import Darwin
import Foundation

/// A download keeps the same parent and Updates descriptors through promotion.
/// Never chmod the user's general cache directory or an unverified path.
public final class AppUpdateCacheDirectory: Sendable {
    private let parent: Int32
    private let directory: Int32
    public let url: URL
    private static let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
    private static let unavailable = AppUpdateCacheLocationError.unavailable

    public static func existing() -> AppUpdateCacheDirectory? {
        guard let updates = AppUpdateCacheLocation.updatesURL else { return nil }
        return try? AppUpdateCacheDirectory(updates)
    }

    public static func prepare() throws -> AppUpdateCacheDirectory {
        guard let updates = AppUpdateCacheLocation.updatesURL else { throw unavailable }
        return try AppUpdateCacheDirectory(updates, create: true)
    }

    public convenience init(_ updates: URL) throws {
        try self.init(updates, create: false)
    }

    // Only the explicit preparation path can migrate a cache. Tests use an
    // isolated cache root with the same application-specific layout.
    init(_ updates: URL, create: Bool) throws {
        let base = updates.deletingLastPathComponent()
        guard updates.isFileURL, updates.lastPathComponent == "Updates",
              !create || base.lastPathComponent == "CleanNest" else { throw Self.unavailable }
        let root = Darwin.open(base.deletingLastPathComponent().path, Self.flags)
        guard root >= 0 else { throw Self.unavailable }
        defer { close(root) }
        var rootInfo = stat()
        guard fstat(root, &rootInfo) == 0, rootInfo.st_mode & S_IFMT == S_IFDIR,
              rootInfo.st_uid == geteuid(), rootInfo.st_mode & 0o022 == 0 else { throw Self.unavailable }
        let p = try Self.openDirectory(root, base.lastPathComponent, create: create)
        do {
            let d = try Self.openDirectory(p, "Updates", create: create)
            do {
                var info = stat()
                guard fstat(d, &info) == 0,
                      (info.st_mode & 0o7777 == 0o700 || (create && fchmod(d, 0o700) == 0)),
                      fstat(d, &info) == 0, info.st_mode & 0o7777 == 0o700,
                      info.st_uid == geteuid() else { throw Self.unavailable }
            } catch {
                close(d)
                throw error
            }
            directory = d
        } catch {
            close(p)
            throw error
        }
        parent = p
        url = updates
        if create { try migrateExistingFiles() }
    }

    deinit { close(directory); close(parent) }

    private func migrateExistingFiles() throws {
        let fd = openat(directory, ".", Self.flags)
        guard fd >= 0 else { throw Self.unavailable }
        guard let stream = fdopendir(fd) else {
            close(fd)
            throw Self.unavailable
        }
        defer { closedir(stream) }
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { throw Self.unavailable }
                return
            }
            let filename = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            guard filename.hasSuffix(".pkg") || filename.hasSuffix(".part")
                    || filename.hasSuffix(".pkg.part.meta.json") else { continue }
            var info = stat()
            guard fstatat(directory, filename, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
                  info.st_nlink == 1, info.st_mode & 0o7777 != 0o600 else { continue }
            // openFile rechecks the opened inode both before and after fchmod.
            try openFile(url.appendingPathComponent(filename), migrating: true).close()
        }
    }

    private static func openDirectory(_ fd: Int32, _ name: String, create: Bool) throws -> Int32 {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else {
            throw unavailable
        }
        if create && mkdirat(fd, name, 0o700) != 0 && errno != EEXIST { throw unavailable }
        let result = openat(fd, name, flags)
        guard result >= 0 else { throw unavailable }
        var info = stat()
        guard fstat(result, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else {
            close(result)
            throw unavailable
        }
        return result
    }

    private func name(_ file: URL) throws -> String {
        var p = stat(), d = stat(), current = stat()
        let base = url.deletingLastPathComponent()
        let name = file.lastPathComponent
        guard file.isFileURL, file.deletingLastPathComponent().path == url.path,
              !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0"),
              fstat(parent, &p) == 0, p.st_uid == geteuid(), p.st_mode & 0o022 == 0,
              lstat(base.path, &current) == 0, current.st_dev == p.st_dev, current.st_ino == p.st_ino,
              fstat(directory, &d) == 0, d.st_uid == geteuid(), d.st_mode & 0o7777 == 0o700,
              fstatat(parent, "Updates", &current, AT_SYMLINK_NOFOLLOW) == 0,
              current.st_dev == d.st_dev, current.st_ino == d.st_ino else { throw Self.unavailable }
        return name
    }

    private func openFile(_ file: URL, flags: Int32 = O_RDONLY, offset: Int64? = nil,
                          migrating: Bool = false) throws -> FileHandle {
        guard [O_RDONLY, O_WRONLY, O_WRONLY | O_CREAT | O_EXCL].contains(flags) else { throw Self.unavailable }
        let fd = openat(directory, try name(file), flags | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, mode_t(0o600))
        guard fd >= 0 else { throw Self.unavailable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_nlink == 1,
              offset == nil || info.st_size == offset,
              (info.st_mode & 0o7777 == 0o600 || (migrating && fchmod(fd, 0o600) == 0)),
              fstat(fd, &info) == 0, info.st_mode & 0o7777 == 0o600,
              info.st_uid == geteuid(), info.st_nlink == 1, info.st_mode & S_IFMT == S_IFREG,
              offset == nil || info.st_size == offset else { throw Self.unavailable }
        return handle
    }

    public func openPartialFile(at file: URL, flags: Int32, expectedOffset: Int64,
                                expectedIdentity: AppUpdateCachedFileIdentity? = nil) throws -> FileHandle {
        let handle = try openFile(file, flags: flags, offset: expectedOffset)
        if let expectedIdentity, try AppUpdateCachedFileIdentity.capture(handle) != expectedIdentity {
            throw Self.unavailable
        }
        return handle
    }

    public func identity(_ file: URL) throws -> AppUpdateCachedFileIdentity {
        let handle = try openFile(file)
        defer { try? handle.close() }
        return try AppUpdateCachedFileIdentity.capture(handle)
    }

    public func verify(_ file: URL, package: AppUpdatePackage) throws -> AppUpdateCachedFileIdentity {
        let handle = try openFile(file)
        defer { try? handle.close() }
        let before = try AppUpdateCachedFileIdentity.capture(handle)
        try AppUpdatePackageVerifier.verify(handle, package: package)
        guard try identity(file) == before else { throw Self.unavailable }
        return before
    }

    public func promote(_ part: URL, to file: URL, verified: AppUpdateCachedFileIdentity) throws {
        guard try identity(part) == verified,
              renameat(directory, try name(part), directory, try name(file)) == 0,
              try identity(file) == verified else { throw Self.unavailable }
        try remove(AppUpdateDownloadRangePlanner.metadataURL(for: part))
    }

    public func remove(_ file: URL) throws {
        guard unlinkat(directory, try name(file), 0) == 0 || errno == ENOENT else { throw Self.unavailable }
    }

    public func removePartialFiles(at part: URL) throws {
        try remove(part)
        try remove(AppUpdateDownloadRangePlanner.metadataURL(for: part))
    }

    public func loadPartialMetadata(for part: URL) -> AppUpdatePartialMetadata? {
        guard let handle = try? openFile(AppUpdateDownloadRangePlanner.metadataURL(for: part)) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 8193), data.count <= 8192 else { return nil }
        return try? JSONDecoder().decode(AppUpdatePartialMetadata.self, from: data)
    }

    public func savePartialMetadata(_ metadata: AppUpdatePartialMetadata, for part: URL) throws {
        let file = AppUpdateDownloadRangePlanner.metadataURL(for: part)
        let handle = try openFile(file, flags: O_WRONLY | O_CREAT | O_EXCL, offset: 0)
        try handle.write(contentsOf: JSONEncoder().encode(metadata))
        try handle.close()
    }

    public var relaunchIntentURL: URL {
        url.appendingPathComponent(AppUpdateRelaunchIntent.fileName, isDirectory: false)
    }

    public var activeWriteLockURL: URL {
        url.appendingPathComponent(AppUpdateActiveWriteLock.fileName, isDirectory: false)
    }

    /// Atomically writes `active-write-lock.json` inside the validated `0700` Updates directory
    /// using an `O_NOFOLLOW | O_EXCL` `0600` temporary file promoted via `renameat`.
    public func writeActiveWriteLock(_ lock: AppUpdateActiveWriteLock) throws {
        guard lock.isValid(at: lock.createdAtEpoch) else { throw Self.unavailable }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(lock)
        guard payload.count <= 4096 else { throw Self.unavailable }

        let tempFile = url.appendingPathComponent(
            "\(AppUpdateActiveWriteLock.fileName).tmp.\(UUID().uuidString)",
            isDirectory: false
        )
        let targetFile = activeWriteLockURL
        do {
            let handle = try openFile(tempFile, flags: O_WRONLY | O_CREAT | O_EXCL, offset: 0)
            do {
                try handle.write(contentsOf: payload)
                try handle.close()
            } catch {
                try? handle.close()
                throw error
            }
            let tempName = try name(tempFile)
            let targetName = try name(targetFile)
            guard renameat(directory, tempName, directory, targetName) == 0 else {
                throw Self.unavailable
            }
            try openFile(targetFile).close()
        } catch {
            try? remove(tempFile)
            throw error
        }
    }

    public func readActiveWriteLock() -> AppUpdateActiveWriteLock? {
        guard let handle = try? openFile(activeWriteLockURL) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4097), data.count <= 4096 else { return nil }
        return try? JSONDecoder().decode(AppUpdateActiveWriteLock.self, from: data)
    }

    public func removeActiveWriteLock() throws {
        try remove(activeWriteLockURL)
    }

    /// Atomically writes `relaunch-intent.json` inside the validated `0700` Updates directory
    /// using an `O_NOFOLLOW | O_EXCL` `0600` temporary file promoted via `renameat`.
    public func writeRelaunchIntent(_ intent: AppUpdateRelaunchIntent) throws {
        guard intent.isValid(at: intent.createdAtEpoch) else { throw Self.unavailable }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(intent)
        guard payload.count <= 4096 else { throw Self.unavailable }

        let tempFile = url.appendingPathComponent(
            "\(AppUpdateRelaunchIntent.fileName).tmp.\(UUID().uuidString)",
            isDirectory: false
        )
        let targetFile = relaunchIntentURL
        do {
            let handle = try openFile(tempFile, flags: O_WRONLY | O_CREAT | O_EXCL, offset: 0)
            do {
                try handle.write(contentsOf: payload)
                try handle.close()
            } catch {
                try? handle.close()
                throw error
            }
            let tempName = try name(tempFile)
            let targetName = try name(targetFile)
            guard renameat(directory, tempName, directory, targetName) == 0 else {
                throw Self.unavailable
            }
            // Verify promoted target is a regular 0600 file owned by current user.
            try openFile(targetFile).close()
        } catch {
            try? remove(tempFile)
            throw error
        }
    }

    public func readRelaunchIntent() -> AppUpdateRelaunchIntent? {
        guard let handle = try? openFile(relaunchIntentURL) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4097), data.count <= 4096 else { return nil }
        return try? JSONDecoder().decode(AppUpdateRelaunchIntent.self, from: data)
    }

    public func removeRelaunchIntent() throws {
        try remove(relaunchIntentURL)
    }

    /// Safely removes stale update packages and expired relaunch beacons using fd-anchored
    /// `fstatat(..., AT_SYMLINK_NOFOLLOW)` and `unlinkat`, never dereferencing symlinks.
    @discardableResult
    public func cleanupStaleArtifacts(
        localVersion: String?,
        localBuild: String?,
        nowEpoch: Int64 = Int64(Date().timeIntervalSince1970)
    ) throws -> AppUpdateCacheCleanupResult {
        func installed(_ version: String, _ build: String?) -> Bool {
            guard let localVersion else { return false }
            return AppUpdatePolicy.isInstalledVersionAtLeast(
                localVersion: localVersion, localBuild: localBuild, targetVersion: version, targetBuild: build
            )
        }
        // Accept both legacy and digest-prefixed cache names. Never infer that
        // every file is obsolete from an up-to-date (possibly stale) mirror.
        let artifact = try NSRegularExpression(
            pattern: #"\A(?:[a-fA-F0-9]{16}-)?CleanNest-([0-9]+\.[0-9]+\.[0-9]+)-([0-9]+)\.pkg(?:\.part(?:\.meta\.json)?)?\z"#
        )
        _ = try name(relaunchIntentURL)
        let fd = openat(directory, ".", Self.flags)
        guard fd >= 0 else { throw Self.unavailable }
        guard let stream = fdopendir(fd) else {
            close(fd)
            throw Self.unavailable
        }
        defer { closedir(stream) }

        var removedPackages: [String] = []
        var removedStaleIntent = false
        var removedStaleWriteLock = false

        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { throw Self.unavailable }
                break
            }
            let filename = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            guard !filename.isEmpty, filename != ".", filename != ".." else { continue }

            var info = stat()
            guard fstatat(directory, filename, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == geteuid(),
                  info.st_nlink == 1 else {
                continue
            }

            if filename == AppUpdateRelaunchIntent.fileName {
                let shouldRemove: Bool
                if let intent = readRelaunchIntent() {
                    shouldRemove = !intent.isValid(at: nowEpoch) || installed(intent.targetVersion, intent.targetBuild)
                } else {
                    shouldRemove = true
                }
                if shouldRemove {
                    try removeRelaunchIntent()
                    removedStaleIntent = true
                }
                continue
            }

            if filename == AppUpdateActiveWriteLock.fileName {
                let shouldRemove: Bool
                if let lock = readActiveWriteLock() {
                    let ownerAlive = lock.pid > 1 && (kill(lock.pid, 0) == 0 || errno == EPERM)
                    shouldRemove = !lock.isValid(at: nowEpoch) || !ownerAlive
                } else {
                    shouldRemove = true
                }
                if shouldRemove {
                    try removeActiveWriteLock()
                    removedStaleWriteLock = true
                }
                continue
            }

            guard let match = artifact.firstMatch(in: filename, range: NSRange(filename.startIndex..., in: filename)),
                  let version = Range(match.range(at: 1), in: filename),
                  let build = Range(match.range(at: 2), in: filename),
                  installed(String(filename[version]), String(filename[build])) else { continue }
            let file = url.appendingPathComponent(filename)
            if unlinkat(directory, try name(file), 0) == 0 {
                removedPackages.append(filename)
            }
        }

        return AppUpdateCacheCleanupResult(
            removedPackageFiles: removedPackages.sorted(),
            removedStaleIntent: removedStaleIntent,
            removedStaleWriteLock: removedStaleWriteLock
        )
    }
}

import Darwin
import Foundation
import CleanNestCore
import CleanNestThermalContract

public struct CN1ActivationStatus: Equatable, Sendable {
    public let tier: CN1LicenseTier
    public let seats: Int
    public let maskedLicenseID: String
    public let issuedAt: Date

    public init(claims: CN1LicenseClaims) {
        tier = claims.tier
        seats = claims.seats
        maskedLicenseID = claims.maskedLicenseID
        issuedAt = claims.issuedAt
    }
}

public enum CN1LicenseStoreError: Error, Equatable {
    case invalidCredential
    case unusableDirectory
    case storageFailed
}

/// Local activation file. The stored bytes are the normalized credential itself;
/// logs and thrown errors never include that credential or the full license id.
public struct CN1LicenseStore: Sendable {
    private let fileURL: URL
    private let verifier: CN1LicenseVerifier

    public init(
        directory: URL,
        verifier: CN1LicenseVerifier,
        fileManager _: FileManager = .default
    ) {
        fileURL = directory.appendingPathComponent("offline-license.cn1", isDirectory: false)
        self.verifier = verifier
    }

    public static func live(fileManager: FileManager = .default) throws -> CN1LicenseStore {
        CN1LicenseStore(
            directory: CleanNestDataPaths.applicationSupportDirectory(fileManager: fileManager),
            verifier: try CN1LicenseVerifier(),
            fileManager: fileManager
        )
    }

    public func status() -> CN1ActivationStatus? {
        verifiedCredential()?.status
    }

    /// Reads and verifies the stored credential with strict regular-file and
    /// bounded-byte checks so both the UI and privileged XPC calls share the
    /// exact same verified token source.
    public func verifiedCredential() -> (credential: String, status: CN1ActivationStatus)? {
        guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isSymbolicLink != true,
              values.isRegularFile == true,
              let size = values.fileSize,
              size > 0,
              size <= CN1LicenseVerifier.maximumCredentialBytes else {
            return nil
        }
        let descriptor = fileURL.path.withCString { path in
            Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        }
        guard descriptor >= 0 else { return nil }
        defer { Darwin.close(descriptor) }

        var st = stat()
        guard Darwin.fstat(descriptor, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size > 0,
              st.st_size <= Int64(CN1LicenseVerifier.maximumCredentialBytes) else {
            return nil
        }

        let maxRead = CN1LicenseVerifier.maximumCredentialBytes + 1
        var buffer = [UInt8](repeating: 0, count: maxRead)
        var total = 0
        while total < maxRead {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.read(descriptor, base.advanced(by: total), maxRead - total)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { break }
            total += count
        }
        guard total > 0, total <= CN1LicenseVerifier.maximumCredentialBytes else { return nil }
        let data = Data(buffer.prefix(total))
        guard let rawCredential = String(data: data, encoding: .utf8),
              let normalized = CN1LicenseVerifier.normalizedCredential(rawCredential),
              let claims = try? verifier.verify(normalized) else {
            return nil
        }
        return (normalized, CN1ActivationStatus(claims: claims))
    }

    public func activate(_ credential: String) throws -> CN1ActivationStatus {
        let claims: CN1LicenseClaims
        do {
            claims = try verifier.verify(credential)
        } catch {
            throw CN1LicenseStoreError.invalidCredential
        }
        guard let stored = CN1LicenseVerifier.normalizedCredential(credential),
              let data = stored.data(using: .utf8) else {
            throw CN1LicenseStoreError.storageFailed
        }
        let directory = fileURL.deletingLastPathComponent()
        let fileManager = FileManager.default
        do {
            try ensureSafeDirectory(directory, fileManager: fileManager)
            try atomicWrite0600(data: data, to: fileURL, in: directory)
        } catch {
            throw CN1LicenseStoreError.storageFailed
        }
        return CN1ActivationStatus(claims: claims)
    }

    public func remove() throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        do {
            try fileManager.removeItem(at: fileURL)
        } catch {
            throw CN1LicenseStoreError.storageFailed
        }
    }

    private func ensureSafeDirectory(_ directory: URL, fileManager: FileManager) throws {
        var st = stat()
        let exists = directory.path.withCString { Darwin.lstat($0, &st) == 0 }
        if exists {
            guard (st.st_mode & S_IFMT) == S_IFDIR else {
                throw CN1LicenseStoreError.unusableDirectory
            }
        } else {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    /// Writes to a new `0600` temporary file in the same directory, verifies
    /// mode and flushes bytes, then atomically renames over the target path.
    private func atomicWrite0600(data: Data, to destination: URL, in directory: URL) throws {
        var destStat = stat()
        if destination.path.withCString({ Darwin.lstat($0, &destStat) == 0 }),
           (destStat.st_mode & S_IFMT) == S_IFLNK {
            throw CN1LicenseStoreError.storageFailed
        }

        let tempURL = directory.appendingPathComponent(
            ".offline-license-\(UUID().uuidString).tmp",
            isDirectory: false
        )
        let fd = tempURL.path.withCString { path in
            Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        }
        guard fd >= 0 else { throw CN1LicenseStoreError.storageFailed }
        var closed = false
        let cleanup = {
            if !closed {
                Darwin.close(fd)
                closed = true
            }
            _ = tempURL.path.withCString { Darwin.unlink($0) }
        }

        let bytes = Array(data)
        var written = 0
        while written < bytes.count {
            let chunk = bytes.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.write(fd, base.advanced(by: written), bytes.count - written)
            }
            if chunk < 0 {
                if errno == EINTR { continue }
                cleanup()
                throw CN1LicenseStoreError.storageFailed
            }
            written += chunk
        }

        guard Darwin.fchmod(fd, 0o600) == 0,
              Darwin.fsync(fd) == 0 else {
            cleanup()
            throw CN1LicenseStoreError.storageFailed
        }
        guard Darwin.close(fd) == 0 else {
            closed = true
            _ = tempURL.path.withCString { Darwin.unlink($0) }
            throw CN1LicenseStoreError.storageFailed
        }
        closed = true

        let renamed = tempURL.path.withCString { src in
            destination.path.withCString { dst in
                Darwin.rename(src, dst)
            }
        }
        guard renamed == 0 else {
            _ = tempURL.path.withCString { Darwin.unlink($0) }
            throw CN1LicenseStoreError.storageFailed
        }
    }
}

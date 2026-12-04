import Darwin
import Foundation

public struct FileTreeTraversalEvidence: Codable, Equatable, Hashable, Sendable {
    public let rootWasReadable: Bool
    public let visitedEntryCount: Int
    public let regularFileCount: Int
    public let unreadableEntryCount: Int
    public let crossVolumeEntryCount: Int
    public let symbolicLinkCount: Int
    public let externalSymbolicLinkCount: Int
    public let skippedProtectedSubtreeCount: Int
    public let reachedEntryLimit: Bool
    public let entryLimit: Int?

    private enum CodingKeys: String, CodingKey {
        case rootWasReadable
        case visitedEntryCount
        case regularFileCount
        case unreadableEntryCount
        case crossVolumeEntryCount
        case symbolicLinkCount
        case externalSymbolicLinkCount
        case skippedProtectedSubtreeCount
        case reachedEntryLimit
        case entryLimit
    }

    public init(
        rootWasReadable: Bool,
        visitedEntryCount: Int,
        regularFileCount: Int,
        unreadableEntryCount: Int,
        crossVolumeEntryCount: Int,
        symbolicLinkCount: Int,
        externalSymbolicLinkCount: Int = 0,
        skippedProtectedSubtreeCount: Int = 0,
        reachedEntryLimit: Bool,
        entryLimit: Int?
    ) {
        self.rootWasReadable = rootWasReadable
        self.visitedEntryCount = max(0, visitedEntryCount)
        self.regularFileCount = max(0, regularFileCount)
        self.unreadableEntryCount = max(0, unreadableEntryCount)
        self.crossVolumeEntryCount = max(0, crossVolumeEntryCount)
        self.symbolicLinkCount = max(0, symbolicLinkCount)
        self.externalSymbolicLinkCount = max(0, min(max(0, symbolicLinkCount), externalSymbolicLinkCount))
        self.skippedProtectedSubtreeCount = max(0, skippedProtectedSubtreeCount)
        self.reachedEntryLimit = reachedEntryLimit
        self.entryLimit = entryLimit.map { max(1, $0) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let symbolicLinks = try container.decode(Int.self, forKey: .symbolicLinkCount)
        self.init(
            rootWasReadable: try container.decode(Bool.self, forKey: .rootWasReadable),
            visitedEntryCount: try container.decode(Int.self, forKey: .visitedEntryCount),
            regularFileCount: try container.decode(Int.self, forKey: .regularFileCount),
            unreadableEntryCount: try container.decode(Int.self, forKey: .unreadableEntryCount),
            crossVolumeEntryCount: try container.decode(Int.self, forKey: .crossVolumeEntryCount),
            symbolicLinkCount: symbolicLinks,
            externalSymbolicLinkCount: try container.decodeIfPresent(Int.self, forKey: .externalSymbolicLinkCount) ?? symbolicLinks,
            skippedProtectedSubtreeCount: try container.decodeIfPresent(Int.self, forKey: .skippedProtectedSubtreeCount) ?? 0,
            reachedEntryLimit: try container.decode(Bool.self, forKey: .reachedEntryLimit),
            entryLimit: try container.decodeIfPresent(Int.self, forKey: .entryLimit)
        )
    }

    public var isCompleteWithinFileSystem: Bool {
        rootWasReadable && !reachedEntryLimit && unreadableEntryCount == 0 && skippedProtectedSubtreeCount == 0
    }

    public static func unreadable(entryLimit: Int?) -> Self {
        Self(
            rootWasReadable: false,
            visitedEntryCount: 0,
            regularFileCount: 0,
            unreadableEntryCount: 1,
            crossVolumeEntryCount: 0,
            symbolicLinkCount: 0,
            reachedEntryLimit: false,
            entryLimit: entryLimit
        )
    }
}

public struct FileTreeLargeFile: Equatable, Hashable, Sendable {
    public let url: URL
    public let allocatedBytes: Int64
    public let modifiedAt: Date

    public init(url: URL, allocatedBytes: Int64, modifiedAt: Date) {
        self.url = url.standardizedFileURL
        self.allocatedBytes = max(0, allocatedBytes)
        self.modifiedAt = modifiedAt
    }
}

public struct FileTreeMetrics: Sendable {
    public let allocatedBytes: Int64
    public let latestModificationDate: Date?
    public let traversal: FileTreeTraversalEvidence
    public let largestFiles: [FileTreeLargeFile]

    public init(
        allocatedBytes: Int64,
        latestModificationDate: Date?,
        traversal: FileTreeTraversalEvidence = FileTreeTraversalEvidence(
            rootWasReadable: true,
            visitedEntryCount: 0,
            regularFileCount: 0,
            unreadableEntryCount: 0,
            crossVolumeEntryCount: 0,
            symbolicLinkCount: 0,
            reachedEntryLimit: false,
            entryLimit: nil
        ),
        largestFiles: [FileTreeLargeFile] = []
    ) {
        self.allocatedBytes = allocatedBytes
        self.latestModificationDate = latestModificationDate
        self.traversal = traversal
        self.largestFiles = largestFiles
    }
}

public struct FileTreeChildrenResult: Sendable {
    public let children: [URL]
    public let readErrorCount: Int

    public init(children: [URL], readErrorCount: Int) {
        self.children = children
        self.readErrorCount = max(0, readErrorCount)
    }
}

public enum FileTree {
    public static func allocatedSize(of root: URL, skipPackages: Bool = false) -> Int64 {
        metrics(of: root, skipPackages: skipPackages).allocatedBytes
    }

    public static func metrics(
        of root: URL,
        skipPackages: Bool = false,
        includeLatestModificationDate: Bool = false,
        maximumEntries: Int? = 500_000,
        stayOnFileSystem: Bool = false,
        largestFilesLimit: Int = 0,
        excludedDirectoryPaths: Set<String> = []
    ) -> FileTreeMetrics {
        let normalizedMaximumEntries = maximumEntries.map { max(1, $0) }
        let normalizedLargeLimit = max(0, min(largestFilesLimit, 128))
        let rootPath = root.standardizedFileURL.path
        if DiskPrivacyPolicy.matchesProtectedSubtree(path: rootPath, excludedPaths: excludedDirectoryPaths) {
            return FileTreeMetrics(
                allocatedBytes: 0,
                latestModificationDate: nil,
                traversal: FileTreeTraversalEvidence(
                    rootWasReadable: true,
                    visitedEntryCount: 0,
                    regularFileCount: 0,
                    unreadableEntryCount: 0,
                    crossVolumeEntryCount: 0,
                    symbolicLinkCount: 0,
                    skippedProtectedSubtreeCount: 1,
                    reachedEntryLimit: false,
                    entryLimit: normalizedMaximumEntries
                )
            )
        }
        var rootStat = stat()
        let rootStatus = rootPath.withCString { lstat($0, &rootStat) }
        guard rootStatus == 0 else {
            return FileTreeMetrics(
                allocatedBytes: 0,
                latestModificationDate: nil,
                traversal: .unreadable(entryLimit: normalizedMaximumEntries)
            )
        }
        if (rootStat.st_mode & S_IFMT) == S_IFREG {
            let fileBytes = max(0, Int64(rootStat.st_blocks) * 512)
            let modified = modificationDate(from: rootStat)
            let largest: [FileTreeLargeFile] = normalizedLargeLimit > 0 && fileBytes > 0
                ? [FileTreeLargeFile(url: root, allocatedBytes: fileBytes, modifiedAt: modified)]
                : []
            return FileTreeMetrics(
                allocatedBytes: fileBytes,
                latestModificationDate: includeLatestModificationDate ? modified : nil,
                traversal: FileTreeTraversalEvidence(
                    rootWasReadable: true,
                    visitedEntryCount: 1,
                    regularFileCount: 1,
                    unreadableEntryCount: 0,
                    crossVolumeEntryCount: 0,
                    symbolicLinkCount: 0,
                    reachedEntryLimit: false,
                    entryLimit: normalizedMaximumEntries
                ),
                largestFiles: largest
            )
        }
        guard (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            let isLink = (rootStat.st_mode & S_IFMT) == S_IFLNK
            return FileTreeMetrics(
                allocatedBytes: 0,
                latestModificationDate: nil,
                traversal: FileTreeTraversalEvidence(
                    rootWasReadable: true,
                    visitedEntryCount: 1,
                    regularFileCount: 0,
                    unreadableEntryCount: 0,
                    crossVolumeEntryCount: 0,
                    symbolicLinkCount: isLink ? 1 : 0,
                    externalSymbolicLinkCount: isLink ? 1 : 0,
                    reachedEntryLimit: false,
                    entryLimit: normalizedMaximumEntries
                )
            )
        }

        guard let rootCString = strdup(rootPath) else {
            return FileTreeMetrics(
                allocatedBytes: 0,
                latestModificationDate: nil,
                traversal: .unreadable(entryLimit: normalizedMaximumEntries)
            )
        }
        defer { free(rootCString) }

        let paths = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: 2)
        paths.initialize(repeating: nil, count: 2)
        paths[0] = rootCString
        defer { paths.deinitialize(count: 2); paths.deallocate() }

        var options = FTS_PHYSICAL | FTS_NOCHDIR
        if stayOnFileSystem { options |= FTS_XDEV }
        guard let stream = fts_open(
            UnsafePointer(paths),
            options,
            nil
        ) else {
            return FileTreeMetrics(
                allocatedBytes: 0,
                latestModificationDate: nil,
                traversal: .unreadable(entryLimit: normalizedMaximumEntries)
            )
        }
        defer { fts_close(stream) }

        var total: Int64 = 0
        var latestModificationDate: Date?
        var visited = 0
        var regularFiles = 0
        var unreadableEntries = 0
        var crossVolumeEntries = 0
        var symbolicLinks = 0
        var externalSymbolicLinks = 0
        var skippedProtectedSubtrees = 0
        var reachedEntryLimit = false
        var topLargeFiles: [(path: String, bytes: Int64, modifiedAt: Date)] = []
        var minTopLargeBytes: Int64 = 0
        if normalizedLargeLimit > 0 {
            topLargeFiles.reserveCapacity(normalizedLargeLimit + 1)
        }
        let canonicalRootPath = canonicalDirectoryPath(rootPath) ?? rootPath
        if DiskPrivacyPolicy.matchesProtectedSubtree(path: canonicalRootPath, excludedPaths: excludedDirectoryPaths) {
            return FileTreeMetrics(
                allocatedBytes: 0,
                latestModificationDate: nil,
                traversal: FileTreeTraversalEvidence(
                    rootWasReadable: true,
                    visitedEntryCount: 0,
                    regularFileCount: 0,
                    unreadableEntryCount: 0,
                    crossVolumeEntryCount: 0,
                    symbolicLinkCount: 0,
                    skippedProtectedSubtreeCount: 1,
                    reachedEntryLimit: false,
                    entryLimit: normalizedMaximumEntries
                )
            )
        }

        // fts performs a physical POSIX walk and never constructs one NSURL +
        // resource-value cache per entry. That keeps a large cache tree from
        // inflating the main process allocator by several gigabytes.
        while !Task.isCancelled, let entry = fts_read(stream) {
            let info = Int32(entry.pointee.fts_info)
            if entry.pointee.fts_level == FTS_ROOTLEVEL { continue }
            if info == FTS_D,
               !excludedDirectoryPaths.isEmpty,
               let rawPath = entry.pointee.fts_path,
               DiskPrivacyPolicy.matchesProtectedSubtree(
                   path: String(cString: rawPath),
                   excludedPaths: excludedDirectoryPaths
               ) {
                skippedProtectedSubtrees += 1
                _ = fts_set(stream, entry, FTS_SKIP)
                continue
            }
            if let normalizedMaximumEntries, visited >= normalizedMaximumEntries {
                reachedEntryLimit = true
                break
            }
            visited += 1

            if info == FTS_DNR || info == FTS_ERR || info == FTS_NS {
                unreadableEntries += 1
                continue
            }
            if info == FTS_SL || info == FTS_SLNONE {
                symbolicLinks += 1
                if symlinkEscapesRoot(
                    entryPath: entry.pointee.fts_path,
                    rootPath: rootPath,
                    canonicalRootPath: canonicalRootPath
                ) {
                    externalSymbolicLinks += 1
                }
                continue
            }
            if stayOnFileSystem,
               let statPointer = entry.pointee.fts_statp,
               statPointer.pointee.st_dev != rootStat.st_dev {
                crossVolumeEntries += 1
                if info == FTS_D { _ = fts_set(stream, entry, FTS_SKIP) }
                continue
            }

            if skipPackages,
               info == FTS_D,
               isPackagePath(entry.pointee.fts_path) {
                _ = fts_set(stream, entry, FTS_SKIP)
                continue
            }
            guard info == FTS_F,
                  let statPointer = entry.pointee.fts_statp else { continue }
            let fileStat = statPointer.pointee
            regularFiles += 1
            let fileBytes = max(0, Int64(fileStat.st_blocks) * 512)
            total += fileBytes
            if includeLatestModificationDate {
                let modified = modificationDate(from: fileStat)
                latestModificationDate = latestModificationDate.map {
                    max($0, modified)
                } ?? modified
            }
            if normalizedLargeLimit > 0,
               fileBytes > 0,
               (topLargeFiles.count < normalizedLargeLimit || fileBytes > minTopLargeBytes),
               let rawPath = entry.pointee.fts_path {
                let filePath = String(cString: rawPath)
                let modified = modificationDate(from: fileStat)
                topLargeFiles.append((filePath, fileBytes, modified))
                if topLargeFiles.count > normalizedLargeLimit {
                    topLargeFiles.sort {
                        if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
                        return $0.path < $1.path
                    }
                    topLargeFiles.removeLast(topLargeFiles.count - normalizedLargeLimit)
                    minTopLargeBytes = topLargeFiles.last?.bytes ?? 0
                } else if topLargeFiles.count == normalizedLargeLimit {
                    topLargeFiles.sort {
                        if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
                        return $0.path < $1.path
                    }
                    minTopLargeBytes = topLargeFiles.last?.bytes ?? 0
                }
            }
        }
        let largestFiles = topLargeFiles
            .sorted {
                if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
                return $0.path < $1.path
            }
            .map {
                FileTreeLargeFile(
                    url: URL(fileURLWithPath: $0.path, isDirectory: false),
                    allocatedBytes: $0.bytes,
                    modifiedAt: $0.modifiedAt
                )
            }
        return FileTreeMetrics(
            allocatedBytes: total,
            latestModificationDate: latestModificationDate,
            traversal: FileTreeTraversalEvidence(
                rootWasReadable: true,
                visitedEntryCount: visited,
                regularFileCount: regularFiles,
                unreadableEntryCount: unreadableEntries,
                crossVolumeEntryCount: crossVolumeEntries,
                symbolicLinkCount: symbolicLinks,
                externalSymbolicLinkCount: externalSymbolicLinks,
                skippedProtectedSubtreeCount: skippedProtectedSubtrees,
                reachedEntryLimit: reachedEntryLimit,
                entryLimit: normalizedMaximumEntries
            ),
            largestFiles: largestFiles
        )
    }

    private static func canonicalDirectoryPath(_ path: String) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(PATH_MAX)) { buffer in
            guard let base = buffer.baseAddress else { return nil }
            guard path.withCString({ Darwin.realpath($0, base) }) != nil else { return nil }
            return String(cString: base)
        }
    }

    private static func symlinkEscapesRoot(
        entryPath: UnsafeMutablePointer<CChar>?,
        rootPath: String,
        canonicalRootPath: String
    ) -> Bool {
        guard let entryPath else { return true }
        let target: String? = withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(PATH_MAX) + 1) { buffer in
            guard let base = buffer.baseAddress else { return nil }
            let length = Darwin.readlink(entryPath, base, buffer.count - 1)
            guard length > 0 else { return nil }
            base[length] = 0
            return String(cString: base)
        }
        guard let target else { return true }

        let entryString = String(cString: entryPath)
        let parentURL = URL(fileURLWithPath: entryString).deletingLastPathComponent()
        let lexicalURL = target.hasPrefix("/")
            ? URL(fileURLWithPath: target).standardizedFileURL
            : URL(fileURLWithPath: target, relativeTo: parentURL).standardizedFileURL
        let lexicalPath = lexicalURL.path
        let lexicallyContained = lexicalPath == rootPath
            || lexicalPath.hasPrefix(rootPath + "/")
            || lexicalPath == canonicalRootPath
            || lexicalPath.hasPrefix(canonicalRootPath + "/")
        guard lexicallyContained else { return true }

        return withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(PATH_MAX)) { buffer in
            guard let base = buffer.baseAddress else { return true }
            if Darwin.realpath(entryPath, base) != nil {
                let resolved = String(cString: base)
                return !(resolved == canonicalRootPath || resolved.hasPrefix(canonicalRootPath + "/"))
            }
            let code = errno
            return !(code == ENOENT || code == ELOOP)
        }
    }

    private static func modificationDate(from fileStat: stat) -> Date {
        Date(
            timeIntervalSince1970: TimeInterval(fileStat.st_mtimespec.tv_sec)
                + TimeInterval(fileStat.st_mtimespec.tv_nsec) / 1_000_000_000
        )
    }

    private static let packageExtensionNames: Set<String> = [
        "app", "bundle", "framework", "plugin", "kext", "pkg",
        "xcodeproj", "xcworkspace", "playground", "photoslibrary",
        "imovielibrary", "musiclibrary", "logicx", "garageband",
        "prefpane", "mdimporter", "qlgenerator", "saver", "workflow"
    ]

    private static func isPackagePath(_ path: UnsafeMutablePointer<CChar>?) -> Bool {
        guard let path else { return false }
        let length = strlen(path)
        guard length > 1 else { return false }
        let bytes = UnsafeRawPointer(path).assumingMemoryBound(to: UInt8.self)
        var end = length
        while end > 0 && bytes[end - 1] == UInt8(ascii: "/") {
            end -= 1
        }
        guard end > 1 else { return false }
        var dotIndex: Int?
        var index = end
        while index > 0 {
            index -= 1
            let byte = bytes[index]
            if byte == UInt8(ascii: "/") { break }
            if byte == UInt8(ascii: ".") {
                dotIndex = index
                break
            }
        }
        guard let dotIndex, dotIndex + 1 < end else { return false }
        let extLength = end - (dotIndex + 1)
        guard extLength <= 20 else { return false }
        let slice = UnsafeBufferPointer(start: bytes.advanced(by: dotIndex + 1), count: extLength)
        let ext = String(decoding: slice, as: UTF8.self).lowercased()
        return packageExtensionNames.contains(ext)
    }

    public static func directChildren(
        of root: URL,
        includingHidden: Bool = false
    ) -> [URL] {
        directChildrenResult(of: root, includingHidden: includingHidden).children
    }

    public static func directChildrenResult(
        of root: URL,
        includingHidden: Bool = false
    ) -> FileTreeChildrenResult {
        var readErrorCount = 0
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey],
            options: includingHidden
                ? [.skipsSubdirectoryDescendants]
                : [.skipsHiddenFiles, .skipsSubdirectoryDescendants],
            errorHandler: { _, _ in
                readErrorCount += 1
                return true
            }
        ) else {
            return FileTreeChildrenResult(children: [], readErrorCount: 1)
        }

        var children: [URL] = []
        var exhausted = false
        while !exhausted, !Task.isCancelled {
            autoreleasepool {
                for _ in 0..<256 {
                    guard !Task.isCancelled,
                          let url = enumerator.nextObject() as? URL else {
                        exhausted = true
                        break
                    }
                    // Recreate the URL from its path so prefetched resource
                    // values from DirectoryEnumerator cannot escape this pool.
                    children.append(
                        URL(fileURLWithPath: (url.path as NSString).standardizingPath)
                    )
                }
            }
        }
        return FileTreeChildrenResult(children: children, readErrorCount: readErrorCount)
    }
}

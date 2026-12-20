import CryptoKit
import Darwin
import Foundation

// MARK: - APFS Honest Physical File Accounting

/// Read-only physical accounting captured for a single filesystem entry via `lstat`,
/// `getattrlist(ATTR_CMNEXT_EXT_FLAGS, FSOPT_NOFOLLOW)`, and `getxattr`.
public struct APFSFilePhysicalAccounting: Codable, Equatable, Sendable {
    public static let timeMachineExcludeXattrName = "com.apple.metadata:com_apple_backup_excludeItem"
    public static let extendedFlagMayShareBlocks: UInt64 = 0x0000_0001
    public static let extendedFlagNoXattrs: UInt64 = 0x0000_0002

    public let path: String
    public let logicalBytes: Int64
    public let allocatedBytes: Int64
    public let mayShareBlocks: Bool
    public let exclusivePhysicalBytes: Int64
    public let sharedBlockBytes: Int64
    public let deviceID: UInt64
    public let inode: UInt64
    public let hardLinkCount: UInt32
    public let isRegularFile: Bool
    public let isDirectory: Bool
    public let isSymbolicLink: Bool
    public let modificationDate: Date
    public let isTimeMachineExcluded: Bool

    public init(
        path: String,
        logicalBytes: Int64,
        allocatedBytes: Int64,
        mayShareBlocks: Bool,
        deviceID: UInt64,
        inode: UInt64,
        hardLinkCount: UInt32,
        isRegularFile: Bool,
        isDirectory: Bool,
        isSymbolicLink: Bool,
        modificationDate: Date,
        isTimeMachineExcluded: Bool
    ) {
        self.path = path
        self.logicalBytes = max(0, logicalBytes)
        let safeAllocated = max(0, allocatedBytes)
        self.allocatedBytes = safeAllocated
        self.mayShareBlocks = mayShareBlocks
        self.exclusivePhysicalBytes = mayShareBlocks ? 0 : safeAllocated
        self.sharedBlockBytes = mayShareBlocks ? safeAllocated : 0
        self.deviceID = deviceID
        self.inode = inode
        self.hardLinkCount = hardLinkCount
        self.isRegularFile = isRegularFile
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.modificationDate = modificationDate
        self.isTimeMachineExcluded = isTimeMachineExcluded
    }

    /// Reads extended APFS flags via `getattrlist(ATTR_CMNEXT_EXT_FLAGS)` without following symlinks.
    public static func readExtendedFlags(atPath path: String) -> UInt64? {
        var list = attrlist()
        list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        list.commonattr = UInt32(ATTR_CMN_RETURNED_ATTRS)
        list.forkattr = UInt32(ATTR_CMNEXT_EXT_FLAGS)

        var buffer = [UInt8](repeating: 0, count: 64)
        let options = UInt32(FSOPT_NOFOLLOW) | UInt32(FSOPT_ATTR_CMN_EXTENDED)
        let rc: Int32 = path.withCString { cPath in
            buffer.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return -1 }
                return getattrlist(cPath, &list, base, raw.count, options)
            }
        }
        guard rc == 0 else { return nil }

        // Packed layout:
        // [0..<4]:   UInt32 length
        // [4..<24]:  attribute_set_t (5 x UInt32: common, vol, dir, file, fork)
        // [24..<32]: UInt64 extended flags (present when returned.forkattr & ATTR_CMNEXT_EXT_FLAGS != 0)
        guard buffer.count >= 32 else { return nil }
        var length: UInt32 = 0
        var returned = attribute_set_t()
        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            memcpy(&length, base, MemoryLayout<UInt32>.size)
            memcpy(&returned, base.advanced(by: 4), MemoryLayout<attribute_set_t>.size)
        }
        guard length >= 32,
              (returned.forkattr & UInt32(ATTR_CMNEXT_EXT_FLAGS)) != 0 else {
            return nil
        }

        var extendedFlags: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            memcpy(&extendedFlags, base.advanced(by: 24), MemoryLayout<UInt64>.size)
        }
        return extendedFlags
    }

    /// Checks whether the Time Machine backup exclusion xattr is present without following symlinks.
    public static func readTimeMachineExcluded(atPath path: String, extendedFlags: UInt64? = nil) -> Bool {
        if let flags = extendedFlags, (flags & extendedFlagNoXattrs) != 0 {
            return false
        }
        let size = path.withCString { cPath in
            timeMachineExcludeXattrName.withCString { cAttr in
                getxattr(cPath, cAttr, nil, 0, 0, XATTR_NOFOLLOW)
            }
        }
        return size > 0
    }

    /// Captures honest physical accounting for one path without following symlinks.
    public static func inspect(at url: URL) -> APFSFilePhysicalAccounting? {
        let standardized = url.standardizedFileURL
        var st = stat()
        guard standardized.path.withCString({ lstat($0, &st) }) == 0 else {
            return nil
        }
        let fileType = st.st_mode & S_IFMT
        let isReg = fileType == S_IFREG
        let isDir = fileType == S_IFDIR
        let isLnk = fileType == S_IFLNK
        let modDate = Date(
            timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)
                + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
        )

        let extFlags = isLnk ? nil : readExtendedFlags(atPath: standardized.path)
        let mayShare = isReg && ((extFlags ?? 0) & extendedFlagMayShareBlocks) != 0
        let tmExcluded = isLnk ? false : readTimeMachineExcluded(atPath: standardized.path, extendedFlags: extFlags)
        let allocated: Int64 = isReg ? max(0, Int64(st.st_blocks) * 512) : 0
        let logical: Int64 = isReg ? max(0, Int64(st.st_size)) : 0

        return APFSFilePhysicalAccounting(
            path: standardized.path,
            logicalBytes: logical,
            allocatedBytes: allocated,
            mayShareBlocks: mayShare,
            deviceID: UInt64(st.st_dev),
            inode: UInt64(st.st_ino),
            hardLinkCount: UInt32(st.st_nlink),
            isRegularFile: isReg,
            isDirectory: isDir,
            isSymbolicLink: isLnk,
            modificationDate: modDate,
            isTimeMachineExcluded: tmExcluded
        )
    }
}

// MARK: - Bounded Radial Space Lens Tree & Vault Models

/// Bounded hierarchical node for radial disk-lens presentation.
public struct SpaceLensNode: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let logicalBytes: Int64
    public let exclusivePhysicalBytes: Int64
    public let sharedBlockBytes: Int64
    public let fileCount: Int
    public let isTimeMachineExcluded: Bool
    public let children: [SpaceLensNode]

    public var totalPhysicalBytes: Int64 {
        exclusivePhysicalBytes + sharedBlockBytes
    }

    public init(
        id: String? = nil,
        name: String,
        path: String,
        isDirectory: Bool,
        logicalBytes: Int64,
        exclusivePhysicalBytes: Int64,
        sharedBlockBytes: Int64,
        fileCount: Int,
        isTimeMachineExcluded: Bool,
        children: [SpaceLensNode] = []
    ) {
        self.id = id ?? path
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.logicalBytes = max(0, logicalBytes)
        self.exclusivePhysicalBytes = max(0, exclusivePhysicalBytes)
        self.sharedBlockBytes = max(0, sharedBlockBytes)
        self.fileCount = max(0, fileCount)
        self.isTimeMachineExcluded = isTimeMachineExcluded
        self.children = children
    }
}

public struct ModelDuplicateCandidateFile: Codable, Equatable, Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let fileName: String
    public let logicalBytes: Int64
    public let allocatedBytes: Int64
    public let mayShareBlocks: Bool
    public let deviceID: UInt64
    public let inode: UInt64
    public let modificationDate: Date

    public init(
        path: String,
        fileName: String,
        logicalBytes: Int64,
        allocatedBytes: Int64,
        mayShareBlocks: Bool,
        deviceID: UInt64,
        inode: UInt64,
        modificationDate: Date
    ) {
        self.path = path
        self.fileName = fileName
        self.logicalBytes = max(0, logicalBytes)
        self.allocatedBytes = max(0, allocatedBytes)
        self.mayShareBlocks = mayShareBlocks
        self.deviceID = deviceID
        self.inode = inode
        self.modificationDate = modificationDate
    }
}

/// Candidate group of regular single-link files on the same APFS volume (`st_dev`)
/// that match in byte size (`>= 1 MiB`) and boundary fingerprint.
public struct ModelDuplicateCandidateGroup: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let deviceID: UInt64
    public let fileSizeBytes: Int64
    public let quickFingerprint: String
    public let files: [ModelDuplicateCandidateFile]
    public let estimatedReclaimablePhysicalBytes: Int64

    public init(
        id: String? = nil,
        deviceID: UInt64,
        fileSizeBytes: Int64,
        quickFingerprint: String,
        files: [ModelDuplicateCandidateFile],
        estimatedReclaimablePhysicalBytes: Int64
    ) {
        self.id = id ?? "\(deviceID):\(fileSizeBytes):\(quickFingerprint)"
        self.deviceID = deviceID
        self.fileSizeBytes = max(0, fileSizeBytes)
        self.quickFingerprint = quickFingerprint
        self.files = files
        self.estimatedReclaimablePhysicalBytes = max(0, estimatedReclaimablePhysicalBytes)
    }
}

/// Stale partial download remnant (`*.part`, `*-partial*`, `*.tmp`, `*.incomplete`).
public struct ModelStalePartialArtifact: Codable, Equatable, Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let fileName: String
    public let logicalBytes: Int64
    public let allocatedBytes: Int64
    public let modificationDate: Date
    public let ageSeconds: TimeInterval

    public init(
        path: String,
        fileName: String,
        logicalBytes: Int64,
        allocatedBytes: Int64,
        modificationDate: Date,
        ageSeconds: TimeInterval
    ) {
        self.path = path
        self.fileName = fileName
        self.logicalBytes = max(0, logicalBytes)
        self.allocatedBytes = max(0, allocatedBytes)
        self.modificationDate = modificationDate
        self.ageSeconds = max(0, ageSeconds)
    }
}

public struct AIModelVaultScanReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let scannedRoots: [String]
    public let totalLogicalBytes: Int64
    public let totalExclusivePhysicalBytes: Int64
    public let totalSharedBlockBytes: Int64
    public let totalFileCount: Int
    public let rootNodes: [SpaceLensNode]
    public let duplicateGroups: [ModelDuplicateCandidateGroup]
    public let stalePartialArtifacts: [ModelStalePartialArtifact]
    public let truncatedByLimit: Bool

    public var totalPhysicalBytes: Int64 {
        totalExclusivePhysicalBytes + totalSharedBlockBytes
    }

    public var totalEstimatedCoWReclaimableBytes: Int64 {
        duplicateGroups.reduce(0) { $0 + $1.estimatedReclaimablePhysicalBytes }
    }

    public init(
        capturedAt: Date = Date(),
        scannedRoots: [String],
        totalLogicalBytes: Int64,
        totalExclusivePhysicalBytes: Int64,
        totalSharedBlockBytes: Int64,
        totalFileCount: Int,
        rootNodes: [SpaceLensNode],
        duplicateGroups: [ModelDuplicateCandidateGroup],
        stalePartialArtifacts: [ModelStalePartialArtifact],
        truncatedByLimit: Bool
    ) {
        self.capturedAt = capturedAt
        self.scannedRoots = scannedRoots
        self.totalLogicalBytes = max(0, totalLogicalBytes)
        self.totalExclusivePhysicalBytes = max(0, totalExclusivePhysicalBytes)
        self.totalSharedBlockBytes = max(0, totalSharedBlockBytes)
        self.totalFileCount = max(0, totalFileCount)
        self.rootNodes = rootNodes
        self.duplicateGroups = duplicateGroups
        self.stalePartialArtifacts = stalePartialArtifacts
        self.truncatedByLimit = truncatedByLimit
    }
}

// MARK: - Read-Only AI Model Vault & APFS Space Lens Scanner

public struct AIModelVaultScanner: Sendable {
    public static let defaultMinimumDuplicateBytes: Int64 = 1_048_576 // 1 MiB
    public static let defaultMaxDepth: Int = 4
    public static let defaultMaxChildrenPerNode: Int = 24
    public static let defaultMaxEntries: Int = 100_000
    public static let quickFingerprintChunkBytes: Int = 65_536

    public let homeDirectory: URL
    public let customRoots: [URL]?
    public let minimumDuplicateBytes: Int64
    public let maxDepth: Int
    public let maxChildrenPerNode: Int
    public let maxEntries: Int

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        customRoots: [URL]? = nil,
        minimumDuplicateBytes: Int64 = AIModelVaultScanner.defaultMinimumDuplicateBytes,
        maxDepth: Int = AIModelVaultScanner.defaultMaxDepth,
        maxChildrenPerNode: Int = AIModelVaultScanner.defaultMaxChildrenPerNode,
        maxEntries: Int = AIModelVaultScanner.defaultMaxEntries
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.customRoots = customRoots?.map(\.standardizedFileURL)
        self.minimumDuplicateBytes = max(1, minimumDuplicateBytes)
        self.maxDepth = max(1, min(maxDepth, 12))
        self.maxChildrenPerNode = max(1, min(maxChildrenPerNode, 128))
        self.maxEntries = max(100, min(maxEntries, 500_000))
    }

    /// Default local AI model weight and cache directories under the user's home directory.
    public static func defaultModelVaultRoots(homeDirectory: URL) -> [URL] {
        let relativePaths = [
            ".cache/huggingface/hub",
            ".ollama/models",
            ".lmstudio/models",
            ".cache/lm-studio",
            "Library/Caches/com.apple.mlx",
            ".mlx-serve/models",
            ".mlx/models",
            ".omlx/models",
            ".cache/mlx",
            ".cache/modelscope/hub"
        ]
        return relativePaths.map {
            homeDirectory.appendingPathComponent($0, isDirectory: true).standardizedFileURL
        }
    }

    /// Determines whether a filename looks like an interrupted or temporary model download remnant.
    public static func isPartialDownloadArtifactName(_ fileName: String) -> Bool {
        let lower = fileName.lowercased()
        if lower.hasSuffix(".part")
            || lower.hasSuffix(".tmp")
            || lower.hasSuffix(".incomplete")
            || lower.contains("-partial") {
            return true
        }
        return false
    }

    /// Scans all existing real directory roots strictly read-only without following symlinks.
    public func scan(now: Date = Date()) -> AIModelVaultScanReport {
        let candidateRoots = customRoots ?? Self.defaultModelVaultRoots(homeDirectory: homeDirectory)

        var existingRoots: [URL] = []
        var seenRootPaths = Set<String>()
        for root in candidateRoots {
            var st = stat()
            guard root.path.withCString({ lstat($0, &st) }) == 0,
                  (st.st_mode & S_IFMT) == S_IFDIR else {
                continue
            }
            let canonical = root.resolvingSymlinksInPath().standardizedFileURL
            if seenRootPaths.insert(canonical.path).inserted {
                existingRoots.append(root)
            }
        }

        var visitedEntries = 0
        var truncated = false
        var duplicateCandidates: [ModelDuplicateCandidateFile] = []
        var stalePartials: [ModelStalePartialArtifact] = []
        var seenInodes = Set<FileIdentityKey>()
        var rootNodes: [SpaceLensNode] = []

        for root in existingRoots {
            guard visitedEntries < maxEntries else {
                truncated = true
                break
            }
            if let node = scanNode(
                url: root,
                depth: 0,
                now: now,
                visitedEntries: &visitedEntries,
                truncated: &truncated,
                seenInodes: &seenInodes,
                duplicateCandidates: &duplicateCandidates,
                stalePartials: &stalePartials
            ) {
                rootNodes.append(node)
            }
        }

        rootNodes.sort { lhs, rhs in
            if lhs.totalPhysicalBytes != rhs.totalPhysicalBytes {
                return lhs.totalPhysicalBytes > rhs.totalPhysicalBytes
            }
            return lhs.path < rhs.path
        }

        let duplicateGroups = buildDuplicateCandidateGroups(from: duplicateCandidates)
        stalePartials.sort { lhs, rhs in
            if lhs.allocatedBytes != rhs.allocatedBytes {
                return lhs.allocatedBytes > rhs.allocatedBytes
            }
            return lhs.path < rhs.path
        }

        let totalLogical = rootNodes.reduce(Int64(0)) { $0 + $1.logicalBytes }
        let totalExclusive = rootNodes.reduce(Int64(0)) { $0 + $1.exclusivePhysicalBytes }
        let totalShared = rootNodes.reduce(Int64(0)) { $0 + $1.sharedBlockBytes }
        let totalFiles = rootNodes.reduce(0) { $0 + $1.fileCount }

        return AIModelVaultScanReport(
            capturedAt: now,
            scannedRoots: existingRoots.map(\.path),
            totalLogicalBytes: totalLogical,
            totalExclusivePhysicalBytes: totalExclusive,
            totalSharedBlockBytes: totalShared,
            totalFileCount: totalFiles,
            rootNodes: rootNodes,
            duplicateGroups: duplicateGroups,
            stalePartialArtifacts: stalePartials,
            truncatedByLimit: truncated
        )
    }

    // MARK: - Private Traversal & Grouping

    private struct FileIdentityKey: Hashable {
        let deviceID: UInt64
        let inode: UInt64
    }

    private struct DeviceSizeKey: Hashable {
        let deviceID: UInt64
        let logicalBytes: Int64
    }

    private func scanNode(
        url: URL,
        depth: Int,
        now: Date,
        visitedEntries: inout Int,
        truncated: inout Bool,
        seenInodes: inout Set<FileIdentityKey>,
        duplicateCandidates: inout [ModelDuplicateCandidateFile],
        stalePartials: inout [ModelStalePartialArtifact]
    ) -> SpaceLensNode? {
        guard visitedEntries < maxEntries else {
            truncated = true
            return nil
        }
        visitedEntries += 1

        guard let accounting = APFSFilePhysicalAccounting.inspect(at: url) else {
            return nil
        }
        if accounting.isSymbolicLink {
            return nil
        }

        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent

        if accounting.isRegularFile {
            let fileKey = FileIdentityKey(deviceID: accounting.deviceID, inode: accounting.inode)
            let isFirstInodeObservation = seenInodes.insert(fileKey).inserted

            if Self.isPartialDownloadArtifactName(name) {
                stalePartials.append(
                    ModelStalePartialArtifact(
                        path: accounting.path,
                        fileName: name,
                        logicalBytes: accounting.logicalBytes,
                        allocatedBytes: accounting.allocatedBytes,
                        modificationDate: accounting.modificationDate,
                        ageSeconds: max(0, now.timeIntervalSince(accounting.modificationDate))
                    )
                )
            }

            if isFirstInodeObservation,
               accounting.hardLinkCount == 1,
               accounting.logicalBytes >= minimumDuplicateBytes {
                duplicateCandidates.append(
                    ModelDuplicateCandidateFile(
                        path: accounting.path,
                        fileName: name,
                        logicalBytes: accounting.logicalBytes,
                        allocatedBytes: accounting.allocatedBytes,
                        mayShareBlocks: accounting.mayShareBlocks,
                        deviceID: accounting.deviceID,
                        inode: accounting.inode,
                        modificationDate: accounting.modificationDate
                    )
                )
            }

            // Hard-linked aliases after first encounter do not double-count exclusive bytes.
            let exclusive = isFirstInodeObservation ? accounting.exclusivePhysicalBytes : 0
            let shared = isFirstInodeObservation ? accounting.sharedBlockBytes : accounting.allocatedBytes

            return SpaceLensNode(
                name: name,
                path: accounting.path,
                isDirectory: false,
                logicalBytes: accounting.logicalBytes,
                exclusivePhysicalBytes: exclusive,
                sharedBlockBytes: shared,
                fileCount: 1,
                isTimeMachineExcluded: accounting.isTimeMachineExcluded,
                children: []
            )
        }

        guard accounting.isDirectory else { return nil }

        let childURLs = directChildren(of: url)
        var logicalTotal: Int64 = 0
        var exclusiveTotal: Int64 = 0
        var sharedTotal: Int64 = 0
        var fileCountTotal = 0
        var childNodes: [SpaceLensNode] = []

        for childURL in childURLs {
            if visitedEntries >= maxEntries {
                truncated = true
                break
            }
            guard let childNode = scanNode(
                url: childURL,
                depth: depth + 1,
                now: now,
                visitedEntries: &visitedEntries,
                truncated: &truncated,
                seenInodes: &seenInodes,
                duplicateCandidates: &duplicateCandidates,
                stalePartials: &stalePartials
            ) else {
                continue
            }
            logicalTotal += childNode.logicalBytes
            exclusiveTotal += childNode.exclusivePhysicalBytes
            sharedTotal += childNode.sharedBlockBytes
            fileCountTotal += childNode.fileCount

            if depth < maxDepth {
                childNodes.append(childNode)
            }
        }

        let boundedChildren: [SpaceLensNode]
        if depth < maxDepth {
            childNodes.sort { lhs, rhs in
                if lhs.totalPhysicalBytes != rhs.totalPhysicalBytes {
                    return lhs.totalPhysicalBytes > rhs.totalPhysicalBytes
                }
                return lhs.path < rhs.path
            }
            boundedChildren = Array(childNodes.prefix(maxChildrenPerNode))
        } else {
            boundedChildren = []
        }

        return SpaceLensNode(
            name: name,
            path: accounting.path,
            isDirectory: true,
            logicalBytes: logicalTotal,
            exclusivePhysicalBytes: exclusiveTotal,
            sharedBlockBytes: sharedTotal,
            fileCount: fileCountTotal,
            isTimeMachineExcluded: accounting.isTimeMachineExcluded,
            children: boundedChildren
        )
    }

    private func directChildren(of directory: URL) -> [URL] {
        guard let dir = opendir(directory.path) else { return [] }
        defer { closedir(dir) }
        var urls: [URL] = []
        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                    String(cString: $0)
                }
            }
            if name == "." || name == ".." { continue }
            urls.append(directory.appendingPathComponent(name))
        }
        return urls
    }

    private func buildDuplicateCandidateGroups(
        from files: [ModelDuplicateCandidateFile]
    ) -> [ModelDuplicateCandidateGroup] {
        var byDeviceAndSize: [DeviceSizeKey: [ModelDuplicateCandidateFile]] = [:]
        for file in files {
            let key = DeviceSizeKey(deviceID: file.deviceID, logicalBytes: file.logicalBytes)
            byDeviceAndSize[key, default: []].append(file)
        }

        var groups: [ModelDuplicateCandidateGroup] = []
        for (key, bucket) in byDeviceAndSize where bucket.count >= 2 {
            // Only consider volumes formatted as APFS so clonefile(2) candidates are honest.
            guard let first = bucket.first, Self.isAPFSVolume(atPath: first.path) else {
                continue
            }

            var byFingerprint: [String: [ModelDuplicateCandidateFile]] = [:]
            for candidate in bucket {
                guard let fp = Self.quickBoundaryFingerprint(
                    atPath: candidate.path,
                    expectedSize: key.logicalBytes
                ) else {
                    continue
                }
                byFingerprint[fp, default: []].append(candidate)
            }

            for (fingerprint, matched) in byFingerprint where matched.count >= 2 {
                let sortedFiles = matched.sorted { lhs, rhs in
                    if lhs.mayShareBlocks != rhs.mayShareBlocks {
                        return lhs.mayShareBlocks && !rhs.mayShareBlocks
                    }
                    if lhs.modificationDate != rhs.modificationDate {
                        return lhs.modificationDate < rhs.modificationDate
                    }
                    return lhs.path < rhs.path
                }

                // Estimate reclaimable exclusive physical bytes (keep 1 canonical copy;
                // copies not yet marked `EF_MAY_SHARE_BLOCKS` can yield physical space).
                let unsharedCopies = sortedFiles.dropFirst().filter { !$0.mayShareBlocks }
                let reclaimable = unsharedCopies.reduce(Int64(0)) { $0 + $1.allocatedBytes }

                groups.append(
                    ModelDuplicateCandidateGroup(
                        deviceID: key.deviceID,
                        fileSizeBytes: key.logicalBytes,
                        quickFingerprint: fingerprint,
                        files: sortedFiles,
                        estimatedReclaimablePhysicalBytes: reclaimable
                    )
                )
            }
        }

        groups.sort { lhs, rhs in
            if lhs.estimatedReclaimablePhysicalBytes != rhs.estimatedReclaimablePhysicalBytes {
                return lhs.estimatedReclaimablePhysicalBytes > rhs.estimatedReclaimablePhysicalBytes
            }
            if lhs.fileSizeBytes != rhs.fileSizeBytes {
                return lhs.fileSizeBytes > rhs.fileSizeBytes
            }
            return lhs.id < rhs.id
        }
        return groups
    }

    public static func isAPFSVolume(atPath path: String) -> Bool {
        var fs = statfs()
        guard path.withCString({ statfs($0, &fs) }) == 0 else { return false }
        let fsType = withUnsafePointer(to: fs.f_fstypename) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) {
                String(cString: $0)
            }
        }
        return fsType.lowercased() == "apfs"
    }

    /// Reads up to 64 KiB from head and 64 KiB from tail via `O_RDONLY | O_NOFOLLOW | O_CLOEXEC`
    /// to pre-screen duplicate model candidates without reading multi-gigabyte files during scan.
    static func quickBoundaryFingerprint(atPath path: String, expectedSize: Int64) -> String? {
        let fd = path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC) }
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              Int64(st.st_size) == expectedSize else {
            return nil
        }

        var hasher = SHA256()
        let chunkLen = Int(min(Int64(quickFingerprintChunkBytes), expectedSize))
        var buffer = [UInt8](repeating: 0, count: chunkLen)

        guard readExact(fd: fd, offset: 0, into: &buffer, count: chunkLen) else { return nil }
        hasher.update(data: Data(buffer))

        if expectedSize > Int64(quickFingerprintChunkBytes) {
            let tailOffset = expectedSize - Int64(chunkLen)
            guard readExact(fd: fd, offset: off_t(tailOffset), into: &buffer, count: chunkLen) else {
                return nil
            }
            hasher.update(data: Data(buffer))
        }

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func readExact(
        fd: Int32,
        offset: off_t,
        into buffer: inout [UInt8],
        count: Int
    ) -> Bool {
        var total = 0
        while total < count {
            let readCount = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return pread(fd, base.advanced(by: total), count - total, offset + off_t(total))
            }
            if readCount < 0 {
                if errno == EINTR { continue }
                return false
            }
            if readCount == 0 { return false }
            total += readCount
        }
        return true
    }
}

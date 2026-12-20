import CleanNestCore
import CryptoKit
import Darwin
import Foundation

// MARK: - Errors & Ledger Contracts

public enum APFSModelCoWError: LocalizedError, Equatable, Sendable {
    case pathOutOfBounds(String)
    case symlinkDetected(String)
    case notAPFSOrCrossVolume(String)
    case ineligibleFile(String)
    case fileTooRecent(String)
    case activeModelPathProtected(String)
    case contentMismatch
    case toctouTargetModified
    case clonefileFailed(Int32)
    case renameFailed(Int32)
    case timeMachineXattrFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .pathOutOfBounds(let detail):
            return "路径超出允许的本地模型目录范围：\(detail)"
        case .symlinkDetected(let detail):
            return "检测到符号链接，已拒绝 APFS 克隆去重以防止路径逃逸：\(detail)"
        case .notAPFSOrCrossVolume(let detail):
            return "目标文件不在同一 APFS 卷上，无法执行零损 CoW 克隆：\(detail)"
        case .ineligibleFile(let detail):
            return "文件不满足零损去重前置条件：\(detail)"
        case .fileTooRecent(let detail):
            return "文件近期仍在修改（未满静止窗口），已跳过保护：\(detail)"
        case .activeModelPathProtected(let detail):
            return "文件正被活跃本地推理模型占用，已拒绝去重：\(detail)"
        case .contentMismatch:
            return "全量流式 SHA-256 校验不一致，已拒绝去重，原文件未做任何修改。"
        case .toctouTargetModified:
            return "替换前检测到目标文件发生并发改动（TOCTOU），已清理临时克隆并中止替换，原文件内容零损坏。"
        case .clonefileFailed(let code):
            return "系统 clonefile(2) 创建写时复制克隆失败（errno=\(code)）。"
        case .renameFailed(let code):
            return "原子替换 rename(2) 失败（errno=\(code)），原文件保持不变。"
        case .timeMachineXattrFailed(let code):
            return "写入或移除 Time Machine 备份排除属性失败（errno=\(code)）。"
        }
    }
}

public struct ModelCoWDedupLedgerEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let timestamp: Date
    public let canonicalPathRedacted: String
    public let duplicatePathRedacted: String
    public let duplicatePathFingerprint: String
    public let savedBytes: Int64
    public let sha256: String

    public init(
        id: String = UUID().uuidString,
        timestamp: Date,
        canonicalPathRedacted: String,
        duplicatePathRedacted: String,
        duplicatePathFingerprint: String,
        savedBytes: Int64,
        sha256: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.canonicalPathRedacted = canonicalPathRedacted
        self.duplicatePathRedacted = duplicatePathRedacted
        self.duplicatePathFingerprint = duplicatePathFingerprint
        self.savedBytes = max(0, savedBytes)
        self.sha256 = sha256
    }
}

public struct ModelCoWDedupLedger: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maximumEntries = 200

    public let schemaVersion: Int
    public var entries: [ModelCoWDedupLedgerEntry]

    public init(
        schemaVersion: Int = ModelCoWDedupLedger.currentSchemaVersion,
        entries: [ModelCoWDedupLedgerEntry] = []
    ) {
        self.schemaVersion = schemaVersion
        self.entries = Array(entries.prefix(Self.maximumEntries))
    }
}

public struct APFSModelCoWOutcome: Equatable, Sendable {
    public let canonicalPath: String
    public let deduplicatedPaths: [String]
    public let estimatedSavedBytes: Int64
    public let sha256: String
    public let entriesRecorded: Int

    public init(
        canonicalPath: String,
        deduplicatedPaths: [String],
        estimatedSavedBytes: Int64,
        sha256: String,
        entriesRecorded: Int
    ) {
        self.canonicalPath = canonicalPath
        self.deduplicatedPaths = deduplicatedPaths
        self.estimatedSavedBytes = max(0, estimatedSavedBytes)
        self.sha256 = sha256
        self.entriesRecorded = max(0, entriesRecorded)
    }
}

// MARK: - APFS Lossless clonefile(2) Deduplicator & User-Mode Time Machine Exclusion

public struct APFSModelCoWDeduplicator: Sendable {
    public static let minimumFileSizeBytes: Int64 = 1_048_576 // 1 MiB
    public static let streamingChunkBytes: Int = 1_048_576    // 1 MiB streaming buffer
    public static let defaultMinimumQuiescentSeconds: TimeInterval = 60

    private let licenseGate: ProLicenseGate
    private let homeDirectory: URL
    private let allowedRoots: [URL]
    private let valueLedgerStore: ProValueLedgerStore
    private let dedupLedgerURL: URL
    private let minimumQuiescentSeconds: TimeInterval
    private let now: @Sendable () -> Date
    private let beforeRenameHook: (@Sendable (URL) -> Void)?

    public init(
        licenseGate: ProLicenseGate = ProLicenseGate(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        allowedRoots: [URL]? = nil,
        valueLedgerStore: ProValueLedgerStore = ProValueLedgerStore(),
        dedupLedgerURL: URL = CleanNestDataPaths.modelCoWDedupLedger(),
        minimumQuiescentSeconds: TimeInterval = APFSModelCoWDeduplicator.defaultMinimumQuiescentSeconds,
        now: @escaping @Sendable () -> Date = { Date() },
        beforeRenameHook: (@Sendable (URL) -> Void)? = nil
    ) {
        self.licenseGate = licenseGate
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.allowedRoots = (allowedRoots ?? AIModelVaultScanner.defaultModelVaultRoots(homeDirectory: self.homeDirectory))
            .map(\.standardizedFileURL)
        self.valueLedgerStore = valueLedgerStore
        self.dedupLedgerURL = dedupLedgerURL.standardizedFileURL
        self.minimumQuiescentSeconds = max(0, minimumQuiescentSeconds)
        self.now = now
        self.beforeRenameHook = beforeRenameHook
    }

    /// Deduplicates duplicate model weight files against `canonicalFile` using atomic APFS `clonefile(2)`.
    ///
    /// Fail-Closed six-step verification:
    /// 1. Safe user root bounds and zero-symlink parent chain check.
    /// 2. Same APFS volume (`statfs` == `"apfs"` and identical `st_dev`).
    /// 3. Both are regular single-link files (`S_ISREG`, `st_nlink == 1`, `st_size >= 1 MiB`, equal size, distinct inodes).
    /// 4. Quiescent `mtime` (`>= minimumQuiescentSeconds`) and not matching any active local model path.
    /// 5. Full streaming 1 MiB-chunk SHA-256 byte-for-byte equality verification.
    /// 6. Same-directory `clonefile(CLONE_NOFOLLOW)` -> preserve mode & mtime -> pre-rename `lstat` TOCTOU recheck -> `rename`.
    public func deduplicateGroup(
        canonicalFile: URL,
        duplicateFiles: [URL],
        activeModelDescriptors: [ActiveLocalModelDescriptor] = []
    ) throws -> APFSModelCoWOutcome {
        try licenseGate.requireProLicense()

        guard !duplicateFiles.isEmpty else {
            throw APFSModelCoWError.ineligibleFile("未提供待去重副本文件。")
        }

        let currentTime = now()
        let canonical = canonicalFile.standardizedFileURL
        let canonicalStat = try validateFileEligibility(
            canonical,
            activeModelDescriptors: activeModelDescriptors,
            now: currentTime
        )
        guard AIModelVaultScanner.isAPFSVolume(atPath: canonical.path) else {
            throw APFSModelCoWError.notAPFSOrCrossVolume(canonical.lastPathComponent)
        }

        let canonicalDigest = try streamingSHA256(at: canonical, expectedStat: canonicalStat)

        var deduplicatedPaths: [String] = []
        var totalSavedBytes: Int64 = 0
        var newLedgerEntries: [ModelCoWDedupLedgerEntry] = []

        for rawDuplicate in duplicateFiles {
            let duplicate = rawDuplicate.standardizedFileURL
            let dupStat = try validateFileEligibility(
                duplicate,
                activeModelDescriptors: activeModelDescriptors,
                now: currentTime
            )

            // Same volume + APFS + distinct inode + identical byte length.
            guard AIModelVaultScanner.isAPFSVolume(atPath: duplicate.path),
                  dupStat.st_dev == canonicalStat.st_dev else {
                throw APFSModelCoWError.notAPFSOrCrossVolume(duplicate.lastPathComponent)
            }
            guard dupStat.st_ino != canonicalStat.st_ino else {
                throw APFSModelCoWError.ineligibleFile("基准文件与副本指向同一 inode。")
            }
            guard dupStat.st_size == canonicalStat.st_size else {
                throw APFSModelCoWError.ineligibleFile("基准文件与副本大小不一致。")
            }

            // Step 5: Full streaming SHA-256 byte-for-byte comparison.
            let dupDigest = try streamingSHA256(at: duplicate, expectedStat: dupStat)
            guard dupDigest == canonicalDigest else {
                throw APFSModelCoWError.contentMismatch
            }

            // Step 6: Atomic clonefile + metadata preservation + TOCTOU recheck + rename.
            let parentDir = duplicate.deletingLastPathComponent()
            let tempURL = parentDir.appendingPathComponent(
                ".cleannest-cow-\(UUID().uuidString).tmp",
                isDirectory: false
            )

            var tempExists = stat()
            guard tempURL.path.withCString({ Darwin.lstat($0, &tempExists) }) != 0 else {
                throw APFSModelCoWError.clonefileFailed(EEXIST)
            }

            let cloneRC = canonical.path.withCString { src in
                tempURL.path.withCString { dst in
                    Darwin.clonefile(src, dst, UInt32(CLONE_NOFOLLOW))
                }
            }
            guard cloneRC == 0 else {
                let err = errno
                _ = tempURL.path.withCString { Darwin.unlink($0) }
                throw APFSModelCoWError.clonefileFailed(err)
            }

            // Preserve original duplicate POSIX mode (without special bits) and mtime on the temp clone without following symlinks.
            let mode = dupStat.st_mode & 0o0777
            _ = tempURL.path.withCString { fchmodat(AT_FDCWD, $0, mode, AT_SYMLINK_NOFOLLOW) }
            let times = [dupStat.st_atimespec, dupStat.st_mtimespec]
            _ = tempURL.path.withCString { cPath in
                times.withUnsafeBufferPointer { buf in
                    utimensat(AT_FDCWD, cPath, buf.baseAddress, AT_SYMLINK_NOFOLLOW)
                }
            }

            // Optional test hook to deterministically exercise TOCTOU concurrent mutation.
            beforeRenameHook?(duplicate)

            // Re-lstat BOTH canonical and duplicate immediately before atomic rename to catch concurrent changes.
            var preRenameCanonicalStat = stat()
            let canonicalStillExists = canonical.path.withCString { Darwin.lstat($0, &preRenameCanonicalStat) } == 0
            let canonicalMatchesBeforeHash = canonicalStillExists
                && (preRenameCanonicalStat.st_mode & S_IFMT) == S_IFREG
                && preRenameCanonicalStat.st_dev == canonicalStat.st_dev
                && preRenameCanonicalStat.st_ino == canonicalStat.st_ino
                && preRenameCanonicalStat.st_size == canonicalStat.st_size
                && preRenameCanonicalStat.st_mtimespec.tv_sec == canonicalStat.st_mtimespec.tv_sec
                && preRenameCanonicalStat.st_mtimespec.tv_nsec == canonicalStat.st_mtimespec.tv_nsec

            var preRenameStat = stat()
            let stillExists = duplicate.path.withCString { Darwin.lstat($0, &preRenameStat) } == 0
            let matchesBeforeHash = stillExists
                && (preRenameStat.st_mode & S_IFMT) == S_IFREG
                && preRenameStat.st_dev == dupStat.st_dev
                && preRenameStat.st_ino == dupStat.st_ino
                && preRenameStat.st_size == dupStat.st_size
                && preRenameStat.st_mtimespec.tv_sec == dupStat.st_mtimespec.tv_sec
                && preRenameStat.st_mtimespec.tv_nsec == dupStat.st_mtimespec.tv_nsec

            guard canonicalMatchesBeforeHash && matchesBeforeHash else {
                _ = tempURL.path.withCString { Darwin.unlink($0) }
                throw APFSModelCoWError.toctouTargetModified
            }

            let renameRC = tempURL.path.withCString { src in
                duplicate.path.withCString { dst in
                    Darwin.rename(src, dst)
                }
            }
            guard renameRC == 0 else {
                let err = errno
                _ = tempURL.path.withCString { Darwin.unlink($0) }
                throw APFSModelCoWError.renameFailed(err)
            }

            let savedBytes = max(0, Int64(dupStat.st_blocks) * 512)
            totalSavedBytes += savedBytes
            deduplicatedPaths.append(duplicate.path)

            let redactionContext = ProRedactionContext(username: homeDirectory.lastPathComponent)
            let canonicalRedacted = ProPrivacyRedactor.redact(canonical.path, context: redactionContext)
            let duplicateRedacted = ProPrivacyRedactor.redact(duplicate.path, context: redactionContext)
            let pathDigest = SHA256.hash(data: Data(duplicate.path.utf8))
                .map { String(format: "%02x", $0) }
                .joined()

            newLedgerEntries.append(
                ModelCoWDedupLedgerEntry(
                    timestamp: currentTime,
                    canonicalPathRedacted: canonicalRedacted,
                    duplicatePathRedacted: duplicateRedacted,
                    duplicatePathFingerprint: pathDigest,
                    savedBytes: savedBytes,
                    sha256: canonicalDigest
                )
            )
        }

        if !newLedgerEntries.isEmpty {
            try appendDedupLedger(newLedgerEntries)
            _ = try? valueLedgerStore.recordCoWDeduplication(
                savedBytes: totalSavedBytes,
                now: currentTime
            )
        }

        return APFSModelCoWOutcome(
            canonicalPath: canonical.path,
            deduplicatedPaths: deduplicatedPaths,
            estimatedSavedBytes: totalSavedBytes,
            sha256: canonicalDigest,
            entriesRecorded: newLedgerEntries.count
        )
    }

    /// Toggles user-mode Time Machine exclusion (`com.apple.metadata:com_apple_backup_excludeItem`)
    /// on a verified model directory without root privileges.
    public func setTimeMachineExcluded(_ excluded: Bool, forDirectory directory: URL) throws {
        try licenseGate.requireProLicense()

        let standardized = directory.standardizedFileURL
        guard isInsideAllowedDirectoryScope(standardized, allowRootSelf: true) else {
            throw APFSModelCoWError.pathOutOfBounds(standardized.lastPathComponent)
        }
        guard SafePathPolicy.isRealDirectoryChainWithoutSymlinks(standardized) else {
            throw APFSModelCoWError.symlinkDetected(standardized.lastPathComponent)
        }

        var st = stat()
        guard standardized.path.withCString({ Darwin.lstat($0, &st) }) == 0 else {
            throw APFSModelCoWError.ineligibleFile("目标目录不存在。")
        }
        if (st.st_mode & S_IFMT) == S_IFLNK {
            throw APFSModelCoWError.symlinkDetected(standardized.lastPathComponent)
        }
        guard (st.st_mode & S_IFMT) == S_IFDIR else {
            throw APFSModelCoWError.ineligibleFile("Time Machine 排除仅作用于目录。")
        }
        guard st.st_uid == UInt32(Darwin.getuid()) else {
            throw APFSModelCoWError.pathOutOfBounds("目录不属于当前登录用户。")
        }

        let attrName = APFSFilePhysicalAccounting.timeMachineExcludeXattrName
        if excluded {
            let plistData = try PropertyListSerialization.data(
                fromPropertyList: "com.apple.backupd",
                format: .binary,
                options: 0
            )
            let rc: Int32 = standardized.path.withCString { cPath in
                attrName.withCString { cAttr in
                    plistData.withUnsafeBytes { raw in
                        setxattr(cPath, cAttr, raw.baseAddress, raw.count, 0, XATTR_NOFOLLOW)
                    }
                }
            }
            guard rc == 0 else {
                throw APFSModelCoWError.timeMachineXattrFailed(errno)
            }
        } else {
            let rc: Int32 = standardized.path.withCString { cPath in
                attrName.withCString { cAttr in
                    removexattr(cPath, cAttr, XATTR_NOFOLLOW)
                }
            }
            if rc != 0 && errno != ENOATTR {
                throw APFSModelCoWError.timeMachineXattrFailed(errno)
            }
        }
    }

    /// Reads the persisted CoW deduplication ledger.
    public func loadDedupLedger() -> ModelCoWDedupLedger {
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: dedupLedgerURL) else {
            return ModelCoWDedupLedger()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(ModelCoWDedupLedger.self, from: data),
              decoded.schemaVersion == ModelCoWDedupLedger.currentSchemaVersion else {
            return ModelCoWDedupLedger()
        }
        return decoded
    }

    // MARK: - Private Validation & Streaming Hash

    private func validateFileEligibility(
        _ fileURL: URL,
        activeModelDescriptors: [ActiveLocalModelDescriptor],
        now: Date
    ) throws -> stat {
        let standardized = fileURL.standardizedFileURL

        // Step 1: Must lie inside an allowed model root with zero symlinks anywhere in parent chain.
        guard isInsideAllowedDirectoryScope(standardized, allowRootSelf: false) else {
            throw APFSModelCoWError.pathOutOfBounds(standardized.lastPathComponent)
        }
        let parentDir = standardized.deletingLastPathComponent()
        guard SafePathPolicy.isRealDirectoryChainWithoutSymlinks(parentDir) else {
            throw APFSModelCoWError.symlinkDetected(standardized.lastPathComponent)
        }

        // Step 3: lstat must prove S_ISREG, non-symlink, st_nlink == 1, st_size >= 1 MiB.
        var st = stat()
        guard standardized.path.withCString({ Darwin.lstat($0, &st) }) == 0 else {
            throw APFSModelCoWError.ineligibleFile("文件不存在：\(standardized.lastPathComponent)")
        }
        let fileType = st.st_mode & S_IFMT
        if fileType == S_IFLNK {
            throw APFSModelCoWError.symlinkDetected(standardized.lastPathComponent)
        }
        guard fileType == S_IFREG else {
            throw APFSModelCoWError.ineligibleFile("目标不是普通文件：\(standardized.lastPathComponent)")
        }
        guard st.st_nlink == 1 else {
            throw APFSModelCoWError.ineligibleFile("硬链接文件（st_nlink=\(st.st_nlink)）不支持 CoW 替换。")
        }
        guard Int64(st.st_size) >= Self.minimumFileSizeBytes else {
            throw APFSModelCoWError.ineligibleFile("文件小于 1 MiB，跳过 CoW 去重。")
        }

        // Step 4: Quiescent mtime >= minimumQuiescentSeconds and not actively loaded by a local LLM runtime.
        let modifiedAt = Date(
            timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)
                + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
        )
        if now.timeIntervalSince(modifiedAt) < minimumQuiescentSeconds {
            throw APFSModelCoWError.fileTooRecent(standardized.lastPathComponent)
        }

        let pathCandidateIDs = Self.candidateIdentifiers(fromModelFilePath: standardized)
        for descriptor in activeModelDescriptors {
            if let activePath = descriptor.modelPath,
               ActiveLocalModelMatcher.pathsMatch(
                   entryPath: standardized.path,
                   activePath: activePath,
                   homeDirectory: homeDirectory
               ) {
                throw APFSModelCoWError.activeModelPathProtected(standardized.lastPathComponent)
            }
            if let modelID = descriptor.modelID, !modelID.isEmpty {
                let activeIDs = ActiveLocalModelMatcher.normalizedIdentifiers(for: modelID)
                for candidateID in pathCandidateIDs {
                    let entryIDs = ActiveLocalModelMatcher.normalizedIdentifiers(for: candidateID)
                    if ActiveLocalModelMatcher.identifiersMatch(
                        entry: entryIDs,
                        active: activeIDs,
                        allowUntaggedRepoFallback: true
                    ) {
                        throw APFSModelCoWError.activeModelPathProtected(standardized.lastPathComponent)
                    }
                }
            }
        }

        return st
    }

    private static func candidateIdentifiers(fromModelFilePath url: URL) -> [String] {
        var candidates: [String] = []
        let components = url.pathComponents
        for component in components {
            if component.hasPrefix("models--") {
                let stripped = String(component.dropFirst("models--".count))
                let repo = stripped.replacingOccurrences(of: "--", with: "/")
                if !repo.isEmpty {
                    candidates.append(repo)
                    candidates.append(component)
                }
            }
        }
        let stem = url.deletingPathExtension().lastPathComponent
        if !stem.isEmpty {
            candidates.append(stem)
        }
        let parent = url.deletingLastPathComponent().lastPathComponent
        let grandParent = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        if !parent.isEmpty && parent != "/" {
            candidates.append(parent)
            if !grandParent.isEmpty && grandParent != "/" {
                candidates.append("\(grandParent)/\(parent)")
            }
            if !stem.isEmpty {
                candidates.append("\(parent)/\(stem)")
            }
        }
        return candidates
    }

    private func isInsideAllowedDirectoryScope(_ target: URL, allowRootSelf: Bool) -> Bool {
        let targetNorm = SafePathPolicy.normalizedRealPOSIXPath(target)
        let forbiddenExact: Set<String> = [
            "/", "/System", "/Library", "/Applications", "/Users", "/Volumes",
            "/private", "/private/var", "/usr", "/bin", "/sbin", "/etc",
            SafePathPolicy.normalizedRealPOSIXPath(homeDirectory)
        ]
        if forbiddenExact.contains(targetNorm) { return false }

        for root in allowedRoots {
            let rootNorm = SafePathPolicy.normalizedRealPOSIXPath(root)
            guard !forbiddenExact.contains(rootNorm) else { continue }
            if allowRootSelf && targetNorm == rootNorm {
                return true
            }
            if targetNorm.hasPrefix(rootNorm + "/") {
                return true
            }
        }
        return false
    }

    /// Streams the entire file in 1 MiB chunks to compute an exact SHA-256 digest
    /// without ever mapping or loading multi-GB weights into memory.
    private func streamingSHA256(at url: URL, expectedStat: stat) throws -> String {
        let fd = url.path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC) }
        guard fd >= 0 else {
            throw APFSModelCoWError.ineligibleFile("无法打开文件进行流式校验。")
        }
        defer { Darwin.close(fd) }

        var liveStat = stat()
        guard Darwin.fstat(fd, &liveStat) == 0,
              (liveStat.st_mode & S_IFMT) == S_IFREG,
              liveStat.st_dev == expectedStat.st_dev,
              liveStat.st_ino == expectedStat.st_ino,
              liveStat.st_size == expectedStat.st_size else {
            throw APFSModelCoWError.toctouTargetModified
        }

        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: Self.streamingChunkBytes)
        var totalRead: Int64 = 0

        while true {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.read(fd, base, Self.streamingChunkBytes)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw APFSModelCoWError.ineligibleFile("读取文件进行 SHA-256 校验失败。")
            }
            if count == 0 { break }
            totalRead += Int64(count)
            buffer.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                hasher.update(bufferPointer: UnsafeRawBufferPointer(start: base, count: count))
            }
        }

        guard totalRead == Int64(expectedStat.st_size) else {
            throw APFSModelCoWError.toctouTargetModified
        }

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func appendDedupLedger(_ newEntries: [ModelCoWDedupLedgerEntry]) throws {
        var ledger = loadDedupLedger()
        ledger.entries = Array((newEntries + ledger.entries).prefix(ModelCoWDedupLedger.maximumEntries))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(ledger)
        try ProSecureFileIO.atomicWrite0600(data: data, to: dedupLedgerURL)
    }
}

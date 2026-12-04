import Darwin
import Foundation
import CleanNestCore

public struct AgentSafeCacheExecutionOutcome: Equatable, Sendable {
    public let movedItemCount: Int
    public let skippedActiveCount: Int
    public let estimatedMovedBytes: Int64
    public let freeBytesBefore: Int64
    public let freeBytesAfter: Int64
    public let affectedProviders: [String]
    public let summary: String

    public var measuredFreedBytes: Int64 {
        max(0, freeBytesAfter - freeBytesBefore)
    }

    public init(
        movedItemCount: Int,
        skippedActiveCount: Int = 0,
        estimatedMovedBytes: Int64,
        freeBytesBefore: Int64,
        freeBytesAfter: Int64,
        affectedProviders: [String],
        summary: String
    ) {
        self.movedItemCount = max(0, movedItemCount)
        self.skippedActiveCount = max(0, skippedActiveCount)
        self.estimatedMovedBytes = max(0, estimatedMovedBytes)
        self.freeBytesBefore = max(0, freeBytesBefore)
        self.freeBytesAfter = max(0, freeBytesAfter)
        self.affectedProviders = affectedProviders
        self.summary = summary
    }
}

public enum AgentSafeCacheMutationError: LocalizedError, Equatable, Sendable {
    case activityProbeUnavailable(String)
    case unsupportedArtifactKind(String)
    case outsideVerifiedRoot(String)
    case activeOrRecentWorkloadLocked(String)

    public var errorDescription: String? {
        switch self {
        case .activityProbeUnavailable(let msg),
             .unsupportedArtifactKind(let msg),
             .outsideVerifiedRoot(let msg),
             .activeOrRecentWorkloadLocked(let msg):
            return msg
        }
    }
}

public struct AgentSafeCacheMutator: Sendable {
    public typealias OpenFilesProbe = @Sendable () async -> AgentWorkspaceOpenFileProbe.Result
    public typealias ItemRecycler = @Sendable (URL) throws -> URL?

    public let homeDirectory: URL
    public let minimumSettleSeconds: TimeInterval
    private let openFilesProbe: OpenFilesProbe?
    private let itemRecycler: ItemRecycler?

    private static let hardBlockedNameKeywords: [String] = [
        "credential", "token", "cookie", "keychain", "auth", "oauth",
        "userdata", "brain", "memory", "memories", "skill", "skills",
        "sqlite", ".db", "local storage", "session storage", "indexeddb",
        "webstorage", "partitions", "preferences", "config", ".env", "projects"
    ]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        minimumSettleSeconds: TimeInterval = 15 * 60,
        openFilesProbe: OpenFilesProbe? = nil,
        itemRecycler: ItemRecycler? = nil
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.minimumSettleSeconds = max(60, minimumSettleSeconds)
        self.openFilesProbe = openFilesProbe
        self.itemRecycler = itemRecycler
    }

    public func trashSafeAgentCaches(
        snapshot: AgentWorkspaceSnapshot,
        now: Date = Date()
    ) async throws -> AgentSafeCacheExecutionOutcome {
        let probe = await captureOpenFiles()
        guard probe.succeeded else {
            throw AgentSafeCacheMutationError.activityProbeUnavailable(
                "无法读取当前打开文件列表，为保护运行中的 AI 助手已中止清理。"
            )
        }
        let openPaths = Set(probe.records.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)

        var movedCount = 0
        var skippedCount = 0
        var movedBytes: Int64 = 0
        var providerNames: [String] = []

        for agent in snapshot.detectedAgents {
            guard let builtInRule = AgentRuleCatalog.builtIn.rule(for: agent.provider) else { continue }
            let verifiedRoots = builtInRule.resolvedRoots(homeDirectory: homeDirectory).map {
                $0.url.standardizedFileURL.path
            }
            var agentMovedAny = false

            for artifact in agent.artifacts {
                guard SpaceSavingAdvisor.safeAgentCacheKinds.contains(artifact.kind),
                      artifact.disposition == .regenerable else {
                    continue
                }

                for rawSourcePath in artifact.sourcePaths {
                    let result = try recycleVerifiedSourcePath(
                        rawSourcePath,
                        kind: artifact.kind,
                        verifiedRoots: verifiedRoots,
                        openPaths: openPaths,
                        now: now
                    )
                    movedCount += result.movedCount
                    skippedCount += result.skippedCount
                    movedBytes += result.movedBytes
                    if result.movedCount > 0 {
                        agentMovedAny = true
                    }
                }
            }

            if agentMovedAny {
                providerNames.append(agent.provider.displayName)
            }
        }

        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
        let summary: String
        if movedCount == 0 {
            summary = skippedCount > 0
                ? "检测到缓存目录刚有近期写入或正在使用，已自动跳过保护，未移动任何文件。"
                : "当前没有需要清理的静置 AI 助手缓存。"
        } else {
            let namesText = providerNames.prefix(5).joined(separator: "、")
            summary = "已将 \(namesText) 等共 \(movedCount) 项缓存与旧日志（约 \(CleanNestFormatting.bytes(movedBytes))）移入废纸篓；全部账号登录态、配置与聊天记录 100% 保留。"
        }

        return AgentSafeCacheExecutionOutcome(
            movedItemCount: movedCount,
            skippedActiveCount: skippedCount,
            estimatedMovedBytes: movedBytes,
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            affectedProviders: providerNames,
            summary: summary
        )
    }

    public func trashOptionalAgentItem(
        _ item: AgentOptionalTrashItem,
        now: Date = Date()
    ) async throws -> AgentSafeCacheExecutionOutcome {
        let allowedOptionalKinds: Set<AgentArtifactKind> = [.virtualMachines, .backups, .archivedSessions]
        guard allowedOptionalKinds.contains(item.kind) else {
            throw AgentSafeCacheMutationError.unsupportedArtifactKind(
                "仅支持将隔离沙盒虚拟机、历史升级备份或已归档旧会话移入废纸篓；活跃会话与账号数据保持只读。"
            )
        }
        guard let builtInRule = AgentRuleCatalog.builtIn.rule(for: item.provider) else {
            throw AgentSafeCacheMutationError.outsideVerifiedRoot("未找到 \(item.provider.displayName) 的内置安全目录规则。")
        }

        let probe = await captureOpenFiles()
        guard probe.succeeded else {
            throw AgentSafeCacheMutationError.activityProbeUnavailable(
                "无法确认当前打开文件状态，已失败关闭中止操作。"
            )
        }
        let openPaths = Set(probe.records.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
        let verifiedRoots = builtInRule.resolvedRoots(homeDirectory: homeDirectory).map {
            $0.url.standardizedFileURL.path
        }

        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        var movedCount = 0
        var skippedCount = 0
        var movedBytes: Int64 = 0

        for rawSourcePath in item.sourcePaths {
            let result = try recycleVerifiedSourcePath(
                rawSourcePath,
                kind: item.kind,
                verifiedRoots: verifiedRoots,
                openPaths: openPaths,
                now: now
            )
            movedCount += result.movedCount
            skippedCount += result.skippedCount
            movedBytes += result.movedBytes
        }

        if movedCount == 0 && skippedCount > 0 {
            throw AgentSafeCacheMutationError.activeOrRecentWorkloadLocked(
                "\(item.title) 内存在正在使用或刚写入的文件，已自动锁定保护。"
            )
        }

        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
        return AgentSafeCacheExecutionOutcome(
            movedItemCount: movedCount,
            skippedActiveCount: skippedCount,
            estimatedMovedBytes: max(movedBytes, movedCount > 0 ? item.allocatedBytes : 0),
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            affectedProviders: movedCount > 0 ? [item.provider.displayName] : [],
            summary: "已将「\(item.title)」（约 \(CleanNestFormatting.bytes(max(movedBytes, item.allocatedBytes)))）移入废纸篓；\(item.provider.displayName) 登录态与当前聊天不受影响，清空废纸篓前可随时放回。"
        )
    }

    private func captureOpenFiles() async -> AgentWorkspaceOpenFileProbe.Result {
        if let openFilesProbe {
            return await openFilesProbe()
        }
        return await AgentWorkspaceOpenFileProbe().capture()
    }

    private func recycleVerifiedSourcePath(
        _ rawPath: String,
        kind: AgentArtifactKind,
        verifiedRoots: [String],
        openPaths: Set<String>,
        now: Date
    ) throws -> (movedCount: Int, skippedCount: Int, movedBytes: Int64) {
        let targetURL = URL(fileURLWithPath: rawPath).standardizedFileURL
        let targetPath = targetURL.path

        guard let matchedRoot = verifiedRoots.first(where: { root in
            targetPath == root || targetPath.hasPrefix(root + "/")
        }) else {
            throw AgentSafeCacheMutationError.outsideVerifiedRoot(
                "目标路径不在已验证的 AI 助手目录范围内，已拒绝处理。"
            )
        }

        guard FileManager.default.fileExists(atPath: targetPath) else {
            return (0, 0, 0)
        }

        // Verify no symlinks along the path from matchedRoot down to targetPath
        guard Self.hasNoSymlinkComponents(fromRoot: matchedRoot, toTarget: targetPath) else {
            return (0, 1, 0)
        }

        let fm = FileManager.default
        // If targetPath is the top-level root itself (e.g. ~/Library/Caches/kimi-code),
        // recycle its direct children rather than deleting the root folder entry.
        let candidateURLs: [URL]
        if targetPath == matchedRoot {
            candidateURLs = (try? fm.contentsOfDirectory(
                at: targetURL,
                includingPropertiesForKeys: nil,
                options: []
            )) ?? []
        } else {
            candidateURLs = [targetURL]
        }

        var moved = 0
        var skipped = 0
        var bytes: Int64 = 0

        for candidate in candidateURLs {
            let candidateStd = candidate.standardizedFileURL
            let nameLower = candidateStd.lastPathComponent.lowercased()

            if Self.isBlockedBasename(nameLower, kind: kind) {
                skipped += 1
                continue
            }

            let inspection = Self.inspectSubtreeSafety(
                at: candidateStd.path,
                openPaths: openPaths,
                minimumSettleSeconds: minimumSettleSeconds,
                now: now
            )
            guard inspection.isSafeToTrash else {
                skipped += 1
                continue
            }
            guard inspection.allocatedBytes > 0 || inspection.itemCount > 0 else {
                continue
            }

            if let itemRecycler {
                _ = try itemRecycler(candidateStd)
            } else {
                var resulting: NSURL?
                try fm.trashItem(at: candidateStd, resultingItemURL: &resulting)
            }
            moved += 1
            bytes += inspection.allocatedBytes
        }

        return (moved, skipped, bytes)
    }

    private static func isBlockedBasename(_ lowerName: String, kind: AgentArtifactKind) -> Bool {
        if hardBlockedNameKeywords.contains(where: { lowerName.contains($0) }) {
            return true
        }
        if kind != .archivedSessions {
            if lowerName.contains("session") || lowerName.contains("conversation") || lowerName.contains("thread") {
                return true
            }
        }
        return false
    }

    private static func hasNoSymlinkComponents(fromRoot root: String, toTarget target: String) -> Bool {
        var rootStat = stat()
        guard root.withCString({ lstat($0, &rootStat) }) == 0,
              (rootStat.st_mode & S_IFMT) != S_IFLNK,
              rootStat.st_uid == getuid() else {
            return false
        }
        if root == target { return true }
        let suffix = String(target.dropFirst(root.count))
        var current = root
        for part in suffix.split(separator: "/") {
            current += "/" + part
            var st = stat()
            guard current.withCString({ lstat($0, &st) }) == 0,
                  (st.st_mode & S_IFMT) != S_IFLNK,
                  st.st_uid == getuid() else {
                return false
            }
        }
        return true
    }

    private static func inspectSubtreeSafety(
        at path: String,
        openPaths: Set<String>,
        minimumSettleSeconds: TimeInterval,
        now: Date
    ) -> (isSafeToTrash: Bool, allocatedBytes: Int64, itemCount: Int) {
        var st = stat()
        guard path.withCString({ lstat($0, &st) }) == 0 else {
            return (false, 0, 0)
        }
        let mode = st.st_mode & S_IFMT
        guard mode != S_IFLNK, st.st_uid == getuid() else {
            return (false, 0, 0)
        }

        if openPaths.contains(path) {
            return (false, 0, 0)
        }

        if mode == S_IFREG {
            let mod = Date(
                timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)
                    + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
            )
            if now.timeIntervalSince(mod) < minimumSettleSeconds {
                return (false, 0, 0)
            }
            return (true, max(0, Int64(st.st_blocks) * 512), 1)
        }

        guard mode == S_IFDIR else {
            return (false, 0, 0)
        }

        let prefix = path + "/"
        if openPaths.contains(where: { $0.hasPrefix(prefix) }) {
            return (false, 0, 0)
        }

        guard let cStr = strdup(path) else { return (false, 0, 0) }
        defer { free(cStr) }
        let argv = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: 2)
        argv.initialize(repeating: nil, count: 2)
        argv[0] = cStr
        defer { argv.deinitialize(count: 2); argv.deallocate() }

        guard let stream = fts_open(UnsafePointer(argv), FTS_PHYSICAL | FTS_NOCHDIR, nil) else {
            return (false, 0, 0)
        }
        defer { fts_close(stream) }

        let uid = getuid()
        var totalAlloc: Int64 = 0
        var count = 0

        while let entry = fts_read(stream) {
            let info = Int32(entry.pointee.fts_info)
            switch info {
            case FTS_SL, FTS_SLNONE, FTS_DNR, FTS_ERR, FTS_NS:
                return (false, 0, 0)
            case FTS_F:
                guard let sp = entry.pointee.fts_statp else { return (false, 0, 0) }
                let fst = sp.pointee
                if fst.st_uid != uid { return (false, 0, 0) }
                let mod = Date(
                    timeIntervalSince1970: TimeInterval(fst.st_mtimespec.tv_sec)
                        + TimeInterval(fst.st_mtimespec.tv_nsec) / 1_000_000_000
                )
                if now.timeIntervalSince(mod) < minimumSettleSeconds {
                    return (false, 0, 0)
                }
                totalAlloc += max(0, Int64(fst.st_blocks) * 512)
                count += 1
                if count > 200_000 { return (false, 0, 0) }
            case FTS_D:
                guard let sp = entry.pointee.fts_statp else { continue }
                if sp.pointee.st_uid != uid { return (false, 0, 0) }
            default:
                break
            }
        }

        return (true, totalAlloc, max(1, count))
    }

    private static func currentFreeBytes(at path: String) -> Int64 {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path)
        return max(0, (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0)
    }
}

import Darwin
import Foundation
import CleanNestCore

public struct HiddenSpaceTrapExecutionOutcome: Equatable, Sendable {
    public let movedItemCount: Int
    public let skippedActiveCount: Int
    public let estimatedMovedBytes: Int64
    public let freeBytesBefore: Int64
    public let freeBytesAfter: Int64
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
        summary: String
    ) {
        self.movedItemCount = max(0, movedItemCount)
        self.skippedActiveCount = max(0, skippedActiveCount)
        self.estimatedMovedBytes = max(0, estimatedMovedBytes)
        self.freeBytesBefore = max(0, freeBytesBefore)
        self.freeBytesAfter = max(0, freeBytesAfter)
        self.summary = summary
    }
}

public enum HiddenSpaceTrapMutationError: LocalizedError, Equatable, Sendable {
    case activityProbeUnavailable(String)
    case outsideVerifiedBoundary(String)
    case activeWorkloadLocked(String)
    case targetMissingOrChanged(String)

    public var errorDescription: String? {
        switch self {
        case .activityProbeUnavailable(let msg),
             .outsideVerifiedBoundary(let msg),
             .activeWorkloadLocked(let msg),
             .targetMissingOrChanged(let msg):
            return msg
        }
    }
}

public struct HiddenSpaceTrapMutator: Sendable {
    public typealias OpenFilesProbe = @Sendable () async -> AgentWorkspaceOpenFileProbe.Result
    public typealias ItemRecycler = @Sendable (URL) throws -> URL?

    public let homeDirectory: URL
    public let customDarwinUserRoot: URL?
    public let customWorkspaceRoots: [URL]?
    private let openFilesProbe: OpenFilesProbe?
    private let itemRecycler: ItemRecycler?

    private static let allowedProjectCacheSuffixes: [String] = [
        "/.turbo/cache",
        "/.next/cache",
        "/node_modules/.vite",
        "/node_modules/.cache",
        "/.parcel-cache",
        "/.nuxt/.cache",
        "/.angular/cache",
        "/.playwright-cli/traces",
        "/output/playwright"
    ]

    private static let protectedAppSupportNames: Set<String> = HiddenSpaceTrapScanner.skippedAppSupportFolderNames.union([
        "steam"
    ])

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        customDarwinUserRoot: URL? = nil,
        customWorkspaceRoots: [URL]? = nil,
        openFilesProbe: OpenFilesProbe? = nil,
        itemRecycler: ItemRecycler? = nil
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.customDarwinUserRoot = customDarwinUserRoot?.standardizedFileURL
        self.customWorkspaceRoots = customWorkspaceRoots?.map(\.standardizedFileURL)
        self.openFilesProbe = openFilesProbe
        self.itemRecycler = itemRecycler
    }

    // MARK: - 1. Stale macOS Code-Sign Clones

    public func trashStaleCodeSignClones(
        groups: [CodeSignCloneTrapGroup],
        minimumCloneAgeSeconds: TimeInterval = 2 * 3_600,
        now: Date = Date()
    ) async throws -> HiddenSpaceTrapExecutionOutcome {
        guard let darwinRoot = customDarwinUserRoot ?? HiddenSpaceTrapScanner.currentDarwinUserRootDirectory() else {
            throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary("未定位到当前用户的系统临时目录，已中止清理。")
        }
        let uid = getuid()
        let rawXURL = darwinRoot.appendingPathComponent("X", isDirectory: true)
        guard let darwinStat = Self.lstatInfo(at: darwinRoot.path),
              (darwinStat.st_mode & S_IFMT) == S_IFDIR,
              darwinStat.st_uid == uid,
              let xStat = Self.lstatInfo(at: rawXURL.path),
              (xStat.st_mode & S_IFMT) == S_IFDIR,
              xStat.st_uid == uid,
              xStat.st_dev == darwinStat.st_dev else {
            throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary("系统临时签名目录校验未通过，已安全中止。")
        }
        let xRoot = rawXURL.resolvingSymlinksInPath().standardizedFileURL

        let openPaths = try await verifiedOpenPaths()
        let freeBefore = Self.currentFreeBytes(at: xRoot.path)

        var movedCount = 0
        var skippedCount = 0
        var estimatedBytes: Int64 = 0
        var appNames: [String] = []

        for group in groups {
            var groupMoved = 0
            let perCloneEstimate = group.staleCloneCount > 0
                ? max(0, group.reclaimableBytes / Int64(group.staleCloneCount))
                : 0

            for rawClonePath in group.staleClonePaths {
                let cloneURL = URL(fileURLWithPath: rawClonePath).standardizedFileURL
                let parentURL = cloneURL.deletingLastPathComponent().standardizedFileURL
                let grandParentURL = parentURL.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL

                guard grandParentURL.path == xRoot.path,
                      parentURL.lastPathComponent.hasSuffix(".code_sign_clone"),
                      cloneURL.lastPathComponent.hasPrefix("code_sign_clone.") else {
                    throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary(
                        "克隆目录不在受控的系统临时签名目录范围内，已拒绝处理。"
                    )
                }

                guard let pStat = Self.lstatInfo(at: parentURL.path),
                      (pStat.st_mode & S_IFMT) == S_IFDIR,
                      pStat.st_uid == uid,
                      let cStat = Self.lstatInfo(at: cloneURL.path),
                      (cStat.st_mode & S_IFMT) == S_IFDIR,
                      cStat.st_uid == uid else {
                    continue
                }

                let mod = Self.modificationDate(from: cStat)
                if now.timeIntervalSince(mod) < minimumCloneAgeSeconds {
                    skippedCount += 1
                    continue
                }

                if Self.hasOpenFiles(under: cloneURL, openPaths: openPaths) {
                    skippedCount += 1
                    continue
                }

                try recycle(cloneURL)
                movedCount += 1
                groupMoved += 1
                estimatedBytes += perCloneEstimate
            }

            if groupMoved > 0 {
                appNames.append(group.appDisplayName)
            }
        }

        let freeAfter = Self.currentFreeBytes(at: xRoot.path)
        let summary: String
        if movedCount == 0 {
            summary = skippedCount > 0
                ? "检测到克隆副本仍在使用中或刚生成，已自动保护跳过。"
                : "当前没有可清理的临时克隆死副本。"
        } else {
            let names = appNames.prefix(3).joined(separator: "、")
            summary = "已将 \(names) 的 \(movedCount) 份临时克隆死副本（约 \(CleanNestFormatting.bytes(estimatedBytes))）移入废纸篓；正在使用的浏览器与登录态不受任何影响。"
        }

        return HiddenSpaceTrapExecutionOutcome(
            movedItemCount: movedCount,
            skippedActiveCount: skippedCount,
            estimatedMovedBytes: estimatedBytes,
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            summary: summary
        )
    }

    // MARK: - 2. Project Regenerable Build Caches (.turbo/cache, .next/cache, etc.)

    public func trashProjectBuildCaches(
        items: [ProjectBuildCacheTrapItem],
        minimumIdleSeconds: TimeInterval = 1_800,
        now: Date = Date()
    ) async throws -> HiddenSpaceTrapExecutionOutcome {
        let openPaths = try await verifiedOpenPaths()
        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        let uid = getuid()
        let allowedRoots = (customWorkspaceRoots ?? [homeDirectory]).map {
            $0.resolvingSymlinksInPath().standardizedFileURL.path
        }

        var movedCount = 0
        var skippedCount = 0
        var movedBytes: Int64 = 0
        var projectNames: [String] = []

        for item in items {
            let cacheURL = URL(fileURLWithPath: item.cachePath).standardizedFileURL
            let projectURL = URL(fileURLWithPath: item.projectPath).standardizedFileURL
            let canonicalProjectPath = projectURL.resolvingSymlinksInPath().standardizedFileURL.path

            guard allowedRoots.contains(where: { canonicalProjectPath == $0 || canonicalProjectPath.hasPrefix($0 + "/") }),
                  Self.allowedProjectCacheSuffixes.contains(where: { cacheURL.path == projectURL.path + $0 }),
                  Self.hasNoSymlinksBetween(ancestor: projectURL, descendant: cacheURL) else {
                throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary(
                    "目标路径不在白名单项目构建缓存目录范围内，已拒绝处理。"
                )
            }

            guard let cStat = Self.lstatInfo(at: cacheURL.path),
                  (cStat.st_mode & S_IFMT) == S_IFDIR,
                  cStat.st_uid == uid else {
                continue
            }

            let mod = Self.latestSubtreeModificationDate(
                at: cacheURL.path,
                fallbackStat: cStat,
                expectedDevice: cStat.st_dev,
                maximumEntries: 30_000,
                now: now
            )
            if now.timeIntervalSince(mod) < minimumIdleSeconds
                || Self.hasOpenFiles(under: cacheURL, openPaths: openPaths) {
                skippedCount += 1
                continue
            }

            try recycle(cacheURL)
            movedCount += 1
            movedBytes += item.allocatedBytes
            if !projectNames.contains(item.projectName) {
                projectNames.append(item.projectName)
            }
        }

        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)
        let summary: String
        if movedCount == 0 {
            summary = skippedCount > 0
                ? "检测到项目正在编译或缓存刚更新，已自动跳过保护。"
                : "当前没有需要清理的项目编译缓存。"
        } else {
            let names = projectNames.prefix(4).joined(separator: "、")
            summary = "已将 \(names) 等项目的 \(movedCount) 处编译缓存（约 \(CleanNestFormatting.bytes(movedBytes))）安全移入废纸篓，项目源码与 Git 提交 100% 完好。"
        }

        return HiddenSpaceTrapExecutionOutcome(
            movedItemCount: movedCount,
            skippedActiveCount: skippedCount,
            estimatedMovedBytes: movedBytes,
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            summary: summary
        )
    }

    // MARK: - 3. Uninstalled App / Game Leftovers in ~/Library/Application Support

    public func trashOrphanedAppSupport(
        _ item: OrphanedAppSupportTrapItem
    ) async throws -> HiddenSpaceTrapExecutionOutcome {
        let appSupportURL = homeDirectory
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .standardizedFileURL
        let targetURL = URL(fileURLWithPath: item.directoryPath).standardizedFileURL
        let folderName = targetURL.lastPathComponent
        let lowered = folderName.lowercased()

        guard targetURL.deletingLastPathComponent().standardizedFileURL.path == appSupportURL.path,
              Self.hasNoSymlinksBetween(ancestor: homeDirectory, descendant: targetURL),
              !lowered.hasPrefix("com.apple."),
              !lowered.hasPrefix("group.com.apple."),
              !Self.protectedAppSupportNames.contains(lowered) else {
            throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary(
                "目标目录不在可安全处理的第三方应用支持目录范围内。"
            )
        }

        guard let statInfo = Self.lstatInfo(at: targetURL.path),
              (statInfo.st_mode & S_IFMT) == S_IFDIR,
              statInfo.st_uid == getuid() else {
            throw HiddenSpaceTrapMutationError.targetMissingOrChanged(
                "目标目录已不存在或类型发生变化，请重新扫描后再试。"
            )
        }

        let openPaths = try await verifiedOpenPaths()
        if Self.hasOpenFiles(under: targetURL, openPaths: openPaths) {
            throw HiddenSpaceTrapMutationError.activeWorkloadLocked(
                "检测到「\(item.displayName)」目录仍有后台程序正在占用，请先退出相关启动器或软件后再移入废纸篓。"
            )
        }

        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        try recycle(targetURL)
        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)

        return HiddenSpaceTrapExecutionOutcome(
            movedItemCount: 1,
            skippedActiveCount: 0,
            estimatedMovedBytes: item.allocatedBytes,
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            summary: "已将「\(item.displayName)」（约 \(CleanNestFormatting.bytes(item.allocatedBytes))）移入系统废纸篓；清空废纸篓前可随时放回原处，清倒废纸篓后即可彻底释放硬盘空间。"
        )
    }

    // MARK: - 4. Dormant Standalone Local LLM Directory (.mlx-serve, mlx-models, LM Studio, HF repo)

    public func trashLocalModelDirectory(
        path: String,
        displayName: String,
        estimatedBytes: Int64
    ) async throws -> HiddenSpaceTrapExecutionOutcome {
        let targetURL = URL(fileURLWithPath: path).standardizedFileURL
        let allowedModelRoots: [URL] = [
            "Models/MLX",
            "mlx-models",
            ".mlx-serve/models",
            ".mlx/models",
            ".omlx/models",
            ".cache/mlx",
            ".cache/modelscope/hub",
            ".lmstudio/models",
            ".cache/huggingface/hub"
        ].map { homeDirectory.appendingPathComponent($0, isDirectory: true).standardizedFileURL }

        guard let matchedRoot = allowedModelRoots.first(where: { root in
            targetURL.path.hasPrefix(root.path + "/") && targetURL.path != root.path
        }),
              Self.hasNoSymlinksBetween(ancestor: matchedRoot, descendant: targetURL) else {
            throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary(
                "目标模型不在受控的本地模型目录范围内，请前往「本地模型」页面使用官方命令移除。"
            )
        }

        if matchedRoot.path.hasSuffix("/.cache/huggingface/hub") {
            guard targetURL.lastPathComponent.hasPrefix("models--") else {
                throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary(
                    "Hugging Face 模型仅允许按顶层 models-- 仓库目录整包移入废纸篓。"
                )
            }
        } else {
            guard Self.isLeafModelRepositoryDirectory(targetURL) else {
                throw HiddenSpaceTrapMutationError.outsideVerifiedBoundary(
                    "目标目录仅包含多款模型子文件夹而非单一模型仓库，已拒绝整包移入废纸篓。"
                )
            }
        }

        guard let statInfo = Self.lstatInfo(at: targetURL.path),
              (statInfo.st_mode & S_IFMT) == S_IFDIR,
              statInfo.st_uid == getuid() else {
            throw HiddenSpaceTrapMutationError.targetMissingOrChanged(
                "本地模型目录已不存在或发生变化，请重新扫描。"
            )
        }

        let openPaths = try await verifiedOpenPaths()
        if Self.hasOpenFiles(under: targetURL, openPaths: openPaths) {
            throw HiddenSpaceTrapMutationError.activeWorkloadLocked(
                "检测到本地模型「\(displayName)」正被运行中的推理服务占用，请先停止该模型后再清理。"
            )
        }

        let freeBefore = Self.currentFreeBytes(at: homeDirectory.path)
        try recycle(targetURL)
        let freeAfter = Self.currentFreeBytes(at: homeDirectory.path)

        return HiddenSpaceTrapExecutionOutcome(
            movedItemCount: 1,
            skippedActiveCount: 0,
            estimatedMovedBytes: estimatedBytes,
            freeBytesBefore: freeBefore,
            freeBytesAfter: freeAfter,
            summary: "已将本地大模型「\(displayName)」（约 \(CleanNestFormatting.bytes(estimatedBytes))）安全移入废纸篓；清倒废纸篓后即可彻底释放空间。"
        )
    }

    // MARK: - Private Helpers

    private func verifiedOpenPaths() async throws -> Set<String> {
        let probe: AgentWorkspaceOpenFileProbe.Result
        if let openFilesProbe {
            probe = await openFilesProbe()
        } else {
            probe = await AgentWorkspaceOpenFileProbe().capture()
        }
        guard probe.succeeded else {
            throw HiddenSpaceTrapMutationError.activityProbeUnavailable(
                "无法核对当前打开文件占用状态，出于安全保护已中止本次清理。"
            )
        }
        var paths = Set<String>()
        for rec in probe.records {
            let raw = rec.path
            if raw.hasPrefix("/System/Library/") || raw.hasPrefix("/usr/lib/") || raw.hasPrefix("/usr/share/") {
                continue
            }
            let u = URL(fileURLWithPath: raw)
            paths.insert(u.standardizedFileURL.path)
            if raw.hasPrefix("/var/") || raw.hasPrefix("/tmp/") || raw.contains("/Library/") || raw.hasPrefix(homeDirectory.path) {
                paths.insert(u.resolvingSymlinksInPath().standardizedFileURL.path)
            }
        }
        return paths
    }

    private static func isLeafModelRepositoryDirectory(_ dirURL: URL) -> Bool {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        let markerNames: Set<String> = ["config.json", "model.safetensors.index.json", "tokenizer.json", "tokenizer_config.json", "snapshots"]
        for entry in entries {
            let name = entry.lastPathComponent.lowercased()
            let ext = entry.pathExtension.lowercased()
            if markerNames.contains(name) || ext == "safetensors" || ext == "gguf" || ext == "mlx" || ext == "npz" {
                return true
            }
        }
        return false
    }

    private static func latestSubtreeModificationDate(
        at path: String,
        fallbackStat: stat,
        expectedDevice: dev_t,
        maximumEntries: Int,
        now: Date
    ) -> Date {
        var latest = modificationDate(from: fallbackStat)
        guard let cStr = strdup(path) else { return now }
        defer { free(cStr) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cStr, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
            return now
        }
        defer { fts_close(fts) }
        var visited = 0
        while let ent = fts_read(fts) {
            visited += 1
            if visited > maximumEntries {
                // Fail-closed: if a build cache has >30k entries and cannot be boundedly verified, treat as recently active
                return now
            }
            let info = Int32(ent.pointee.fts_info)
            guard info == FTS_F || info == FTS_D, let sp = ent.pointee.fts_statp, sp.pointee.st_dev == expectedDevice else {
                continue
            }
            let mod = modificationDate(from: sp.pointee)
            if mod > latest { latest = mod }
        }
        return latest
    }

    private func recycle(_ url: URL) throws {
        if let itemRecycler {
            _ = try itemRecycler(url)
        } else {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        }
    }

    private static func hasOpenFiles(under directoryURL: URL, openPaths: Set<String>) -> Bool {
        let lexical = directoryURL.standardizedFileURL.path
        let resolved = directoryURL.resolvingSymlinksInPath().standardizedFileURL.path
        let lexicalPrefix = lexical + "/"
        let resolvedPrefix = resolved + "/"
        return openPaths.contains { p in
            p == lexical || p == resolved || p.hasPrefix(lexicalPrefix) || p.hasPrefix(resolvedPrefix)
        }
    }

    private static func hasNoSymlinksBetween(ancestor: URL, descendant: URL) -> Bool {
        let base = ancestor.standardizedFileURL.pathComponents
        let target = descendant.standardizedFileURL.pathComponents
        guard target.count > base.count,
              Array(target.prefix(base.count)) == base else {
            return false
        }
        var current = ancestor.standardizedFileURL
        for comp in target.dropFirst(base.count) {
            current.appendPathComponent(comp, isDirectory: true)
            guard let st = lstatInfo(at: current.path),
                  (st.st_mode & S_IFMT) == S_IFDIR else {
                return false
            }
        }
        return true
    }

    private static func lstatInfo(at path: String) -> stat? {
        var info = stat()
        guard path.withCString({ lstat($0, &info) }) == 0 else { return nil }
        return info
    }

    private static func modificationDate(from info: stat) -> Date {
        Date(
            timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
        )
    }

    private static func currentFreeBytes(at path: String) -> Int64 {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path)
        return max(0, (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0)
    }
}

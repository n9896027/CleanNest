import Darwin
import Foundation

public enum NativeDeveloperStorageTool: String, CaseIterable, Codable, Identifiable, Sendable {
    case gitWorktree
    case homebrew
    case uv
    case pnpm
    case xcodeSimulator
    case xcodeSimRuntime
    case huggingFace
    case docker
    case npm
    case pip

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gitWorktree: return "Git worktree"
        case .homebrew: return "Homebrew"
        case .uv: return "uv"
        case .pnpm: return "pnpm"
        case .xcodeSimulator: return "Xcode 模拟器"
        case .xcodeSimRuntime: return "Xcode 模拟器运行时"
        case .huggingFace: return "Hugging Face"
        case .docker: return "Docker"
        case .npm: return "npm"
        case .pip: return "pip"
        }
    }
}

public enum NativeDeveloperStorageState: String, Codable, Equatable, Sendable {
    case ready
    case needsSelection
    case unavailable
    case notInstalled

    public var displayName: String {
        switch self {
        case .ready: return "原生预览已就绪"
        case .needsSelection: return "需要选择范围"
        case .unavailable: return "暂时不可用"
        case .notInstalled: return "本机未安装"
        }
    }
}

public struct NativeDeveloperStorageEntry: Identifiable, Codable, Equatable, Sendable {
    public let tool: NativeDeveloperStorageTool
    public let state: NativeDeveloperStorageState
    public let executablePath: String?
    public let scopePath: String?
    public let targetPaths: [String]
    public let summary: String
    public let detail: String
    public let preview: String?
    public let supportsNativeCleanup: Bool
    public let cleanupRisk: String
    public let estimatedReclaimableBytes: Int64
    public let activeSharedBytes: Int64
    public let reclaimablePaths: [String]

    public var id: String { tool.rawValue }

    public init(
        tool: NativeDeveloperStorageTool,
        state: NativeDeveloperStorageState,
        executablePath: String?,
        scopePath: String? = nil,
        targetPaths: [String] = [],
        summary: String,
        detail: String,
        preview: String? = nil,
        supportsNativeCleanup: Bool,
        cleanupRisk: String,
        estimatedReclaimableBytes: Int64 = 0,
        activeSharedBytes: Int64 = 0,
        reclaimablePaths: [String] = []
    ) {
        self.tool = tool
        self.state = state
        self.executablePath = executablePath
        self.scopePath = scopePath
        self.targetPaths = targetPaths
        self.summary = summary
        self.detail = detail
        self.preview = preview
        self.supportsNativeCleanup = supportsNativeCleanup
        self.cleanupRisk = cleanupRisk
        self.estimatedReclaimableBytes = max(0, estimatedReclaimableBytes)
        self.activeSharedBytes = max(0, activeSharedBytes)
        self.reclaimablePaths = reclaimablePaths
    }

    private enum CodingKeys: String, CodingKey {
        case tool, state, executablePath, scopePath, targetPaths, summary, detail, preview
        case supportsNativeCleanup, cleanupRisk, estimatedReclaimableBytes, activeSharedBytes, reclaimablePaths
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            tool: try c.decode(NativeDeveloperStorageTool.self, forKey: .tool),
            state: try c.decode(NativeDeveloperStorageState.self, forKey: .state),
            executablePath: try c.decodeIfPresent(String.self, forKey: .executablePath),
            scopePath: try c.decodeIfPresent(String.self, forKey: .scopePath),
            targetPaths: try c.decodeIfPresent([String].self, forKey: .targetPaths) ?? [],
            summary: try c.decode(String.self, forKey: .summary),
            detail: try c.decode(String.self, forKey: .detail),
            preview: try c.decodeIfPresent(String.self, forKey: .preview),
            supportsNativeCleanup: try c.decode(Bool.self, forKey: .supportsNativeCleanup),
            cleanupRisk: try c.decode(String.self, forKey: .cleanupRisk),
            estimatedReclaimableBytes: try c.decodeIfPresent(Int64.self, forKey: .estimatedReclaimableBytes) ?? 0,
            activeSharedBytes: try c.decodeIfPresent(Int64.self, forKey: .activeSharedBytes) ?? 0,
            reclaimablePaths: try c.decodeIfPresent([String].self, forKey: .reclaimablePaths) ?? []
        )
    }
}

public struct NativeDeveloperStorageSnapshot: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let entries: [NativeDeveloperStorageEntry]

    public init(capturedAt: Date, entries: [NativeDeveloperStorageEntry]) {
        self.capturedAt = capturedAt
        self.entries = entries
    }
}

public struct UnavailableSimulatorPreview: Equatable, Sendable {
    public let deviceCount: Int
    public let shutdownCount: Int
    public let estimatedDataBytes: Int64
    public let previewLines: [String]

    public var canSafelyDeleteUnavailable: Bool {
        deviceCount > 0 && deviceCount == shutdownCount
    }
}

public struct SimulatorRuntimeRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let runtimeIdentifier: String
    public let platformName: String
    public let version: String
    public let build: String
    public let sizeBytes: Int64
    public let state: String
    public let deletable: Bool
    public let kind: String?
    public let lastUsedAt: Date?

    public init(
        id: String,
        runtimeIdentifier: String,
        platformName: String,
        version: String,
        build: String,
        sizeBytes: Int64,
        state: String,
        deletable: Bool,
        kind: String? = nil,
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.runtimeIdentifier = runtimeIdentifier
        self.platformName = platformName
        self.version = version
        self.build = build
        self.sizeBytes = sizeBytes
        self.state = state
        self.deletable = deletable
        self.kind = kind
        self.lastUsedAt = lastUsedAt
    }

    public var identifier: String { runtimeIdentifier }
    public var name: String { version.isEmpty ? platformName : "\(platformName) \(version)" }
}

public struct SimulatorRuntimeAudit: Equatable, Sendable {
    public let runtimes: [SimulatorRuntimeRecord]
    public let totalBytes: Int64
    public let deletableBytes: Int64
    public let deletableCount: Int
    public let previewLines: [String]

    public init(
        runtimes: [SimulatorRuntimeRecord],
        totalBytes: Int64,
        deletableBytes: Int64,
        deletableCount: Int,
        previewLines: [String]
    ) {
        self.runtimes = runtimes
        self.totalBytes = totalBytes
        self.deletableBytes = deletableBytes
        self.deletableCount = deletableCount
        self.previewLines = previewLines
    }
}

public struct HuggingFaceCacheRemovalPreview: Equatable, Identifiable, Sendable {
    public let id: String
    public let entryID: String
    public let repoID: String
    public let targetArgument: String
    public let executablePath: String
    public let commandDisplay: String
    public let rawOutput: String
    public let summaryLines: [String]
    public let reportedReclaimableText: String?
    public let reportedRevisionsCount: Int?
    public let hasDeletableItems: Bool

    public init(
        entryID: String,
        repoID: String,
        targetArgument: String,
        executablePath: String,
        commandDisplay: String,
        rawOutput: String,
        summaryLines: [String],
        reportedReclaimableText: String?,
        reportedRevisionsCount: Int?,
        hasDeletableItems: Bool
    ) {
        self.id = entryID
        self.entryID = entryID
        self.repoID = repoID
        self.targetArgument = targetArgument
        self.executablePath = executablePath
        self.commandDisplay = commandDisplay
        self.rawOutput = rawOutput
        self.summaryLines = summaryLines
        self.reportedReclaimableText = reportedReclaimableText
        self.reportedRevisionsCount = reportedRevisionsCount
        self.hasDeletableItems = hasDeletableItems
    }
}

/// Uses each tool's documented CLI instead of guessing private cache layouts.
/// Inspection never invokes a mutating command.
public struct NativeDeveloperStorageInspector: Sendable {
    public static let uvOfflineEnvironment = [
        "UV_OFFLINE": "1",
        "UV_NO_PROGRESS": "1",
        "DO_NOT_TRACK": "1"
    ]

    public static let pnpmSafeEnvironment = [
        "CI": "1",
        "COREPACK_ENABLE_DOWNLOAD_PROMPT": "0",
        "NO_UPDATE_NOTIFIER": "1"
    ]

    public static let huggingFaceOfflineEnvironment = [
        "HF_HUB_OFFLINE": "1",
        "HF_HUB_DISABLE_TELEMETRY": "1",
        "DO_NOT_TRACK": "1"
    ]

    public static let homebrewSafeEnvironment = [
        "HOMEBREW_NO_AUTO_UPDATE": "1",
        "HOMEBREW_NO_ANALYTICS": "1",
        "HOMEBREW_NO_ENV_HINTS": "1",
        "CI": "1"
    ]

    public struct HomebrewCleanupPreview: Equatable, Sendable {
        public let candidateCount: Int
        public let summaryLine: String?
        public let previewLines: [String]

        public init(candidateCount: Int, summaryLine: String?, previewLines: [String]) {
            self.candidateCount = max(0, candidateCount)
            self.summaryLine = summaryLine
            self.previewLines = previewLines
        }
    }

    public static func parseHomebrewCleanupDryRun(output: String) -> HomebrewCleanupPreview {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        var summaryLine: String?
        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("Would remove:") {
                let item = String(trimmed.dropFirst("Would remove:".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: home, with: "~")
                if !item.isEmpty { candidates.append(item) }
            } else if trimmed.lowercased().contains("would free approximately") {
                summaryLine = trimmed
            }
        }
        return HomebrewCleanupPreview(
            candidateCount: candidates.count,
            summaryLine: summaryLine,
            previewLines: Array(candidates.prefix(18))
        )
    }

    public init() {}

    public func inspect(gitRepository: URL? = nil) async -> NativeDeveloperStorageSnapshot {
        async let git = inspectGit(repository: gitRepository)
        async let homebrew = inspectHomebrew()
        async let uv = inspectUV()
        async let pnpm = inspectPNPM()
        async let simulator = inspectXcodeSimulator()
        async let simRuntime = inspectXcodeSimRuntimes()
        async let huggingFace = inspectHuggingFace()
        async let docker = inspectDocker()
        async let npm = inspectNPM()
        async let pip = inspectPIP()
        return await NativeDeveloperStorageSnapshot(
            capturedAt: Date(),
            entries: [git, homebrew, uv, pnpm, simulator, simRuntime, huggingFace, docker, npm, pip]
        )
    }

    /// Parses offline JSON output from `xcrun simctl runtime list -j`.
    /// Strictly read-only audit; never authorizes privileged or root deletion.
    public static func parseSimulatorRuntimes(jsonData: Data) -> SimulatorRuntimeAudit? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }
        let isoWithFractional = ISO8601DateFormatter()
        isoWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        var records: [SimulatorRuntimeRecord] = []
        for (key, rawValue) in root {
            guard let item = rawValue as? [String: Any] else { continue }
            let id = (item["identifier"] as? String) ?? key
            let runtimeIdentifier = (item["runtimeIdentifier"] as? String) ?? id
            let platformID = (item["platformIdentifier"] as? String) ?? ""
            let platformName = Self.displayPlatformName(
                platformIdentifier: platformID,
                runtimeIdentifier: runtimeIdentifier
            )
            let version = (item["version"] as? String) ?? ""
            let build = (item["build"] as? String) ?? ""
            let sizeBytes = max(0, (item["sizeBytes"] as? NSNumber)?.int64Value ?? 0)
            let state = (item["state"] as? String) ?? "Unknown"
            let deletable = (item["deletable"] as? Bool) ?? false
            let kind = item["kind"] as? String
            let lastUsedAt: Date? = (item["lastUsedAt"] as? String).flatMap { raw in
                isoWithFractional.date(from: raw) ?? isoPlain.date(from: raw)
            }
            records.append(
                SimulatorRuntimeRecord(
                    id: id,
                    runtimeIdentifier: runtimeIdentifier,
                    platformName: platformName,
                    version: version,
                    build: build,
                    sizeBytes: sizeBytes,
                    state: state,
                    deletable: deletable,
                    kind: kind,
                    lastUsedAt: lastUsedAt
                )
            )
        }

        records.sort { lhs, rhs in
            if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
            if lhs.platformName != rhs.platformName { return lhs.platformName < rhs.platformName }
            if lhs.version != rhs.version { return lhs.version > rhs.version }
            return lhs.id < rhs.id
        }

        let totalBytes = records.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let deletableRecords = records.filter(\.deletable)
        let deletableBytes = deletableRecords.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let previewLines = records.prefix(16).map { record in
            let versionSegment = record.version.isEmpty ? record.runtimeIdentifier : "\(record.platformName) \(record.version)"
            let buildSegment = record.build.isEmpty ? "" : " (\(record.build))"
            let sizeSegment = record.sizeBytes > 0 ? " · \(CleanNestFormatting.bytes(record.sizeBytes))" : ""
            let manageHint = record.deletable ? " · 可在 Xcode 移除" : " · 系统/随 Xcode 绑定"
            return "\(versionSegment)\(buildSegment)\(sizeSegment) · \(record.state)\(manageHint)"
        }

        return SimulatorRuntimeAudit(
            runtimes: records,
            totalBytes: totalBytes,
            deletableBytes: deletableBytes,
            deletableCount: deletableRecords.count,
            previewLines: previewLines
        )
    }

    private static func displayPlatformName(
        platformIdentifier: String,
        runtimeIdentifier: String
    ) -> String {
        let lowerPlatform = platformIdentifier.lowercased()
        let lowerRuntime = runtimeIdentifier.lowercased()
        if lowerPlatform.contains("iphonesimulator") || lowerRuntime.contains("ios-") {
            return "iOS"
        }
        if lowerPlatform.contains("watchsimulator") || lowerRuntime.contains("watchos-") {
            return "watchOS"
        }
        if lowerPlatform.contains("appletvsimulator") || lowerRuntime.contains("tvos-") {
            return "tvOS"
        }
        if lowerPlatform.contains("xrsimulator") || lowerRuntime.contains("xros-") || lowerRuntime.contains("visionos-") {
            return "visionOS"
        }
        let stripped = runtimeIdentifier
            .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
        return stripped.isEmpty ? "Simulator" : stripped
    }

    public static func parseUnavailableSimulators(jsonData: Data) -> UnavailableSimulatorPreview? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let devicesByRuntime = root["devices"] as? [String: Any] else {
            return nil
        }
        var total = 0
        var shutdown = 0
        var bytes: Int64 = 0
        var lines: [String] = []

        for runtimeKey in devicesByRuntime.keys.sorted() {
            guard let list = devicesByRuntime[runtimeKey] as? [[String: Any]] else { continue }
            let runtimeLabel = runtimeKey
                .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
            for item in list {
                if let available = item["isAvailable"] as? Bool, available {
                    continue
                }
                let name = (item["name"] as? String) ?? "Simulator"
                let state = (item["state"] as? String) ?? "Unknown"
                let size = (item["dataPathSize"] as? NSNumber)?.int64Value ?? 0
                total += 1
                if state.caseInsensitiveCompare("Shutdown") == .orderedSame {
                    shutdown += 1
                }
                if size > 0 { bytes += size }
                if lines.count < 16 {
                    let sizeText = size > 0 ? " · \(CleanNestFormatting.bytes(size))" : ""
                    lines.append("\(name) (\(runtimeLabel)) · \(state)\(sizeText)")
                }
            }
        }
        return UnavailableSimulatorPreview(
            deviceCount: total,
            shutdownCount: shutdown,
            estimatedDataBytes: bytes,
            previewLines: lines
        )
    }

    public static func discoverGitRepositories(in scope: URL, maximumRepositories: Int = 48) -> [URL] {
        let standardized = scope.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir),
              isDir.boolValue else {
            return []
        }
        let gitMarker = standardized.appendingPathComponent(".git")
        if FileManager.default.fileExists(atPath: gitMarker.path) {
            return [standardized]
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: standardized,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var repositories: [URL] = []
        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard repositories.count < maximumRepositories else { break }
            guard let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isSymbolicLink != true,
                  values.isDirectory == true else {
                continue
            }
            if FileManager.default.fileExists(atPath: child.appendingPathComponent(".git").path) {
                repositories.append(child.standardizedFileURL)
            }
        }
        return repositories
    }

    private func inspectGit(repository: URL?) async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["git"],
            additionalPaths: ["/usr/bin/git"]
        ) else {
            return missing(.gitWorktree)
        }
        guard let repository else {
            return NativeDeveloperStorageEntry(
                tool: .gitWorktree,
                state: .needsSelection,
                executablePath: executable.path,
                summary: "选择单个 Git 仓库或包含多个仓库的工作目录后再预演",
                detail: "Git 的 worktree 管理信息属于具体仓库；可选择项目根目录批量预演多个子仓库的失效 worktree 记录。",
                supportsNativeCleanup: true,
                cleanupRisk: "只清理由 Git 判定为缺失且达到过期条件的 worktree 管理记录，绝不删除仍存在或含未提交改动的工作树目录。"
            )
        }
        let scope = repository.standardizedFileURL
        let runner = CommandRunner()
        var targetRepos = Self.discoverGitRepositories(in: scope)

        if targetRepos.isEmpty {
            do {
                let rootResult = try await runner.run(
                    executable: executable,
                    arguments: ["-C", scope.path, "rev-parse", "--show-toplevel"],
                    timeout: 6
                )
                guard rootResult.exitCode == 0 else {
                    return unavailable(
                        .gitWorktree,
                        executable: executable,
                        scope: scope,
                        summary: "所选目录既不是 Git 仓库，也未发现直接子仓库",
                        result: rootResult,
                        risk: "不会在仓库身份未确认时运行 prune。"
                    )
                }
                let rootPath = rootResult.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !rootPath.isEmpty {
                    targetRepos = [URL(fileURLWithPath: rootPath).standardizedFileURL]
                }
            } catch {
                return unavailable(
                    .gitWorktree,
                    executable: executable,
                    scope: scope,
                    summary: "Git worktree 检查没有完成",
                    error: error,
                    risk: "检查失败时不会开放执行。"
                )
            }
        }

        var totalWorktrees = 0
        var linkedAgentWorktrees = 0
        var previewChunks: [String] = []
        var prunableRepos: [String] = []

        for repoURL in targetRepos {
            do {
                let list = try await runner.run(
                    executable: executable,
                    arguments: ["-C", repoURL.path, "worktree", "list", "--porcelain"],
                    timeout: 8
                )
                let dryRun = try await runner.run(
                    executable: executable,
                    arguments: ["-C", repoURL.path, "worktree", "prune", "--dry-run", "--verbose"],
                    timeout: 8
                )
                guard list.exitCode == 0, dryRun.exitCode == 0 else {
                    return unavailable(
                        .gitWorktree,
                        executable: executable,
                        scope: scope,
                        summary: CoreText.format("Git worktree 预演在 %@ 上失败", "\(repoURL.lastPathComponent)"),
                        result: dryRun.exitCode == 0 ? list : dryRun,
                        risk: "任一目标仓库预演失败时停止整批开放。"
                    )
                }
                let lines = list.standardOutput.components(separatedBy: .newlines)
                let worktreePaths = lines.compactMap { line -> String? in
                    guard line.hasPrefix("worktree ") else { return nil }
                    return String(line.dropFirst("worktree ".count))
                }
                totalWorktrees += max(1, worktreePaths.count)
                linkedAgentWorktrees += worktreePaths.dropFirst().filter {
                    $0.contains("/.worktrees/") || $0.contains("/.claude/worktrees/") || $0.contains("/worktrees/")
                }.count

                let trimmedDryRun = dryRun.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedDryRun.isEmpty {
                    prunableRepos.append(repoURL.path)
                    previewChunks.append("[\(repoURL.lastPathComponent)] \(trimmedDryRun)")
                }
            } catch {
                return unavailable(
                    .gitWorktree,
                    executable: executable,
                    scope: scope,
                    summary: "Git worktree 检查没有完成",
                    error: error,
                    risk: "检查失败时不会开放执行。"
                )
            }
        }

        let preview = Self.boundedText(previewChunks.joined(separator: "\n"))
        let repoSummary = targetRepos.count == 1
            ? CoreText.format("Git 报告 %@ 个工作树", "\(totalWorktrees)")
            : CoreText.format("已扫描 %@ 个仓库 · 共 %@ 个工作树（含 %@ 个独立分支工作树）", "\(targetRepos.count)", "\(totalWorktrees)", "\(linkedAgentWorktrees)")
        let detailText: String
        if prunableRepos.isEmpty {
            detailText = linkedAgentWorktrees > 0
                ? "没有失效管理记录；仍存在的独立工作树受活跃与未提交状态保护，不会被自动删除。"
                : "没有达到 prune 条件的失效管理记录。"
        } else {
            detailText = CoreText.format("已在 %@ 个仓库中生成失效 worktree 记录的删除预演。", "\(prunableRepos.count)")
        }

        return NativeDeveloperStorageEntry(
            tool: .gitWorktree,
            state: .ready,
            executablePath: executable.path,
            scopePath: scope.path,
            targetPaths: prunableRepos.isEmpty ? targetRepos.map(\.path) : prunableRepos,
            summary: repoSummary,
            detail: detailText,
            preview: preview.isEmpty ? nil : preview,
            supportsNativeCleanup: true,
            cleanupRisk: "prune 只清理缺失工作树的 Git 管理信息，绝不删除磁盘上仍存在的工作树目录；便携盘工作树应先用 Git lock 保护。"
        )
    }

    private func inspectHomebrew() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["brew"],
            additionalPaths: ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        ) else {
            return missing(.homebrew)
        }

        let cacheScope = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/Homebrew", isDirectory: true)
        do {
            let runner = CommandRunner()
            let dryRun = try await runner.run(
                executable: executable,
                arguments: ["cleanup", "--dry-run", "-s"],
                environment: Self.homebrewSafeEnvironment,
                timeout: 25
            )
            guard dryRun.exitCode == 0 else {
                return unavailable(
                    .homebrew,
                    executable: executable,
                    scope: cacheScope,
                    summary: "Homebrew 缓存预演读取失败",
                    result: dryRun,
                    risk: "无法确认 brew cleanup 预演清单时不开放自动清理。"
                )
            }
            let parsed = Self.parseHomebrewCleanupDryRun(output: dryRun.standardOutput)
            let brewBreakdown = PackageStoreStorageInspector.inspectHomebrewDownloads(
                cacheDirectory: cacheScope
            )
            let canClean = parsed.candidateCount > 0 || brewBreakdown.reclaimableBytes > 0
            let summaryText: String
            if canClean {
                summaryText = parsed.summaryLine.map {
                    CoreText.format("预演可移除 %@ 项旧包与源码缓存（%@）", "\(parsed.candidateCount)", "\($0)")
                } ?? CoreText.format("预演发现 %@ 项可回收旧版本与下载缓存", "\(max(parsed.candidateCount, brewBreakdown.reclaimablePaths.count))")
            } else {
                summaryText = "当前没有过期旧版本或悬空安装包缓存"
            }
            let previewText = parsed.previewLines.isEmpty
                ? nil
                : parsed.previewLines.joined(separator: "\n")
            return NativeDeveloperStorageEntry(
                tool: .homebrew,
                state: .ready,
                executablePath: executable.path,
                scopePath: cacheScope.path,
                summary: summaryText,
                detail: "来自 brew cleanup --dry-run -s；当前已激活的新版软件包与配置文件保持不变。",
                preview: previewText,
                supportsNativeCleanup: canClean,
                cleanupRisk: "只调用 brew cleanup -s 移除旧版本残留与已安装归档包，不触发自动升级或卸载在用软件。",
                estimatedReclaimableBytes: brewBreakdown.reclaimableBytes,
                activeSharedBytes: brewBreakdown.activeBytes,
                reclaimablePaths: brewBreakdown.reclaimablePaths
            )
        } catch {
            return unavailable(
                .homebrew,
                executable: executable,
                scope: cacheScope,
                summary: "Homebrew 缓存预演检查没有完成",
                error: error,
                risk: "预演失败时不执行 brew cleanup。"
            )
        }
    }

    private func inspectUV() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["uv"],
            additionalPaths: [
                "/opt/homebrew/bin/uv",
                "/usr/local/bin/uv",
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/uv").path,
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cargo/bin/uv").path
            ]
        ) else {
            return missing(.uv)
        }
        let runner = CommandRunner()
        do {
            let dirResult = try await runner.run(
                executable: executable,
                arguments: ["cache", "dir", "--no-config", "--offline"],
                environment: Self.uvOfflineEnvironment,
                timeout: 8
            )
            let sizeResult = try await runner.run(
                executable: executable,
                arguments: ["cache", "size", "--no-config", "--offline"],
                environment: Self.uvOfflineEnvironment,
                timeout: 15
            )
            guard dirResult.exitCode == 0, sizeResult.exitCode == 0 else {
                return unavailable(
                    .uv,
                    executable: executable,
                    summary: "uv 缓存位置或体积读取失败",
                    result: dirResult.exitCode == 0 ? sizeResult : dirResult,
                    risk: "无法确认 uv 缓存状态时不开放 prune。"
                )
            }
            let cachePath = dirResult.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawSizeText = sizeResult.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            let formattedSizeText: String
            if let byteCount = Int64(rawSizeText), byteCount >= 0 {
                formattedSizeText = CleanNestFormatting.bytes(byteCount)
            } else {
                formattedSizeText = rawSizeText
            }
            let cacheExists = !cachePath.isEmpty && FileManager.default.fileExists(atPath: cachePath)
            let uvBreakdown = cacheExists
                ? PackageStoreStorageInspector.inspectUVCache(root: URL(fileURLWithPath: cachePath, isDirectory: true))
                : PackageStoreStorageBreakdown()
            return NativeDeveloperStorageEntry(
                tool: .uv,
                state: .ready,
                executablePath: executable.path,
                scopePath: cachePath.isEmpty ? nil : cachePath,
                summary: formattedSizeText.isEmpty ? "uv 缓存目录已读取" : CoreText.format("uv 报告缓存占用 %@", "\(formattedSizeText)"),
                detail: cacheExists
                    ? "uv cache prune 只移除不再被任何虚拟环境引用的悬空构建与归档对象，不传 --force。"
                    : "默认缓存目录当前为空或尚未创建。",
                preview: Self.boundedText([cachePath, formattedSizeText].filter { !$0.isEmpty }.joined(separator: " · ")),
                supportsNativeCleanup: cacheExists && uvBreakdown.reclaimableBytes > 0,
                cleanupRisk: "只调用 uv cache prune（绝不传 --force 跳过占用锁，也不调用整目录清空的 uv cache clean）；后续离线创建新环境时可能需要重新下载 wheel。",
                estimatedReclaimableBytes: uvBreakdown.reclaimableBytes,
                activeSharedBytes: uvBreakdown.activeBytes,
                reclaimablePaths: uvBreakdown.reclaimablePaths
            )
        } catch {
            return unavailable(
                .uv,
                executable: executable,
                summary: "uv 缓存检查没有完成",
                error: error,
                risk: "检查失败时不执行 uv cache prune。"
            )
        }
    }

    private func inspectPNPM() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["pnpm"],
            additionalPaths: [
                "/opt/homebrew/bin/pnpm",
                "/usr/local/bin/pnpm",
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/pnpm/pnpm").path
            ]
        ) else {
            return missing(.pnpm)
        }
        let runner = CommandRunner()
        do {
            let pathResult = try await runner.run(
                executable: executable,
                arguments: ["store", "path", "--loglevel", "error"],
                environment: Self.pnpmSafeEnvironment,
                timeout: 10
            )
            guard pathResult.exitCode == 0 else {
                return unavailable(
                    .pnpm,
                    executable: executable,
                    summary: "pnpm store 路径读取失败",
                    result: pathResult,
                    risk: "无法确认 pnpm 共享仓库位置时不开放 prune。"
                )
            }
            let storePath = pathResult.standardOutput
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .last { !$0.isEmpty } ?? ""
            guard !storePath.isEmpty else {
                return unavailable(
                    .pnpm,
                    executable: executable,
                    summary: "pnpm 未返回有效的共享仓库路径",
                    result: pathResult,
                    risk: "路径为空时不执行 prune。"
                )
            }
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: storePath, isDirectory: &isDir) && isDir.boolValue
            let pnpmBreakdown = exists
                ? PackageStoreStorageInspector.inspectPNPMStore(root: URL(fileURLWithPath: storePath, isDirectory: true))
                : PackageStoreStorageBreakdown()
            let allocatedBytes = pnpmBreakdown.reclaimableBytes + pnpmBreakdown.activeBytes
            let summaryText = exists
                ? CoreText.format("pnpm 共享仓库当前分配 %@", "\(CleanNestFormatting.bytes(allocatedBytes))")
                : "pnpm 共享仓库目录尚未生成"
            return NativeDeveloperStorageEntry(
                tool: .pnpm,
                state: .ready,
                executablePath: executable.path,
                scopePath: storePath,
                summary: summaryText,
                detail: "与现有项目 node_modules 硬链接共享的包会被保留；prune 只移除没有任何项目引用的孤儿包。",
                preview: Self.boundedText(storePath),
                supportsNativeCleanup: exists && pnpmBreakdown.reclaimableBytes > 0,
                cleanupRisk: "只调用 pnpm store prune（不传 --force）；因内容寻址与硬链接共享，显示占用不等于全部可释放物理块，实际释放以完成后 APFS 实测为准。",
                estimatedReclaimableBytes: pnpmBreakdown.reclaimableBytes,
                activeSharedBytes: pnpmBreakdown.activeBytes,
                reclaimablePaths: pnpmBreakdown.reclaimablePaths
            )
        } catch {
            return unavailable(
                .pnpm,
                executable: executable,
                summary: "pnpm 共享仓库检查没有完成",
                error: error,
                risk: "检查失败时不执行 pnpm store prune。"
            )
        }
    }

    private func inspectXcodeSimulator() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["simctl"],
            additionalPaths: [
                "/Applications/Xcode.app/Contents/Developer/usr/bin/simctl"
            ]
        ) else {
            return missing(.xcodeSimulator)
        }
        let runner = CommandRunner()
        do {
            let listResult = try await runner.run(
                executable: executable,
                arguments: ["list", "devices", "unavailable", "-j"],
                timeout: 12
            )
            guard listResult.exitCode == 0,
                  let previewData = listResult.standardOutput.data(using: .utf8),
                  let parsed = Self.parseUnavailableSimulators(jsonData: previewData) else {
                return unavailable(
                    .xcodeSimulator,
                    executable: executable,
                    summary: "Xcode 不可用模拟器列表读取失败",
                    result: listResult,
                    risk: "无法准确解析不可用设备清单时不开放删除。"
                )
            }

            if parsed.deviceCount == 0 {
                return NativeDeveloperStorageEntry(
                    tool: .xcodeSimulator,
                    state: .ready,
                    executablePath: executable.path,
                    summary: "没有发现旧版 Xcode 遗留的不可用模拟器",
                    detail: "当前 SDK 支持的可用模拟器及其测试数据均保持只读，不会触碰。",
                    supportsNativeCleanup: false,
                    cleanupRisk: "只处理 Xcode 标记为 unavailable 的失效设备，不删除可用模拟器或系统级 Runtime。"
                )
            }

            let sizeNote = parsed.estimatedDataBytes > 0
                ? CoreText.format("（数据目录约 %@）", "\(CleanNestFormatting.bytes(parsed.estimatedDataBytes))")
                : ""
            if !parsed.canSafelyDeleteUnavailable {
                return NativeDeveloperStorageEntry(
                    tool: .xcodeSimulator,
                    state: .unavailable,
                    executablePath: executable.path,
                    summary: CoreText.format("发现 %@ 台不可用模拟器，但仍有设备未处于 Shutdown 状态", "\(parsed.deviceCount)"),
                    detail: "请先关闭模拟器进程后再重新检查；CleanNest 不在设备运行中执行删除。",
                    preview: Self.boundedText(parsed.previewLines.joined(separator: "\n")),
                    supportsNativeCleanup: false,
                    cleanupRisk: "有设备未完全关机时保持失败关闭。"
                )
            }

            return NativeDeveloperStorageEntry(
                tool: .xcodeSimulator,
                state: .ready,
                executablePath: executable.path,
                summary: CoreText.format("发现 %@ 台已关机的不可用模拟器%@", "\(parsed.deviceCount)", "\(sizeNote)"),
                detail: "全部被当前 Xcode SDK 标记为 unavailable；可用模拟器不在清理范围内。",
                preview: Self.boundedText(parsed.previewLines.joined(separator: "\n")),
                supportsNativeCleanup: true,
                cleanupRisk: "调用 simctl delete unavailable 移除当前 Xcode 已不支持的旧模拟器及其中沙盒数据；不会进入废纸篓，可用模拟器不受影响。"
            )
        } catch {
            return unavailable(
                .xcodeSimulator,
                executable: executable,
                summary: "Xcode 模拟器检查没有完成",
                error: error,
                risk: "检查失败时不执行 simctl delete unavailable。"
            )
        }
    }

    func inspectXcodeSimRuntimes() async -> NativeDeveloperStorageEntry {
        let xcrunURL = Self.locateExecutable(names: ["xcrun"], additionalPaths: ["/usr/bin/xcrun"])
        let directSimctl = Self.locateExecutable(
            names: ["simctl"],
            additionalPaths: ["/Applications/Xcode.app/Contents/Developer/usr/bin/simctl"]
        )
        guard let executable = xcrunURL ?? directSimctl else {
            return missing(.xcodeSimRuntime)
        }

        let runner = CommandRunner()
        let xcodeDeveloperDir = "/Applications/Xcode.app/Contents/Developer"
        let hasXcodeApp = FileManager.default.fileExists(atPath: xcodeDeveloperDir)

        do {
            var result: CommandResult
            if let xcrunURL {
                var env: [String: String] = [:]
                if hasXcodeApp {
                    env["DEVELOPER_DIR"] = xcodeDeveloperDir
                }
                result = try await runner.run(
                    executable: xcrunURL,
                    arguments: ["simctl", "runtime", "list", "-j"],
                    environment: env,
                    timeout: 15
                )
                if result.exitCode != 0, let directSimctl {
                    result = try await runner.run(
                        executable: directSimctl,
                        arguments: ["runtime", "list", "-j"],
                        timeout: 15
                    )
                }
            } else {
                result = try await runner.run(
                    executable: executable,
                    arguments: ["runtime", "list", "-j"],
                    timeout: 15
                )
            }

            guard result.exitCode == 0,
                  let data = result.standardOutput.data(using: .utf8),
                  let audit = Self.parseSimulatorRuntimes(jsonData: data) else {
                return unavailable(
                    .xcodeSimRuntime,
                    executable: executable,
                    summary: "CoreSimulator 运行时清单读取失败",
                    result: result,
                    risk: "系统级 Simulator Runtime 仅支持只读审计；请通过 Xcode → 设置 → Components 管理。"
                )
            }

            if audit.runtimes.isEmpty {
                return NativeDeveloperStorageEntry(
                    tool: .xcodeSimRuntime,
                    state: .ready,
                    executablePath: executable.path,
                    summary: "未检测到额外的 CoreSimulator 运行时镜像",
                    detail: "只读审计来自 xcrun simctl runtime list -j；如需下载或移除运行时，请打开 Xcode → 设置 → Components。",
                    supportsNativeCleanup: false,
                    cleanupRisk: "模拟器运行时镜像受系统 Cryptex / MobileAsset 管理，CleanNest 保持只读审计，绝不执行提权或 root 删除。"
                )
            }

            let summary = audit.deletableCount > 0
                ? CoreText.format("已发现 %@ 个模拟器运行时（共 %@，其中 %@ 个可在 Xcode 移除 · %@）", "\(audit.runtimes.count)", "\(CleanNestFormatting.bytes(audit.totalBytes))", "\(audit.deletableCount)", "\(CleanNestFormatting.bytes(audit.deletableBytes))")
                : CoreText.format("已发现 %@ 个模拟器运行时（共 %@）", "\(audit.runtimes.count)", "\(CleanNestFormatting.bytes(audit.totalBytes))")
            return NativeDeveloperStorageEntry(
                tool: .xcodeSimRuntime,
                state: .ready,
                executablePath: executable.path,
                summary: summary,
                detail: "只读审计来自 xcrun simctl runtime list -j；系统级运行时镜像由 macOS Cryptex / Xcode 管理，请前往 Xcode → 设置 → Components（旧版为 Platforms）移除。",
                preview: Self.boundedText(audit.previewLines.joined(separator: "\n")),
                supportsNativeCleanup: false,
                cleanupRisk: "模拟器运行时镜像受系统级权限保护，CleanNest 绝不执行提权删除或触碰 /Library/Developer/CoreSimulator/Images，仅提供只读审计与 Xcode 设置指引。"
            )
        } catch {
            return unavailable(
                .xcodeSimRuntime,
                executable: executable,
                summary: "CoreSimulator 运行时审计没有完成",
                error: error,
                risk: "系统级 Simulator Runtime 仅支持只读审计，请通过 Xcode → 设置 → Components 管理。"
            )
        }
    }

    private func inspectDocker() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["docker"],
            additionalPaths: [
                "/Applications/Docker.app/Contents/Resources/bin/docker",
                "/usr/local/bin/docker",
                "/opt/homebrew/bin/docker"
            ]
        ) else {
            return missing(.docker)
        }
        let runner = CommandRunner()
        do {
            let result = try await runner.run(
                executable: executable,
                arguments: ["system", "df", "--format", "json"],
                timeout: 10
            )
            guard result.exitCode == 0 else {
                let errLower = result.standardError.lowercased()
                let daemonOffline = errLower.contains("cannot connect to the docker daemon")
                    || errLower.contains("failed to connect to the docker api")
                    || errLower.contains("is the docker daemon running")
                    || errLower.contains("connect: no such file or directory")
                if daemonOffline {
                    let vmRoot = FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("Library/Containers/com.docker.docker/Data/vms", isDirectory: true)
                    let vmBytes = FileManager.default.fileExists(atPath: vmRoot.path)
                        ? FileTree.metrics(of: vmRoot, maximumEntries: 1_000, stayOnFileSystem: true).allocatedBytes
                        : 0
                    let vmNote = vmBytes > 0 ? CoreText.format("（虚拟磁盘约 %@）", "\(CleanNestFormatting.bytes(vmBytes))") : ""
                    return NativeDeveloperStorageEntry(
                        tool: .docker,
                        state: .unavailable,
                        executablePath: executable.path,
                        scopePath: vmBytes > 0 ? vmRoot.path : nil,
                        summary: CoreText.format("Docker Desktop 当前未启动%@", "\(vmNote)"),
                        detail: "未连接到本机 Docker 守护进程；启动 Docker Desktop 后可读取镜像、容器与构建缓存明细。",
                        supportsNativeCleanup: false,
                        cleanupRisk: "Docker system prune 没有 dry-run；只显示 df，不开放一键执行。"
                    )
                }
                return unavailable(
                    .docker,
                    executable: executable,
                    summary: "Docker CLI 已安装，但 daemon 未返回磁盘账本",
                    result: result,
                    risk: "Docker system prune 没有 dry-run；只显示 df，不开放一键执行。"
                )
            }
            let preview = Self.boundedText(result.standardOutput)
            return NativeDeveloperStorageEntry(
                tool: .docker,
                state: .ready,
                executablePath: executable.path,
                summary: "Docker 磁盘账本已读取",
                detail: "来自 docker system df；没有读取镜像内容或容器日志。",
                preview: preview.isEmpty ? nil : preview,
                supportsNativeCleanup: false,
                cleanupRisk: "system prune 会删除停止的容器、未使用网络、悬空镜像和构建缓存，且官方没有 dry-run。"
            )
        } catch {
            return unavailable(
                .docker,
                executable: executable,
                summary: "Docker 磁盘账本没有完成",
                error: error,
                risk: "不在 daemon 状态未知时执行 prune。"
            )
        }
    }

    public static func locateHuggingFaceCLI() -> URL? {
        locateExecutable(
            names: ["hf"],
            additionalPaths: [
                "/opt/homebrew/bin/hf",
                "/usr/local/bin/hf",
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/hf").path
            ]
        )
    }

    /// Parses offline `hf cache rm model/<owner>/<repo> --dry-run` output into
    /// a bounded, home-redacted confirmation payload. Returns `nil` if `repoID`
    /// fails the strict `<owner>/<repo>` allowlist.
    public static func parseHuggingFaceCacheRemovalDryRun(
        entryID: String,
        repoID: String,
        executablePath: String,
        stdout: String,
        stderr: String,
        homeDirectoryPath: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> HuggingFaceCacheRemovalPreview? {
        guard let targetArgument = LocalModelStorageInspector.huggingFaceCacheTarget(forRepoID: repoID) else {
            return nil
        }
        let combined = [stdout, stderr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let redacted = combined
            .replacingOccurrences(of: homeDirectoryPath, with: "~")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let allLines = redacted
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let boundedLines = Array(allLines.prefix(40))
        let boundedRaw = String(boundedLines.joined(separator: "\n").prefix(4_000))
        let lowered = boundedRaw.lowercased()

        let emptySignals = [
            "nothing to delete",
            "no matching",
            "not found in cache",
            "0 revisions",
            "no cached repositories"
        ]
        let hasDeletable = !boundedRaw.isEmpty && !emptySignals.contains(where: { lowered.contains($0) })

        var reclaimableText: String?
        if let sizeRegex = try? NSRegularExpression(
            pattern: #"(?<![A-Za-z0-9._-])(\d+(?:\.\d+)?(?:\s*(?:[KMGT]i?B|[KMGT]B|bytes)|\s+B|\s*[KMGT])(?![A-Za-z0-9._-]))"#,
            options: [.caseInsensitive]
        ) {
            let summaryLinesPriority = boundedLines.filter { line in
                let l = line.lowercased()
                return l.contains("free") || l.contains("reclaim") || l.contains("total") || l.contains("size")
            }
            let secondaryLines = boundedLines.filter { line in
                let l = line.lowercased()
                return l.contains("delete") || l.contains("dry run")
            }
            for candidateLine in (summaryLinesPriority + secondaryLines + boundedLines) {
                let range = NSRange(candidateLine.startIndex..<candidateLine.endIndex, in: candidateLine)
                if let match = sizeRegex.firstMatch(in: candidateLine, range: range),
                   let swiftRange = Range(match.range(at: 1), in: candidateLine) {
                    reclaimableText = String(candidateLine[swiftRange])
                    break
                }
            }
        }

        var revisionsCount: Int?
        if let revRegex = try? NSRegularExpression(
            pattern: #"(\d+)\s+revision"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(boundedRaw.startIndex..<boundedRaw.endIndex, in: boundedRaw)
            if let match = revRegex.firstMatch(in: boundedRaw, range: range),
               let swiftRange = Range(match.range(at: 1), in: boundedRaw) {
                revisionsCount = Int(boundedRaw[swiftRange])
            }
        }

        return HuggingFaceCacheRemovalPreview(
            entryID: entryID,
            repoID: repoID,
            targetArgument: targetArgument,
            executablePath: executablePath,
            commandDisplay: "HF_HUB_OFFLINE=1 hf cache rm \(targetArgument) --dry-run",
            rawOutput: boundedRaw.isEmpty ? "(无输出)" : boundedRaw,
            summaryLines: Array(boundedLines.prefix(12)),
            reportedReclaimableText: reclaimableText,
            reportedRevisionsCount: revisionsCount,
            hasDeletableItems: hasDeletable
        )
    }

    private func inspectHuggingFace() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateHuggingFaceCLI() else {
            return missing(.huggingFace)
        }
        let runner = CommandRunner()
        do {
            let list = try await runner.run(
                executable: executable,
                arguments: ["cache", "ls", "--format", "json", "--limit", "20"],
                environment: Self.huggingFaceOfflineEnvironment,
                timeout: 15
            )
            let dryRun = try await runner.run(
                executable: executable,
                arguments: ["cache", "prune", "--dry-run"],
                environment: Self.huggingFaceOfflineEnvironment,
                timeout: 20
            )
            guard list.exitCode == 0, dryRun.exitCode == 0 else {
                let combinedOutput = [list.standardError, list.standardOutput, dryRun.standardError, dryRun.standardOutput]
                    .joined(separator: "\n")
                    .lowercased()
                let defaultHub = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent(".cache/huggingface/hub", isDirectory: true)
                if combinedOutput.contains("cache directory not found")
                    || (!FileManager.default.fileExists(atPath: defaultHub.path)
                        && ProcessInfo.processInfo.environment["HF_HUB_CACHE"] == nil
                        && ProcessInfo.processInfo.environment["HF_HOME"] == nil) {
                    return NativeDeveloperStorageEntry(
                        tool: .huggingFace,
                        state: .ready,
                        executablePath: executable.path,
                        scopePath: defaultHub.path,
                        summary: "Hugging Face 默认缓存目录尚未创建（0 KB）",
                        detail: "本机已安装 hf CLI，但默认模型缓存目录当前不存在，无需清理。",
                        supportsNativeCleanup: false,
                        cleanupRisk: "只使用 hf cache prune；被移除的未引用修订以后可能需要重新下载。"
                    )
                }
                return unavailable(
                    .huggingFace,
                    executable: executable,
                    summary: "Hugging Face 缓存预演失败",
                    result: dryRun.exitCode == 0 ? list : dryRun,
                    risk: "dry-run 失败时不会开放 prune。"
                )
            }
            let preview = Self.boundedText(dryRun.standardOutput)
            return NativeDeveloperStorageEntry(
                tool: .huggingFace,
                state: .ready,
                executablePath: executable.path,
                summary: "已检查最多 20 个缓存仓库",
                detail: preview.isEmpty ? "没有未引用修订需要清理。" : "hf cache prune dry-run 已生成删除预演。",
                preview: preview.isEmpty ? Self.boundedText(list.standardOutput) : preview,
                supportsNativeCleanup: true,
                cleanupRisk: "只使用 hf cache prune；被移除的未引用修订以后可能需要重新下载。"
            )
        } catch {
            return unavailable(
                .huggingFace,
                executable: executable,
                summary: "Hugging Face 缓存检查没有完成",
                error: error,
                risk: "检查失败时不会开放执行。"
            )
        }
    }

    private func inspectNPM() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["npm"],
            additionalPaths: ["/opt/homebrew/bin/npm", "/usr/local/bin/npm"]
        ) else {
            return missing(.npm)
        }
        let runner = CommandRunner()
        do {
            let result = try await runner.run(
                executable: executable,
                arguments: ["config", "get", "cache"],
                environment: ["NO_UPDATE_NOTIFIER": "1"],
                timeout: 8
            )
            guard result.exitCode == 0 else {
                return unavailable(
                    .npm,
                    executable: executable,
                    summary: "npm 缓存位置读取失败",
                    result: result,
                    risk: "npm cache verify 会执行垃圾回收，不冒充只读预演。"
                )
            }
            let cachePath = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            return NativeDeveloperStorageEntry(
                tool: .npm,
                state: .ready,
                executablePath: executable.path,
                scopePath: cachePath.isEmpty ? nil : cachePath,
                summary: "npm 已返回当前缓存位置",
                detail: "npm 没有内容级只读预演 API；verify 会同时垃圾回收，clean 会清空缓存。",
                preview: cachePath.isEmpty ? nil : cachePath,
                supportsNativeCleanup: false,
                cleanupRisk: "改用清理空间页备份优先通道处理达到账龄条件的 npm 缓存，不直接调用 cache clean --force。"
            )
        } catch {
            return unavailable(
                .npm,
                executable: executable,
                summary: "npm 缓存检查没有完成",
                error: error,
                risk: "检查失败时不执行 cache clean。"
            )
        }
    }

    private func inspectPIP() async -> NativeDeveloperStorageEntry {
        guard let executable = Self.locateExecutable(
            names: ["python3", "python"],
            additionalPaths: ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        ) else {
            return missing(.pip)
        }
        let runner = CommandRunner()
        do {
            let result = try await runner.run(
                executable: executable,
                arguments: ["-m", "pip", "cache", "info"],
                environment: ["PIP_DISABLE_PIP_VERSION_CHECK": "1"],
                timeout: 10
            )
            guard result.exitCode == 0 else {
                return unavailable(
                    .pip,
                    executable: executable,
                    summary: "Python 可用，但 pip cache info 不可用",
                    result: result,
                    risk: "pip cache purge 没有 dry-run；不会在预览失败时执行。"
                )
            }
            return NativeDeveloperStorageEntry(
                tool: .pip,
                state: .ready,
                executablePath: executable.path,
                summary: "pip 缓存账本已读取",
                detail: "来自 python -m pip cache info；只显示位置、数量和体积。",
                preview: Self.boundedText(result.standardOutput),
                supportsNativeCleanup: false,
                cleanupRisk: "pip cache purge 会清空 wheel 与 HTTP 缓存且没有 dry-run；不开放一键清空。"
            )
        } catch {
            return unavailable(
                .pip,
                executable: executable,
                summary: "pip 缓存检查没有完成",
                error: error,
                risk: "检查失败时不执行 purge。"
            )
        }
    }

    private func missing(_ tool: NativeDeveloperStorageTool) -> NativeDeveloperStorageEntry {
        NativeDeveloperStorageEntry(
            tool: tool,
            state: .notInstalled,
            executablePath: nil,
            summary: CoreText.format("本机没有发现 %@ CLI", "\(tool.displayName)"),
            detail: "CleanNest 不会为了此功能自动安装命令行工具。",
            supportsNativeCleanup: false,
            cleanupRisk: "没有可验证的原生接口时保持只读。"
        )
    }

    private func unavailable(
        _ tool: NativeDeveloperStorageTool,
        executable: URL,
        scope: URL? = nil,
        summary: String,
        result: CommandResult,
        risk: String
    ) -> NativeDeveloperStorageEntry {
        let detail = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
        return NativeDeveloperStorageEntry(
            tool: tool,
            state: .unavailable,
            executablePath: executable.path,
            scopePath: scope?.path,
            summary: summary,
            detail: detail.isEmpty ? CoreText.format("原生命令退出状态 %@。", "\(result.exitCode)") : Self.boundedText(detail),
            supportsNativeCleanup: false,
            cleanupRisk: risk
        )
    }

    private func unavailable(
        _ tool: NativeDeveloperStorageTool,
        executable: URL,
        scope: URL? = nil,
        summary: String,
        error: Error,
        risk: String
    ) -> NativeDeveloperStorageEntry {
        NativeDeveloperStorageEntry(
            tool: tool,
            state: .unavailable,
            executablePath: executable.path,
            scopePath: scope?.path,
            summary: summary,
            detail: error.localizedDescription,
            supportsNativeCleanup: false,
            cleanupRisk: risk
        )
    }

    private static func locateExecutable(
        names: [String],
        additionalPaths: [String]
    ) -> URL? {
        let environmentDirectories = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        let standardDirectories = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
        ]
        let direct = additionalPaths.map { URL(fileURLWithPath: $0).standardizedFileURL }
        let generated = (environmentDirectories + standardDirectories).flatMap { directory in
            names.map { URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent($0) }
        }
        var seen = Set<String>()
        return (direct + generated).first { candidate in
            seen.insert(candidate.path).inserted
                && FileManager.default.isExecutableFile(atPath: candidate.path)
        }
    }

    private static func boundedText(_ raw: String) -> String {
        let normalized = raw
            .replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).prefix(20)
        let value = lines.joined(separator: "\n")
        return String(value.prefix(4_000))
    }
}

public struct PackageStoreStorageBreakdown: Equatable, Sendable {
    public let reclaimableBytes: Int64
    public let activeBytes: Int64
    public let reclaimablePaths: [String]
    public let examinedEntries: Int
    public let isComplete: Bool

    public init(
        reclaimableBytes: Int64 = 0,
        activeBytes: Int64 = 0,
        reclaimablePaths: [String] = [],
        examinedEntries: Int = 0,
        isComplete: Bool = true
    ) {
        self.reclaimableBytes = max(0, reclaimableBytes)
        self.activeBytes = max(0, activeBytes)
        self.reclaimablePaths = reclaimablePaths
        self.examinedEntries = max(0, examinedEntries)
        self.isComplete = isComplete
    }

    public var totalBytes: Int64 { reclaimableBytes + activeBytes }
}

/// Zero-subprocess physical storage breakdown for uv cache, pnpm CAS store, and
/// Homebrew downloads. Uses `lstat` hard-link counts (`st_nlink`) and installed
/// Cellar/Caskroom manifests to separate unreferenced dead caches from live shared files.
public enum PackageStoreStorageInspector {
    /// Splits `~/.cache/uv` into unreferenced download/archive cache (`st_nlink == 1`)
    /// vs hard-linked active virtual environment entries (`st_nlink > 1`).
    public static func inspectUVCache(
        root: URL,
        openFilePaths: [String] = [],
        maximumEntries: Int = 80_000
    ) -> PackageStoreStorageBreakdown {
        guard IdleStorageProbe.validRoot(root) else { return PackageStoreStorageBreakdown() }
        let normalizedOpen = Set(openFilePaths.map { CleanNestPath.fastNormalized($0) })
        var seenInodes = Set<StorageFileID>()
        var reclaimable: Int64 = 0
        var active: Int64 = 0
        var paths: [String] = []
        var remaining = max(1_000, maximumEntries)
        let complete = IdleStorageProbe.walk(root, remaining: &remaining) { url, info in
            guard (info.st_mode & S_IFMT) == S_IFREG else { return .descend }
            let id = StorageFileID(info)
            guard seenInodes.insert(id).inserted else { return .skip }
            let bytes = max(0, Int64(info.st_blocks) * 512)
            let normPath = CleanNestPath.fastNormalized(url.path)
            if info.st_nlink > 1 || normalizedOpen.contains(normPath) {
                active += bytes
            } else {
                reclaimable += bytes
                if paths.count < 64 {
                    paths.append(normPath)
                }
            }
            return .skip
        }
        return PackageStoreStorageBreakdown(
            reclaimableBytes: reclaimable,
            activeBytes: active,
            reclaimablePaths: paths,
            examinedEntries: max(0, maximumEntries - remaining),
            isComplete: complete
        )
    }

    /// Splits `~/Library/pnpm/store` CAS blocks by `st_nlink == 1` (unreferenced dead
    /// objects with no project `node_modules` hard-link) vs `st_nlink > 1` (active shared).
    public static func inspectPNPMStore(
        root: URL,
        openFilePaths: [String] = [],
        maximumEntries: Int = 120_000
    ) -> PackageStoreStorageBreakdown {
        guard IdleStorageProbe.validRoot(root) else { return PackageStoreStorageBreakdown() }
        let normalizedOpen = Set(openFilePaths.map { CleanNestPath.fastNormalized($0) })
        var seenInodes = Set<StorageFileID>()
        var reclaimable: Int64 = 0
        var active: Int64 = 0
        var paths: [String] = []
        var remaining = max(1_000, maximumEntries)
        let complete = IdleStorageProbe.walk(root, remaining: &remaining) { url, info in
            guard (info.st_mode & S_IFMT) == S_IFREG else { return .descend }
            let id = StorageFileID(info)
            guard seenInodes.insert(id).inserted else { return .skip }
            let bytes = max(0, Int64(info.st_blocks) * 512)
            let normPath = CleanNestPath.fastNormalized(url.path)
            if info.st_nlink == 1 && !normalizedOpen.contains(normPath) {
                reclaimable += bytes
                if paths.count < 64 {
                    paths.append(normPath)
                }
            } else {
                active += bytes
            }
            return .skip
        }
        return PackageStoreStorageBreakdown(
            reclaimableBytes: reclaimable,
            activeBytes: active,
            reclaimablePaths: paths,
            examinedEntries: max(0, maximumEntries - remaining),
            isComplete: complete
        )
    }

    /// Splits `~/Library/Caches/Homebrew/downloads` into already-installed dead archive
    /// downloads (idle >= 24h, `lsof == 0`, matching installed Cellar/Caskroom names)
    /// vs active/in-progress/uninstalled downloads.
    public static func inspectHomebrewDownloads(
        cacheDirectory: URL,
        cellarRoots: [URL]? = nil,
        openFilePaths: [String] = [],
        minimumIdleSeconds: TimeInterval = 24 * 3_600,
        now: Date = Date()
    ) -> PackageStoreStorageBreakdown {
        let downloadsDir = cacheDirectory.appendingPathComponent("downloads", isDirectory: true).standardizedFileURL
        guard IdleStorageProbe.validRoot(downloadsDir),
              let names = try? FileManager.default.contentsOfDirectory(atPath: downloadsDir.path) else {
            return PackageStoreStorageBreakdown()
        }
        let installedNames = installedHomebrewPackageNames(cellarRoots: cellarRoots)
        let normalizedOpen = Set(openFilePaths.map { CleanNestPath.fastNormalized($0) })
        let cutoff = now.addingTimeInterval(-max(0, minimumIdleSeconds))
        let archiveSuffixes = [".bottle.tar.gz", ".tar.gz", ".tgz", ".pkg", ".dmg", ".zip", ".tar.xz", ".tar.zst"]

        var reclaimable: Int64 = 0
        var active: Int64 = 0
        var paths: [String] = []
        var examined = 0

        for name in names.sorted().prefix(2_000) {
            let fileURL = downloadsDir.appendingPathComponent(name, isDirectory: false).standardizedFileURL
            guard let info = IdleStorageProbe.info(fileURL),
                  (info.st_mode & S_IFMT) == S_IFREG else { continue }
            examined += 1
            let bytes = max(0, Int64(info.st_blocks) * 512)
            let normPath = CleanNestPath.fastNormalized(fileURL.path)
            let lower = name.lowercased()
            let isIncomplete = lower.hasSuffix(".incomplete") || lower.hasSuffix(".part")
            let isOpen = normalizedOpen.contains(normPath)
            let modified = IdleStorageProbe.modified(info)
            let isArchive = archiveSuffixes.contains { lower.hasSuffix($0) }
            let matchedInstalled = isArchive && matchesInstalledPackage(fileName: lower, installedNames: installedNames)

            if !isIncomplete && !isOpen && modified <= cutoff && matchedInstalled {
                reclaimable += bytes
                if paths.count < 128 {
                    paths.append(normPath)
                }
            } else {
                active += bytes
            }
        }
        return PackageStoreStorageBreakdown(
            reclaimableBytes: reclaimable,
            activeBytes: active,
            reclaimablePaths: paths,
            examinedEntries: examined,
            isComplete: true
        )
    }

    private static func installedHomebrewPackageNames(cellarRoots: [URL]?) -> Set<String> {
        let roots = cellarRoots ?? [
            URL(fileURLWithPath: "/opt/homebrew/Cellar", isDirectory: true),
            URL(fileURLWithPath: "/opt/homebrew/Caskroom", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/Cellar", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/Caskroom", isDirectory: true)
        ]
        var names = Set<String>()
        for root in roots {
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                names.insert(entry.lowercased())
            }
        }
        return names
    }

    private static func matchesInstalledPackage(fileName: String, installedNames: Set<String>) -> Bool {
        guard !installedNames.isEmpty else { return false }
        // Homebrew downloads typically follow `<sha256>--<name>-<version>...` or `<sha256>--<name>--<version>...`
        let payload: String
        if let separator = fileName.range(of: "--") {
            payload = String(fileName[separator.upperBound...])
        } else {
            payload = fileName
        }
        for installed in installedNames {
            if payload == installed
                || payload.hasPrefix(installed + "-")
                || payload.hasPrefix(installed + "_")
                || payload.hasPrefix(installed + ".")
                || payload.hasPrefix(installed + "@") {
                return true
            }
        }
        return false
    }
}

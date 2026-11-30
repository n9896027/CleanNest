import Foundation

public enum NativeDeveloperStorageTool: String, CaseIterable, Codable, Identifiable, Sendable {
    case gitWorktree
    case uv
    case pnpm
    case xcodeSimulator
    case huggingFace
    case docker
    case npm
    case pip

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gitWorktree: return "Git worktree"
        case .uv: return "uv"
        case .pnpm: return "pnpm"
        case .xcodeSimulator: return "Xcode 模拟器"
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
        cleanupRisk: String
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

    public init() {}

    public func inspect(gitRepository: URL? = nil) async -> NativeDeveloperStorageSnapshot {
        async let git = inspectGit(repository: gitRepository)
        async let uv = inspectUV()
        async let pnpm = inspectPNPM()
        async let simulator = inspectXcodeSimulator()
        async let huggingFace = inspectHuggingFace()
        async let docker = inspectDocker()
        async let npm = inspectNPM()
        async let pip = inspectPIP()
        return await NativeDeveloperStorageSnapshot(
            capturedAt: Date(),
            entries: [git, uv, pnpm, simulator, huggingFace, docker, npm, pip]
        )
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
                        summary: "Git worktree 预演在 \(repoURL.lastPathComponent) 上失败",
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
            ? "Git 报告 \(totalWorktrees) 个工作树"
            : "已扫描 \(targetRepos.count) 个仓库 · 共 \(totalWorktrees) 个工作树（含 \(linkedAgentWorktrees) 个独立分支工作树）"
        let detailText: String
        if prunableRepos.isEmpty {
            detailText = linkedAgentWorktrees > 0
                ? "没有失效管理记录；仍存在的独立工作树受活跃与未提交状态保护，不会被自动删除。"
                : "没有达到 prune 条件的失效管理记录。"
        } else {
            detailText = "已在 \(prunableRepos.count) 个仓库中生成失效 worktree 记录的删除预演。"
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
            return NativeDeveloperStorageEntry(
                tool: .uv,
                state: .ready,
                executablePath: executable.path,
                scopePath: cachePath.isEmpty ? nil : cachePath,
                summary: formattedSizeText.isEmpty ? "uv 缓存目录已读取" : "uv 报告缓存占用 \(formattedSizeText)",
                detail: cacheExists
                    ? "uv cache prune 只移除不再被任何虚拟环境引用的悬空构建与归档对象，不传 --force。"
                    : "默认缓存目录当前为空或尚未创建。",
                preview: Self.boundedText([cachePath, formattedSizeText].filter { !$0.isEmpty }.joined(separator: " · ")),
                supportsNativeCleanup: cacheExists,
                cleanupRisk: "只调用 uv cache prune（绝不传 --force 跳过占用锁，也不调用整目录清空的 uv cache clean）；后续离线创建新环境时可能需要重新下载 wheel。"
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
            let allocatedBytes = exists
                ? FileTree.metrics(of: URL(fileURLWithPath: storePath, isDirectory: true), maximumEntries: 60_000, stayOnFileSystem: true).allocatedBytes
                : 0
            let summaryText = exists
                ? "pnpm 共享仓库当前分配 \(CleanNestFormatting.bytes(allocatedBytes))"
                : "pnpm 共享仓库目录尚未生成"
            return NativeDeveloperStorageEntry(
                tool: .pnpm,
                state: .ready,
                executablePath: executable.path,
                scopePath: storePath,
                summary: summaryText,
                detail: "与现有项目 node_modules 硬链接共享的包会被保留；prune 只移除没有任何项目引用的孤儿包。",
                preview: Self.boundedText(storePath),
                supportsNativeCleanup: exists && allocatedBytes > 0,
                cleanupRisk: "只调用 pnpm store prune（不传 --force）；因内容寻址与硬链接共享，显示占用不等于全部可释放物理块，实际释放以完成后 APFS 实测为准。"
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
                ? "（数据目录约 \(CleanNestFormatting.bytes(parsed.estimatedDataBytes))）"
                : ""
            if !parsed.canSafelyDeleteUnavailable {
                return NativeDeveloperStorageEntry(
                    tool: .xcodeSimulator,
                    state: .unavailable,
                    executablePath: executable.path,
                    summary: "发现 \(parsed.deviceCount) 台不可用模拟器，但仍有设备未处于 Shutdown 状态",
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
                summary: "发现 \(parsed.deviceCount) 台已关机的不可用模拟器\(sizeNote)",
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
                    let vmNote = vmBytes > 0 ? "（虚拟磁盘约 \(CleanNestFormatting.bytes(vmBytes))）" : ""
                    return NativeDeveloperStorageEntry(
                        tool: .docker,
                        state: .unavailable,
                        executablePath: executable.path,
                        scopePath: vmBytes > 0 ? vmRoot.path : nil,
                        summary: "Docker Desktop 当前未启动\(vmNote)",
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
            summary: "本机没有发现 \(tool.displayName) CLI",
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
            detail: detail.isEmpty ? "原生命令退出状态 \(result.exitCode)。" : Self.boundedText(detail),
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

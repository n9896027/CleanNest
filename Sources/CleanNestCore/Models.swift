import Foundation

public struct CommandResult: Equatable, Sendable {
    public let executable: URL
    public let arguments: [String]
    public let exitCode: Int32
    public let standardOutput: String
    public let standardError: String
    public let duration: TimeInterval

    public init(
        executable: URL,
        arguments: [String],
        exitCode: Int32,
        standardOutput: String,
        standardError: String,
        duration: TimeInterval
    ) {
        self.executable = executable
        self.arguments = arguments
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.duration = duration
    }
}

public enum CleanupKind: String, CaseIterable, Codable, Hashable, Sendable {
    case developer = "开发缓存"
    case xcodeArchive = "Xcode 归档"
    case packageManager = "包管理器缓存"
    case projectArtifact = "项目构建产物"
    case logs = "旧日志"
    case installer = "安装包"
    case archive = "下载压缩包"
    case screenshot = "截图"
    case image = "图片文件"
    case video = "视频文件"
    case audio = "音频文件"
    case duplicate = "重复文件"
    case appCache = "应用缓存"
    case leftover = "应用残留"

    public var symbolName: String {
        switch self {
        case .developer: return "hammer"
        case .xcodeArchive: return "archivebox.fill"
        case .packageManager: return "shippingbox"
        case .projectArtifact: return "folder.badge.gearshape"
        case .logs: return "doc.text"
        case .installer: return "externaldrive.badge.xmark"
        case .archive: return "archivebox"
        case .screenshot: return "camera.viewfinder"
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "waveform"
        case .duplicate: return "square.on.square"
        case .appCache: return "square.stack.3d.up"
        case .leftover: return "app.badge"
        }
    }

    public var isPersonalFile: Bool {
        switch self {
        case .installer, .archive, .screenshot, .image, .video, .audio, .duplicate:
            return true
        case .developer, .xcodeArchive, .packageManager, .projectArtifact, .logs, .appCache, .leftover:
            return false
        }
    }

    public var isWorkspaceProjectArtifact: Bool {
        self == .projectArtifact
    }
}

public struct XcodeArchiveEvidence: Codable, Hashable, Sendable {
    public static let defaultDSYMWarning = "移除此归档会一并移走其中的 dSYM 调试符号与打包产物，可能导致无法符号化该版本的线上崩溃日志或重新导出发版。默认不勾选，请先在 Xcode Organizer 确认后再手动处理。"

    public let appName: String
    public let bundleIdentifier: String?
    public let shortVersion: String?
    public let buildVersion: String?
    public let schemeName: String?
    public let creationDate: Date?
    public let containsDSYMs: Bool
    public let dsymWarning: String

    public var formattedVersion: String? {
        switch (shortVersion?.trimmingCharacters(in: .whitespacesAndNewlines), buildVersion?.trimmingCharacters(in: .whitespacesAndNewlines)) {
        case let (short?, build?) where !short.isEmpty && !build.isEmpty && short != build:
            return "\(short) (\(build))"
        case let (short?, _) where !short.isEmpty:
            return short
        case let (_, build?) where !build.isEmpty:
            return build
        default:
            return nil
        }
    }

    public init(
        appName: String,
        bundleIdentifier: String?,
        shortVersion: String?,
        buildVersion: String?,
        schemeName: String?,
        creationDate: Date?,
        containsDSYMs: Bool,
        dsymWarning: String = XcodeArchiveEvidence.defaultDSYMWarning
    ) {
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.schemeName = schemeName
        self.creationDate = creationDate
        self.containsDSYMs = containsDSYMs
        self.dsymWarning = dsymWarning
    }
}

public enum ProjectArtifactEcosystem: String, CaseIterable, Codable, Hashable, Sendable {
    case node = "Node.js"
    case rust = "Rust"
    case swift = "Swift"
    case python = "Python"
    case gradle = "Gradle"

    public var rebuildHint: String {
        switch self {
        case .node: return "npm / pnpm / yarn install 或重新构建"
        case .rust: return "cargo build"
        case .swift: return "swift build"
        case .python: return "重建虚拟环境或重新运行 Python"
        case .gradle: return "./gradlew build"
        }
    }
}

public enum ProjectGitWorktreeStatus: String, Codable, Hashable, Sendable {
    case notGitRepository
    case clean
    case dirty
    case unavailable
}

public enum ProjectArtifactActivityTier: String, Codable, Hashable, Sendable {
    case hot
    case dormant
    case unknown
}

public enum ProjectArtifactTierReason: String, Codable, Hashable, Sendable {
    case recentCommit
    case recentSourceChange
    case gitDirty
    case commitOlderThanThreshold
    case sourceOlderThanThreshold
    case gitClean
    case notGitRepository
    case gitUnavailable
    case noCommits
}

public struct ProjectArtifactHotNotice: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let projectName: String
    public let artifactDirectoryName: String
    public let allocatedBytes: Int64
    public let reasons: [ProjectArtifactTierReason]
    public let lastCommitAt: Date?

    public init(
        id: String,
        projectName: String,
        artifactDirectoryName: String,
        allocatedBytes: Int64,
        reasons: [ProjectArtifactTierReason],
        lastCommitAt: Date? = nil
    ) {
        self.id = id
        self.projectName = projectName
        self.artifactDirectoryName = artifactDirectoryName
        self.allocatedBytes = max(0, allocatedBytes)
        self.reasons = reasons
        self.lastCommitAt = lastCommitAt
    }
}

public struct ProjectArtifactEvidence: Codable, Hashable, Sendable {
    public let workspaceRoot: URL
    public let projectRoot: URL
    public let projectName: String
    public let ecosystem: ProjectArtifactEcosystem
    public let manifestFilename: String
    public let artifactDirectoryName: String
    public let newestSourceModifiedAt: Date?
    public let inactiveDays: Int?
    public let gitStatus: ProjectGitWorktreeStatus
    public let isGitWorktree: Bool
    public let lastCommitAt: Date?
    public let activityTier: ProjectArtifactActivityTier?
    public let tierReasons: [ProjectArtifactTierReason]?

    public init(
        workspaceRoot: URL,
        projectRoot: URL,
        projectName: String,
        ecosystem: ProjectArtifactEcosystem,
        manifestFilename: String,
        artifactDirectoryName: String,
        newestSourceModifiedAt: Date?,
        inactiveDays: Int?,
        gitStatus: ProjectGitWorktreeStatus,
        isGitWorktree: Bool,
        lastCommitAt: Date? = nil,
        activityTier: ProjectArtifactActivityTier? = nil,
        tierReasons: [ProjectArtifactTierReason]? = nil
    ) {
        self.workspaceRoot = workspaceRoot.standardizedFileURL
        self.projectRoot = projectRoot.standardizedFileURL
        self.projectName = projectName
        self.ecosystem = ecosystem
        self.manifestFilename = manifestFilename
        self.artifactDirectoryName = artifactDirectoryName
        self.newestSourceModifiedAt = newestSourceModifiedAt
        self.inactiveDays = inactiveDays
        self.gitStatus = gitStatus
        self.isGitWorktree = isGitWorktree
        self.lastCommitAt = lastCommitAt
        self.activityTier = activityTier
        self.tierReasons = tierReasons
    }
}

public struct CleanupFileIdentity: Codable, Hashable, Sendable {
    public let deviceID: UInt64
    public let fileID: UInt64
    public let logicalBytes: Int64
    public let modifiedAt: Date?

    public init(deviceID: UInt64, fileID: UInt64, logicalBytes: Int64, modifiedAt: Date?) {
        self.deviceID = deviceID
        self.fileID = fileID
        self.logicalBytes = logicalBytes
        self.modifiedAt = modifiedAt
    }
}

public struct DuplicateFileEvidence: Codable, Hashable, Sendable {
    public let groupID: String
    public let contentSHA256: String
    public let retainedURL: URL
    public let retainedIdentity: CleanupFileIdentity
    public let groupFileCount: Int

    public init(
        groupID: String,
        contentSHA256: String,
        retainedURL: URL,
        retainedIdentity: CleanupFileIdentity,
        groupFileCount: Int
    ) {
        self.groupID = groupID
        self.contentSHA256 = contentSHA256
        self.retainedURL = retainedURL.standardizedFileURL
        self.retainedIdentity = retainedIdentity
        self.groupFileCount = groupFileCount
    }
}

public struct CleanupCandidate: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let kind: CleanupKind
    public let allocatedBytes: Int64
    public let modifiedAt: Date?
    public let isRecommended: Bool
    public let detail: String
    public let fileIdentity: CleanupFileIdentity?
    public let duplicateEvidence: DuplicateFileEvidence?
    public let projectArtifactEvidence: ProjectArtifactEvidence?
    public let xcodeArchiveEvidence: XcodeArchiveEvidence?

    public init(
        id: String? = nil,
        name: String,
        url: URL,
        kind: CleanupKind,
        allocatedBytes: Int64,
        modifiedAt: Date?,
        isRecommended: Bool,
        detail: String,
        fileIdentity: CleanupFileIdentity? = nil,
        duplicateEvidence: DuplicateFileEvidence? = nil,
        projectArtifactEvidence: ProjectArtifactEvidence? = nil,
        xcodeArchiveEvidence: XcodeArchiveEvidence? = nil
    ) {
        self.id = id ?? url.standardizedFileURL.path
        self.name = name
        self.url = url
        self.kind = kind
        self.allocatedBytes = allocatedBytes
        self.modifiedAt = modifiedAt
        self.isRecommended = isRecommended
        self.detail = detail
        self.fileIdentity = fileIdentity
        self.duplicateEvidence = duplicateEvidence
        self.projectArtifactEvidence = projectArtifactEvidence
        self.xcodeArchiveEvidence = xcodeArchiveEvidence
    }
}

public struct InstalledApplication: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let version: String?
    public let buildVersion: String?
    public let url: URL
    public let allocatedBytes: Int64
    public let modifiedAt: Date?
    public let lastUsedAt: Date?
    public let fileIdentity: ApplicationFileIdentity?

    public init(
        name: String,
        bundleIdentifier: String?,
        version: String?,
        buildVersion: String? = nil,
        url: URL,
        allocatedBytes: Int64,
        modifiedAt: Date?,
        lastUsedAt: Date? = nil,
        fileIdentity: ApplicationFileIdentity? = nil
    ) {
        self.id = url.standardizedFileURL.path
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.buildVersion = buildVersion
        self.url = url
        self.allocatedBytes = allocatedBytes
        self.modifiedAt = modifiedAt
        self.lastUsedAt = lastUsedAt
        self.fileIdentity = fileIdentity
    }
}

public struct DiskEntry: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let bytes: Int64
    public let isDirectory: Bool
    public let modifiedAt: Date?
    public let traversal: FileTreeTraversalEvidence?

    public init(
        name: String,
        url: URL,
        bytes: Int64,
        isDirectory: Bool,
        modifiedAt: Date? = nil,
        traversal: FileTreeTraversalEvidence? = nil
    ) {
        self.id = url.standardizedFileURL.path
        self.name = name
        self.url = url
        self.bytes = bytes
        self.isDirectory = isDirectory
        self.modifiedAt = modifiedAt
        self.traversal = traversal
    }
}

public struct DiskReport: Codable, Equatable, Sendable {
    public let root: URL
    public let entries: [DiskEntry]
    public let largeFiles: [DiskEntry]
    public let totalBytes: Int64
    public let totalFiles: Int

    public init(root: URL, entries: [DiskEntry], largeFiles: [DiskEntry], totalBytes: Int64, totalFiles: Int) {
        self.root = root
        self.entries = entries
        self.largeFiles = largeFiles
        self.totalBytes = totalBytes
        self.totalFiles = totalFiles
    }
}

public struct SystemSnapshot: Equatable, Sendable {
    public let host: String
    public let healthScore: Int?
    public let cpuUsage: Double?
    public let logicalCPUCount: Int?
    public let memoryUsedBytes: Int64?
    public let memoryTotalBytes: Int64?
    public let memoryUsedPercent: Double?
    public let memoryAvailableBytes: Int64?
    public let memoryCachedBytes: Int64?
    public let memoryCompressedBytes: Int64?
    public let memorySwapUsedBytes: Int64?
    public let memorySwapTotalBytes: Int64?
    public let memoryPressureLevel: MemoryPressureLevel
    public let processCount: Int?
    public let diskUsedPercent: Double?
    public let diskFreeBytes: Int64?
    public let batteryLevel: Double?
    public let batteryStatus: String?
    public let temperatureCelsius: Double?
    public let temperatureSource: String?
    public let uptime: String?
    public let sampledAt: Date

    public init(
        host: String,
        healthScore: Int?,
        cpuUsage: Double?,
        logicalCPUCount: Int?,
        memoryUsedBytes: Int64?,
        memoryTotalBytes: Int64?,
        memoryUsedPercent: Double?,
        memoryAvailableBytes: Int64?,
        memoryCachedBytes: Int64?,
        memoryCompressedBytes: Int64?,
        memorySwapUsedBytes: Int64?,
        memorySwapTotalBytes: Int64?,
        memoryPressureLevel: MemoryPressureLevel,
        processCount: Int?,
        diskUsedPercent: Double?,
        diskFreeBytes: Int64?,
        batteryLevel: Double?,
        batteryStatus: String?,
        temperatureCelsius: Double?,
        temperatureSource: String?,
        uptime: String?,
        sampledAt: Date = Date()
    ) {
        self.host = host
        self.healthScore = healthScore
        self.cpuUsage = cpuUsage
        self.logicalCPUCount = logicalCPUCount
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.memoryUsedPercent = memoryUsedPercent
        self.memoryAvailableBytes = memoryAvailableBytes
        self.memoryCachedBytes = memoryCachedBytes
        self.memoryCompressedBytes = memoryCompressedBytes
        self.memorySwapUsedBytes = memorySwapUsedBytes
        self.memorySwapTotalBytes = memorySwapTotalBytes
        self.memoryPressureLevel = memoryPressureLevel
        self.processCount = processCount
        self.diskUsedPercent = diskUsedPercent
        self.diskFreeBytes = diskFreeBytes
        self.batteryLevel = batteryLevel
        self.batteryStatus = batteryStatus
        self.temperatureCelsius = temperatureCelsius
        self.temperatureSource = temperatureSource
        self.uptime = uptime
        self.sampledAt = sampledAt
    }
}

public struct MemoryAnalysis: Equatable, Sendable {
    public let level: MemoryPressureLevel
    public let title: String
    public let detail: String
    public let notes: [String]

    public init(level: MemoryPressureLevel, title: String, detail: String, notes: [String]) {
        self.level = level
        self.title = title
        self.detail = detail
        self.notes = notes
    }
}

public enum MemoryAnalyzer {
    public static func analyze(
        snapshot: SystemSnapshot,
        processes: [MemoryProcessSnapshot]
    ) -> MemoryAnalysis {
        let title: String
        let detail: String
        switch snapshot.memoryPressureLevel {
        case .normal:
            title = "当前内存供应正常"
            detail = "macOS 仍有足够内存可供应用使用，无需为了降低“已用”百分比而关闭 App。"
        case .warning:
            title = "内存压力值得留意"
            detail = "系统正在更积极地压缩或换出内存。若同时感觉卡顿，可先保存工作，再退出暂时不用的应用。"
        case .critical:
            title = "当前内存供应紧张"
            detail = "系统可能出现明显卡顿。请先保存工作，再从下方确认并退出不需要的高占用进程。"
        case .unknown:
            title = "本次压力状态数据不足"
            detail = "已读取容量和进程占用，但没有取得可靠的内存压力等级，因此不会仅凭百分比判断异常。"
        }

        var notes = [
            "内存占用高不等于内存不足。macOS 会主动利用空闲内存做缓存，并在其他 App 需要时回收。",
            "下方进程数值是单次采样的内存足迹近似值；共享内存、压缩内存和统一内存的计算方式不同，进程相加不会等于系统已用内存。"
        ]
        if let compressed = snapshot.memoryCompressedBytes, compressed > 0 {
            notes.append(
                CoreText.format("压缩内存约 %@：这是系统压缩暂时不用的数据，不是可以删除的文件缓存。", "\(CleanNestFormatting.bytes(compressed))")
            )
        }
        if let swapUsed = snapshot.memorySwapUsedBytes, swapUsed > 0 {
            notes.append(
                CoreText.format("交换空间已使用 %@；单次看到已有占用不代表此刻仍在频繁交换，应结合压力状态和持续卡顿判断。", "\(CleanNestFormatting.bytes(swapUsed))")
            )
        }
        if let top = processes.first {
            let displayName = top.applicationName ?? top.name
            notes.append(
                CoreText.format("本次单个内存足迹最高的是 %@，约 %@；可刷新后观察是否持续增长。", "\(displayName)", "\(CleanNestFormatting.bytes(top.physicalFootprintBytes))")
            )
        }

        return MemoryAnalysis(
            level: snapshot.memoryPressureLevel,
            title: title,
            detail: detail,
            notes: notes
        )
    }
}

public enum TrashFailureKind: String, Equatable, Sendable {
    case validation
    case targetChanged
    case activeFile
    case activityProbeUnavailable
    case authorizationCancelled
    case authorizationDenied
    case automationDenied
    case permissionDenied
    case operationFailed
    case missingResult
}

public struct TrashOutcome: Identifiable, Sendable {
    public let id = UUID()
    public let source: URL
    public let trashedURL: URL?
    public let errorDescription: String?
    public let failureKind: TrashFailureKind?
    public let technicalDescription: String?

    public var succeeded: Bool { errorDescription == nil }

    public init(
        source: URL,
        trashedURL: URL?,
        errorDescription: String?,
        failureKind: TrashFailureKind? = nil,
        technicalDescription: String? = nil
    ) {
        self.source = source
        self.trashedURL = trashedURL
        self.errorDescription = errorDescription
        self.failureKind = failureKind
        self.technicalDescription = technicalDescription
    }
}

public enum MaintenanceAction: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case quickLook = "quicklook_cache"
    case finder = "finder_restart"
    case dock = "dock_restart"
    case menuBar = "menubar_restart"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .quickLook: return "重建快速预览缓存"
        case .finder: return "重新启动 Finder"
        case .dock: return "重新启动 Dock"
        case .menuBar: return "重新启动菜单栏服务"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let resolved = Self.fromPersistedIdentifier(raw) {
            self = resolved
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Unknown MaintenanceAction identifier: \(raw)"
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// Maps both current stable English IDs and legacy v0.14.x Chinese rawValue
    /// strings so persisted maintenance history migrates transparently.
    public static func fromPersistedIdentifier(_ raw: String) -> MaintenanceAction? {
        if let direct = MaintenanceAction(rawValue: raw) {
            return direct
        }
        switch raw {
        case "重建快速预览缓存", "quickLook": return .quickLook
        case "重新启动 Finder", "finder": return .finder
        case "重新启动 Dock", "dock": return .dock
        case "重新启动菜单栏服务", "menuBar": return .menuBar
        default: return nil
        }
    }

    public var symbolName: String {
        switch self {
        case .quickLook: return "eye"
        case .finder: return "face.smiling"
        case .dock: return "dock.rectangle"
        case .menuBar: return "menubar.rectangle"
        }
    }

    public var symptom: String {
        switch self {
        case .quickLook:
            return "文件缩略图空白，或按空格后仍显示旧预览。"
        case .finder:
            return "桌面或文件窗口没有刷新，或 Finder 长时间无响应。"
        case .dock:
            return "Dock 或启动台卡住、图标不更新，或自动隐藏失效。"
        case .menuBar:
            return "菜单栏图标、控制中心或时钟没有刷新。"
        }
    }

    public var effect: String {
        switch self {
        case .quickLook:
            return "重置 Quick Look 缓存；第一次重新预览时可能稍慢。"
        case .finder:
            return "Finder 和桌面会短暂消失，macOS 随后自动重启 Finder。"
        case .dock:
            return "Dock 与启动台会短暂消失，macOS 随后自动重启 Dock。"
        case .menuBar:
            return "菜单栏和控制中心会短暂消失，macOS 随后自动重启它们。"
        }
    }

    public var safetyNote: String {
        switch self {
        case .quickLook:
            return "不删除原文件，不关闭正在编辑的文稿。"
        case .finder:
            return "不删除文件；正在进行的拷贝、移动或清空废纸篓可能中断。"
        case .dock:
            return "不会退出正在运行的 App，也不改变 Dock 布局。"
        case .menuBar:
            return "不会注销用户或退出 App；菜单栏工具会短暂重新连接。"
        }
    }

    public var recovery: String {
        switch self {
        case .quickLook:
            return "重新选中文件并按空格；仍异常时可安全重试。"
        case .finder:
            return "若 Finder 没有自动返回，可通过 Spotlight 重新打开 Finder。"
        case .dock:
            return "若 Dock 没有在数秒内返回，注销后重新登录可恢复。"
        case .menuBar:
            return "若菜单栏没有在数秒内返回，注销后重新登录可恢复。"
        }
    }

    public var interruptionSummary: String {
        switch self {
        case .quickLook: return "不中断界面"
        case .finder, .dock, .menuBar: return "界面会短暂重载"
        }
    }

    public var explanation: String {
        switch self {
        case .quickLook: return "快速预览缓存已重置，原文件没有改变。"
        case .finder: return "Finder 已重新启动并恢复运行。"
        case .dock: return "Dock 已重新启动并恢复运行。"
        case .menuBar: return "菜单栏服务已重新启动并恢复运行。"
        }
    }

    public var executable: URL {
        switch self {
        case .quickLook: return URL(fileURLWithPath: "/usr/bin/qlmanage")
        case .finder, .dock, .menuBar: return URL(fileURLWithPath: "/usr/bin/killall")
        }
    }

    public var arguments: [String] {
        switch self {
        case .quickLook: return ["-r", "cache"]
        case .finder: return ["Finder"]
        case .dock: return ["Dock"]
        case .menuBar: return ["SystemUIServer", "ControlCenter"]
        }
    }

    public var verificationProcessName: String? {
        switch self {
        case .quickLook: return nil
        case .finder: return "Finder"
        case .dock: return "Dock"
        case .menuBar: return "SystemUIServer / ControlCenter"
        }
    }

    /// Exact target process names monitored and controlled for this action.
    /// On macOS 11+, `.menuBar` includes both `SystemUIServer` and `ControlCenter`.
    public func targetProcessNames(
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> [String] {
        switch self {
        case .quickLook:
            return []
        case .finder:
            return ["Finder"]
        case .dock:
            return ["Dock"]
        case .menuBar:
            return osMajorVersion >= 11 ? ["SystemUIServer", "ControlCenter"] : ["SystemUIServer"]
        }
    }

    /// QuickLook helper processes sampled via Darwin `proc_pid_rusage` during preflight.
    public static let quickLookHelperProcessNames: Set<String> = [
        "QuickLookUIService",
        "quicklookd",
        "QuickLookSatellite",
        "com.apple.quicklook.ThumbnailsAgent"
    ]

    public var memoryAnomalyThresholdBytes: Int64 {
        switch self {
        case .quickLook: return 512 * 1_024 * 1_024
        case .finder: return 1_536 * 1_024 * 1_024
        case .dock, .menuBar: return 1_024 * 1_024 * 1_024
        }
    }

    public var cpuAnomalyThresholdPercent: Double {
        switch self {
        case .quickLook: return 60.0
        case .finder, .dock, .menuBar: return 80.0
        }
    }
}

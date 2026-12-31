import Foundation

public enum SpaceSavingTier: String, CaseIterable, Codable, Identifiable, Sendable {
    case safeRebuildable
    case reviewableAssets
    case accountingDisclosure

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .safeRebuildable:
            return "无损安全释放"
        case .reviewableAssets:
            return "大体积历史残留与按需瘦身"
        case .accountingDisclosure:
            return "系统自动回收与空间说明"
        }
    }

    public var subtitle: String {
        switch self {
        case .safeRebuildable:
            return "只清可自动重建的缓存、旧日志与过期安装包，保留全部账号、聊天记录与项目代码。"
        case .reviewableAssets:
            return "帮你回忆以前 AI 或开发工具留下的大件用途，不再需要即可直接清理或移入废纸篓。"
        case .accountingDisclosure:
            return "说明 macOS 自动可回收快照与整盘目录分布，无需手动冒险删除。"
        }
    }
}

public enum SpaceSavingDestination: String, Codable, Equatable, Hashable, Sendable {
    case cleanupRecommended
    case cleanupAllReview
    case containersAndSimulators
    case developerNativeTools
    case agentWorkspace
    case localModels
    case largeApplications
    case diskAnalyzerHome
    case diskAnalyzerVolume
    case systemDataSheet
}

public struct SpaceSavingRecommendation: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let tier: SpaceSavingTier
    public let badge: String
    public let title: String
    public let contextLabel: String?
    public let summary: String
    public let estimatedBytes: Int64
    public let itemCount: Int
    public let actionTitle: String
    public let destination: SpaceSavingDestination

    public init(
        id: String,
        tier: SpaceSavingTier,
        badge: String,
        title: String,
        contextLabel: String? = nil,
        summary: String,
        estimatedBytes: Int64,
        itemCount: Int = 0,
        actionTitle: String,
        destination: SpaceSavingDestination
    ) {
        self.id = id
        self.tier = tier
        self.badge = badge
        self.title = title
        self.contextLabel = contextLabel
        self.summary = summary
        self.estimatedBytes = max(0, estimatedBytes)
        self.itemCount = max(0, itemCount)
        self.actionTitle = actionTitle
        self.destination = destination
    }
}

public struct SpaceSavingSafeCleanupPlan: Codable, Equatable, Sendable {
    public let recommendedCleanupCount: Int
    public let recommendedCleanupBytes: Int64
    public let agentSafeCacheBytes: Int64
    public let agentSafeCacheProviderNames: [String]
    public let dockerSafeBytes: Int64
    public let simulatorSafeBytes: Int64
    public let simulatorTrashableCacheBytes: Int64
    public let orphanModelBlobCount: Int
    public let orphanModelBlobBytes: Int64
    public let codeSignCloneCount: Int
    public let codeSignCloneBytes: Int64
    public let codeSignCloneAppNames: [String]
    public let projectBuildCacheCount: Int
    public let projectBuildCacheBytes: Int64
    public let projectBuildCacheProjectNames: [String]
    public let readyNativeTools: [NativeDeveloperStorageTool]

    public init(
        recommendedCleanupCount: Int = 0,
        recommendedCleanupBytes: Int64 = 0,
        agentSafeCacheBytes: Int64 = 0,
        agentSafeCacheProviderNames: [String] = [],
        dockerSafeBytes: Int64 = 0,
        simulatorSafeBytes: Int64 = 0,
        simulatorTrashableCacheBytes: Int64? = nil,
        orphanModelBlobCount: Int = 0,
        orphanModelBlobBytes: Int64 = 0,
        codeSignCloneCount: Int = 0,
        codeSignCloneBytes: Int64 = 0,
        codeSignCloneAppNames: [String] = [],
        projectBuildCacheCount: Int = 0,
        projectBuildCacheBytes: Int64 = 0,
        projectBuildCacheProjectNames: [String] = [],
        readyNativeTools: [NativeDeveloperStorageTool] = []
    ) {
        self.recommendedCleanupCount = max(0, recommendedCleanupCount)
        self.recommendedCleanupBytes = max(0, recommendedCleanupBytes)
        self.agentSafeCacheBytes = max(0, agentSafeCacheBytes)
        self.agentSafeCacheProviderNames = agentSafeCacheProviderNames
        self.dockerSafeBytes = max(0, dockerSafeBytes)
        self.simulatorSafeBytes = max(0, simulatorSafeBytes)
        self.simulatorTrashableCacheBytes = max(0, simulatorTrashableCacheBytes ?? simulatorSafeBytes)
        self.orphanModelBlobCount = max(0, orphanModelBlobCount)
        self.orphanModelBlobBytes = max(0, orphanModelBlobBytes)
        self.codeSignCloneCount = max(0, codeSignCloneCount)
        self.codeSignCloneBytes = max(0, codeSignCloneBytes)
        self.codeSignCloneAppNames = codeSignCloneAppNames
        self.projectBuildCacheCount = max(0, projectBuildCacheCount)
        self.projectBuildCacheBytes = max(0, projectBuildCacheBytes)
        self.projectBuildCacheProjectNames = projectBuildCacheProjectNames
        self.readyNativeTools = readyNativeTools
    }

    public var totalSafeBytes: Int64 {
        recommendedCleanupBytes
            + agentSafeCacheBytes
            + dockerSafeBytes
            + simulatorSafeBytes
            + orphanModelBlobBytes
            + codeSignCloneBytes
            + projectBuildCacheBytes
    }

    public var reversibleTrashSafeBytes: Int64 {
        recommendedCleanupBytes
            + agentSafeCacheBytes
            + simulatorTrashableCacheBytes
            + orphanModelBlobBytes
            + codeSignCloneBytes
            + projectBuildCacheBytes
    }

    public var irreversibleDeveloperToolBytes: Int64 {
        dockerSafeBytes + max(0, simulatorSafeBytes - simulatorTrashableCacheBytes)
    }

    public var hasReversibleTrashWork: Bool {
        reversibleTrashSafeBytes > 0
    }

    public var hasIrreversibleDeveloperToolWork: Bool {
        irreversibleDeveloperToolBytes > 0 || !readyNativeTools.isEmpty
    }

    public var hasExecutableWork: Bool {
        totalSafeBytes > 0 || !readyNativeTools.isEmpty
    }
}

public struct SpaceSavingSafeTrapHighlight: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: Codable, Equatable, Hashable, Sendable {
        case codeSignClones(CodeSignCloneTrapGroup)
        case projectBuildCache(ProjectBuildCacheTrapItem)
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String
    public let allocatedBytes: Int64
    public let revealPath: String

    public init(
        id: String,
        kind: Kind,
        title: String,
        subtitle: String,
        allocatedBytes: Int64,
        revealPath: String
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.allocatedBytes = max(0, allocatedBytes)
        self.revealPath = revealPath
    }
}

public struct AgentSafeCacheProviderSummary: Identifiable, Codable, Equatable, Sendable {
    public let provider: AgentWorkspaceProvider
    public let displayName: String
    public let totalAllocatedBytes: Int64
    public let safeCacheBytes: Int64
    public let hasActiveFiles: Bool

    public var id: String { provider.rawValue }

    public init(
        provider: AgentWorkspaceProvider,
        displayName: String,
        totalAllocatedBytes: Int64,
        safeCacheBytes: Int64,
        hasActiveFiles: Bool
    ) {
        self.provider = provider
        self.displayName = displayName
        self.totalAllocatedBytes = max(0, totalAllocatedBytes)
        self.safeCacheBytes = max(0, safeCacheBytes)
        self.hasActiveFiles = hasActiveFiles
    }
}

public struct AgentOptionalTrashItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let provider: AgentWorkspaceProvider
    public let kind: AgentArtifactKind
    public let title: String
    public let whatIsIt: String
    public let deletionImpact: String
    public let allocatedBytes: Int64
    public let sourcePaths: [String]
    public let idleDays: Int?
    public let isLockedByActivity: Bool

    public init(
        id: String,
        provider: AgentWorkspaceProvider,
        kind: AgentArtifactKind,
        title: String,
        whatIsIt: String,
        deletionImpact: String,
        allocatedBytes: Int64,
        sourcePaths: [String],
        idleDays: Int?,
        isLockedByActivity: Bool
    ) {
        self.id = id
        self.provider = provider
        self.kind = kind
        self.title = title
        self.whatIsIt = whatIsIt
        self.deletionImpact = deletionImpact
        self.allocatedBytes = max(0, allocatedBytes)
        self.sourcePaths = sourcePaths
        self.idleDays = idleDays
        self.isLockedByActivity = isLockedByActivity
    }
}

public struct SpaceSavingAgentSlimmingOverview: Codable, Equatable, Sendable {
    public let detectedAgentCount: Int
    public let totalAllocatedBytes: Int64
    public let preservedCoreBytes: Int64
    public let safeCacheBytes: Int64
    public let providers: [AgentSafeCacheProviderSummary]
    public let optionalItems: [AgentOptionalTrashItem]

    public init(
        detectedAgentCount: Int,
        totalAllocatedBytes: Int64,
        preservedCoreBytes: Int64,
        safeCacheBytes: Int64,
        providers: [AgentSafeCacheProviderSummary],
        optionalItems: [AgentOptionalTrashItem]
    ) {
        self.detectedAgentCount = max(0, detectedAgentCount)
        self.totalAllocatedBytes = max(0, totalAllocatedBytes)
        self.preservedCoreBytes = max(0, preservedCoreBytes)
        self.safeCacheBytes = max(0, safeCacheBytes)
        self.providers = providers
        self.optionalItems = optionalItems
    }

    public var optionalTrashableBytes: Int64 {
        optionalItems.filter { !$0.isLockedByActivity }.reduce(0) { $0 + $1.allocatedBytes }
    }
}

public enum SpaceSavingHeavyDecisionKind: Codable, Equatable, Hashable, Sendable {
    case containerVirtualDisk(engine: ContainerEngineKind, path: String, isRunning: Bool)
    case xcodeSimulatorRuntime(id: String, runtimeIdentifier: String, displayName: String, bootedDeviceNames: [String])
    case orphanedAppSupport(OrphanedAppSupportTrapItem)
    case individualLocalModel(id: String, displayName: String, path: String, source: LocalModelStorageSource)
    case dormantLocalModels(count: Int, topModelNames: [String])
    case largeApplications(count: Int, topAppNames: [String])
    case reviewDownloadsAndArchives(count: Int)
    case extraSystemData(count: Int)
}

public struct SpaceSavingHeavyDecisionItem: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let kind: SpaceSavingHeavyDecisionKind
    public let title: String
    public let allocatedBytes: Int64
    public let statusTag: String
    public let isActiveOrLocked: Bool
    public let whatIsIt: String
    public let memoryClue: String
    public let deletionImpact: String
    public let primaryActionTitle: String
    public let secondaryActionTitle: String?

    public init(
        id: String,
        kind: SpaceSavingHeavyDecisionKind,
        title: String,
        allocatedBytes: Int64,
        statusTag: String,
        isActiveOrLocked: Bool,
        whatIsIt: String,
        memoryClue: String,
        deletionImpact: String,
        primaryActionTitle: String,
        secondaryActionTitle: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.allocatedBytes = max(0, allocatedBytes)
        self.statusTag = statusTag
        self.isActiveOrLocked = isActiveOrLocked
        self.whatIsIt = whatIsIt
        self.memoryClue = memoryClue
        self.deletionImpact = deletionImpact
        self.primaryActionTitle = primaryActionTitle
        self.secondaryActionTitle = secondaryActionTitle
    }
}

public struct ProtectedHotArtifactsSummary: Codable, Equatable, Hashable, Sendable {
    public let artifactCount: Int
    public let totalAllocatedBytes: Int64
    public let notices: [ProjectArtifactHotNotice]

    public init(notices: [ProjectArtifactHotNotice]) {
        self.notices = notices
        self.artifactCount = notices.count
        self.totalAllocatedBytes = notices.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
    }
}

public struct SpaceSavingAdvisorReport: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let volumeTotalBytes: Int64
    public let volumeUsedBytes: Int64
    public let volumeAvailableBytes: Int64
    public let apfsPurgeableBytes: Int64
    public let safeImmediateBytes: Int64
    public let reviewableAssetBytes: Int64
    public let readyNativeToolCount: Int
    public let recommendations: [SpaceSavingRecommendation]
    public let safeCleanupPlan: SpaceSavingSafeCleanupPlan
    public let safeTrapHighlights: [SpaceSavingSafeTrapHighlight]
    public let agentSlimming: SpaceSavingAgentSlimmingOverview?
    public let heavyDecisions: [SpaceSavingHeavyDecisionItem]
    public let trashEvidence: TrashPendingSpaceEvidence
    public let protectedHotArtifactsSummary: ProtectedHotArtifactsSummary?
    public let storageSlimming: StorageSlimmingReport?
    /// True when `cleannest advisor --fast` skipped deep directory walks.
    public let isFastSummary: Bool

    public init(
        generatedAt: Date = Date(),
        volumeTotalBytes: Int64,
        volumeUsedBytes: Int64,
        volumeAvailableBytes: Int64,
        apfsPurgeableBytes: Int64,
        safeImmediateBytes: Int64,
        reviewableAssetBytes: Int64,
        readyNativeToolCount: Int,
        recommendations: [SpaceSavingRecommendation],
        safeCleanupPlan: SpaceSavingSafeCleanupPlan = SpaceSavingSafeCleanupPlan(),
        safeTrapHighlights: [SpaceSavingSafeTrapHighlight] = [],
        agentSlimming: SpaceSavingAgentSlimmingOverview? = nil,
        heavyDecisions: [SpaceSavingHeavyDecisionItem] = [],
        trashEvidence: TrashPendingSpaceEvidence = TrashPendingSpaceEvidence(),
        protectedHotArtifactsSummary: ProtectedHotArtifactsSummary? = nil,
        storageSlimming: StorageSlimmingReport? = nil,
        isFastSummary: Bool = false
    ) {
        self.generatedAt = generatedAt
        self.volumeTotalBytes = max(0, volumeTotalBytes)
        self.volumeUsedBytes = max(0, volumeUsedBytes)
        self.volumeAvailableBytes = max(0, volumeAvailableBytes)
        self.apfsPurgeableBytes = max(0, apfsPurgeableBytes)
        self.safeImmediateBytes = max(0, safeImmediateBytes)
        self.reviewableAssetBytes = max(0, reviewableAssetBytes)
        self.readyNativeToolCount = max(0, readyNativeToolCount)
        self.recommendations = recommendations
        self.safeCleanupPlan = safeCleanupPlan
        self.safeTrapHighlights = safeTrapHighlights
        self.agentSlimming = agentSlimming
        self.heavyDecisions = heavyDecisions
        self.trashEvidence = trashEvidence
        self.protectedHotArtifactsSummary = protectedHotArtifactsSummary
        self.storageSlimming = storageSlimming
        self.isFastSummary = isFastSummary
    }

    public var totalActionableBytes: Int64 {
        safeImmediateBytes + reviewableAssetBytes
    }

    public var usedFraction: Double {
        guard volumeTotalBytes > 0 else { return 0 }
        return min(1, max(0, Double(volumeUsedBytes) / Double(volumeTotalBytes)))
    }

    public var projectedAvailableBytesAfterSafeCleanup: Int64 {
        guard volumeTotalBytes > 0 else { return volumeAvailableBytes + safeImmediateBytes }
        return min(volumeTotalBytes, volumeAvailableBytes + safeImmediateBytes)
    }

    public func recommendations(for tier: SpaceSavingTier) -> [SpaceSavingRecommendation] {
        recommendations.filter { $0.tier == tier }
    }
}

public enum SpaceSavingAdvisor {
    private static let coveredSystemDataLocationIDs: Set<String> = [
        "docker", "orbstack", "colima", "lima",
        "ollama", "huggingface", "lmstudio",
        "simulators", "claude-vm",
        "xcode-build", "xcode-archives",
        "user-logs", "npm", "pip", "uv", "pnpm-mac", "pnpm-local"
    ]

    public static let safeAgentCacheKinds: Set<AgentArtifactKind> = [
        .caches, .temporaryFiles, .logs, .installerLeftovers
    ]

    /// Title follows the cache kinds that were actually found, instead of a fixed `.turbo / .next` label.
    public static func projectBuildCacheRecommendationTitle(kinds: [ProjectBuildCacheKind]) -> String {
        var ordered: [ProjectBuildCacheKind] = []
        for kind in kinds where !ordered.contains(kind) {
            ordered.append(kind)
        }
        if ordered.isEmpty {
            return "清理项目文件夹里膨胀的纯编译缓存"
        }
        if ordered.count == 1, ordered[0] == .playwrightArtifacts {
            return "清理项目文件夹里膨胀的 Playwright 测试与构建快照缓存"
        }
        let labels = ordered.map(\.shortLabel).joined(separator: " / ")
        return CoreText.format("清理项目文件夹里膨胀的 %@ 纯编译缓存", "\(labels)")
    }

    public static func evaluate(
        volume: DiskVolumeSnapshot?,
        cleanupCandidates: [CleanupCandidate],
        containerSnapshot: ContainerSimulatorSnapshot?,
        nativeTools: NativeDeveloperStorageSnapshot?,
        agentSnapshot: AgentWorkspaceSnapshot?,
        modelLedger: LocalModelStorageLedgerSnapshot?,
        applications: [InstalledApplication],
        systemData: SystemDataReport?,
        diskReport: DiskReport?,
        hiddenTraps: HiddenSpaceTrapSnapshot? = nil,
        protectedHotArtifacts: [ProjectArtifactHotNotice] = [],
        activeLocalModelRuntimeSnapshot: LocalModelRuntimeSnapshot? = nil,
        activeLocalModels: [ActiveLocalModelDescriptor] = [],
        homeDirectory: URL? = nil,
        now: Date = Date(),
        storageSlimming: StorageSlimmingReport? = nil,
        isFastSummary: Bool = false
    ) -> SpaceSavingAdvisorReport {
        var recommendations: [SpaceSavingRecommendation] = []
        var safeTrapHighlights: [SpaceSavingSafeTrapHighlight] = []
        var heavyDecisions: [SpaceSavingHeavyDecisionItem] = []
        var safeImmediateBytes: Int64 = 0
        var reviewableAssetBytes: Int64 = 0

        let shortDateFormatter = DateFormatter()
        shortDateFormatter.locale = Locale(identifier: "en_US_POSIX")
        shortDateFormatter.dateFormat = "yyyy-MM-dd"

        let protectedToolchainPaths: [String] = (storageSlimming?.revisions ?? [])
            .filter { $0.disposition == .active || $0.disposition == .keepLatest }
            .map { $0.directory.standardizedFileURL.path }

        let isProtectedToolchainCandidate: (CleanupCandidate) -> Bool = { candidate in
            guard !protectedToolchainPaths.isEmpty else { return false }
            let path = candidate.url.standardizedFileURL.path
            return protectedToolchainPaths.contains { protectedPath in
                path == protectedPath
                    || path.hasPrefix(protectedPath + "/")
                    || protectedPath.hasPrefix(path + "/")
            }
        }

        let effectiveCleanupCandidates = cleanupCandidates.filter { !isProtectedToolchainCandidate($0) }

        // 1. Cleanup candidates (split strictly into recommended vs manual review, deduplicating nested build caches)
        let recommendedCleanup = effectiveCleanupCandidates.filter(\.isRecommended)
        let recommendedCleanupPaths = recommendedCleanup.map { $0.url.standardizedFileURL.path }
        let recommendedCleanupBytes = recommendedCleanup.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
        if !recommendedCleanup.isEmpty, recommendedCleanupBytes > 0 {
            safeImmediateBytes += recommendedCleanupBytes
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "cleanup-recommended",
                    tier: .safeRebuildable,
                    badge: "CACHE",
                    title: "清理系统与开发推荐缓存",
                    summary: "包含静置编译缓存、过期缓存与旧日志，默认移入废纸篓并支持原位恢复。",
                    estimatedBytes: recommendedCleanupBytes,
                    itemCount: recommendedCleanup.count,
                    actionTitle: "前往查看",
                    destination: .cleanupRecommended
                )
            )
        }

        let trapBuildCaches = (hiddenTraps?.projectBuildCaches ?? []).filter { cache in
            let cachePath = URL(fileURLWithPath: cache.cachePath).standardizedFileURL.path
            return !recommendedCleanupPaths.contains { recPath in
                cachePath == recPath || cachePath.hasPrefix(recPath + "/") || recPath.hasPrefix(cachePath + "/")
            }
        }
        let allReviewCleanup = effectiveCleanupCandidates.filter { !$0.isRecommended }
        let dormantProjectArtifacts = allReviewCleanup.filter {
            $0.kind == .projectArtifact && $0.projectArtifactEvidence?.activityTier == .dormant
        }
        let reviewCleanup = allReviewCleanup.filter {
            !($0.kind == .projectArtifact
                && ($0.projectArtifactEvidence?.activityTier == .dormant
                    || $0.projectArtifactEvidence?.activityTier == .hot))
        }
        let deduplicatedReviewBytes: ([CleanupCandidate]) -> Int64 = { items in
            items.reduce(Int64(0)) { acc, candidate in
                let candidatePath = candidate.url.standardizedFileURL.path
                let overlappingTrapBytes = trapBuildCaches
                    .filter { cache in
                        let cachePath = URL(fileURLWithPath: cache.cachePath).standardizedFileURL.path
                        return cachePath == candidatePath
                            || cachePath.hasPrefix(candidatePath + "/")
                            || candidatePath.hasPrefix(cachePath + "/")
                    }
                    .reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
                return acc + max(0, candidate.allocatedBytes - overlappingTrapBytes)
            }
        }
        let reviewCleanupBytes = deduplicatedReviewBytes(reviewCleanup)
        if !reviewCleanup.isEmpty, reviewCleanupBytes >= 50_000_000 {
            reviewableAssetBytes += reviewCleanupBytes
            let bytesByKind = Dictionary(grouping: reviewCleanup, by: \.kind)
                .mapValues { $0.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) } }
            let dominantKind = bytesByKind.max { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value < rhs.value }
                return lhs.key.rawValue > rhs.key.rawValue
            }?.key
            let reviewCopy = Self.reviewCleanupPresentation(for: dominantKind)
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "cleanup-review",
                    tier: .reviewableAssets,
                    badge: "REVIEW",
                    title: reviewCopy.recommendationTitle,
                    summary: reviewCopy.recommendationSummary,
                    estimatedBytes: reviewCleanupBytes,
                    itemCount: reviewCleanup.count,
                    actionTitle: "逐项复核",
                    destination: .cleanupAllReview
                )
            )
            let sampleNames = Array(reviewCleanup.sorted { $0.allocatedBytes > $1.allocatedBytes }.prefix(3).map(\.name))
            heavyDecisions.append(
                SpaceSavingHeavyDecisionItem(
                    id: "heavy-review-cleanup",
                    kind: .reviewDownloadsAndArchives(count: reviewCleanup.count),
                    title: reviewCopy.decisionTitle,
                    allocatedBytes: reviewCleanupBytes,
                    statusTag: CoreText.format("%@ 个待确认大文件", "\(reviewCleanup.count)"),
                    isActiveOrLocked: false,
                    whatIsIt: reviewCopy.whatIsIt,
                    memoryClue: sampleNames.isEmpty ? reviewCopy.fallbackClue : CoreText.format("体积最大项：%@", "\(sampleNames.joined(separator: "、"))"),
                    deletionImpact: reviewCopy.deletionImpact,
                    primaryActionTitle: "打开清单勾选清理"
                )
            )
        }

        // 1b. Dormant rebuildable project build caches (reviewable only, never counted into safeImmediateBytes)
        let dormantProjectArtifactBytes = deduplicatedReviewBytes(dormantProjectArtifacts)
        if !dormantProjectArtifacts.isEmpty, dormantProjectArtifactBytes > 0 {
            reviewableAssetBytes += dormantProjectArtifactBytes
            var seenProjectNames = Set<String>()
            let topDormantProjects = dormantProjectArtifacts
                .sorted { $0.allocatedBytes > $1.allocatedBytes }
                .compactMap { $0.projectArtifactEvidence?.projectName }
                .filter { seenProjectNames.insert($0).inserted }
                .prefix(3)
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "project-artifacts-dormant",
                    tier: .reviewableAssets,
                    badge: "BUILD",
                    title: "复核长期未活跃项目的可重建冷缓存",
                    contextLabel: topDormantProjects.isEmpty ? nil : topDormantProjects.joined(separator: " / "),
                    summary: "超过休眠阈值且工作区干净的项目构建缓存，默认不预选，确认后移入废纸篓并支持原位恢复。",
                    estimatedBytes: dormantProjectArtifactBytes,
                    itemCount: dormantProjectArtifacts.count,
                    actionTitle: "查看冷缓存",
                    destination: .cleanupAllReview
                )
            )
        }

        // 1c. Read-only protected hot build cache summary (never added to safeImmediateBytes or reviewableAssetBytes)
        let protectedHotArtifactsSummary: ProtectedHotArtifactsSummary? = protectedHotArtifacts.isEmpty
            ? nil
            : ProtectedHotArtifactsSummary(notices: protectedHotArtifacts)

        // 2. Containers & Xcode Simulators
        var dockerSafeBytes: Int64 = 0
        var simSafeBytes: Int64 = 0
        var simTrashableCacheBytes: Int64 = 0

        if let containerSnapshot {
            if containerSnapshot.dockerDaemon.status == .running {
                dockerSafeBytes = max(0, containerSnapshot.dockerDaemon.buildCacheReclaimableBytes)
                    + max(0, containerSnapshot.dockerDaemon.danglingImageBytes)
            }
            simTrashableCacheBytes = containerSnapshot.simulator.canTrashCoreSimulatorCaches
                ? max(0, containerSnapshot.simulator.coreSimulatorCacheBytes)
                : 0
            simSafeBytes = (containerSnapshot.simulator.canDeleteUnavailableDevices
                ? max(0, containerSnapshot.simulator.unavailableBytes)
                : 0)
                + simTrashableCacheBytes

            let combinedSafeContainerSim = dockerSafeBytes + simSafeBytes
            if combinedSafeContainerSim > 0 {
                safeImmediateBytes += combinedSafeContainerSim
                var itemCount = containerSnapshot.dockerDaemon.danglingImageCount
                    + containerSnapshot.simulator.unavailableShutdownCount
                if dockerSafeBytes > 0 { itemCount += 1 }
                if containerSnapshot.simulator.canTrashCoreSimulatorCaches { itemCount += 1 }
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "containers-simulators-safe",
                        tier: .safeRebuildable,
                        badge: "CONTAINER",
                        title: "清理容器无用构建缓存与失效模拟器缓存",
                        summary: "不动任何运行中容器与数据库卷，仅清理过期构建中间层与旧模拟器共享缓存。",
                        estimatedBytes: combinedSafeContainerSim,
                        itemCount: max(1, itemCount),
                        actionTitle: "查看详情",
                        destination: .containersAndSimulators
                    )
                )
            }

            // Deletable Xcode Simulator Runtimes (e.g. iOS 27.2 8.32 GB)
            let deletableRuntimes = containerSnapshot.simulator.runtimes.filter {
                $0.deletable && $0.sizeBytes >= 200_000_000
            }
            if containerSnapshot.simulator.runtimeDeletableBytes >= 500_000_000 {
                reviewableAssetBytes += containerSnapshot.simulator.runtimeDeletableBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "simulator-runtimes",
                        tier: .reviewableAssets,
                        badge: "SIMULATOR",
                        title: "Xcode 虚拟手机系统镜像",
                        summary: "用于在电脑屏幕上弹出虚拟 iPhone / iPad 测试手机 App 的系统镜像；不测手机 App 时可一键移除，绝不删源码。",
                        estimatedBytes: containerSnapshot.simulator.runtimeDeletableBytes,
                        itemCount: max(1, deletableRuntimes.count),
                        actionTitle: "查看模拟器",
                        destination: .containersAndSimulators
                    )
                )
            }

            for rt in deletableRuntimes {
                let bootedNames = containerSnapshot.simulator.bootedDevices(for: rt).map(\.name)
                let notableNames = containerSnapshot.simulator.notableDeviceNames(for: rt, limit: 3)
                let lastUsedClue: String = {
                    guard let lastUsed = rt.lastUsedAt else { return "无最近启动记录" }
                    let days = max(0, Int(now.timeIntervalSince(lastUsed) / 86_400))
                    let dateStr = shortDateFormatter.string(from: lastUsed)
                    return days == 0 ? CoreText.format("今天刚使用过（%@）", "\(dateStr)") : CoreText.format("上次使用 %@ 天前（%@）", "\(days)", "\(dateStr)")
                }()

                let deviceClue: String
                if !bootedNames.isEmpty {
                    deviceClue = CoreText.format("关联虚拟手机「%@」（当前正在后台运行） · %@", "\(bootedNames.joined(separator: "、"))", "\(lastUsedClue)")
                } else if !notableNames.isEmpty {
                    deviceClue = CoreText.format("曾用于虚拟设备「%@」 · %@", "\(notableNames.joined(separator: "、"))", "\(lastUsedClue)")
                } else {
                    deviceClue = lastUsedClue
                }

                let statusTag = bootedNames.isEmpty
                    ? "当前未运行 · 可直接移除"
                    : CoreText.format("后台运行中：%@", "\(bootedNames.joined(separator: "、"))")

                let primaryBtn = bootedNames.isEmpty
                    ? CoreText.format("一键移除 %@（省 %@）", "\(rt.name)", "\(CleanNestFormatting.bytes(rt.sizeBytes))")
                    : CoreText.format("关停并移除 %@（省 %@）", "\(rt.name)", "\(CleanNestFormatting.bytes(rt.sizeBytes))")
                let secondaryBtn = bootedNames.isEmpty ? nil : "仅关停后台虚拟手机"

                heavyDecisions.append(
                    SpaceSavingHeavyDecisionItem(
                        id: "heavy-sim-runtime-\(rt.id)",
                        kind: .xcodeSimulatorRuntime(
                            id: rt.id,
                            runtimeIdentifier: rt.runtimeIdentifier,
                            displayName: rt.name,
                            bootedDeviceNames: bootedNames
                        ),
                        title: CoreText.format("Xcode 虚拟手机系统（%@）", "\(rt.name)"),
                        allocatedBytes: rt.sizeBytes,
                        statusTag: statusTag,
                        isActiveOrLocked: !bootedNames.isEmpty,
                        whatIsIt: "以前在电脑屏幕上弹出一部“虚拟 iPhone / iPad”测试预览手机 App 时下载的苹果手机系统包——它不是你的项目代码，也不是 Xcode 软件本身。",
                        memoryClue: deviceClue,
                        deletionImpact: "放心，绝不会删掉半行你的项目代码。如果最近不用在电脑屏幕上开虚拟手机测 App，可以直接移除腾出空间；哪天又要测手机 App 了，打开 Xcode 会自动重下。",
                        primaryActionTitle: primaryBtn,
                        secondaryActionTitle: secondaryBtn
                    )
                )
            }

            // Container Virtual Disks (e.g. Docker Desktop 28.99 GB, Apple Container 1.37 GB)
            let activeDisks = containerSnapshot.virtualDisks.filter { $0.exists && $0.allocatedBytes >= 500_000_000 }
            let totalVMAllocated = activeDisks.reduce(Int64(0)) { $0 + $1.allocatedBytes }
            if totalVMAllocated > 0 {
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "container-vm-disclosure",
                        tier: .accountingDisclosure,
                        badge: "VM DISK",
                        title: "容器虚拟磁盘真实物理占用对账",
                        summary: "展示 Docker Desktop / Apple Container 等虚拟硬盘真实占用的磁盘空间与闲置天数。",
                        estimatedBytes: totalVMAllocated,
                        itemCount: activeDisks.count,
                        actionTitle: "管理虚拟磁盘",
                        destination: .containersAndSimulators
                    )
                )
            }

            for disk in activeDisks {
                let effectiveRunning = disk.isEngineRunning
                    || (disk.engine == .dockerDesktop && containerSnapshot.dockerDaemon.status == .running)
                let idleDays = disk.idleDays(from: now)
                let timeClue: String = {
                    guard let mod = disk.lastModifiedAt else {
                        return effectiveRunning ? "当前正在运行" : "当前未运行"
                    }
                    let dateStr = shortDateFormatter.string(from: mod)
                    if let idleDays {
                        return idleDays == 0
                            ? CoreText.format("今天有变动（%@）", "\(dateStr)")
                            : CoreText.format("最后变动于 %@ 天前（%@）", "\(idleDays)", "\(dateStr)")
                    }
                    return CoreText.format("最后变动日期 %@", "\(dateStr)")
                }()
                let clueParts = ([timeClue] + disk.forensicClues).filter { !$0.isEmpty }
                let statusTag: String = {
                    if effectiveRunning {
                        return "正在运行 · 已保护虚拟盘"
                    }
                    if let idleDays, idleDays >= 7 {
                        return CoreText.format("已闲置 %@ 天 · 当前未运行", "\(idleDays)")
                    }
                    return "当前未运行"
                }()

                let deletionImpact: String = effectiveRunning
                    ? CoreText.format("%@ 目前正在运行中，为保护你正在跑的服务不会动它；如果以后彻底不用了，先退出 %@ 再来移入废纸篓即可。", "\(disk.engine.displayName)", "\(disk.engine.displayName)")
                    : CoreText.format("如果几个月前那个测试项目里的本地临时数据已经不用了，直接移入废纸篓就行。放进废纸篓不等于彻底删掉——在清空废纸篓前随时能一键放回原处；以后重开 %@ 它也会自动新建干净虚拟盘。", "\(disk.engine.displayName)")

                let primaryBtn = effectiveRunning
                    ? "正在运行 · 查看内部缓存"
                    : CoreText.format("不再使用 · 移入废纸篓（省 %@）", "\(CleanNestFormatting.bytes(disk.allocatedBytes))")

                heavyDecisions.append(
                    SpaceSavingHeavyDecisionItem(
                        id: "heavy-vm-\(disk.engine.rawValue)",
                        kind: .containerVirtualDisk(
                            engine: disk.engine,
                            path: disk.path,
                            isRunning: effectiveRunning
                        ),
                        title: CoreText.format("%@ 容器虚拟硬盘", "\(disk.engine.displayName)"),
                        allocatedBytes: disk.allocatedBytes,
                        statusTag: statusTag,
                        isActiveOrLocked: effectiveRunning,
                        whatIsIt: disk.engine.plainPurposeDescription,
                        memoryClue: clueParts.joined(separator: " · "),
                        deletionImpact: deletionImpact,
                        primaryActionTitle: primaryBtn
                    )
                )
            }
        }

        // 3. Native Developer CLI Tools (Homebrew, uv, pnpm, Hugging Face prune)
        let readyTools = (nativeTools?.entries ?? []).filter {
            $0.state == .ready && $0.supportsNativeCleanup && $0.tool != .xcodeSimulator
        }
        var measuredPackageStoreBytes: Int64 = 0
        var packageStoreLabels: [String] = []
        var packageStoreItemCount = 0
        var measuredTools = Set<NativeDeveloperStorageTool>()
        for entry in readyTools {
            if entry.estimatedReclaimableBytes > 0 {
                let overlappedWithCleanup: Bool
                if entry.tool == .homebrew {
                    overlappedWithCleanup = recommendedCleanupPaths.contains {
                        $0.contains("/Library/Caches/Homebrew")
                    }
                } else {
                    overlappedWithCleanup = false
                }
                if !overlappedWithCleanup {
                    measuredPackageStoreBytes += entry.estimatedReclaimableBytes
                    measuredTools.insert(entry.tool)
                }
            }
            if !packageStoreLabels.contains(entry.tool.displayName) {
                packageStoreLabels.append(entry.tool.displayName)
            }
            packageStoreItemCount += 1
        }
        if let homeDirectory {
            if !measuredTools.contains(.uv) {
                let uvRoot = homeDirectory.appendingPathComponent(".cache/uv", isDirectory: true)
                let uvBreakdown = PackageStoreStorageInspector.inspectUVCache(root: uvRoot)
                if uvBreakdown.reclaimableBytes > 0 {
                    measuredPackageStoreBytes += uvBreakdown.reclaimableBytes
                    if !packageStoreLabels.contains(NativeDeveloperStorageTool.uv.displayName) {
                        packageStoreLabels.append(NativeDeveloperStorageTool.uv.displayName)
                    }
                    packageStoreItemCount += 1
                }
            }
            if !measuredTools.contains(.pnpm) {
                let pnpmRoots = [
                    homeDirectory.appendingPathComponent("Library/pnpm/store", isDirectory: true),
                    homeDirectory.appendingPathComponent(".local/share/pnpm/store", isDirectory: true)
                ]
                var pnpmAdded = false
                for pnpmRoot in pnpmRoots {
                    let pnpmBreakdown = PackageStoreStorageInspector.inspectPNPMStore(root: pnpmRoot)
                    if pnpmBreakdown.reclaimableBytes > 0 {
                        measuredPackageStoreBytes += pnpmBreakdown.reclaimableBytes
                        pnpmAdded = true
                    }
                }
                if pnpmAdded {
                    if !packageStoreLabels.contains(NativeDeveloperStorageTool.pnpm.displayName) {
                        packageStoreLabels.append(NativeDeveloperStorageTool.pnpm.displayName)
                    }
                    packageStoreItemCount += 1
                }
            }
        }
        if !readyTools.isEmpty || measuredPackageStoreBytes > 0 {
            if measuredPackageStoreBytes > 0 {
                safeImmediateBytes += measuredPackageStoreBytes
            }
            let names = packageStoreLabels.joined(separator: " / ")
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "native-dev-tools",
                    tier: .safeRebuildable,
                    badge: "BREW · CLI",
                    title: "清理包管理器历史旧安装包副本",
                    contextLabel: names,
                    summary: "已按硬链与安装清单区分在用共享块与孤立死缓存，可安全清理 Homebrew、uv、pnpm 悬空下载与旧包缓存，不影响已装好的开发工具。",
                    estimatedBytes: measuredPackageStoreBytes,
                    itemCount: max(1, packageStoreItemCount),
                    actionTitle: "查看详情",
                    destination: .developerNativeTools
                )
            )
        }

        // 4. AI Agent Workspace — "Occasional Multi-Agent User" Lossless Slimming
        var agentSafeCacheBytes: Int64 = 0
        var agentSafeCacheProviderNames: [String] = []
        var agentSlimming: SpaceSavingAgentSlimmingOverview?

        if let agentSnapshot, !agentSnapshot.detectedAgents.isEmpty {
            var agentRegenerableCount = 0
            var agentReviewBytes: Int64 = 0
            var agentReviewCount = 0
            var providerSummaries: [AgentSafeCacheProviderSummary] = []
            var optionalItems: [AgentOptionalTrashItem] = []
            let totalAgentBytes = agentSnapshot.allocatedBytes

            for agent in agentSnapshot.detectedAgents {
                var thisAgentSafeBytes: Int64 = 0
                for artifact in agent.artifacts {
                    let isCoveredByRecommendedCleanup = artifact.sourcePaths.contains { rawPath in
                        let norm = URL(fileURLWithPath: rawPath).standardizedFileURL.path
                        return recommendedCleanupPaths.contains { recPath in
                            norm == recPath || norm.hasPrefix(recPath + "/")
                        }
                    }
                    let hasActiveOrRecentHold = !agentSnapshot.openFileProbeSucceeded
                        || artifact.activeFileCount > 0
                        || artifact.recentlyModifiedFileCount > 0
                    if safeAgentCacheKinds.contains(artifact.kind),
                       artifact.disposition == .regenerable,
                       !isCoveredByRecommendedCleanup {
                        let reclaim = hasActiveOrRecentHold
                            ? max(0, artifact.previewBytes)
                            : (artifact.previewBytes > 0 ? artifact.previewBytes : artifact.allocatedBytes)
                        if reclaim > 0 {
                            thisAgentSafeBytes += reclaim
                            agentSafeCacheBytes += reclaim
                            agentRegenerableCount += 1
                        }
                    } else if artifact.disposition == .review, !isCoveredByRecommendedCleanup {
                        let reclaim: Int64
                        if artifact.kind == .activeSessions {
                            reclaim = agentSnapshot.openFileProbeSucceeded ? max(0, artifact.coldSessionBytes) : 0
                        } else {
                            reclaim = hasActiveOrRecentHold
                                ? max(0, artifact.previewBytes)
                                : (artifact.previewBytes > 0 ? artifact.previewBytes : artifact.allocatedBytes)
                        }
                        if reclaim > 0 {
                            agentReviewBytes += reclaim
                            agentReviewCount += 1
                        }
                    }

                    // Surface high-value optional slimming items with plain-language explanations
                    let optionalThresholdBytes: Int64 = artifact.kind == .activeSessions
                        ? artifact.coldSessionBytes
                        : artifact.allocatedBytes
                    if optionalThresholdBytes >= 50_000_000 {
                        let idleDays = artifact.latestModificationDate.map {
                            max(0, Int(now.timeIntervalSince($0) / 86_400))
                        }
                        let isLocked = artifact.kind == .activeSessions
                            ? !agentSnapshot.openFileProbeSucceeded
                            : (!agentSnapshot.openFileProbeSucceeded
                                || artifact.activeFileCount > 0
                                || artifact.recentlyModifiedFileCount > 0)

                        switch artifact.kind {
                        case .activeSessions:
                            let coldPaths = artifact.coldSessionPaths.isEmpty ? artifact.sourcePaths : artifact.coldSessionPaths
                            optionalItems.append(
                                AgentOptionalTrashItem(
                                    id: artifact.id,
                                    provider: agent.provider,
                                    kind: .activeSessions,
                                    title: CoreText.format("%@ 历史完结冷会话（%@ 个文件）", "\(agent.provider.displayName)", "\(artifact.coldSessionFileCount)"),
                                    whatIsIt: "超过静置阈值且当前无进程打开的历史对话记录；正在进行的活跃会话已独立锁定保护。",
                                    deletionImpact: "仅归档或清理历史冷会话，不会触碰近期活跃对话、账号凭据与技能配置。",
                                    allocatedBytes: artifact.coldSessionBytes,
                                    sourcePaths: coldPaths,
                                    idleDays: idleDays,
                                    isLockedByActivity: isLocked
                                )
                            )
                        case .virtualMachines:
                            optionalItems.append(
                                AgentOptionalTrashItem(
                                    id: artifact.id,
                                    provider: agent.provider,
                                    kind: .virtualMachines,
                                    title: CoreText.format("%@ 隔离沙盒虚拟机", "\(agent.provider.displayName)"),
                                    whatIsIt: CoreText.format("以前让 %@ 自动操控电脑或跑隔离代码时，它自己在后台下载的一套独立运行环境。", "\(agent.provider.displayName)"),
                                    deletionImpact: CoreText.format("移入废纸篓后，%@ 照常登录和聊天；万一以后又用到电脑操控沙盒，它会自动重新下载。", "\(agent.provider.displayName)"),
                                    allocatedBytes: artifact.allocatedBytes,
                                    sourcePaths: artifact.sourcePaths,
                                    idleDays: idleDays,
                                    isLockedByActivity: isLocked
                                )
                            )
                        case .backups, .archivedSessions:
                            let kindTitle = artifact.kind == .backups ? "历史升级备份" : "已归档旧对话副本"
                            optionalItems.append(
                                AgentOptionalTrashItem(
                                    id: artifact.id,
                                    provider: agent.provider,
                                    kind: artifact.kind,
                                    title: "\(agent.provider.displayName) \(kindTitle)",
                                    whatIsIt: "AI 软件以前版本升级时留下的旧备份，或早已被归档收起的老对话副本。",
                                    deletionImpact: "移入废纸篓不会弄丢你现在的账号、提示词和最近对话；在清空废纸篓前随时能放回原位。",
                                    allocatedBytes: artifact.allocatedBytes,
                                    sourcePaths: artifact.sourcePaths,
                                    idleDays: idleDays,
                                    isLockedByActivity: isLocked
                                )
                            )
                        default:
                            break
                        }
                    }
                }

                if thisAgentSafeBytes > 0 {
                    agentSafeCacheProviderNames.append(agent.provider.displayName)
                }
                providerSummaries.append(
                    AgentSafeCacheProviderSummary(
                        provider: agent.provider,
                        displayName: agent.provider.displayName,
                        totalAllocatedBytes: agent.allocatedBytes,
                        safeCacheBytes: thisAgentSafeBytes,
                        hasActiveFiles: agent.activeFileCount > 0
                    )
                )
            }

            providerSummaries.sort { lhs, rhs in
                if lhs.safeCacheBytes != rhs.safeCacheBytes { return lhs.safeCacheBytes > rhs.safeCacheBytes }
                return lhs.totalAllocatedBytes > rhs.totalAllocatedBytes
            }
            optionalItems.sort { $0.allocatedBytes > $1.allocatedBytes }

            let optionalTotal = optionalItems.reduce(Int64(0)) { $0 + $1.allocatedBytes }
            let preservedBytes = max(0, totalAgentBytes - agentSafeCacheBytes - optionalTotal)
            agentSlimming = SpaceSavingAgentSlimmingOverview(
                detectedAgentCount: agentSnapshot.detectedAgents.count,
                totalAllocatedBytes: totalAgentBytes,
                preservedCoreBytes: preservedBytes,
                safeCacheBytes: agentSafeCacheBytes,
                providers: providerSummaries,
                optionalItems: optionalItems
            )

            if agentSafeCacheBytes > 0 {
                safeImmediateBytes += agentSafeCacheBytes
                if agentSafeCacheBytes >= 20_000_000 {
                    recommendations.append(
                        SpaceSavingRecommendation(
                            id: "agent-regenerable",
                            tier: .safeRebuildable,
                            badge: "AGENT",
                            title: "无损清理 AI 助手运行缓存与旧日志（保留账号与聊天）",
                            summary: "仅把各款 AI 助手已静置的缓存、临时文件与旧日志移入废纸篓；登录态、API 配置、记忆与对话记录 100% 保留。",
                            estimatedBytes: agentSafeCacheBytes,
                            itemCount: max(1, agentRegenerableCount),
                            actionTitle: "管理 AI 助手",
                            destination: .agentWorkspace
                        )
                    )
                }
            }

            if agentReviewBytes >= 100_000_000 {
                reviewableAssetBytes += agentReviewBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "agent-review",
                        tier: .reviewableAssets,
                        badge: "AGENT",
                        title: "按需清理 AI 助手旧备份、归档与沙盒环境",
                        summary: "包含历史升级备份、已归档旧会话或隔离沙盒虚拟机，按需移入废纸篓且不影响账号登录。",
                        estimatedBytes: agentReviewBytes,
                        itemCount: max(1, agentReviewCount),
                        actionTitle: "查看 AI 详情",
                        destination: .agentWorkspace
                    )
                )
            }
        }

        // 5. Local LLM weights & eligible partial orphan blobs (using deduplicated exclusiveBytes)
        var orphanBlobBytes: Int64 = 0
        var orphanBlobCount = 0
        if let modelLedger {
            let eligibleOrphanBlobs = modelLedger.orphanBlobs.filter { blob in
                LocalModelStorageInspector.evaluatePartialBlobEligibility(
                    blob,
                    ollamaGraphIsComplete: modelLedger.ollamaGraphIsComplete,
                    now: now
                ) == .eligibleForTrash
            }
            orphanBlobBytes = eligibleOrphanBlobs.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            orphanBlobCount = eligibleOrphanBlobs.count
            if orphanBlobBytes > 0 {
                safeImmediateBytes += orphanBlobBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "model-orphan-blobs",
                        tier: .safeRebuildable,
                        badge: "LLM BLOB",
                        title: "清理下载中断残留的孤儿模型分片",
                        summary: "未被任何本地大模型引用的半截残留分片，移入废纸篓不影响可用模型。",
                        estimatedBytes: orphanBlobBytes,
                        itemCount: orphanBlobCount,
                        actionTitle: "清理分片",
                        destination: .localModels
                    )
                )
            }

            if let cacheReview = modelLedger.cacheReview {
                let retiredKVBytes = cacheReview.retiredKVDirectories.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
                if retiredKVBytes > 0 {
                    safeImmediateBytes += retiredKVBytes
                    recommendations.append(
                        SpaceSavingRecommendation(
                            id: "model-retired-kv-cache",
                            tier: .safeRebuildable,
                            badge: "MLX KV",
                            title: "清理换模遗留的无主 MLX KV 缓存",
                            summary: "已静置超过 24 小时、无进程占用且不再关联活跃模型的旧 KV 缓存目录，移入废纸篓不影响当前推理模型。",
                            estimatedBytes: retiredKVBytes,
                            itemCount: cacheReview.retiredKVDirectories.count,
                            actionTitle: "查看模型缓存",
                            destination: .localModels
                        )
                    )
                }

                let hfOrphanBytes = cacheReview.orphanedHubBlobs.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
                if hfOrphanBytes > 0 {
                    safeImmediateBytes += hfOrphanBytes
                    recommendations.append(
                        SpaceSavingRecommendation(
                            id: "model-hf-orphan-blobs",
                            tier: .safeRebuildable,
                            badge: "HF BLOB",
                            title: "清理 Hugging Face 脱链孤儿权重块",
                            summary: "未被任何 snapshots 软链引用且无进程占用的孤立 blob 或中断残留块，移入废纸篓不影响可用模型。",
                            estimatedBytes: hfOrphanBytes,
                            itemCount: cacheReview.orphanedHubBlobs.count,
                            actionTitle: "查看模型缓存",
                            destination: .localModels
                        )
                    )
                }

                let hfStaleRevBytes = cacheReview.staleRevisionHubBlobs.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
                if hfStaleRevBytes > 0 {
                    reviewableAssetBytes += hfStaleRevBytes
                    recommendations.append(
                        SpaceSavingRecommendation(
                            id: "model-hf-stale-revisions",
                            tier: .reviewableAssets,
                            badge: "HF REV",
                            title: "复核 Hugging Face 旧修订独占缓存块",
                            summary: "refs 已指向更新版本且旧修订独占的静置（≥14 天）权重块，确认无回滚需求后可移入废纸篓。",
                            estimatedBytes: hfStaleRevBytes,
                            itemCount: cacheReview.staleRevisionHubBlobs.count,
                            actionTitle: "查看模型缓存",
                            destination: .localModels
                        )
                    )
                }
            }

            let resolvedActiveModels = ActiveLocalModelMatcher.descriptors(
                from: activeLocalModelRuntimeSnapshot,
                homeDirectory: homeDirectory
            ) + activeLocalModels
            let unlockedModels = modelLedger.entries
                .filter { entry in
                    guard entry.lockReasons.isEmpty, entry.exclusiveBytes >= 200_000_000 else {
                        return false
                    }
                    return !ActiveLocalModelMatcher.matches(
                        entry: entry,
                        against: resolvedActiveModels,
                        homeDirectory: homeDirectory
                    )
                }
                .sorted { $0.exclusiveBytes > $1.exclusiveBytes }
            let unlockedExclusiveBytes = unlockedModels.reduce(Int64(0)) { $0 + max(0, $1.exclusiveBytes) }
            if unlockedExclusiveBytes > 0 {
                reviewableAssetBytes += unlockedExclusiveBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "model-dormant-weights",
                        tier: .reviewableAssets,
                        badge: "LLM",
                        title: "移除不再使用的本地开源大模型文件",
                        summary: "当前未在后台运行、也未被配置锁定的本地大模型权重。",
                        estimatedBytes: unlockedExclusiveBytes,
                        itemCount: unlockedModels.count,
                        actionTitle: "挑选移除模型",
                        destination: .localModels
                    )
                )

                var remainingGroupedModels: [LocalModelStorageEntry] = []
                for entry in unlockedModels {
                    if let locPath = entry.locationPath,
                       !locPath.isEmpty,
                       entry.source != .ollama,
                       entry.exclusiveBytes >= 1_000_000_000 {
                        let timeClue: String = {
                            guard let mod = entry.modifiedAt else { return CoreText.format("位于 %@", "\(entry.displayLocation)") }
                            let days = max(0, Int(now.timeIntervalSince(mod) / 86_400))
                            let dStr = shortDateFormatter.string(from: mod)
                            let idleStr = days == 0 ? CoreText.format("今天刚变动（%@）", "\(dStr)") : CoreText.format("最后变动于 %@ 天前（%@）", "\(days)", "\(dStr)")
                            return CoreText.format("存放于 %@ · %@", "\(entry.displayLocation)", "\(idleStr)")
                        }()
                        heavyDecisions.append(
                            SpaceSavingHeavyDecisionItem(
                                id: "heavy-model-\(entry.id)",
                                kind: .individualLocalModel(
                                    id: entry.id,
                                    displayName: entry.displayName,
                                    path: locPath,
                                    source: entry.source
                                ),
                                title: CoreText.format("本地离线大模型：%@", "\(entry.displayName)"),
                                allocatedBytes: entry.exclusiveBytes,
                                statusTag: CoreText.format("当前未运行 · %@", "\(entry.source.displayName)"),
                                isActiveOrLocked: false,
                                whatIsIt: "以前测试在电脑本地离线跑 AI 时下载到隐藏文件夹里的完整模型文件——你平时用 Claude / Cursor / Codex / ChatGPT 等云端 AI 根本不会用到它。",
                                memoryClue: timeClue,
                                deletionImpact: CoreText.format("如果不跑这个本地离线模型，移入废纸篓完全不影响任何云端 AI 助手和项目代码；清倒废纸篓后即可腾出 %@。", "\(CleanNestFormatting.bytes(entry.exclusiveBytes))"),
                                primaryActionTitle: CoreText.format("移入废纸篓（省 %@）", "\(CleanNestFormatting.bytes(entry.exclusiveBytes))"),
                                secondaryActionTitle: "打开模型列表"
                            )
                        )
                    } else {
                        remainingGroupedModels.append(entry)
                    }
                }

                if !remainingGroupedModels.isEmpty {
                    let groupedBytes = remainingGroupedModels.reduce(Int64(0)) { $0 + max(0, $1.exclusiveBytes) }
                    let topNames = Array(remainingGroupedModels.prefix(3).map(\.displayName))
                    heavyDecisions.append(
                        SpaceSavingHeavyDecisionItem(
                            id: "heavy-local-models",
                            kind: .dormantLocalModels(count: remainingGroupedModels.count, topModelNames: topNames),
                            title: "闲置的本地开源大模型权重",
                            allocatedBytes: groupedBytes,
                            statusTag: CoreText.format("%@ 个模型当前未运行", "\(remainingGroupedModels.count)"),
                            isActiveOrLocked: false,
                            whatIsIt: "以前通过 Ollama、Hugging Face 或 LM Studio 下载到电脑本地运行的大模型文件（跟云端 ChatGPT / Claude 网页或 API 完全无关）。",
                            memoryClue: CoreText.format("占用最大模型：%@", "\(topNames.joined(separator: "、"))"),
                            deletionImpact: "如果你现在主要用云端 AI 助手，删掉本地大模型完全不影响日常工作；以后想跑本地模型随时能重下。",
                            primaryActionTitle: "打开模型列表按需移除"
                        )
                    )
                }
            }
        }

        // 5b. Hidden Vibe-Coder Space Traps (Code-Sign Clones, Project Build Caches, Orphaned App Support)
        var codeSignCloneCount = 0
        var codeSignCloneBytes: Int64 = 0
        var codeSignCloneAppNames: [String] = []
        var projectBuildCacheCount = 0
        var projectBuildCacheBytes: Int64 = 0
        var projectBuildCacheProjectNames: [String] = []
        var projectBuildCacheKinds: [ProjectBuildCacheKind] = []

        if let hiddenTraps {
            // (a) macOS /private/var/folders/.../X/*.code_sign_clone dead browser/app clones
            for group in hiddenTraps.codeSignCloneGroups where group.reclaimableBytes > 0 && group.staleCloneCount > 0 {
                codeSignCloneCount += group.staleCloneCount
                codeSignCloneBytes += group.reclaimableBytes
                if !codeSignCloneAppNames.contains(group.appDisplayName) {
                    codeSignCloneAppNames.append(group.appDisplayName)
                }
                let dateRange: String = {
                    if let oldest = group.oldestModifiedAt, let newest = group.latestModifiedAt {
                        return CoreText.format("%@ 至 %@", "\(shortDateFormatter.string(from: oldest))", "\(shortDateFormatter.string(from: newest))")
                    }
                    return "系统临时目录历史遗留"
                }()
                safeTrapHighlights.append(
                    SpaceSavingSafeTrapHighlight(
                        id: "trap-clone-\(group.id)",
                        kind: .codeSignClones(group),
                        title: CoreText.format("%@ 临时签名克隆死副本（%@ 份）", "\(group.appDisplayName)", "\(group.staleCloneCount)"),
                        subtitle: CoreText.format("之前 AI 自动调浏览器或软件后台更新时，macOS 在系统临时目录卡出的完整冗余拷贝（%@）；清掉 100%% 不影响书签、插件与登录态。", "\(dateRange)"),
                        allocatedBytes: group.reclaimableBytes,
                        revealPath: group.containerPath
                    )
                )
            }
            if codeSignCloneBytes > 0 {
                safeImmediateBytes += codeSignCloneBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "code-sign-clones",
                        tier: .safeRebuildable,
                        badge: "CLONE",
                        title: "清理系统深处卡死的应用签名临时克隆副本",
                        contextLabel: codeSignCloneAppNames.prefix(3).joined(separator: " / "),
                        summary: "macOS 在后台更新或自动化调用浏览器时遗留在 /private/var/folders 的死副本，移入废纸篓不影响原软件。",
                        estimatedBytes: codeSignCloneBytes,
                        itemCount: codeSignCloneCount,
                        actionTitle: "一键清理",
                        destination: .cleanupRecommended
                    )
                )
            }

            // (b) Runaway project build caches (.turbo/cache, .next/cache, Playwright traces)
            for cache in trapBuildCaches where cache.allocatedBytes > 0 {
                projectBuildCacheCount += 1
                projectBuildCacheBytes += cache.allocatedBytes
                if !projectBuildCacheProjectNames.contains(cache.projectName) {
                    projectBuildCacheProjectNames.append(cache.projectName)
                }
                projectBuildCacheKinds.append(cache.kind)
                let modClue: String = {
                    guard let mod = cache.lastModifiedAt else { return "" }
                    let days = max(0, Int(now.timeIntervalSince(mod) / 86_400))
                    let dStr = shortDateFormatter.string(from: mod)
                    return days == 0 ? "（\(dStr)）" : CoreText.format("（已静置 %@ 天，%@）", "\(days)", "\(dStr)")
                }()
                safeTrapHighlights.append(
                    SpaceSavingSafeTrapHighlight(
                        id: "trap-build-cache-\(cache.id)",
                        kind: .projectBuildCache(cache),
                        title: CoreText.format("项目「%@」的纯编译缓存（%@）", "\(cache.projectName)", "\(cache.kind.shortLabel)"),
                        subtitle: CoreText.format("打包工具自动攒下的纯临时构建缓存%@；100%% 不含项目代码、Git 提交或业务数据，随时可自动重建。", "\(modClue)"),
                        allocatedBytes: cache.allocatedBytes,
                        revealPath: cache.cachePath
                    )
                )
            }
            if projectBuildCacheBytes > 0 {
                safeImmediateBytes += projectBuildCacheBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "project-build-caches",
                        tier: .safeRebuildable,
                        badge: "BUILD",
                        title: projectBuildCacheRecommendationTitle(kinds: projectBuildCacheKinds),
                        contextLabel: projectBuildCacheProjectNames.prefix(3).joined(separator: " / "),
                        summary: "前端与测试工具在项目内攒下的纯临时构建产物，100% 不碰源代码与 Git 记录。",
                        estimatedBytes: projectBuildCacheBytes,
                        itemCount: projectBuildCacheCount,
                        actionTitle: "一键清理",
                        destination: .cleanupRecommended
                    )
                )
            }

            // (c) Uninstalled App / Game Leftovers in ~/Library/Application Support (e.g. 燕云十六声 108 GB)
            let appSupportItems = hiddenTraps.orphanedAppSupportItems.filter { $0.allocatedBytes > 0 }
            let totalAppSupportTrapBytes = appSupportItems.reduce(Int64(0)) { $0 + $1.allocatedBytes }
            if totalAppSupportTrapBytes > 0 {
                reviewableAssetBytes += totalAppSupportTrapBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "orphaned-app-support",
                        tier: .reviewableAssets,
                        badge: "LEFTOVER",
                        title: "清理已卸载大型游戏或软件遗留在隐藏目录的数据包",
                        summary: "很多游戏启动器或大软件拖进废纸篓后，几十上百 GB 的资源包仍留在 Application Support 里。",
                        estimatedBytes: totalAppSupportTrapBytes,
                        itemCount: appSupportItems.count,
                        actionTitle: "逐项查看",
                        destination: .largeApplications
                    )
                )

                for item in appSupportItems {
                    let idleClue: String = {
                        guard let mod = item.lastModifiedAt else { return CoreText.format("位于 ~/Library/Application Support/%@", "\(item.folderName)") }
                        let days = max(0, Int(now.timeIntervalSince(mod) / 86_400))
                        let dStr = shortDateFormatter.string(from: mod)
                        let idleStr = days == 0 ? CoreText.format("今天有变动（%@）", "\(dStr)") : CoreText.format("最后变动于 %@ 天前（%@）", "\(days)", "\(dStr)")
                        return CoreText.format("隐藏目录 ~/Library/Application Support/%@ · %@", "\(item.folderName)", "\(idleStr)")
                    }()

                    let titlePrefix = item.isConfirmedUninstalled ? "卸载残留数据包" : "大型应用内部数据包"
                    let statusTag = item.isConfirmedUninstalled ? "软件已卸载 · 残留数据" : "软件仍在 · 数据包巨大"
                    let whatText = item.isConfirmedUninstalled
                        ? "以前安装大型游戏或启动器时，它偷偷下载在系统隐藏目录（Application Support）里的本体资源包；就算早就把应用程序图标删了，这包数据依然占着硬盘。"
                        : "这款软件存放在系统隐藏目录（Application Support）里的超大数据包（如游戏资源或离线素材）。"
                    let impactText = item.isConfirmedUninstalled
                        ? CoreText.format("如果不玩这款游戏或不再使用该软件，可在 CleanNest 中把它移入废纸篓；清空废纸篓后立刻腾出 %@。", "\(CleanNestFormatting.bytes(item.allocatedBytes))")
                        : "请先确认是否还需要里面的本地资源；如已不再需要，可先退出软件再移入废纸篓（清空前随时能放回）。"

                    heavyDecisions.append(
                        SpaceSavingHeavyDecisionItem(
                            id: "heavy-appsupport-\(item.folderName)",
                            kind: .orphanedAppSupport(item),
                            title: "\(titlePrefix)：\(item.displayName)",
                            allocatedBytes: item.allocatedBytes,
                            statusTag: statusTag,
                            isActiveOrLocked: false,
                            whatIsIt: whatText,
                            memoryClue: idleClue,
                            deletionImpact: impactText,
                            primaryActionTitle: CoreText.format("不再使用 · 移入废纸篓（省 %@）", "\(CleanNestFormatting.bytes(item.allocatedBytes))")
                        )
                    )
                }
            }
        }

        safeTrapHighlights.sort { $0.allocatedBytes > $1.allocatedBytes }

        // 6. Large installed applications (>= 1 GB non-system apps)
        let largeApps = applications.filter { app in
            guard app.allocatedBytes >= 1_000_000_000 else { return false }
            let path = app.url.standardizedFileURL.path
            guard !path.hasPrefix("/System/") else { return false }
            if let bundleID = app.bundleIdentifier, bundleID == "com.zone.cleannest" || bundleID.hasPrefix("com.apple.") {
                return false
            }
            return true
        }.sorted { $0.allocatedBytes > $1.allocatedBytes }

        if !largeApps.isEmpty {
            let largeAppsBytes = largeApps.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            reviewableAssetBytes += largeAppsBytes
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "large-applications",
                    tier: .reviewableAssets,
                    badge: "APP",
                    title: "检查 1 GB 以上大型软件与残留",
                    summary: "列出本机体积最大的第三方软件，不再使用可连同残留缓存一起移入废纸篓。",
                    estimatedBytes: largeAppsBytes,
                    itemCount: largeApps.count,
                    actionTitle: "按大小看软件",
                    destination: .largeApplications
                )
            )
            let topAppNames = Array(largeApps.prefix(4).map {
                "\($0.name)（\(CleanNestFormatting.bytes($0.allocatedBytes))）"
            })
            heavyDecisions.append(
                SpaceSavingHeavyDecisionItem(
                    id: "heavy-large-apps",
                    kind: .largeApplications(count: largeApps.count, topAppNames: topAppNames),
                    title: "1 GB 以上大型应用程序",
                    allocatedBytes: largeAppsBytes,
                    statusTag: CoreText.format("共 %@ 款大型软件", "\(largeApps.count)"),
                    isActiveOrLocked: false,
                    whatIsIt: "安装在应用程序目录中体积超过 1 GB 的大型工具、创意软件或游戏。",
                    memoryClue: topAppNames.joined(separator: " · "),
                    deletionImpact: "只卸载你确认不再使用的软件，可连带清理它的关联缓存并移入废纸篓。",
                    primaryActionTitle: "按体积查看并卸载"
                )
            )
        }

        // 7. Additional uncovered System Data items (iOS backups, Android SDK, Rust Cargo, Gradle, Maven, etc.)
        if let systemData {
            let allCleanupPaths = cleanupCandidates.map { $0.url.standardizedFileURL.path }
            let extraItems = systemData.items.filter { item in
                guard item.status == .measured,
                      let bytes = item.allocatedBytes,
                      bytes >= 500_000_000,
                      !coveredSystemDataLocationIDs.contains(item.location.id) else {
                    return false
                }
                let itemPath = item.url.standardizedFileURL.path
                let alreadyInCleanup = allCleanupPaths.contains { cPath in
                    itemPath == cPath || itemPath.hasPrefix(cPath + "/") || cPath.hasPrefix(itemPath + "/")
                }
                return !alreadyInCleanup
            }.sorted { ($0.allocatedBytes ?? 0) > ($1.allocatedBytes ?? 0) }
            let extraBytes = extraItems.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes ?? 0) }
            if extraBytes > 0 {
                reviewableAssetBytes += extraBytes
                recommendations.append(
                    SpaceSavingRecommendation(
                        id: "system-data-extra",
                        tier: .reviewableAssets,
                        badge: "SYS DATA",
                        title: "检查手机本地备份与语言工具链缓存（Cargo / Gradle 等）",
                        summary: "隐藏在系统数据目录中的旧手机整机备份或编译包仓库。",
                        estimatedBytes: extraBytes,
                        itemCount: extraItems.count,
                        actionTitle: "打开系统数据清单",
                        destination: .systemDataSheet
                    )
                )
                let clueNames = Array(extraItems.prefix(3).map {
                    "\($0.location.name)（\(CleanNestFormatting.bytes($0.allocatedBytes ?? 0))）"
                })
                heavyDecisions.append(
                    SpaceSavingHeavyDecisionItem(
                        id: "heavy-system-data-extra",
                        kind: .extraSystemData(count: extraItems.count),
                        title: "其他隐藏系统数据大项（手机备份 / 语言包仓库）",
                        allocatedBytes: extraBytes,
                        statusTag: CoreText.format("%@ 个隐藏大目录", "\(extraItems.count)"),
                        isActiveOrLocked: false,
                        whatIsIt: "包含 Finder 旧手机整机备份或 Rust Cargo / Java Gradle / Android SDK 等开发依赖库。",
                        memoryClue: clueNames.joined(separator: " · "),
                        deletionImpact: "点开清单可查看每个目录的具体用途和推荐清理方式。",
                        primaryActionTitle: "查看隐藏系统数据清单"
                    )
                )
            }
        }

        // 8. Disk Browse top directory / deep folder locator
        if let diskReport, let largest = diskReport.entries.first, largest.bytes >= 1_000_000_000 {
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "disk-top-directory",
                    tier: .accountingDisclosure,
                    badge: "TREEMAP",
                    title: "浏览个人主目录中的超大文件夹与视频素材",
                    contextLabel: largest.name,
                    summary: "按文件夹层级直观下钻，找出自己存放的大项目、导出视频或素材包。",
                    estimatedBytes: largest.bytes,
                    itemCount: diskReport.entries.count,
                    actionTitle: "打开磁盘浏览",
                    destination: .diskAnalyzerHome
                )
            )
        } else {
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "disk-analyze-home-entry",
                    tier: .accountingDisclosure,
                    badge: "TREEMAP",
                    title: "浏览个人主目录与大文件分布",
                    summary: "免开启完全磁盘访问权限，直观查看主目录里最占空间的文件夹和超大单文件。",
                    estimatedBytes: 0,
                    itemCount: 0,
                    actionTitle: "浏览个人主目录",
                    destination: .diskAnalyzerHome
                )
            )
        }

        // 9. APFS purgeable space disclosure
        let totalBytes = volume?.totalBytes ?? 0
        let availableBytes = volume?.availableBytes ?? 0
        let usedBytes = volume?.usedBytes ?? max(0, totalBytes - availableBytes)
        let purgeableBytes = volume?.purgeableDisclosure?.purgeableDeltaBytes ?? 0
        if purgeableBytes >= 1_000_000_000 {
            recommendations.append(
                SpaceSavingRecommendation(
                    id: "apfs-purgeable-disclosure",
                    tier: .accountingDisclosure,
                    badge: "APFS",
                    title: "macOS 系统预留的可自动回收空间（无需手动清理）",
                    summary: "包含系统本地时间机器快照与临时缓存；当你拷贝大文件空间不够时，macOS 会自动腾出这部分空间。",
                    estimatedBytes: purgeableBytes,
                    itemCount: 1,
                    actionTitle: "查看整盘空间",
                    destination: .diskAnalyzerVolume
                )
            )
        }

        recommendations.sort { lhs, rhs in
            let tierOrder: (SpaceSavingTier) -> Int = { tier in
                switch tier {
                case .safeRebuildable: return 0
                case .reviewableAssets: return 1
                case .accountingDisclosure: return 2
                }
            }
            let lt = tierOrder(lhs.tier)
            let rt = tierOrder(rhs.tier)
            if lt != rt { return lt < rt }
            if lhs.estimatedBytes != rhs.estimatedBytes {
                return lhs.estimatedBytes > rhs.estimatedBytes
            }
            return lhs.id < rhs.id
        }

        // Prioritize high-impact mystery items & hidden leftovers, sorted largest first within each tier
        heavyDecisions.sort { lhs, rhs in
            let priority: (SpaceSavingHeavyDecisionKind) -> Int = { kind in
                switch kind {
                case .orphanedAppSupport, .individualLocalModel, .containerVirtualDisk, .xcodeSimulatorRuntime:
                    return 0
                case .dormantLocalModels, .reviewDownloadsAndArchives, .extraSystemData:
                    return 1
                case .largeApplications:
                    return 2
                }
            }
            let lp = priority(lhs.kind)
            let rp = priority(rhs.kind)
            if lp != rp { return lp < rp }
            if lhs.allocatedBytes != rhs.allocatedBytes {
                return lhs.allocatedBytes > rhs.allocatedBytes
            }
            return lhs.id < rhs.id
        }

        let safePlan = SpaceSavingSafeCleanupPlan(
            recommendedCleanupCount: recommendedCleanup.count,
            recommendedCleanupBytes: recommendedCleanupBytes,
            agentSafeCacheBytes: agentSafeCacheBytes,
            agentSafeCacheProviderNames: agentSafeCacheProviderNames,
            dockerSafeBytes: dockerSafeBytes,
            simulatorSafeBytes: simSafeBytes,
            simulatorTrashableCacheBytes: simTrashableCacheBytes,
            orphanModelBlobCount: orphanBlobCount,
            orphanModelBlobBytes: orphanBlobBytes,
            codeSignCloneCount: codeSignCloneCount,
            codeSignCloneBytes: codeSignCloneBytes,
            codeSignCloneAppNames: codeSignCloneAppNames,
            projectBuildCacheCount: projectBuildCacheCount,
            projectBuildCacheBytes: projectBuildCacheBytes,
            projectBuildCacheProjectNames: projectBuildCacheProjectNames,
            readyNativeTools: readyTools.map(\.tool)
        )

        return SpaceSavingAdvisorReport(
            generatedAt: now,
            volumeTotalBytes: totalBytes,
            volumeUsedBytes: usedBytes,
            volumeAvailableBytes: availableBytes,
            apfsPurgeableBytes: purgeableBytes,
            safeImmediateBytes: safeImmediateBytes,
            reviewableAssetBytes: reviewableAssetBytes,
            readyNativeToolCount: readyTools.count,
            recommendations: recommendations,
            safeCleanupPlan: safePlan,
            safeTrapHighlights: safeTrapHighlights,
            agentSlimming: agentSlimming,
            heavyDecisions: heavyDecisions,
            trashEvidence: hiddenTraps?.trashEvidence ?? TrashPendingSpaceEvidence(),
            protectedHotArtifactsSummary: protectedHotArtifactsSummary,
            storageSlimming: storageSlimming,
            isFastSummary: isFastSummary
        )
    }

    private struct ReviewCleanupPresentation {
        let recommendationTitle: String
        let recommendationSummary: String
        let decisionTitle: String
        let whatIsIt: String
        let fallbackClue: String
        let deletionImpact: String
    }

    private static func reviewCleanupPresentation(for dominantKind: CleanupKind?) -> ReviewCleanupPresentation {
        switch dominantKind {
        case .developer, .xcodeArchive:
            return ReviewCleanupPresentation(
                recommendationTitle: "复核开发工具缓存与 Xcode 历史归档",
                recommendationSummary: "含 Xcode 历史归档、调试符号支持或开发工具缓存（活跃在用工具链已自动保护），确认后再移入废纸篓。",
                decisionTitle: "开发工具缓存与历史打包归档",
                whatIsIt: "Xcode 历史发布归档、设备调试符号或闲置开发工具缓存（正在使用的工具链版本已被自动排除）。",
                fallbackClue: "位于 ~/Library/Developer 与开发缓存目录中",
                deletionImpact: "历史归档与旧符号移除后不影响现有源码；需要时 Xcode 会重新生成或下载。"
            )
        case .packageManager:
            return ReviewCleanupPresentation(
                recommendationTitle: "复核包管理器历史下载缓存",
                recommendationSummary: "含 npm、SwiftPM、Cargo、pip 或 Yarn 等包管理器静置下载缓存，确认后再移入废纸篓。",
                decisionTitle: "包管理器历史下载缓存",
                whatIsIt: "包管理器在安装依赖时留存的压缩包与注册表缓存，不含项目源码。",
                fallbackClue: "位于本机包管理器缓存目录中",
                deletionImpact: "清理不会卸载已安装依赖，下次安装同版本包时可重新拉取。"
            )
        case .logs:
            return ReviewCleanupPresentation(
                recommendationTitle: "复核历史大体积应用日志",
                recommendationSummary: "含长期累积的旧应用与服务日志文件，确认无需排障后再移入废纸篓。",
                decisionTitle: "历史大体积应用日志",
                whatIsIt: "应用或后台服务长期写入的历史运行日志与诊断记录。",
                fallbackClue: "位于 ~/Library/Logs 目录中",
                deletionImpact: "移除历史日志不影响软件运行与个人数据，清空废纸篓前可随时还原。"
            )
        case .appCache, .leftover:
            return ReviewCleanupPresentation(
                recommendationTitle: "复核应用大体积缓存与卸载残留",
                recommendationSummary: "含静置的应用缓存与潜在卸载残留文件，确认后再移入废纸篓。",
                decisionTitle: "应用缓存与历史残留文件",
                whatIsIt: "桌面软件在 Library/Caches 或相关目录留下的长期静置缓存文件。",
                fallbackClue: "位于 ~/Library/Caches 目录中",
                deletionImpact: "应用需要时会自动重建缓存；建议确认后再移入废纸篓。"
            )
        default:
            return ReviewCleanupPresentation(
                recommendationTitle: "复核下载目录安装包、归档与重复文件",
                recommendationSummary: "含下载目录旧 .dmg/.pkg 安装包、Xcode 打包归档或重复文件，确认后再移入废纸篓。",
                decisionTitle: "下载目录旧安装包、归档与重复文件",
                whatIsIt: "以前下载软件留下的安装包（.dmg / .pkg / .zip）、历史打包归档或重复文件。",
                fallbackClue: "位于下载目录与开发归档中",
                deletionImpact: "软件装好后安装包即可删除；建议打开清单扫一眼再移入废纸篓。"
            )
        }
    }
}

import Foundation

public enum AgentCleanupEntrySurface: String, Codable, Equatable, Sendable {
    case spaceRecommendation
    case agentWorkspaceDetail
}

public enum AgentCacheEligibilityDecision: Equatable, Sendable {
    case eligibleForTrash
    case eligibleForRecoveryPointArchive
    case excludedActiveLock(reason: String)
    case requiresAgentWorkspaceDetail(reason: String)

    public var isEligible: Bool {
        switch self {
        case .eligibleForTrash, .eligibleForRecoveryPointArchive:
            return true
        case .excludedActiveLock, .requiresAgentWorkspaceDetail:
            return false
        }
    }
}

/// Distinguishes Trash recovery records from Assistant recovery-point archives.
public enum AgentCleanupRecoveryReference: Codable, Equatable, Hashable, Sendable {
    case trashLedger(executionRecordID: String)
    case assistantRecoveryPoint(recoveryPointID: String)
}

/// Shared eligibility rules for AI assistant cache cleanup across both Recommendations
/// and the AI Assistant workspace detail page.
public enum AgentCacheEligibilityEvaluator {
    public static func evaluate(
        provider: AgentWorkspaceProvider,
        artifactKind: AgentArtifactKind,
        hasActiveSessionLock: Bool,
        isProcessLocked: Bool,
        entrySurface: AgentCleanupEntrySurface
    ) -> AgentCacheEligibilityDecision {
        if hasActiveSessionLock || isProcessLocked {
            return .excludedActiveLock(
                reason: CoreText.format("%@ 当前存在活跃会话或进程锁，已统一排除该目录。", "\(provider.displayName)")
            )
        }

        let isSafeCacheSubset = SpaceSavingAdvisor.safeAgentCacheKinds.contains(artifactKind)
        switch entrySurface {
        case .spaceRecommendation:
            if isSafeCacheSubset {
                return .eligibleForTrash
            }
            return .requiresAgentWorkspaceDetail(
                reason: "归档、会话数据或需创建恢复点的范围仅允许在 AI 助手页复核执行。"
            )
        case .agentWorkspaceDetail:
            return isSafeCacheSubset ? .eligibleForTrash : .eligibleForRecoveryPointArchive
        }
    }
}

public enum DeveloperToolSurfaceActionKind: String, CaseIterable, Codable, Hashable, Sendable {
    case moveRebuildableCacheToTrash
    case pruneNativePackageManagerCache
    case pruneDockerBuildCache
    case removeSimulatorRuntimeImage
    case moveStoppedVirtualDiskToTrash

    public var consequence: ExecutionConsequenceKind {
        switch self {
        case .moveRebuildableCacheToTrash, .moveStoppedVirtualDiskToTrash:
            return .moveToTrash
        case .pruneNativePackageManagerCache, .pruneDockerBuildCache:
            return .irreversibleNativeCommand
        case .removeSimulatorRuntimeImage:
            return .reDownloadRequired
        }
    }

    public var recoveryPromiseSummary: String {
        switch self {
        case .moveRebuildableCacheToTrash, .moveStoppedVirtualDiskToTrash:
            return "移入废纸篓，清空前可原位放回"
        case .pruneNativePackageManagerCache, .pruneDockerBuildCache:
            return "调用官方命令行回收缓存，无法自动放回"
        case .removeSimulatorRuntimeImage:
            return "移除模拟器系统镜像，后续使用需重新下载"
        }
    }
}

public struct DeveloperToolPlannedAction: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let toolName: String
    public let actionKind: DeveloperToolSurfaceActionKind
    public let targetPath: String?
    public let estimatedBytes: Int64

    public var consequence: ExecutionConsequenceKind {
        actionKind.consequence
    }

    public init(
        id: String,
        toolName: String,
        actionKind: DeveloperToolSurfaceActionKind,
        targetPath: String? = nil,
        estimatedBytes: Int64
    ) {
        self.id = id
        self.toolName = toolName
        self.actionKind = actionKind
        self.targetPath = targetPath
        self.estimatedBytes = max(0, estimatedBytes)
    }
}

public struct DeveloperToolConfirmationGroup: Equatable, Sendable {
    public let consequence: ExecutionConsequenceKind
    public let actions: [DeveloperToolPlannedAction]
    public let recoveryPromiseSummary: String

    public var totalEstimatedBytes: Int64 {
        actions.reduce(Int64(0)) { $0 + $1.estimatedBytes }
    }

    public init(
        consequence: ExecutionConsequenceKind,
        actions: [DeveloperToolPlannedAction],
        recoveryPromiseSummary: String
    ) {
        self.consequence = consequence
        self.actions = actions
        self.recoveryPromiseSummary = recoveryPromiseSummary
    }
}

/// Ensures every developer-tool confirmation sheet carries a single recovery promise
/// and inspecting Docker in System Data never pre-selects whole virtual disks.
public enum DeveloperToolConfirmationPolicy {
    public static func splitByRecoveryPromise(
        _ actions: [DeveloperToolPlannedAction]
    ) -> [DeveloperToolConfirmationGroup] {
        var orderedKinds: [ExecutionConsequenceKind] = []
        for action in actions where !orderedKinds.contains(action.consequence) {
            orderedKinds.append(action.consequence)
        }
        return orderedKinds.map { kind in
            let subset = actions.filter { $0.consequence == kind }
            let promise = subset.first?.actionKind.recoveryPromiseSummary ?? ""
            return DeveloperToolConfirmationGroup(
                consequence: kind,
                actions: subset,
                recoveryPromiseSummary: promise
            )
        }
    }

    public static func validateSingleRecoveryPromise(_ actions: [DeveloperToolPlannedAction]) throws {
        let consequences = Set(actions.map(\.consequence))
        if consequences.count > 1 {
            throw ExecutionPlanGuardError.mixedRecoveryPromisesInSingleConfirmation(Array(consequences))
        }
    }

    /// Inspecting Docker / container storage from Disk Browser or System Data is read-only
    /// navigation and must never pre-select any virtual disk for deletion.
    public static func initialSelectionWhenInspectingContainerStorage(
        availableVirtualDiskIDs: [String]
    ) -> Set<String> {
        _ = availableVirtualDiskIDs
        return []
    }
}

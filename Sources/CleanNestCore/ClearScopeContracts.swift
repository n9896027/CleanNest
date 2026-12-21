import Foundation

/// Precisely scoped data domains for clear and reset actions.
/// Invariant: clearing one domain never mutates sibling domains, recovery points,
/// Trash contents, or execution recovery ledgers.
public enum DataClearScopeDomain: String, CaseIterable, Codable, Hashable, Sendable {
    case activitySummary
    case lifetimeTotals
    case evolutionLearning
    case metricHistory
    case incidentSnapshots
    case factorySettingsReset

    public var displayTitleKey: String {
        switch self {
        case .activitySummary: return "活动摘要"
        case .lifetimeTotals: return "累计成果"
        case .evolutionLearning: return "清理偏好学习记录"
        case .metricHistory: return "系统监测历史采样"
        case .incidentSnapshots: return "异常快照"
        case .factorySettingsReset: return "恢复默认设置"
        }
    }
}

/// Preserved recovery and user-data domains explicitly disclosed before confirmation.
public enum PreservedDataDomain: String, CaseIterable, Codable, Hashable, Sendable {
    case cleanupRecoveryLedger
    case assistantRecoveryPoints
    case trashFiles
    case activitySummary
    case lifetimeTotals
    case evolutionLearning
    case metricHistory
    case incidentSnapshots
    case userFiles
}

public struct AffectedManagedService: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let serviceName: String
    public let impactDescription: String

    public init(id: String, serviceName: String, impactDescription: String) {
        self.id = id
        self.serviceName = serviceName
        self.impactDescription = impactDescription
    }
}

public struct DataClearConfirmationPlan: Equatable, Sendable {
    public let targetDomain: DataClearScopeDomain
    public let affectedItemCount: Int
    public let preservedDomains: [PreservedDataDomain]
    public let irreversibleSummary: String
    public let servicesToStop: [AffectedManagedService]

    public var requiresServiceStopDisclosure: Bool {
        !servicesToStop.isEmpty
    }

    public init(
        targetDomain: DataClearScopeDomain,
        affectedItemCount: Int,
        preservedDomains: [PreservedDataDomain],
        irreversibleSummary: String,
        servicesToStop: [AffectedManagedService] = []
    ) {
        self.targetDomain = targetDomain
        self.affectedItemCount = max(0, affectedItemCount)
        self.preservedDomains = preservedDomains
        self.irreversibleSummary = irreversibleSummary
        self.servicesToStop = servicesToStop
    }
}

public struct DataDomainStateSnapshot: Equatable, Sendable {
    public var activitySummaryCount: Int
    public var lifetimeTotalsCount: Int
    public var evolutionLearningCount: Int
    public var metricHistoryCount: Int
    public var incidentSnapshotsCount: Int
    public var cleanupRecoveryLedgerCount: Int
    public var assistantRecoveryPointCount: Int
    public var trashFileCount: Int
    public var managedLocalModelRunning: Bool
    public var backgroundAutopilotRunning: Bool

    public init(
        activitySummaryCount: Int = 0,
        lifetimeTotalsCount: Int = 0,
        evolutionLearningCount: Int = 0,
        metricHistoryCount: Int = 0,
        incidentSnapshotsCount: Int = 0,
        cleanupRecoveryLedgerCount: Int = 0,
        assistantRecoveryPointCount: Int = 0,
        trashFileCount: Int = 0,
        managedLocalModelRunning: Bool = false,
        backgroundAutopilotRunning: Bool = false
    ) {
        self.activitySummaryCount = max(0, activitySummaryCount)
        self.lifetimeTotalsCount = max(0, lifetimeTotalsCount)
        self.evolutionLearningCount = max(0, evolutionLearningCount)
        self.metricHistoryCount = max(0, metricHistoryCount)
        self.incidentSnapshotsCount = max(0, incidentSnapshotsCount)
        self.cleanupRecoveryLedgerCount = max(0, cleanupRecoveryLedgerCount)
        self.assistantRecoveryPointCount = max(0, assistantRecoveryPointCount)
        self.trashFileCount = max(0, trashFileCount)
        self.managedLocalModelRunning = managedLocalModelRunning
        self.backgroundAutopilotRunning = backgroundAutopilotRunning
    }
}

public enum DataClearScopePlanner {
    public static func makePlan(
        for domain: DataClearScopeDomain,
        snapshot: DataDomainStateSnapshot
    ) -> DataClearConfirmationPlan {
        switch domain {
        case .activitySummary:
            return DataClearConfirmationPlan(
                targetDomain: domain,
                affectedItemCount: snapshot.activitySummaryCount,
                preservedDomains: [
                    .cleanupRecoveryLedger,
                    .assistantRecoveryPoints,
                    .trashFiles,
                    .lifetimeTotals,
                    .evolutionLearning,
                    .metricHistory,
                    .incidentSnapshots,
                    .userFiles
                ],
                irreversibleSummary: "仅清空活动摘要列表，无法撤销；清理恢复账本、助手恢复点与废纸篓文件不受影响。"
            )
        case .lifetimeTotals:
            return DataClearConfirmationPlan(
                targetDomain: domain,
                affectedItemCount: snapshot.lifetimeTotalsCount,
                preservedDomains: [
                    .cleanupRecoveryLedger,
                    .assistantRecoveryPoints,
                    .trashFiles,
                    .activitySummary,
                    .evolutionLearning,
                    .metricHistory,
                    .incidentSnapshots,
                    .userFiles
                ],
                irreversibleSummary: "仅归零累计统计数字，无法撤销；历史活动明细与所有恢复账本保持原样。"
            )
        case .evolutionLearning:
            return DataClearConfirmationPlan(
                targetDomain: domain,
                affectedItemCount: snapshot.evolutionLearningCount,
                preservedDomains: [
                    .cleanupRecoveryLedger,
                    .assistantRecoveryPoints,
                    .trashFiles,
                    .activitySummary,
                    .lifetimeTotals,
                    .metricHistory,
                    .incidentSnapshots,
                    .userFiles
                ],
                irreversibleSummary: "仅清除本机清理偏好与建议反馈记录，不影响活动记录、恢复账本或文件。"
            )
        case .metricHistory:
            return DataClearConfirmationPlan(
                targetDomain: domain,
                affectedItemCount: snapshot.metricHistoryCount,
                preservedDomains: [
                    .cleanupRecoveryLedger,
                    .assistantRecoveryPoints,
                    .trashFiles,
                    .activitySummary,
                    .lifetimeTotals,
                    .evolutionLearning,
                    .incidentSnapshots,
                    .userFiles
                ],
                irreversibleSummary: "仅删除本机监测趋势采样数据，不影响异常快照、活动记录或恢复账本。"
            )
        case .incidentSnapshots:
            return DataClearConfirmationPlan(
                targetDomain: domain,
                affectedItemCount: snapshot.incidentSnapshotsCount,
                preservedDomains: [
                    .cleanupRecoveryLedger,
                    .assistantRecoveryPoints,
                    .trashFiles,
                    .activitySummary,
                    .lifetimeTotals,
                    .evolutionLearning,
                    .metricHistory,
                    .userFiles
                ],
                irreversibleSummary: "仅清空异常时刻快照，不影响趋势采样、活动记录或恢复账本。"
            )
        case .factorySettingsReset:
            var servicesToStop: [AffectedManagedService] = []
            if snapshot.managedLocalModelRunning {
                servicesToStop.append(
                    AffectedManagedService(
                        id: "managed-local-model",
                        serviceName: "应用启动的本机模型服务",
                        impactDescription: "恢复默认设置将停止由 CleanNest 启动的本机模型实例。"
                    )
                )
            }
            if snapshot.backgroundAutopilotRunning {
                servicesToStop.append(
                    AffectedManagedService(
                        id: "pro-autopilot-loop",
                        serviceName: "后台自动管理巡检",
                        impactDescription: "恢复默认设置将暂停已开启的后台定时巡检任务。"
                    )
                )
            }
            return DataClearConfirmationPlan(
                targetDomain: domain,
                affectedItemCount: servicesToStop.count,
                preservedDomains: [
                    .cleanupRecoveryLedger,
                    .assistantRecoveryPoints,
                    .trashFiles,
                    .userFiles
                ],
                irreversibleSummary: "将恢复应用默认偏好设置并停止列出的自管服务；用户文件、废纸篓与恢复账本保持不动。",
                servicesToStop: servicesToStop
            )
        }
    }

    /// Applies a clear plan to a domain snapshot only when `confirmed == true`.
    /// Guarantees single-domain isolation and zero side effects on cancellation.
    public static func apply(
        _ plan: DataClearConfirmationPlan,
        confirmed: Bool,
        to snapshot: DataDomainStateSnapshot
    ) -> DataDomainStateSnapshot {
        guard confirmed else {
            return snapshot
        }
        var updated = snapshot
        switch plan.targetDomain {
        case .activitySummary:
            updated.activitySummaryCount = 0
        case .lifetimeTotals:
            updated.lifetimeTotalsCount = 0
        case .evolutionLearning:
            updated.evolutionLearningCount = 0
        case .metricHistory:
            updated.metricHistoryCount = 0
        case .incidentSnapshots:
            updated.incidentSnapshotsCount = 0
        case .factorySettingsReset:
            updated.managedLocalModelRunning = false
            updated.backgroundAutopilotRunning = false
        }
        return updated
    }
}

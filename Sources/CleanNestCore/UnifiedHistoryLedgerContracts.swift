import Foundation

public enum UnifiedHistorySource: String, Codable, Equatable, Hashable, Sendable {
    case cleanupLedger
    case systemMaintenance
    case activitySummary
    case proAutopilot
    case assistantRecoveryPoint
}

public enum HistoryRecoveryCapability: Codable, Equatable, Hashable, Sendable {
    case restoreFromTrash(executionRecordID: String, restorableItemCount: Int)
    case restoreAssistantRecoveryPoint(recoveryPointID: String)
    case reopenSessionApplications(sessionID: String)
    case inspectionEvidenceOnly(reason: String)
    case notRecordedInLedger(reason: String)

    public var supportsDirectRestoreAction: Bool {
        switch self {
        case .restoreFromTrash(_, let count):
            return count > 0
        case .restoreAssistantRecoveryPoint, .reopenSessionApplications:
            return true
        case .inspectionEvidenceOnly, .notRecordedInLedger:
            return false
        }
    }
}

public struct UnifiedHistoryRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let operationID: String
    public let source: UnifiedHistorySource
    public let timestamp: Date
    public let title: String
    public let summary: String
    public let batchStatus: ExecutionBatchStatus
    public let affectedItemCount: Int
    public let movedOrEstimatedBytes: Int64
    public let measuredFreeDeltaBytes: Int64?
    public let recoveryCapability: HistoryRecoveryCapability

    public init(
        id: String,
        operationID: String,
        source: UnifiedHistorySource,
        timestamp: Date,
        title: String,
        summary: String,
        batchStatus: ExecutionBatchStatus,
        affectedItemCount: Int,
        movedOrEstimatedBytes: Int64,
        measuredFreeDeltaBytes: Int64? = nil,
        recoveryCapability: HistoryRecoveryCapability
    ) {
        self.id = id
        self.operationID = operationID
        self.source = source
        self.timestamp = timestamp
        self.title = title
        self.summary = summary
        self.batchStatus = batchStatus
        self.affectedItemCount = max(0, affectedItemCount)
        self.movedOrEstimatedBytes = max(0, movedOrEstimatedBytes)
        self.measuredFreeDeltaBytes = measuredFreeDeltaBytes
        self.recoveryCapability = recoveryCapability
    }
}

public enum AutopilotLedgerResolution: Equatable, Sendable {
    case linkedToCleanupRecord(recordID: String)
    case notRecordedInLedger(reason: String)
}

/// Aggregates Cleanup Execution Ledger, Maintenance PID records, Activity timeline entries,
/// and Pro Autopilot summaries under a single History & Recovery view model.
/// Invariant: clearing activity summaries never deletes persisted cleanup ledger or recovery point records.
public enum UnifiedHistoryAggregator {
    public static func resolveAutopilotLedgerLink(
        run: ProAutopilotRunSummary,
        cleanupRecords: [CleanupExecutionRecord]
    ) -> AutopilotLedgerResolution {
        if run.trashedItemCount == 0 {
            return .notRecordedInLedger(reason: "本次自动检查未移动文件，未生成废纸篓恢复账本。")
        }
        guard let recordID = run.executionRecordID, !recordID.isEmpty else {
            return .notRecordedInLedger(reason: "未关联到已持久化的清理恢复账本（写账失败或未生成精确账本编号）。")
        }
        if let exact = cleanupRecords.first(where: { $0.id == recordID }) {
            return .linkedToCleanupRecord(recordID: exact.id)
        }
        return .notRecordedInLedger(reason: CoreText.format("未在恢复账本中找到编号为 %@ 的记录（可能已被移除或归档）。", "\(recordID)"))
    }

    public static func aggregate(
        activities: [ActivityEntry],
        cleanupRecords: [CleanupExecutionRecord],
        maintenanceRecords: [MaintenanceRunRecord],
        autopilotRuns: [ProAutopilotRunSummary],
        liveCounts: [String: Int]? = nil,
        assistantRecoveryPoints: [(id: String, title: String, createdAt: Date, bytes: Int64)] = []
    ) -> [UnifiedHistoryRecord] {
        var records: [UnifiedHistoryRecord] = []
        var linkedCleanupIDs = Set<String>()

        for record in cleanupRecords {
            linkedCleanupIDs.insert(record.id)
            let receipt = ExecutionBatchReceipt(from: record)
            let restorableCount = liveCounts.map { $0[record.id] ?? 0 } ?? record.items.filter { $0.status == .movedToTrash }.count
            records.append(
                UnifiedHistoryRecord(
                    id: "cleanup-\(record.id)",
                    operationID: record.id,
                    source: .cleanupLedger,
                    timestamp: record.completedAt ?? record.startedAt,
                    title: "清理执行记录",
                    summary: CoreText.format("计划 %@ 项，成功移入废纸篓 %@ 项。", "\(receipt.totalPlannedCount)", "\(receipt.succeededCount)"),
                    batchStatus: receipt.status,
                    affectedItemCount: receipt.totalPlannedCount,
                    movedOrEstimatedBytes: record.movedBytes,
                    measuredFreeDeltaBytes: record.finalAPFSFreeBytesDelta ?? record.immediateAPFSFreeBytesDelta,
                    recoveryCapability: .restoreFromTrash(
                        executionRecordID: record.id,
                        restorableItemCount: restorableCount
                    )
                )
            )
        }

        for point in assistantRecoveryPoints {
            records.append(
                UnifiedHistoryRecord(
                    id: "assistant-rp-\(point.id)",
                    operationID: point.id,
                    source: .assistantRecoveryPoint,
                    timestamp: point.createdAt,
                    title: point.title,
                    summary: "AI 助手恢复点，可按原位置还原。",
                    batchStatus: .completed,
                    affectedItemCount: 1,
                    movedOrEstimatedBytes: point.bytes,
                    recoveryCapability: .restoreAssistantRecoveryPoint(recoveryPointID: point.id)
                )
            )
        }

        for run in maintenanceRecords {
            let status: ExecutionBatchStatus
            switch run.outcome {
            case .verifiedRecovered, .basicVerificationPassed:
                status = .completed
            case .notRecovered, .commandFailed:
                status = .failed
            case .inconclusive:
                status = .needsVerification
            }
            records.append(
                UnifiedHistoryRecord(
                    id: "maintenance-\(run.id.uuidString)",
                    operationID: run.id.uuidString,
                    source: .systemMaintenance,
                    timestamp: run.finishedAt,
                    title: run.action.displayName,
                    summary: run.summary,
                    batchStatus: status,
                    affectedItemCount: 1,
                    movedOrEstimatedBytes: 0,
                    recoveryCapability: .inspectionEvidenceOnly(reason: "系统会话维护仅保留前后 PID 复核凭据，无文件放回动作。")
                )
            )
        }

        for run in autopilotRuns {
            let link = resolveAutopilotLedgerLink(run: run, cleanupRecords: cleanupRecords)
            let capability: HistoryRecoveryCapability
            switch link {
            case .linkedToCleanupRecord(let recordID):
                capability = .restoreFromTrash(
                    executionRecordID: recordID,
                    restorableItemCount: liveCounts.map { $0[recordID] ?? 0 } ?? run.trashedItemCount
                )
            case .notRecordedInLedger(let reason):
                capability = .notRecordedInLedger(reason: reason)
            }
            records.append(
                UnifiedHistoryRecord(
                    id: "autopilot-\(run.id)",
                    operationID: run.id,
                    source: .proAutopilot,
                    timestamp: run.ranAt,
                    title: "Pro 自动管理记录",
                    summary: run.summary,
                    batchStatus: run.trashedItemCount > 0 || run.reapedOrphanCount > 0 ? .completed : .notExecuted,
                    affectedItemCount: run.trashedItemCount + run.reapedOrphanCount,
                    movedOrEstimatedBytes: run.trashedBytes,
                    recoveryCapability: capability
                )
            )
        }

        for entry in activities {
            if let execID = entry.executionID, linkedCleanupIDs.contains(execID) {
                continue
            }
            let status: ExecutionBatchStatus
            switch entry.outcome {
            case .success: status = .completed
            case .partial: status = .partial
            case .failed: status = .failed
            }
            records.append(
                UnifiedHistoryRecord(
                    id: "activity-\(entry.id.uuidString)",
                    operationID: entry.executionID ?? entry.id.uuidString,
                    source: .activitySummary,
                    timestamp: entry.date,
                    title: entry.title,
                    summary: entry.detail,
                    batchStatus: status,
                    affectedItemCount: entry.affectedItems,
                    movedOrEstimatedBytes: entry.bytes,
                    measuredFreeDeltaBytes: entry.cleanupResult?.apfsFreeBytesDelta,
                    recoveryCapability: .inspectionEvidenceOnly(reason: "仅作活动摘要记录；具体恢复以对应账本或恢复点为准。")
                )
            )
        }

        return records.sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp > rhs.timestamp
            }
            return lhs.id < rhs.id
        }
    }
}

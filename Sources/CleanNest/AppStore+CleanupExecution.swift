import Foundation
import CleanNestCore

@MainActor
extension AppStore {
    func publishLedger(_ result: LedgerRevision) {
        guard result.generation > ledgerGeneration else { return }
        ledgerGeneration = result.generation
        let changed = ledgerPresence != result.presence
        ledgerPresence = result.presence
        if cleanupExecutionLedger != result.snapshot { cleanupExecutionLedger = result.snapshot }
        if cleanupExecutionLedgerDiagnostic != result.diagnostic { cleanupExecutionLedgerDiagnostic = result.diagnostic }
        if changed { cleanupLedgerRefreshToken = UUID() }
    }

    func loadCleanupExecutionLedger() {
        Task { publishLedger(await ledgerWorker.read(reload: true)) }
    }

    func beginCleanupExecution(candidates: [CleanupCandidate]) async -> CleanupExecutionRecord? {
        guard !ledgerWriteInFlight, cleanupRestoringItemID == nil, cleanupRestoringRecordID == nil else { return nil }
        ledgerWriteInFlight = true
        let (record, result) = await ledgerWorker.begin(candidates)
        publishLedger(result)
        if record == nil {
            ledgerWriteInFlight = false
            phase = .failed(result.diagnostic ?? CNL10n.string("账本需要复核"))
        }
        return record
    }

    func completeCleanupExecution(_ record: CleanupExecutionRecord, outcomes: [TrashOutcome]) async -> (CleanupExecutionRecord, saved: Bool) {
        let (completed, result) = await ledgerWorker.complete(record, outcomes: outcomes)
        publishLedger(result)
        ledgerWriteInFlight = false
        refreshDiskCapacity()
        return (completed, result.saved)
    }

    @discardableResult
    func warnUnrecordedCleanup(_ record: CleanupExecutionRecord, title: String) -> String {
        let count = record.items.filter { $0.status == .movedToTrash }.count
        let message = CNL10n.format(
            "共计划 %d 项，已将 %d 项（%@）移入废纸篓，另有 %d 项未成功；且恢复账本未能保存，请直接前往废纸篓核对。",
            record.items.count, count, CleanNestFormatting.bytes(record.movedBytes), record.items.count - count)
        phase = .warning(message)
        lastTechnicalDetail = cleanupExecutionLedgerDiagnostic ?? message
        addActivity(title: title, detail: message, outcome: .partial, affectedItems: count,
                    bytes: record.movedBytes, category: .cleanup,
                    cleanupResult: CleanupActivityResult(candidateBytes: record.candidateBytes,
                        trashedBytes: record.movedBytes, apfsFreeBytesDelta: record.immediateAPFSFreeBytesDelta),
                    executionID: nil)
        return message
    }

    func refreshCleanupExecutionLedgerPresence() {
        guard !demoMode else { return }
        Task { publishLedger(await ledgerWorker.read()) }
    }

    func openCleanupExecutionLedger(recordID: String) {
        requestedCleanupLedgerRecordID = recordID
        refreshCleanupExecutionLedgerPresence()
        selection = .cleanup
    }

    private var ledgerBusy: Bool {
        ledgerWriteInFlight || cleanupRestoringItemID != nil || cleanupRestoringRecordID != nil || isWorking
    }

    func dismissCleanupExecutionRecord(recordID: String) {
        guard !ledgerBusy, !demoMode else { return }
        ledgerWriteInFlight = true
        Task {
            publishLedger(await ledgerWorker.dismiss(recordID))
            ledgerWriteInFlight = false
        }
    }

    func pruneEmptiedCleanupExecutionRecords() {
        guard !ledgerBusy, !demoMode else { return }
        ledgerWriteInFlight = true
        Task {
            let (removed, result) = await ledgerWorker.prune()
            publishLedger(result)
            ledgerWriteInFlight = false
            if removed > 0 && result.saved {
                phase = .success(CNL10n.format("已移除 %d 条废纸篓已清空的历史记录", removed))
            }
        }
    }

    func restoreCleanupExecutionItem(recordID: String, itemID: String) async {
        guard !demoMode, !ledgerBusy else { return }
        guard let record = cleanupExecutionLedger.records.first(where: { $0.id == recordID }),
              let item = record.items.first(where: { $0.id == itemID }) else {
            phase = .failed("恢复记录已变化，请重新打开执行账本")
            return
        }
        cleanupRestoringItemID = itemID
        defer { cleanupRestoringItemID = nil }
        phase = .executing(CNL10n.format("正在复核并恢复“%@”…", item.name))
        await workspaceValidationTask?.value
        let updated = await ledgerWorker.restore(item, roots: optedInWorkspaceRoots)
        let result = await ledgerWorker.update(record.updatingItem(updated), replacing: record)
        publishLedger(result)
        restoreReceipt = RestoreReceipt(record: record.id, itemIDs: [item.id],
                                        restored: updated.status == .restored ? 1 : 0, saved: result.saved)

        if updated.status == .restored {
            refreshDiskCapacity()
            if spaceAdvisorReport != nil {
                recomputeSpaceSavingAdvisorReport()
            } else {
                scheduleWidgetSnapshotSync()
            }
            phase = .success(CNL10n.format("已恢复“%@”", item.name))
            addActivity(
                title: "恢复清理项目",
                detail: CNL10n.format("已将“%@”按身份复核放回原位置。", item.name),
                outcome: .success,
                affectedItems: 1,
                bytes: item.candidateAllocatedBytes,
                category: .other,
                executionID: result.saved ? record.id : nil
            )
        } else {
            phase = .failed(updated.errorDescription ?? "未能恢复项目")
            lastTechnicalDetail = CNL10n.format(
                "执行：%@\n项目：%@\n源路径：%@\n废纸篓目标：%@\n状态：%@",
                record.id,
                item.name,
                item.sourceURL.path,
                item.trashURL?.path ?? "未知",
                updated.status.rawValue
            )
        }
    }

    func restoreAllCleanupExecutionItems(recordID: String) async {
        guard !demoMode, !ledgerBusy else { return }
        guard var record = cleanupExecutionLedger.records.first(where: { $0.id == recordID }) else {
            phase = .failed("恢复记录已变化，请重新打开执行账本")
            return
        }
        cleanupRestoringRecordID = recordID
        defer { cleanupRestoringRecordID = nil }
        let original = record
        let targets = await ledgerWorker.targets(record)
        guard !targets.isEmpty else {
            refreshCleanupExecutionLedgerPresence()
            phase = .failed("该次执行中已没有仍在废纸篓里的可恢复项目")
            return
        }
        phase = .executing(CNL10n.format("正在批量复核并恢复 %d 项…", targets.count))
        await workspaceValidationTask?.value
        let roots = optedInWorkspaceRoots
        var restoredCount = 0
        var restoredBytes: Int64 = 0
        var failedCount = 0

        for item in targets {
            cleanupRestoringItemID = item.id
            let updated = await ledgerWorker.restore(item, roots: roots)
            record = record.updatingItem(updated)

            if updated.status == .restored {
                restoredCount += 1
                restoredBytes += item.candidateAllocatedBytes
            } else {
                failedCount += 1
            }
        }
        cleanupRestoringItemID = nil
        let result = await ledgerWorker.update(record, replacing: original)
        publishLedger(result)
        restoreReceipt = RestoreReceipt(record: record.id, itemIDs: targets.map(\.id),
                                        restored: restoredCount, saved: result.saved)

        if failedCount == 0 {
            phase = .success(CNL10n.format("已恢复 %d 项到原位置", restoredCount))
            addActivity(
                title: "批量恢复清理项目",
                detail: CNL10n.format("已按身份复核恢复 %d 项（%@）。", restoredCount, CleanNestFormatting.bytes(restoredBytes)),
                outcome: .success,
                affectedItems: restoredCount,
                bytes: restoredBytes,
                category: .other,
                executionID: result.saved ? record.id : nil
            )
        } else {
            phase = .failed(CNL10n.format("已恢复 %d 项，%d 项未能恢复", restoredCount, failedCount))
            addActivity(
                title: "批量恢复清理项目",
                detail: CNL10n.format("已恢复 %d 项，另有 %d 项因路径冲突或已不在废纸篓未恢复。", restoredCount, failedCount),
                outcome: restoredCount > 0 ? .partial : .failed,
                affectedItems: restoredCount,
                bytes: restoredBytes,
                category: .other,
                executionID: result.saved ? record.id : nil
            )
        }
        if restoredCount > 0 {
            refreshDiskCapacity()
            if spaceAdvisorReport != nil {
                recomputeSpaceSavingAdvisorReport()
            } else {
                scheduleWidgetSnapshotSync()
            }
        }
    }

    func reconcileCleanupExecution(recordID: String) {
        guard !ledgerBusy, !demoMode else { return }
        ledgerWriteInFlight = true
        Task {
            defer { ledgerWriteInFlight = false }
            let result = await ledgerWorker.reconcile(recordID)
            publishLedger(result)
            guard result.saved, result.diagnostic == nil,
                  let updated = result.snapshot.records.first(where: { $0.id == recordID }) else { return }
            if updated.finalAPFSFreeBytesDelta == nil {
                phase = .success("记录中的废纸篓项目仍存在；最终释放量仍需等待清空后复核")
            } else {
                phase = .success("已记录清空废纸篓后的 APFS 观测增量；该数值包含同期系统变化，不作独占归因")
            }
        }
    }
}

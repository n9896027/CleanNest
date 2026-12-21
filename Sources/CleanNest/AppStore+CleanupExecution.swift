import Foundation
import CleanNestCore

@MainActor
extension AppStore {
    func loadCleanupExecutionLedger() {
        do {
            let result = try CleanupExecutionLedgerPersistence.load(
                from: CleanNestDataPaths.cleanupExecutionLedger()
            )
            cleanupExecutionLedger = result.snapshot
            cleanupExecutionLedgerDiagnostic = result.diagnostic
        } catch {
            cleanupExecutionLedger = CleanupExecutionLedgerSnapshot()
            cleanupExecutionLedgerDiagnostic = CNL10n.format(
                "执行账本无法读取；不会据此恢复任何文件：%@",
                error.localizedDescription
            )
        }
        cleanupLedgerRefreshToken = UUID()
    }

    func beginCleanupExecution(
        candidates: [CleanupCandidate],
        freeBytesBefore: Int64
    ) -> CleanupExecutionRecord {
        let record = CleanupExecutionRecord(
            candidates: candidates,
            freeBytesBefore: freeBytesBefore
        )
        cleanupExecutionLedger.insert(record)
        persistCleanupExecutionLedger()
        cleanupLedgerRefreshToken = UUID()
        return record
    }

    func completeCleanupExecution(
        _ record: CleanupExecutionRecord,
        outcomes: [TrashOutcome],
        freeBytesAfter: Int64?
    ) -> CleanupExecutionRecord {
        let completed = record.applying(
            outcomes: outcomes,
            trashDirectory: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".Trash", isDirectory: true),
            freeBytesAfter: freeBytesAfter
        )
        cleanupExecutionLedger.update(completed)
        lastCleanupLedgerPersisted = persistCleanupExecutionLedger()
        cleanupLedgerRefreshToken = UUID()
        return completed
    }

    @discardableResult
    func persistCleanupExecutionLedger() -> Bool {
        guard !demoMode else { return true }
        do {
            try CleanupExecutionLedgerPersistence.save(
                cleanupExecutionLedger,
                to: CleanNestDataPaths.cleanupExecutionLedger()
            )
            return true
        } catch {
            cleanupExecutionLedgerDiagnostic = CNL10n.format(
                "执行账本未能持久化；请保留技术详情，不要仅依赖恢复入口：%@",
                error.localizedDescription
            )
            return false
        }
    }

    func refreshCleanupExecutionLedgerPresence() {
        cleanupLedgerRefreshToken = UUID()
    }

    func openCleanupExecutionLedger(recordID: String) {
        requestedCleanupLedgerRecordID = recordID
        cleanupLedgerRefreshToken = UUID()
        selection = .cleanup
    }

    func dismissCleanupExecutionRecord(recordID: String) {
        cleanupExecutionLedger.remove(recordID: recordID)
        persistCleanupExecutionLedger()
        cleanupLedgerRefreshToken = UUID()
    }

    func pruneEmptiedCleanupExecutionRecords() {
        let removed = cleanupExecutionLedger.pruneCompletedWithoutRestorableItems()
        guard removed > 0 else { return }
        persistCleanupExecutionLedger()
        cleanupLedgerRefreshToken = UUID()
        phase = .success(CNL10n.format("已移除 %d 条废纸篓已清空的历史记录", removed))
    }

    func restoreCleanupExecutionItem(recordID: String, itemID: String) async {
        guard !demoMode, cleanupRestoringItemID == nil, cleanupRestoringRecordID == nil, !isWorking else { return }
        guard let record = cleanupExecutionLedger.records.first(where: { $0.id == recordID }),
              let item = record.items.first(where: { $0.id == itemID }) else {
            phase = .failed("恢复记录已变化，请重新打开执行账本")
            return
        }
        cleanupRestoringItemID = itemID
        defer { cleanupRestoringItemID = nil }
        phase = .executing(CNL10n.format("正在复核并恢复“%@”…", item.name))
        let service = CleanupRestoreService(optedInWorkspaceRoots: optedInWorkspaceRoots)
        let updated = await Task.detached(priority: .userInitiated) {
            service.restore(item)
        }.value
        cleanupExecutionLedger.update(record.updatingItem(updated))
        persistCleanupExecutionLedger()
        cleanupLedgerRefreshToken = UUID()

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
                executionID: record.id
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
        guard !demoMode, cleanupRestoringItemID == nil, cleanupRestoringRecordID == nil, !isWorking else { return }
        guard var record = cleanupExecutionLedger.records.first(where: { $0.id == recordID }) else {
            phase = .failed("恢复记录已变化，请重新打开执行账本")
            return
        }
        let targets = record.liveRestorableItems()
        guard !targets.isEmpty else {
            cleanupLedgerRefreshToken = UUID()
            phase = .failed("该次执行中已没有仍在废纸篓里的可恢复项目")
            return
        }
        cleanupRestoringRecordID = recordID
        defer { cleanupRestoringRecordID = nil }
        phase = .executing(CNL10n.format("正在批量复核并恢复 %d 项…", targets.count))
        let service = CleanupRestoreService(optedInWorkspaceRoots: optedInWorkspaceRoots)
        var restoredCount = 0
        var restoredBytes: Int64 = 0
        var failedCount = 0

        for item in targets {
            cleanupRestoringItemID = item.id
            let updated = await Task.detached(priority: .userInitiated) {
                service.restore(item)
            }.value
            record = record.updatingItem(updated)
            cleanupExecutionLedger.update(record)
            if updated.status == .restored {
                restoredCount += 1
                restoredBytes += item.candidateAllocatedBytes
            } else {
                failedCount += 1
            }
        }
        cleanupRestoringItemID = nil
        persistCleanupExecutionLedger()
        cleanupLedgerRefreshToken = UUID()

        if failedCount == 0 {
            phase = .success(CNL10n.format("已恢复 %d 项到原位置", restoredCount))
            addActivity(
                title: "批量恢复清理项目",
                detail: CNL10n.format("已按身份复核恢复 %d 项（%@）。", restoredCount, CleanNestFormatting.bytes(restoredBytes)),
                outcome: .success,
                affectedItems: restoredCount,
                bytes: restoredBytes,
                category: .other,
                executionID: record.id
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
                executionID: record.id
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
        guard let record = cleanupExecutionLedger.records.first(where: { $0.id == recordID }) else { return }
        guard let attributes = try? FileManager.default.attributesOfFileSystem(
            forPath: FileManager.default.homeDirectoryForCurrentUser.path
        ), let free = (attributes[.systemFreeSize] as? NSNumber)?.int64Value else {
            cleanupExecutionLedgerDiagnostic = "当前 APFS 可用空间未知，最终释放量保持未知。"
            return
        }
        let updated = record.confirmingFinalObservation(currentFreeBytes: free)
        cleanupExecutionLedger.update(updated)
        persistCleanupExecutionLedger()
        cleanupLedgerRefreshToken = UUID()
        if updated.finalAPFSFreeBytesDelta == nil {
            phase = .success("记录中的废纸篓项目仍存在；最终释放量仍需等待清空后复核")
        } else {
            phase = .success("已记录清空废纸篓后的 APFS 观测增量；该数值包含同期系统变化，不作独占归因")
        }
    }
}

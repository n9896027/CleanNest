import Foundation
import CleanNestCore
import CleanNestMutation

struct LedgerPresence: Equatable, Sendable {
    var items: [String: CleanupExecutionTrashPresence] = [:]
    var restorable: [CleanupExecutionItem] = []
    var emptied = 0
    var attention = 0
}

struct LedgerRevision: Sendable {
    let generation: UInt64
    let snapshot: CleanupExecutionLedgerSnapshot
    let presence: [String: LedgerPresence]
    let diagnostic: String?
    let saved: Bool
}

/// The ledger is a single atomic file. Serialize *all* IDs together, including
/// read/modify/write and the presence snapshot. No suspension inside a transaction.
actor CleanupLedgerWorker {
    private var snapshot = CleanupExecutionLedgerSnapshot()
    private var generation: UInt64 = 0
    private var loaded = false
    private var diagnostic: String?
    private var saved = true
    private let location: @Sendable () -> URL
    private let probe: @Sendable (CleanupExecutionItem) -> CleanupExecutionTrashPresence

    init(location: @escaping @Sendable () -> URL = { CleanNestDataPaths.cleanupExecutionLedger() },
         probe: @escaping @Sendable (CleanupExecutionItem) -> CleanupExecutionTrashPresence = { $0.liveTrashPresence() }) {
        self.location = location
        self.probe = probe
    }

    private func transact(_ change: CleanupLedgerTransactions.Change) -> Int {
        let result = CleanupLedgerTransactions.shared.transact(change, at: location())
        snapshot = result.snapshot
        saved = result.saved
        loaded = result.saved
        diagnostic = result.diagnostic.map {
            CNL10n.format("执行账本未能持久化；请保留技术详情，不要仅依赖恢复入口：%@", $0)
        }
        return result.removed
    }

    func read(reload: Bool = false) -> LedgerRevision {
        if !loaded || reload { _ = transact(.read) }
        return revision()
    }

    private func revision() -> LedgerRevision {
        generation &+= 1
        var summary: [String: LedgerPresence] = [:]
        for record in snapshot.records {
            var row = LedgerPresence()
            for item in record.items {
                let state = probe(item)
                row.items[item.id] = state
                switch state {
                case .inTrash: row.restorable.append(item)
                case .emptiedFromTrash: row.emptied += 1
                case .notMoved: row.attention += 1
                case .restored: break
                }
            }
            summary[record.id] = row
        }
        return LedgerRevision(generation: generation, snapshot: snapshot, presence: summary,
                              diagnostic: diagnostic, saved: loaded && saved)
    }

    func begin(_ candidates: [CleanupCandidate]) -> (CleanupExecutionRecord?, LedgerRevision) {
        let record = CleanupExecutionRecord(candidates: candidates, freeBytesBefore: AppStore.diskCapacity()?.free)
        _ = transact(.begin(record))
        return (saved ? record : nil, revision())
    }

    func complete(_ record: CleanupExecutionRecord, outcomes: [TrashOutcome]) -> (CleanupExecutionRecord, LedgerRevision) {
        let completed = record.applying(outcomes: outcomes,
            trashDirectory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true),
            freeBytesAfter: AppStore.diskCapacity()?.free)
        return (completed, update(completed, replacing: record))
    }

    // The initiating revision travels with the operation across every suspension.
    // A reload may already have published a different writer's result.
    func update(_ record: CleanupExecutionRecord, replacing previous: CleanupExecutionRecord) -> LedgerRevision {
        _ = transact(.update(record, replacing: previous))
        return revision()
    }

    func dismiss(_ id: String) -> LedgerRevision {
        _ = transact(.dismiss(id))
        return revision()
    }

    func prune() -> (Int, LedgerRevision) {
        let removed = transact(.prune)
        return (removed, revision())
    }

    func reconcile(_ id: String) -> LedgerRevision {
        guard loaded, let record = snapshot.records.first(where: { $0.id == id }) else { return revision() }
        guard let free = AppStore.diskCapacity()?.free else {
            diagnostic = CNL10n.string("当前 APFS 可用空间未知，最终释放量保持未知。")
            return revision()
        }
        return update(record.confirmingFinalObservation(currentFreeBytes: free), replacing: record)
    }

    func targets(_ record: CleanupExecutionRecord) -> [CleanupExecutionItem] {
        record.liveRestorableItems()
    }

    func restore(_ item: CleanupExecutionItem, roots: [URL]) -> CleanupExecutionItem {
        CleanupRestoreService(optedInWorkspaceRoots: roots).restore(item)
    }
}

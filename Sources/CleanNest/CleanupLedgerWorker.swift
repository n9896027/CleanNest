import Foundation
import CleanNestCore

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

    func read(reload: Bool = false) -> LedgerRevision {
        if !loaded || (reload && saved) {
            do {
                let result = try CleanupExecutionLedgerPersistence.load(from: location())
                snapshot = result.snapshot
                diagnostic = result.diagnostic
                loaded = result.diagnostic == nil
            } catch {
                loaded = false
                diagnostic = CNL10n.format("执行账本无法读取；不会据此恢复任何文件：%@", error.localizedDescription)
            }
        }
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

    private func persist() -> LedgerRevision {
        do {
            try CleanupExecutionLedgerPersistence.save(snapshot, to: location())
            if !saved { diagnostic = nil }
            saved = true
        } catch {
            saved = false
            diagnostic = CNL10n.format("执行账本未能持久化；请保留技术详情，不要仅依赖恢复入口：%@", error.localizedDescription)
        }
        return revision()
    }

    func begin(_ candidates: [CleanupCandidate]) -> (CleanupExecutionRecord?, LedgerRevision) {
        if !loaded { _ = read() }
        guard loaded else { return (nil, revision()) }
        let record = CleanupExecutionRecord(candidates: candidates, freeBytesBefore: AppStore.diskCapacity()?.free)
        let prior = snapshot
        snapshot.insert(record)
        let result = persist()
        guard result.saved else {
            snapshot = prior
            return (nil, revision())
        }
        return (record, result)
    }

    func complete(_ record: CleanupExecutionRecord, outcomes: [TrashOutcome]) -> (CleanupExecutionRecord, LedgerRevision) {
        let completed = record.applying(outcomes: outcomes,
            trashDirectory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true),
            freeBytesAfter: AppStore.diskCapacity()?.free)
        return (completed, update(completed))
    }

    func update(_ record: CleanupExecutionRecord) -> LedgerRevision {
        guard loaded else { return revision() }
        snapshot.update(record)
        return persist()
    }

    func dismiss(_ id: String) -> LedgerRevision {
        guard loaded else { return revision() }
        snapshot.remove(recordID: id)
        return persist()
    }

    func prune() -> (Int, LedgerRevision) {
        guard loaded else { return (0, revision()) }
        let n = snapshot.pruneCompletedWithoutRestorableItems()
        return (n, n > 0 ? persist() : revision())
    }

    func reconcile(_ id: String) -> LedgerRevision {
        guard loaded, let record = snapshot.records.first(where: { $0.id == id }) else { return revision() }
        guard let free = AppStore.diskCapacity()?.free else {
            diagnostic = CNL10n.string("当前 APFS 可用空间未知，最终释放量保持未知。")
            return revision()
        }
        return update(record.confirmingFinalObservation(currentFreeBytes: free))
    }

    func targets(_ record: CleanupExecutionRecord) -> [CleanupExecutionItem] {
        record.liveRestorableItems()
    }

    func restore(_ item: CleanupExecutionItem, roots: [URL]) -> CleanupExecutionItem {
        CleanupRestoreService(optedInWorkspaceRoots: roots).restore(item)
    }
}

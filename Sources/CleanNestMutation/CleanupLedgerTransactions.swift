import CleanNestCore
import Foundation

/// All writers use this process-wide, non-suspending read/modify/replace section.
/// File operations run from the ledger worker or a nonisolated async service.
public final class CleanupLedgerTransactions: @unchecked Sendable {
    public static let shared = CleanupLedgerTransactions()
    private let lock = NSLock()
    private struct Recovery {
        let prior: CleanupExecutionRecord?
        let result: CleanupExecutionRecord
    }
    private var pending: [URL: [String: Recovery]] = [:]

    public enum Change {
        case read, begin(CleanupExecutionRecord), update(CleanupExecutionRecord, replacing: CleanupExecutionRecord?)
        case dismiss(String), prune
    }

    public struct Result {
        public let snapshot: CleanupExecutionLedgerSnapshot
        public let diagnostic: String?
        public let removed: Int
        public var saved: Bool { diagnostic == nil }
    }

    private init() {}

    public func transact(_ change: Change, at location: URL) -> Result {
        lock.lock()
        defer { lock.unlock() }
        let url = location.standardizedFileURL
        var disk = CleanupExecutionLedgerSnapshot()
        do {
            let loaded = try CleanupExecutionLedgerPersistence.load(from: url)
            if let diagnostic = loaded.diagnostic {
                return failure(change, url, disk, diagnostic)
            }
            disk = loaded.snapshot
            guard Set(disk.records.map(\.id)).count == disk.records.count else {
                return failure(change, url, disk, "账本需要复核")
            }
            // Retry only the affected ID. Never write an old whole-file image.
            if let pendingUpdates = pending[url] {
                var merged = disk
                for recovery in pendingUpdates.values {
                    let current = disk.records.first { $0.id == recovery.result.id }
                    guard current == recovery.result || current == recovery.prior || current == nil,
                          merged.update(recovery.result) else {
                        return failure(change, url, disk, "账本需要复核")
                    }
                }
                if merged != disk { try CleanupExecutionLedgerPersistence.save(merged, to: url) }
                disk = merged
                pending[url] = nil
            }
            let before = disk
            var removed = 0
            switch change {
            case .read: return Result(snapshot: disk, diagnostic: nil, removed: 0)
            case .begin(let record):
                guard disk.insert(record) else {
                    return failure(change, url, disk, "账本需要复核")
                }
            case .update(let record, let expected):
                let current = disk.records.first { $0.id == record.id }
                guard current == expected || current == record || current == nil,
                      disk.update(record) else {
                    return failure(change, url, disk, "账本需要复核")
                }
            case .dismiss(let id): disk.remove(recordID: id)
            case .prune: removed = disk.pruneCompletedWithoutRestorableItems()
            }
            do {
                if disk != before { try CleanupExecutionLedgerPersistence.save(disk, to: url) }
            } catch {
                disk = before
                throw error
            }
            return Result(snapshot: disk, diagnostic: nil, removed: removed)
        } catch {
            return failure(change, url, disk, error.localizedDescription)
        }
    }

    private func failure(_ change: Change, _ url: URL, _ snapshot: CleanupExecutionLedgerSnapshot,
                         _ diagnostic: String) -> Result {
        var visible = snapshot
        if case .update(let result, let expected) = change, pending[url]?[result.id] == nil {
            pending[url, default: [:]][result.id] = Recovery(prior: expected, result: result)
        }
        if let updates = pending[url] {
            for recovery in updates.values {
                let current = snapshot.records.first { $0.id == recovery.result.id }
                // A conflicting on-disk receipt remains authoritative in the UI too.
                if current == recovery.prior || current == nil { visible.update(recovery.result) }
            }
        }
        return Result(snapshot: visible, diagnostic: diagnostic, removed: 0)
    }
}

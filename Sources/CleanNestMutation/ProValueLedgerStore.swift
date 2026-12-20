import CleanNestCore
import Foundation

/// Atomic `0600` `O_NOFOLLOW` persistent store for `ProValueLedgerSnapshot`.
public final class ProValueLedgerStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL = CleanNestDataPaths.proValueLedger()) {
        self.fileURL = fileURL.standardizedFileURL
    }

    public func load() -> ProValueLedgerSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked()
    }

    public func save(_ snapshot: ProValueLedgerSnapshot) throws {
        lock.lock()
        defer { lock.unlock() }
        try saveLocked(snapshot)
    }

    @discardableResult
    public func recordCoWDeduplication(savedBytes: Int64, now: Date = Date()) throws -> ProValueLedgerSnapshot {
        try update(now: now) { ledger in
            ledger.cumulativeCoWDeduplicatedBytes = Self.saturatingAdd(
                ledger.cumulativeCoWDeduplicatedBytes,
                max(0, savedBytes)
            )
        }
    }

    @discardableResult
    public func recordAutopilotPass(
        summary: ProAutopilotRunSummary,
        trashedBytes: Int64,
        reapedOrphans: Int,
        now: Date = Date()
    ) throws -> ProValueLedgerSnapshot {
        try update(now: now) { ledger in
            ledger.cumulativeAutopilotTrashedBytes = Self.saturatingAdd(
                ledger.cumulativeAutopilotTrashedBytes,
                max(0, trashedBytes)
            )
            ledger.cumulativeOrphansReapedCount = Self.saturatingAddInt(
                ledger.cumulativeOrphansReapedCount,
                max(0, reapedOrphans)
            )
            ledger.recentAutopilotRuns.insert(summary, at: 0)
            if ledger.recentAutopilotRuns.count > ProValueLedgerSnapshot.maximumRecentRuns {
                ledger.recentAutopilotRuns = Array(
                    ledger.recentAutopilotRuns.prefix(ProValueLedgerSnapshot.maximumRecentRuns)
                )
            }
        }
    }

    @discardableResult
    public func recordTurboSession(
        reclaimedBytes: Int64,
        reapedOrphans: Int,
        now: Date = Date()
    ) throws -> ProValueLedgerSnapshot {
        try update(now: now) { ledger in
            ledger.cumulativeTurboSessionsCount = Self.saturatingAddInt(
                ledger.cumulativeTurboSessionsCount,
                1
            )
            ledger.cumulativeTurboReclaimedBytes = Self.saturatingAdd(
                ledger.cumulativeTurboReclaimedBytes,
                max(0, reclaimedBytes)
            )
            ledger.cumulativeOrphansReapedCount = Self.saturatingAddInt(
                ledger.cumulativeOrphansReapedCount,
                max(0, reapedOrphans)
            )
        }
    }

    @discardableResult
    public func recordThermalSteady(seconds: Int64, now: Date = Date()) throws -> ProValueLedgerSnapshot {
        try update(now: now) { ledger in
            ledger.cumulativeThermalSteadySeconds = Self.saturatingAdd(
                ledger.cumulativeThermalSteadySeconds,
                max(0, seconds)
            )
        }
    }

    // MARK: - Private

    private func update(
        now: Date,
        mutate: (inout ProValueLedgerSnapshot) -> Void
    ) throws -> ProValueLedgerSnapshot {
        lock.lock()
        defer { lock.unlock() }
        var snapshot = loadLocked()
        mutate(&snapshot)
        snapshot.updatedAt = now
        try saveLocked(snapshot)
        return snapshot
    }

    private func loadLocked() -> ProValueLedgerSnapshot {
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: fileURL) else {
            return ProValueLedgerSnapshot()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(ProValueLedgerSnapshot.self, from: data),
              decoded.schemaVersion == ProValueLedgerSnapshot.currentSchemaVersion else {
            return ProValueLedgerSnapshot()
        }
        return decoded
    }

    private func saveLocked(_ snapshot: ProValueLedgerSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try ProSecureFileIO.atomicWrite0600(data: data, to: fileURL)
    }

    private static func saturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        guard rhs > 0 else { return lhs }
        return lhs > Int64.max - rhs ? Int64.max : lhs + rhs
    }

    private static func saturatingAddInt(_ lhs: Int, _ rhs: Int) -> Int {
        guard rhs > 0 else { return lhs }
        return lhs > Int.max - rhs ? Int.max : lhs + rhs
    }
}

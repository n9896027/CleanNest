import Foundation

/// Canonical disk object identity shared across manual cleanup and space-saving recommendations.
public struct SpaceCandidateIdentity: Codable, Equatable, Hashable, Sendable {
    public let standardizedPath: String
    public let deviceID: UInt64?
    public let fileID: UInt64?

    public init(standardizedPath: String, deviceID: UInt64? = nil, fileID: UInt64? = nil) {
        self.standardizedPath = URL(fileURLWithPath: standardizedPath).standardizedFileURL.path
        self.deviceID = deviceID
        self.fileID = fileID
    }

    public init(candidate: CleanupCandidate) {
        self.standardizedPath = candidate.url.standardizedFileURL.path
        self.deviceID = candidate.fileIdentity?.deviceID
        self.fileID = candidate.fileIdentity?.fileID
    }

    /// Two identities refer to the same underlying filesystem object when they share
    /// a valid `(deviceID, fileID)` pair or identical standardized path.
    public func matches(_ other: SpaceCandidateIdentity) -> Bool {
        if let d1 = deviceID, let f1 = fileID, let d2 = other.deviceID, let f2 = other.fileID {
            return d1 == d2 && f1 == f2
        }
        return standardizedPath == other.standardizedPath
    }
}

public enum SpaceCandidateSource: String, Codable, Hashable, Sendable {
    case manualCleanup
    case spaceAdvisorRecommendation
    case agentCache
    case developerTool
}

public struct SpaceCandidateRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let identity: SpaceCandidateIdentity
    public let displayName: String
    public let source: SpaceCandidateSource
    public let consequence: ExecutionConsequenceKind
    public let allocatedBytes: Int64
    public let capturedAt: Date

    public init(
        id: String,
        identity: SpaceCandidateIdentity,
        displayName: String,
        source: SpaceCandidateSource,
        consequence: ExecutionConsequenceKind,
        allocatedBytes: Int64,
        capturedAt: Date
    ) {
        self.id = id
        self.identity = identity
        self.displayName = displayName
        self.source = source
        self.consequence = consequence
        self.allocatedBytes = max(0, allocatedBytes)
        self.capturedAt = capturedAt
    }
}

public struct SpaceScanBatch: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let volumeIdentifier: String
    public let capturedAt: Date
    public let expiresAt: Date
    public let records: [SpaceCandidateRecord]

    public init(
        id: String = UUID().uuidString,
        volumeIdentifier: String,
        capturedAt: Date = Date(),
        ttlSeconds: TimeInterval = 900,
        records: [SpaceCandidateRecord]
    ) {
        self.id = id
        self.volumeIdentifier = volumeIdentifier
        self.capturedAt = capturedAt
        self.expiresAt = capturedAt.addingTimeInterval(max(1, ttlSeconds))
        self.records = records
    }

    public func isExpired(at now: Date) -> Bool {
        now > expiresAt
    }
}

public struct SpaceCandidateConflict: Identifiable, Equatable, Sendable {
    public let id: String
    public let identity: SpaceCandidateIdentity
    public let manualRecord: SpaceCandidateRecord
    public let recommendedRecord: SpaceCandidateRecord

    public init(
        identity: SpaceCandidateIdentity,
        manualRecord: SpaceCandidateRecord,
        recommendedRecord: SpaceCandidateRecord
    ) {
        self.id = identity.standardizedPath
        self.identity = identity
        self.manualRecord = manualRecord
        self.recommendedRecord = recommendedRecord
    }
}

public enum SpaceDraftMergeError: Error, LocalizedError, Equatable, Sendable {
    case batchExpired(batchID: String)

    public var errorDescription: String? {
        switch self {
        case .batchExpired:
            return "当前扫描批次已过期，请重新扫描核对后再合并执行。"
        }
    }
}

public struct MergedSpaceSelectionPlan: Equatable, Sendable {
    public let batchID: String
    public let volumeIdentifier: String
    public let deduplicatedRecords: [SpaceCandidateRecord]
    public let conflicts: [SpaceCandidateConflict]
    public let deduplicatedOverlapCount: Int

    public var totalPlannedBytes: Int64 {
        deduplicatedRecords.reduce(Int64(0)) { $0 + $1.allocatedBytes }
    }

    public var itemIDs: [String] {
        deduplicatedRecords.map(\.id)
    }

    public init(
        batchID: String,
        volumeIdentifier: String,
        deduplicatedRecords: [SpaceCandidateRecord],
        conflicts: [SpaceCandidateConflict],
        deduplicatedOverlapCount: Int
    ) {
        self.batchID = batchID
        self.volumeIdentifier = volumeIdentifier
        self.deduplicatedRecords = deduplicatedRecords
        self.conflicts = conflicts
        self.deduplicatedOverlapCount = max(0, deduplicatedOverlapCount)
    }
}

/// Maintains manual cleanup selection and recommendation drafts independently so canceling
/// recommendations never mutates manual picks, and merges overlapping objects without double-counting.
public struct SpaceSelectionCoordinator: Equatable, Sendable {
    public private(set) var manualSelectedIDs: Set<String>
    public private(set) var recommendationDraftIDs: Set<String>

    public init(
        manualSelectedIDs: Set<String> = [],
        recommendationDraftIDs: Set<String> = []
    ) {
        self.manualSelectedIDs = manualSelectedIDs
        self.recommendationDraftIDs = recommendationDraftIDs
    }

    public mutating func setManualSelection(_ ids: Set<String>) {
        manualSelectedIDs = ids
    }

    public mutating func stageRecommendationDraft(_ ids: Set<String>) {
        recommendationDraftIDs = ids
    }

    /// Canceling a recommendation draft leaves manual selections completely untouched.
    public mutating func cancelRecommendationDraft() {
        recommendationDraftIDs.removeAll()
    }

    public func mergePlan(
        in batch: SpaceScanBatch,
        now: Date = Date()
    ) throws -> MergedSpaceSelectionPlan {
        guard !batch.isExpired(at: now) else {
            throw SpaceDraftMergeError.batchExpired(batchID: batch.id)
        }

        let byID = Dictionary(uniqueKeysWithValues: batch.records.map { ($0.id, $0) })
        let manualRecords = manualSelectedIDs.compactMap { byID[$0] }
            .sorted { $0.id < $1.id }
        let recommendedRecords = recommendationDraftIDs.compactMap { byID[$0] }
            .sorted { $0.id < $1.id }

        var merged: [SpaceCandidateRecord] = []
        var conflicts: [SpaceCandidateConflict] = []
        var overlapCount = 0

        for record in manualRecords {
            if !merged.contains(where: { $0.identity.matches(record.identity) }) {
                merged.append(record)
            }
        }

        for rec in recommendedRecords {
            if let existing = merged.first(where: { $0.identity.matches(rec.identity) }) {
                overlapCount += 1
                if existing.consequence != rec.consequence {
                    conflicts.append(
                        SpaceCandidateConflict(
                            identity: existing.identity,
                            manualRecord: existing,
                            recommendedRecord: rec
                        )
                    )
                }
            } else {
                merged.append(rec)
            }
        }

        return MergedSpaceSelectionPlan(
            batchID: batch.id,
            volumeIdentifier: batch.volumeIdentifier,
            deduplicatedRecords: merged,
            conflicts: conflicts,
            deduplicatedOverlapCount: overlapCount
        )
    }
}

/// Unified four-figure space accounting contract shared across Overview, Cleanup,
/// Recommendations, Activity Receipts, and Desktop Cards.
/// Invariant: estimated savings and moved-to-Trash bytes are never recorded as measured free-space gain.
public struct UnifiedSpaceMetricsSummary: Codable, Equatable, Sendable {
    public let volumeIdentifier: String
    public let batchID: String
    public let capturedAt: Date
    /// 1. Pending inspection bytes (`nil` when measurement is unavailable / unknown).
    public let pendingInspectionBytes: Int64?
    /// 2. Estimated bytes for the current selected/planned batch.
    public let plannedProcessingBytes: Int64?
    /// 3. Bytes already moved to Trash (does not immediately increase volume free space).
    public let movedToTrashBytes: Int64
    /// 4. Measured volume free-space delta (`freeAfter - freeBefore`), kept strictly separate from estimates.
    public let measuredAvailableSpaceDeltaBytes: Int64?
    /// Canonical item IDs backing `pendingInspectionBytes` and `plannedProcessingBytes` so every surface
    /// resolves back to the exact same item set.
    public let pendingItemIDs: [String]
    public let plannedItemIDs: [String]

    public init(
        volumeIdentifier: String,
        batchID: String,
        capturedAt: Date = Date(),
        pendingInspectionBytes: Int64?,
        plannedProcessingBytes: Int64?,
        movedToTrashBytes: Int64 = 0,
        measuredAvailableSpaceDeltaBytes: Int64? = nil,
        pendingItemIDs: [String] = [],
        plannedItemIDs: [String] = []
    ) {
        self.volumeIdentifier = volumeIdentifier
        self.batchID = batchID
        self.capturedAt = capturedAt
        self.pendingInspectionBytes = pendingInspectionBytes.map { max(0, $0) }
        self.plannedProcessingBytes = plannedProcessingBytes.map { max(0, $0) }
        self.movedToTrashBytes = max(0, movedToTrashBytes)
        self.measuredAvailableSpaceDeltaBytes = measuredAvailableSpaceDeltaBytes
        self.pendingItemIDs = pendingItemIDs
        self.plannedItemIDs = plannedItemIDs
    }

    public func isComparable(with other: UnifiedSpaceMetricsSummary) -> Bool {
        volumeIdentifier == other.volumeIdentifier && batchID == other.batchID
    }

    public static func fromBatch(
        _ batch: SpaceScanBatch,
        plannedRecords: [SpaceCandidateRecord],
        movedToTrashBytes: Int64 = 0,
        freeBytesBefore: Int64? = nil,
        freeBytesAfter: Int64? = nil
    ) -> UnifiedSpaceMetricsSummary {
        var uniquePending: [SpaceCandidateRecord] = []
        for record in batch.records where !uniquePending.contains(where: { $0.identity.matches(record.identity) }) {
            uniquePending.append(record)
        }
        var uniquePlanned: [SpaceCandidateRecord] = []
        for record in plannedRecords where !uniquePlanned.contains(where: { $0.identity.matches(record.identity) }) {
            uniquePlanned.append(record)
        }

        let measuredDelta: Int64?
        if let before = freeBytesBefore, let after = freeBytesAfter {
            measuredDelta = after - before
        } else {
            measuredDelta = nil
        }

        return UnifiedSpaceMetricsSummary(
            volumeIdentifier: batch.volumeIdentifier,
            batchID: batch.id,
            capturedAt: batch.capturedAt,
            pendingInspectionBytes: uniquePending.reduce(Int64(0)) { $0 + $1.allocatedBytes },
            plannedProcessingBytes: uniquePlanned.reduce(Int64(0)) { $0 + $1.allocatedBytes },
            movedToTrashBytes: movedToTrashBytes,
            measuredAvailableSpaceDeltaBytes: measuredDelta,
            pendingItemIDs: uniquePending.map(\.id),
            plannedItemIDs: uniquePlanned.map(\.id)
        )
    }
}

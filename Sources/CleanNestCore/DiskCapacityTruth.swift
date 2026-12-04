import Foundation

public struct DiskPurgeableCapacityDisclosure: Equatable, Sendable {
    public let availableBytes: Int64
    public let importantUsageBytes: Int64
    public let purgeableDeltaBytes: Int64
    public let formattedDelta: String
    public let formattedImportantUsage: String
    public let hasSignificantPurgeableDelta: Bool
    public let disclaimer: String

    public init(
        availableBytes: Int64,
        importantUsageBytes: Int64,
        purgeableDeltaBytes: Int64,
        formattedDelta: String,
        formattedImportantUsage: String,
        hasSignificantPurgeableDelta: Bool,
        disclaimer: String
    ) {
        self.availableBytes = availableBytes
        self.importantUsageBytes = importantUsageBytes
        self.purgeableDeltaBytes = purgeableDeltaBytes
        self.formattedDelta = formattedDelta
        self.formattedImportantUsage = formattedImportantUsage
        self.hasSignificantPurgeableDelta = hasSignificantPurgeableDelta
        self.disclaimer = disclaimer
    }
}

public struct DiskVolumeSnapshot: Codable, Equatable, Sendable {
    public let selectedRoot: URL
    public let volumeRoot: URL
    public let volumeName: String
    public let totalBytes: Int64
    public let availableBytes: Int64
    public let availableForImportantUsageBytes: Int64?
    public let selectedRootIsVolumeRoot: Bool

    public init(
        selectedRoot: URL,
        volumeRoot: URL,
        volumeName: String,
        totalBytes: Int64,
        availableBytes: Int64,
        availableForImportantUsageBytes: Int64?,
        selectedRootIsVolumeRoot: Bool
    ) {
        self.selectedRoot = selectedRoot.standardizedFileURL
        self.volumeRoot = volumeRoot.standardizedFileURL
        self.volumeName = volumeName
        self.totalBytes = max(0, totalBytes)
        self.availableBytes = max(0, min(availableBytes, totalBytes))
        self.availableForImportantUsageBytes = availableForImportantUsageBytes.map {
            max(0, min($0, totalBytes))
        }
        self.selectedRootIsVolumeRoot = selectedRootIsVolumeRoot
    }

    public var usedBytes: Int64 {
        max(0, totalBytes - availableBytes)
    }

    public var reclaimableCapacityBytes: Int64? {
        guard let availableForImportantUsageBytes else { return nil }
        return max(0, availableForImportantUsageBytes - availableBytes)
    }

    public var purgeableDisclosure: DiskPurgeableCapacityDisclosure? {
        guard let important = availableForImportantUsageBytes else { return nil }
        let delta = max(0, important - availableBytes)
        return DiskPurgeableCapacityDisclosure(
            availableBytes: availableBytes,
            importantUsageBytes: important,
            purgeableDeltaBytes: delta,
            formattedDelta: CleanNestFormatting.bytes(delta),
            formattedImportantUsage: CleanNestFormatting.bytes(important),
            hasSignificantPurgeableDelta: delta >= 1_000_000,
            disclaimer: "系统另估可回收，不保证立即释放"
        )
    }

    public static func capture(for selectedRoot: URL) -> DiskVolumeSnapshot? {
        let normalized = selectedRoot.standardizedFileURL
        let keys: Set<URLResourceKey> = [
            .volumeURLKey,
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]
        guard let values = try? normalized.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacity,
              total > 0 else {
            return nil
        }
        let volumeRoot = (values.volume ?? normalized).standardizedFileURL
        return DiskVolumeSnapshot(
            selectedRoot: normalized,
            volumeRoot: volumeRoot,
            volumeName: values.volumeName?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
                ?? FileManager.default.displayName(atPath: volumeRoot.path),
            totalBytes: Int64(total),
            availableBytes: Int64(available),
            availableForImportantUsageBytes: values.volumeAvailableCapacityForImportantUsage,
            selectedRootIsVolumeRoot: normalized.path == volumeRoot.path
        )
    }
}

public struct DiskScanCoverage: Codable, Equatable, Sendable {
    public let rootEnumerationErrorCount: Int
    public let topLevelEntryCount: Int
    public let hiddenTopLevelEntryCount: Int
    public let visitedEntryCount: Int
    public let regularFileCount: Int
    public let unreadableEntryCount: Int
    public let crossVolumeEntryCount: Int
    public let symbolicLinkCount: Int
    public let skippedProtectedSubtreeCount: Int
    public let limitedSubtreeCount: Int
    public let unknownCachedSubtreeCount: Int
    public let unboundedTraversal: Bool

    private enum CodingKeys: String, CodingKey {
        case rootEnumerationErrorCount
        case topLevelEntryCount
        case hiddenTopLevelEntryCount
        case visitedEntryCount
        case regularFileCount
        case unreadableEntryCount
        case crossVolumeEntryCount
        case symbolicLinkCount
        case skippedProtectedSubtreeCount
        case limitedSubtreeCount
        case unknownCachedSubtreeCount
        case unboundedTraversal
    }

    public init(
        rootEnumerationErrorCount: Int,
        topLevelEntryCount: Int,
        hiddenTopLevelEntryCount: Int,
        visitedEntryCount: Int,
        regularFileCount: Int,
        unreadableEntryCount: Int,
        crossVolumeEntryCount: Int,
        symbolicLinkCount: Int,
        skippedProtectedSubtreeCount: Int = 0,
        limitedSubtreeCount: Int,
        unknownCachedSubtreeCount: Int,
        unboundedTraversal: Bool
    ) {
        self.rootEnumerationErrorCount = max(0, rootEnumerationErrorCount)
        self.topLevelEntryCount = max(0, topLevelEntryCount)
        self.hiddenTopLevelEntryCount = max(0, hiddenTopLevelEntryCount)
        self.visitedEntryCount = max(0, visitedEntryCount)
        self.regularFileCount = max(0, regularFileCount)
        self.unreadableEntryCount = max(0, unreadableEntryCount)
        self.crossVolumeEntryCount = max(0, crossVolumeEntryCount)
        self.symbolicLinkCount = max(0, symbolicLinkCount)
        self.skippedProtectedSubtreeCount = max(0, skippedProtectedSubtreeCount)
        self.limitedSubtreeCount = max(0, limitedSubtreeCount)
        self.unknownCachedSubtreeCount = max(0, unknownCachedSubtreeCount)
        self.unboundedTraversal = unboundedTraversal
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            rootEnumerationErrorCount: try container.decode(Int.self, forKey: .rootEnumerationErrorCount),
            topLevelEntryCount: try container.decode(Int.self, forKey: .topLevelEntryCount),
            hiddenTopLevelEntryCount: try container.decode(Int.self, forKey: .hiddenTopLevelEntryCount),
            visitedEntryCount: try container.decode(Int.self, forKey: .visitedEntryCount),
            regularFileCount: try container.decode(Int.self, forKey: .regularFileCount),
            unreadableEntryCount: try container.decode(Int.self, forKey: .unreadableEntryCount),
            crossVolumeEntryCount: try container.decode(Int.self, forKey: .crossVolumeEntryCount),
            symbolicLinkCount: try container.decode(Int.self, forKey: .symbolicLinkCount),
            skippedProtectedSubtreeCount: try container.decodeIfPresent(Int.self, forKey: .skippedProtectedSubtreeCount) ?? 0,
            limitedSubtreeCount: try container.decode(Int.self, forKey: .limitedSubtreeCount),
            unknownCachedSubtreeCount: try container.decode(Int.self, forKey: .unknownCachedSubtreeCount),
            unboundedTraversal: try container.decode(Bool.self, forKey: .unboundedTraversal)
        )
    }

    public var hasKnownLimitOrReadGap: Bool {
        rootEnumerationErrorCount > 0
            || unreadableEntryCount > 0
            || skippedProtectedSubtreeCount > 0
            || limitedSubtreeCount > 0
            || unknownCachedSubtreeCount > 0
    }

    public var statusLabel: String {
        if limitedSubtreeCount > 0 { return "达到条目上限" }
        if rootEnumerationErrorCount + unreadableEntryCount > 0 { return "存在不可读项目" }
        if skippedProtectedSubtreeCount > 0 { return "免授权有界遍历" }
        if unknownCachedSubtreeCount > 0 { return "旧索引完整度未知" }
        return unboundedTraversal ? "深度遍历完成" : "有界遍历完成"
    }

    public static func summarize(
        entries: [DiskEntry],
        rootEnumerationErrorCount: Int,
        hiddenTopLevelEntryCount: Int,
        unboundedTraversal: Bool
    ) -> DiskScanCoverage {
        let known = entries.compactMap(\.traversal)
        return DiskScanCoverage(
            rootEnumerationErrorCount: rootEnumerationErrorCount,
            topLevelEntryCount: entries.count,
            hiddenTopLevelEntryCount: hiddenTopLevelEntryCount,
            visitedEntryCount: known.reduce(0) { $0 + $1.visitedEntryCount },
            regularFileCount: known.reduce(0) { $0 + $1.regularFileCount },
            unreadableEntryCount: known.reduce(0) { $0 + $1.unreadableEntryCount },
            crossVolumeEntryCount: known.reduce(0) { $0 + $1.crossVolumeEntryCount },
            symbolicLinkCount: known.reduce(0) { $0 + $1.symbolicLinkCount },
            skippedProtectedSubtreeCount: known.reduce(0) { $0 + $1.skippedProtectedSubtreeCount },
            limitedSubtreeCount: known.filter(\.reachedEntryLimit).count,
            unknownCachedSubtreeCount: entries.count - known.count,
            unboundedTraversal: unboundedTraversal
        )
    }
}

public struct DiskCapacityReconciliation: Equatable, Sendable {
    public let volume: DiskVolumeSnapshot
    public let classifiedBytes: Int64

    public init(volume: DiskVolumeSnapshot, classifiedBytes: Int64) {
        self.volume = volume
        self.classifiedBytes = max(0, classifiedBytes)
    }

    public var isComparable: Bool { volume.selectedRootIsVolumeRoot }

    /// Positive means the APFS allocation ledger contains more used bytes than
    /// the visible file walk classified. Negative values are possible when
    /// clones, hard links or firmlinks make per-file allocated blocks overlap.
    public var accountingDifferenceBytes: Int64? {
        guard isComparable else { return nil }
        return volume.usedBytes - classifiedBytes
    }

    public var classifiedShareOfUsed: Double? {
        guard isComparable, volume.usedBytes > 0 else { return nil }
        return Double(classifiedBytes) / Double(volume.usedBytes)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

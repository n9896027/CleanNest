import CoreGraphics
import Foundation

public enum TreemapColorMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case category = "按用途类别"
    case stalenessAge = "按静置时长"

    public var id: String { rawValue }
}

public enum TreemapStalenessBand: String, CaseIterable, Codable, Equatable, Sendable {
    case activeRecent
    case moderate
    case stale
    case dormant
    case unknown

    public var displayName: String {
        switch self {
        case .activeRecent: return "30 天内活跃"
        case .moderate: return "30–90 天"
        case .stale: return "90 天–1 年"
        case .dormant: return "超过 1 年"
        case .unknown: return "时间未知"
        }
    }

    public static func classify(
        modifiedAt: Date?,
        relativeTo now: Date = Date()
    ) -> TreemapStalenessBand {
        guard let modifiedAt else { return .unknown }
        let days = max(0, now.timeIntervalSince(modifiedAt) / 86_400)
        if days < 30 { return .activeRecent }
        if days < 90 { return .moderate }
        if days < 365 { return .stale }
        return .dormant
    }

    public static func classify(
        evidence: DiskEvidenceEntry?,
        entryModifiedAt: Date? = nil,
        relativeTo now: Date = Date()
    ) -> TreemapStalenessBand {
        if let latest = evidence?.latestModificationDate {
            return classify(modifiedAt: latest, relativeTo: now)
        }
        if let distribution = evidence?.ageDistribution {
            let candidates: [(TreemapStalenessBand, Int64)] = [
                (.activeRecent, distribution.recentBytes),
                (.moderate, distribution.monthBytes),
                (.stale, distribution.quarterBytes),
                (.dormant, distribution.olderBytes)
            ]
            if let dominant = candidates.max(by: { $0.1 < $1.1 }), dominant.1 > 0 {
                return dominant.0
            }
        }
        return classify(modifiedAt: entryModifiedAt, relativeTo: now)
    }
}

public struct TreemapItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let weight: Double

    public init(id: String, weight: Double) {
        self.id = id
        self.weight = weight
    }
}

public struct TreemapPlacement: Identifiable, Equatable, Sendable {
    public let id: String
    public let rect: CGRect
    public let fraction: Double

    public init(id: String, rect: CGRect, fraction: Double) {
        self.id = id
        self.rect = rect
        self.fraction = fraction
    }
}

/// Deterministic squarified-treemap geometry with no UI or file-system access.
public enum TreemapLayout {
    private struct WeightedItem {
        let id: String
        let area: Double
        let fraction: Double
    }

    public static func layout(
        items: [TreemapItem],
        in bounds: CGRect
    ) -> [TreemapPlacement] {
        guard bounds.width.isFinite,
              bounds.height.isFinite,
              bounds.width > 0,
              bounds.height > 0 else { return [] }

        let valid = items
            .filter { $0.weight.isFinite && $0.weight > 0 }
            .sorted {
                if $0.weight == $1.weight { return $0.id < $1.id }
                return $0.weight > $1.weight
            }
        let total = valid.reduce(0) { $0 + $1.weight }
        guard total.isFinite, total > 0 else { return [] }

        let boundsArea = Double(bounds.width * bounds.height)
        let weightedItems = valid.map {
            WeightedItem(
                id: $0.id,
                area: boundsArea * ($0.weight / total),
                fraction: $0.weight / total
            )
        }
        var available = bounds.standardized
        var row: [WeightedItem] = []
        row.reserveCapacity(min(weightedItems.count, 32))
        var rowSum: Double = 0
        var rowSmallest: Double = .infinity
        var rowLargest: Double = 0
        var placements: [TreemapPlacement] = []
        placements.reserveCapacity(weightedItems.count)

        var cursor = 0
        while cursor < weightedItems.count {
            let next = weightedItems[cursor]
            let side = Double(min(available.width, available.height))
            let currentWorst = row.isEmpty
                ? .infinity
                : worstAspectRatio(sum: rowSum, smallest: rowSmallest, largest: rowLargest, side: side)
            let candidateWorst = worstAspectRatio(
                sum: rowSum + next.area,
                smallest: min(rowSmallest, next.area),
                largest: max(rowLargest, next.area),
                side: side
            )
            if row.isEmpty || candidateWorst <= currentWorst {
                row.append(next)
                rowSum += next.area
                rowSmallest = min(rowSmallest, next.area)
                rowLargest = max(rowLargest, next.area)
                cursor += 1
            } else {
                layout(row: row, rowArea: rowSum, in: &available, into: &placements)
                row.removeAll(keepingCapacity: true)
                rowSum = 0
                rowSmallest = .infinity
                rowLargest = 0
            }
        }
        if !row.isEmpty {
            layout(row: row, rowArea: rowSum, in: &available, into: &placements)
        }
        return placements
    }

    private static func worstAspectRatio(
        sum: Double,
        smallest: Double,
        largest: Double,
        side: Double
    ) -> Double {
        guard side > 0, sum > 0, smallest > 0, smallest.isFinite, largest > 0 else {
            return .infinity
        }
        let sideSquared = side * side
        let sumSquared = sum * sum
        return max(
            sideSquared * largest / sumSquared,
            sumSquared / (sideSquared * smallest)
        )
    }

    private static func layout(
        row: [WeightedItem],
        rowArea: Double,
        in available: inout CGRect,
        into placements: inout [TreemapPlacement]
    ) {
        guard !row.isEmpty, available.width > 0, available.height > 0 else { return }

        if available.width >= available.height {
            let stripWidth = min(Double(available.width), rowArea / Double(available.height))
            var y = Double(available.minY)
            for (index, item) in row.enumerated() {
                let remainingHeight = Double(available.maxY) - y
                let height = index == row.count - 1
                    ? remainingHeight
                    : min(remainingHeight, item.area / max(stripWidth, .leastNonzeroMagnitude))
                placements.append(
                    TreemapPlacement(
                        id: item.id,
                        rect: CGRect(x: Double(available.minX), y: y, width: stripWidth, height: height),
                        fraction: item.fraction
                    )
                )
                y += height
            }
            available = CGRect(
                x: Double(available.minX) + stripWidth,
                y: Double(available.minY),
                width: max(0, Double(available.width) - stripWidth),
                height: Double(available.height)
            )
        } else {
            let stripHeight = min(Double(available.height), rowArea / Double(available.width))
            var x = Double(available.minX)
            for (index, item) in row.enumerated() {
                let remainingWidth = Double(available.maxX) - x
                let width = index == row.count - 1
                    ? remainingWidth
                    : min(remainingWidth, item.area / max(stripHeight, .leastNonzeroMagnitude))
                placements.append(
                    TreemapPlacement(
                        id: item.id,
                        rect: CGRect(x: x, y: Double(available.minY), width: width, height: stripHeight),
                        fraction: item.fraction
                    )
                )
                x += width
            }
            available = CGRect(
                x: Double(available.minX),
                y: Double(available.minY) + stripHeight,
                width: Double(available.width),
                height: max(0, Double(available.height) - stripHeight)
            )
        }
    }
}

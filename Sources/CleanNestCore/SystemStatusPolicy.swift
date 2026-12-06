import Foundation

public struct MenuBarWidthCandidate: Equatable, Sendable {
    public let metric: MenuBarMetric
    public let width: Double
    public let healthLevel: NativeMetricHealthLevel

    public init(metric: MenuBarMetric, width: Double, healthLevel: NativeMetricHealthLevel) {
        self.metric = metric
        self.width = max(0, width)
        self.healthLevel = healthLevel
    }
}

public struct MenuBarWidthSelection: Equatable, Sendable {
    public let visible: [MenuBarMetric]
    public let collapsed: [MenuBarMetric]
    public let usedWidth: Double
    public let budget: Double

    public init(
        visible: [MenuBarMetric],
        collapsed: [MenuBarMetric],
        usedWidth: Double,
        budget: Double
    ) {
        self.visible = visible
        self.collapsed = collapsed
        self.usedWidth = usedWidth
        self.budget = budget
    }
}

public enum MenuBarWidthPolicy {
    /// Keeps every abnormal item, then the user's preferred item, then fills
    /// remaining space in the user's order. Values are never shortened to fit.
    public static func select(
        candidates: [MenuBarWidthCandidate],
        budget: Double,
        preferredMetric: MenuBarMetric?
    ) -> MenuBarWidthSelection {
        let safeBudget = max(0, budget)
        var selected = Set<MenuBarMetric>()
        var used = 0.0

        for candidate in candidates where candidate.healthLevel != .normal {
            if selected.insert(candidate.metric).inserted { used += candidate.width }
        }

        if let preferredMetric,
           let preferred = candidates.first(where: { $0.metric == preferredMetric }),
           selected.insert(preferred.metric).inserted {
            used += preferred.width
        }

        if selected.isEmpty, let first = candidates.first {
            selected.insert(first.metric)
            used += first.width
        }

        for candidate in candidates where !selected.contains(candidate.metric) {
            guard used + candidate.width <= safeBudget else { continue }
            selected.insert(candidate.metric)
            used += candidate.width
        }

        return MenuBarWidthSelection(
            visible: candidates.compactMap { selected.contains($0.metric) ? $0.metric : nil },
            collapsed: candidates.compactMap { selected.contains($0.metric) ? nil : $0.metric },
            usedWidth: used,
            budget: safeBudget
        )
    }
}

public struct MenuBarUnifiedStripSegment: Equatable, Sendable {
    public let metric: MenuBarMetric
    public let originX: Double
    public let width: Double

    public var maxX: Double { originX + width }
    public var midX: Double { originX + width / 2 }

    public init(metric: MenuBarMetric, originX: Double, width: Double) {
        self.metric = metric
        self.originX = originX
        self.width = max(1, width)
    }
}

public struct MenuBarUnifiedStripLayout: Equatable, Sendable {
    public let segments: [MenuBarUnifiedStripSegment]
    public let totalWidth: Double
    public let dividerPositionsX: [Double]

    public init(
        metrics: [(metric: MenuBarMetric, width: Double)],
        horizontalPadding: Double = 3,
        interItemSpacing: Double = 5
    ) {
        guard !metrics.isEmpty else {
            self.segments = []
            self.totalWidth = 0
            self.dividerPositionsX = []
            return
        }
        var cursor = horizontalPadding
        var builtSegments: [MenuBarUnifiedStripSegment] = []
        var dividers: [Double] = []
        builtSegments.reserveCapacity(metrics.count)

        for (index, entry) in metrics.enumerated() {
            if index > 0 {
                dividers.append(cursor + interItemSpacing / 2)
                cursor += interItemSpacing
            }
            let safeWidth = max(24, entry.width)
            builtSegments.append(
                MenuBarUnifiedStripSegment(
                    metric: entry.metric,
                    originX: cursor,
                    width: safeWidth
                )
            )
            cursor += safeWidth
        }

        self.segments = builtSegments
        self.totalWidth = ceil(cursor + horizontalPadding)
        self.dividerPositionsX = dividers
    }

    public func segment(atX x: Double) -> MenuBarUnifiedStripSegment? {
        guard !segments.isEmpty else { return nil }
        if let direct = segments.first(where: { x >= $0.originX && x <= $0.maxX }) {
            return direct
        }
        return segments.min(by: { abs($0.midX - x) < abs($1.midX - x) })
    }

    public func segment(for metric: MenuBarMetric) -> MenuBarUnifiedStripSegment? {
        segments.first(where: { $0.metric == metric })
    }
}

public enum ProcessSortMode: String, CaseIterable, Identifiable, Sendable {
    case memory
    case cpu

    public var id: String { rawValue }
}

public struct MemoryApplicationGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let processes: [MemoryProcessSnapshot]
    public let physicalFootprintBytes: Int64
    public let residentBytes: Int64
    public let cpuPercent: Double?

    public init(
        id: String,
        displayName: String,
        processes: [MemoryProcessSnapshot],
        physicalFootprintBytes: Int64,
        residentBytes: Int64,
        cpuPercent: Double? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.processes = processes
        self.physicalFootprintBytes = physicalFootprintBytes
        self.residentBytes = residentBytes
        self.cpuPercent = cpuPercent
    }

    public var protectedProcessCount: Int {
        processes.lazy.filter { !$0.canTerminate }.count
    }

    public var applicationBundlePath: String? {
        for process in processes {
            guard let execPath = process.executablePath,
                  let range = execPath.range(of: ".app/") else { continue }
            return String(execPath[..<range.lowerBound]) + ".app"
        }
        return nil
    }
}

public enum MemoryApplicationGrouper {
    private struct GroupIdentity: Hashable {
        let key: String
        let name: String
    }

    public static func groups(
        _ processes: [MemoryProcessSnapshot],
        sortedBy sortMode: ProcessSortMode = .memory
    ) -> [MemoryApplicationGroup] {
        let grouped = Dictionary(grouping: processes) { process in
            groupIdentity(process)
        }
        return grouped.map { identity, members in
            let ordered = members.sorted { lhs, rhs in
                switch sortMode {
                case .memory:
                    return footprint(lhs) == footprint(rhs)
                        ? lhs.pid < rhs.pid
                        : footprint(lhs) > footprint(rhs)
                case .cpu:
                    let leftCPU = lhs.cpuPercent ?? -1
                    let rightCPU = rhs.cpuPercent ?? -1
                    if leftCPU != rightCPU { return leftCPU > rightCPU }
                    return footprint(lhs) == footprint(rhs)
                        ? lhs.pid < rhs.pid
                        : footprint(lhs) > footprint(rhs)
                }
            }
            let cpuValues = ordered.compactMap(\.cpuPercent)
            let aggregatedCPU: Double? = cpuValues.isEmpty
                ? nil
                : max(0, cpuValues.reduce(0, +))
            return MemoryApplicationGroup(
                id: identity.key,
                displayName: identity.name,
                processes: ordered,
                physicalFootprintBytes: saturatedSum(ordered.map(\.physicalFootprintBytes)),
                residentBytes: saturatedSum(ordered.map(\.residentBytes)),
                cpuPercent: aggregatedCPU
            )
        }
        .sorted { lhs, rhs in
            switch sortMode {
            case .memory:
                if lhs.physicalFootprintBytes == rhs.physicalFootprintBytes {
                    return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
                }
                return lhs.physicalFootprintBytes > rhs.physicalFootprintBytes
            case .cpu:
                let leftCPU = lhs.cpuPercent ?? -1
                let rightCPU = rhs.cpuPercent ?? -1
                if abs(leftCPU - rightCPU) > 0.0001 {
                    return leftCPU > rightCPU
                }
                if lhs.physicalFootprintBytes == rhs.physicalFootprintBytes {
                    return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
                }
                return lhs.physicalFootprintBytes > rhs.physicalFootprintBytes
            }
        }
    }

    private static func groupIdentity(_ process: MemoryProcessSnapshot) -> GroupIdentity {
        if let applicationName = nonempty(process.applicationName) {
            return GroupIdentity(
                key: "app:" + applicationName.lowercased(),
                name: applicationName
            )
        }
        if let path = process.executablePath,
           let appComponent = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
            let name = String(appComponent.dropLast(4))
            return GroupIdentity(
                key: "bundle:" + String(appComponent).lowercased(),
                name: name
            )
        }
        let name = nonempty(process.name) ?? "未知进程"
        return GroupIdentity(key: "process:" + name.lowercased(), name: name)
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func footprint(_ process: MemoryProcessSnapshot) -> Int64 {
        process.physicalFootprintBytes > 0
            ? process.physicalFootprintBytes
            : process.residentBytes
    }

    private static func saturatedSum(_ values: [Int64]) -> Int64 {
        values.reduce(0) { result, value in
            let (sum, overflow) = result.addingReportingOverflow(max(0, value))
            return overflow ? Int64.max : sum
        }
    }
}

/// Tracks ownership of the global `OperationPhase` for foreground system status
/// refreshes so silent background ticks never overwrite an active cleanup or
/// maintenance busy state, and cancelled foreground refreshes always restore `.idle`.
public struct SystemStatusRefreshPhaseLock: Equatable, Sendable {
    public private(set) var activeRequestID: UUID?

    public init(activeRequestID: UUID? = nil) {
        self.activeRequestID = activeRequestID
    }

    public mutating func begin(
        requestID: UUID,
        silent: Bool,
        currentPhaseIsBusy: Bool
    ) -> Bool {
        guard !silent else { return false }
        if currentPhaseIsBusy, activeRequestID == nil {
            return false
        }
        activeRequestID = requestID
        return true
    }

    public mutating func end(
        requestID: UUID,
        didClaimPhase: Bool,
        currentPhaseMatchesOwnedScanningPhase: Bool
    ) -> Bool {
        guard didClaimPhase, activeRequestID == requestID else { return false }
        activeRequestID = nil
        return currentPhaseMatchesOwnedScanningPhase
    }
}

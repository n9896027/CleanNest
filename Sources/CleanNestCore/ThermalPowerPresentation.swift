import Foundation

/// Pure view-state for the optical thermal panel. Sensor gaps stay absent.
public enum ThermalMotionPolicy {
    public static func shouldAnimate(
        windowIsVisible: Bool,
        occlusionContainsVisible: Bool,
        reduceMotion: Bool
    ) -> Bool {
        windowIsVisible && occlusionContainsVisible && !reduceMotion
    }
}

public enum PowerFlowRoute: String, Equatable, Sendable {
    case adapterSupply
    case charging
    case discharging
    case unavailable
}

public enum ThermalAttributionReason: Equatable, Sendable {
    case none
    case thermalPressure
    case clusterHighLoad
    case thermalPressureAndClusterHighLoad
}

public enum ThermalChartCoverage: Equatable, Sendable {
    case empty
    case collecting
    case ready
    case degraded
}

public enum ThermalFanPresentation: Equatable, Sendable {
    case fanless
    case unavailable
    case measured
}

public enum ThermalChartChannel: String, Equatable, Sendable, CaseIterable {
    case cpu
    case gpu
    case nvme
    case battery
    case fan
}

public struct OpticalPowerCoreModel: Equatable, Sendable {
    public let route: PowerFlowRoute
    public let systemWatts: Double?
    public let adapterWatts: Double?
    public let batteryNetWatts: Double?
    public let loadFraction: Double
    public let illuminatedTickCount: Int

    public init(
        route: PowerFlowRoute,
        systemWatts: Double?,
        adapterWatts: Double?,
        batteryNetWatts: Double?,
        loadFraction: Double,
        illuminatedTickCount: Int
    ) {
        self.route = route
        self.systemWatts = systemWatts
        self.adapterWatts = adapterWatts
        self.batteryNetWatts = batteryNetWatts
        self.loadFraction = loadFraction
        self.illuminatedTickCount = illuminatedTickCount
    }
}

public struct ClusterFrequencyRowModel: Equatable, Sendable, Identifiable {
    public let role: CPUClusterRole
    public let name: String
    public let frequencyText: String
    public let activeFraction: Double

    public var id: String { name }

    public init(
        role: CPUClusterRole,
        name: String,
        frequencyText: String,
        activeFraction: Double
    ) {
        self.role = role
        self.name = name
        self.frequencyText = frequencyText
        self.activeFraction = activeFraction
    }
}

public struct ThermalChartPoint: Equatable, Sendable, Identifiable {
    public let channel: ThermalChartChannel
    public let startedAt: Date
    public let value: Double
    public let segment: Int

    public var id: String {
        "\(channel.rawValue)-\(segment)-\(startedAt.timeIntervalSince1970)"
    }

    public init(
        channel: ThermalChartChannel,
        startedAt: Date,
        value: Double,
        segment: Int
    ) {
        self.channel = channel
        self.startedAt = startedAt
        self.value = value
        self.segment = segment
    }
}

public struct ThermalBucketReadout: Equatable, Sendable, Identifiable {
    public let startedAt: Date
    public let sampleCount: Int
    public let cpu: Double?
    public let gpu: Double?
    public let nvme: Double?
    public let battery: Double?
    public let fanRPM: Double?

    public var id: Date { startedAt }

    public init(
        startedAt: Date,
        sampleCount: Int,
        cpu: Double?,
        gpu: Double?,
        nvme: Double?,
        battery: Double?,
        fanRPM: Double?
    ) {
        self.startedAt = startedAt
        self.sampleCount = sampleCount
        self.cpu = cpu
        self.gpu = gpu
        self.nvme = nvme
        self.battery = battery
        self.fanRPM = fanRPM
    }
}

public struct ThermalChartModel: Equatable, Sendable {
    public let window: ThermalSeriesWindow
    public let coverage: ThermalChartCoverage
    public let fan: ThermalFanPresentation
    public let missingChannels: [ThermalChartChannel]
    public let points: [ThermalChartPoint]
    public let buckets: [ThermalBucketReadout]
    public let domainStart: Date
    public let domainEnd: Date
    public let temperatureLower: Double
    public let temperatureUpper: Double
    public let fanUpper: Double

    public init(
        window: ThermalSeriesWindow,
        coverage: ThermalChartCoverage,
        fan: ThermalFanPresentation,
        missingChannels: [ThermalChartChannel],
        points: [ThermalChartPoint],
        buckets: [ThermalBucketReadout],
        domainStart: Date,
        domainEnd: Date,
        temperatureLower: Double,
        temperatureUpper: Double,
        fanUpper: Double
    ) {
        self.window = window
        self.coverage = coverage
        self.fan = fan
        self.missingChannels = missingChannels
        self.points = points
        self.buckets = buckets
        self.domainStart = domainStart
        self.domainEnd = domainEnd
        self.temperatureLower = temperatureLower
        self.temperatureUpper = temperatureUpper
        self.fanUpper = fanUpper
    }
}

public struct ThermalMenuBarPillModel: Equatable, Sendable {
    public let systemWattsText: String?
    public let peakCelsiusText: String?
    public let thermalState: NativeThermalState

    public init(
        systemWattsText: String?,
        peakCelsiusText: String?,
        thermalState: NativeThermalState
    ) {
        self.systemWattsText = systemWattsText
        self.peakCelsiusText = peakCelsiusText
        self.thermalState = thermalState
    }
}

public enum ThermalPowerPresentation {
    public static let tickCount = 24
    public static let fullScaleWatts = 60.0
    public static let batteryFlowDeadbandWatts = 0.5
    public static let clusterHighLoadFraction = 0.85
    public static let collectingBucketLimit = 3

    public static func opticalCore(from flow: SystemPowerFlowSnapshot) -> OpticalPowerCoreModel {
        let system = acceptedSystemWatts(flow.systemLoadWatts)
        let adapter = acceptedAdapterWatts(flow.adapterInputWatts)
        let battery = acceptedBatteryWatts(flow.batteryNetWatts)
        let fraction = loadFraction(systemWatts: system)
        return OpticalPowerCoreModel(
            route: route(system: system, adapter: adapter, battery: battery, adapterConnected: flow.adapterConnected),
            systemWatts: system,
            adapterWatts: adapter,
            batteryNetWatts: battery,
            loadFraction: fraction,
            illuminatedTickCount: illuminatedTickCount(loadFraction: fraction)
        )
    }

    public static func route(
        system: Double?,
        adapter: Double?,
        battery: Double?,
        adapterConnected: Bool?
    ) -> PowerFlowRoute {
        if system == nil && adapter == nil && battery == nil && adapterConnected == nil {
            return .unavailable
        }
        if let battery, battery > batteryFlowDeadbandWatts { return .charging }
        if let battery, battery < -batteryFlowDeadbandWatts { return .discharging }
        if adapterConnected == true || (adapter ?? 0) > batteryFlowDeadbandWatts {
            return .adapterSupply
        }
        if adapterConnected == false && (system != nil || battery != nil) {
            return .discharging
        }
        return .unavailable
    }

    public static func acceptedSystemWatts(_ value: Double?) -> Double? {
        SystemPowerFlowSnapshot.acceptingSystemLoad(value)
    }

    public static func acceptedAdapterWatts(_ value: Double?) -> Double? {
        SystemPowerFlowSnapshot.acceptingAdapterInput(value)
    }

    public static func acceptedBatteryWatts(_ value: Double?) -> Double? {
        guard let value, value.isFinite, abs(value) <= 500 else { return nil }
        return value
    }

    public static func loadFraction(systemWatts: Double?) -> Double {
        guard let systemWatts, systemWatts.isFinite, systemWatts > 0 else { return 0 }
        return min(1, systemWatts / fullScaleWatts)
    }

    public static func illuminatedTickCount(loadFraction: Double) -> Int {
        guard loadFraction.isFinite, loadFraction > 0 else { return 0 }
        let count = Int((min(1, loadFraction) * Double(tickCount)).rounded())
        return min(tickCount, max(0, count))
    }

    public static func ringRevolutionsPerSecond(loadFraction: Double) -> Double {
        guard loadFraction.isFinite, loadFraction > 0 else { return 0 }
        return 0.035 + min(1, loadFraction) * 0.12
    }

    /// Degrees for a scale whose zero sits at 12 o'clock. A zero load does not spin.
    public static func ringAngleDegrees(at date: Date, loadFraction: Double) -> Double {
        let speed = ringRevolutionsPerSecond(loadFraction: loadFraction)
        guard speed > 0 else { return -90 }
        let cycle = 1 / speed
        let elapsed = date.timeIntervalSince1970.truncatingRemainder(dividingBy: cycle)
        return -90 + elapsed * speed * 360
    }

    public static func ripplePhase(at date: Date, animates: Bool) -> Double {
        guard animates else { return 0 }
        let period = 2.8
        let elapsed = date.timeIntervalSince1970.truncatingRemainder(dividingBy: period)
        return elapsed / period
    }

    public static func wattsNumber(_ value: Double?) -> String? {
        guard let value, value.isFinite else { return nil }
        return String(format: "%.1f", locale: posix, value)
    }

    public static func signedWattsNumber(_ value: Double?) -> String? {
        guard let value, value.isFinite else { return nil }
        return String(format: "%+.1f", locale: posix, value)
    }

    public static func celsiusNumber(_ value: Double?) -> String? {
        guard let value = acceptedCelsius(value) else { return nil }
        return String(format: "%.1f", locale: posix, value)
    }

    /// Fail-closed. A missing or non-positive frequency never becomes `0.00 GHz`.
    public static func frequencyText(hertz: Double?) -> String? {
        guard let hertz, hertz.isFinite, hertz >= 1_000_000 else { return nil }
        if hertz >= 100_000_000 {
            return String(format: "%.2f GHz", locale: posix, hertz / 1_000_000_000)
        }
        return String(format: "%.0f MHz", locale: posix, hertz / 1_000_000)
    }

    public static func clusterRows(from snapshot: CPUClusterFrequencySnapshot?) -> [ClusterFrequencyRowModel] {
        guard let snapshot else { return [] }
        let order: [CPUClusterRole: Int] = [.efficiency: 0, .performance: 1, .performanceSuper: 2]
        return snapshot.clusters.compactMap { reading -> ClusterFrequencyRowModel? in
            guard let text = frequencyText(hertz: reading.currentHertz),
                  reading.maximumHertz.isFinite,
                  reading.maximumHertz > 0,
                  let current = reading.currentHertz,
                  current.isFinite,
                  current > 0 else {
                return nil
            }
            let fraction = min(1, max(0, current / reading.maximumHertz))
            return ClusterFrequencyRowModel(
                role: reading.role,
                name: reading.name,
                frequencyText: text,
                activeFraction: fraction
            )
        }
        .sorted { lhs, rhs in
            let left = order[lhs.role] ?? 9
            let right = order[rhs.role] ?? 9
            if left != right { return left < right }
            return lhs.name < rhs.name
        }
    }

    public static func attributionReason(
        thermalState: NativeThermalState,
        clusterRows: [ClusterFrequencyRowModel],
        activeInferenceCount: Int
    ) -> ThermalAttributionReason {
        guard activeInferenceCount > 0 else { return .none }
        let thermal = thermalState == .fair || thermalState == .serious || thermalState == .critical
        let highLoad = clusterRows.contains { $0.activeFraction >= clusterHighLoadFraction }
        switch (thermal, highLoad) {
        case (true, true): return .thermalPressureAndClusterHighLoad
        case (true, false): return .thermalPressure
        case (false, true): return .clusterHighLoad
        case (false, false): return .none
        }
    }

    public static func menuBarPill(
        flow: SystemPowerFlowSnapshot,
        coreCelsius: Double?,
        thermalState: NativeThermalState
    ) -> ThermalMenuBarPillModel {
        ThermalMenuBarPillModel(
            systemWattsText: wattsNumber(acceptedSystemWatts(flow.systemLoadWatts)),
            peakCelsiusText: celsiusNumber(coreCelsius),
            thermalState: thermalState
        )
    }

    public static func chart(
        slice: ThermalSeriesSlice,
        fanCount: Int?,
        now: Date
    ) -> ThermalChartModel {
        let domainEnd = now
        let domainStart = now.addingTimeInterval(-slice.window.duration)
        let gap = ThermalTimeSeriesBuffer.bucketSeconds * 1.5
        var segment = 0
        var previousStart: Date?
        var points: [ThermalChartPoint] = []
        var buckets: [ThermalBucketReadout] = []
        var temperatures: [Double] = []
        var fanPeaks: [Double] = []

        for bucket in slice.buckets where bucket.sampleCount > 0 {
            if let previousStart, bucket.startedAt.timeIntervalSince(previousStart) > gap {
                segment += 1
            }
            previousStart = bucket.startedAt
            let cpu = acceptedCelsius(bucket.cpuCelsiusMean)
            let gpu = acceptedCelsius(bucket.gpuCelsiusMean)
            let nvme = acceptedCelsius(bucket.nvmeCelsiusMean)
            let battery = acceptedCelsius(bucket.batteryCelsiusMean)
            let fan = acceptedFanRPM(bucket.fanRPMMean, fanCount: fanCount)
            let readout = ThermalBucketReadout(
                startedAt: bucket.startedAt,
                sampleCount: bucket.sampleCount,
                cpu: cpu,
                gpu: gpu,
                nvme: nvme,
                battery: battery,
                fanRPM: fan
            )
            buckets.append(readout)
            append(&points, channel: .cpu, value: cpu, bucket: readout, segment: segment, into: &temperatures)
            append(&points, channel: .gpu, value: gpu, bucket: readout, segment: segment, into: &temperatures)
            append(&points, channel: .nvme, value: nvme, bucket: readout, segment: segment, into: &temperatures)
            append(&points, channel: .battery, value: battery, bucket: readout, segment: segment, into: &temperatures)
            if let fan {
                points.append(ThermalChartPoint(channel: .fan, startedAt: bucket.startedAt, value: fan, segment: segment))
                fanPeaks.append(fan)
            }
        }

        let temperatureChannels: [ThermalChartChannel] = [.cpu, .gpu, .nvme, .battery]
        let missing = temperatureChannels.filter { channel in
            !points.contains { $0.channel == channel }
        }
        let fan: ThermalFanPresentation
        if fanCount == 0 {
            fan = .fanless
        } else if fanPeaks.isEmpty {
            fan = .unavailable
        } else {
            fan = .measured
        }

        let coverage: ThermalChartCoverage
        if buckets.isEmpty {
            coverage = .empty
        } else if buckets.count < collectingBucketLimit {
            coverage = .collecting
        } else if !missing.isEmpty {
            coverage = .degraded
        } else {
            coverage = .ready
        }

        let lower: Double
        let upper: Double
        if let minValue = temperatures.min(), let maxValue = temperatures.max() {
            let span = max(8, maxValue - minValue)
            let pad = max(1.5, span * 0.12)
            lower = minValue - pad
            upper = maxValue + pad
        } else {
            lower = 20
            upper = 80
        }
        let fanUpper = max(1_200, (fanPeaks.max() ?? 0) * 1.18)

        return ThermalChartModel(
            window: slice.window,
            coverage: coverage,
            fan: fan,
            missingChannels: missing,
            points: points,
            buckets: buckets,
            domainStart: domainStart,
            domainEnd: domainEnd,
            temperatureLower: lower,
            temperatureUpper: upper,
            fanUpper: fanUpper
        )
    }

    public static func nearestBucket(
        in buckets: [ThermalBucketReadout],
        to date: Date
    ) -> ThermalBucketReadout? {
        buckets.min { lhs, rhs in
            abs(lhs.startedAt.timeIntervalSince(date)) < abs(rhs.startedAt.timeIntervalSince(date))
        }
    }

    public static func acceptedCelsius(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 1, value <= 120 else { return nil }
        return value
    }

    public static func acceptedFanRPM(_ value: Double?, fanCount: Int?) -> Double? {
        guard fanCount != 0, let value, value.isFinite, value >= 0, value <= 20_000 else { return nil }
        if fanCount == nil && value == 0 { return nil }
        return value
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    private static func append(
        _ points: inout [ThermalChartPoint],
        channel: ThermalChartChannel,
        value: Double?,
        bucket: ThermalBucketReadout,
        segment: Int,
        into temperatures: inout [Double]
    ) {
        guard let value else { return }
        points.append(ThermalChartPoint(
            channel: channel,
            startedAt: bucket.startedAt,
            value: value,
            segment: segment
        ))
        temperatures.append(value)
    }
}

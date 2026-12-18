import Darwin
import Foundation
import IOKit

/// Read-only whole-machine power flow. Missing or implausible sensors stay `nil`.
public struct SystemPowerFlowSnapshot: Equatable, Sendable {
    public let systemLoadWatts: Double?
    public let systemLoadSource: String?
    public let adapterInputWatts: Double?
    public let adapterInputSource: String?
    public let batteryNetWatts: Double?
    public let batteryNetSource: String?
    public let adapterConnected: Bool?

    public init(
        systemLoadWatts: Double?,
        systemLoadSource: String?,
        adapterInputWatts: Double?,
        adapterInputSource: String?,
        batteryNetWatts: Double?,
        batteryNetSource: String?,
        adapterConnected: Bool?
    ) {
        self.systemLoadWatts = systemLoadWatts
        self.systemLoadSource = systemLoadSource
        self.adapterInputWatts = adapterInputWatts
        self.adapterInputSource = adapterInputSource
        self.batteryNetWatts = batteryNetWatts
        self.batteryNetSource = batteryNetSource
        self.adapterConnected = adapterConnected
    }

    public static let unavailable = SystemPowerFlowSnapshot(
        systemLoadWatts: nil,
        systemLoadSource: nil,
        adapterInputWatts: nil,
        adapterInputSource: nil,
        batteryNetWatts: nil,
        batteryNetSource: nil,
        adapterConnected: nil
    )

    public static func acceptingSystemLoad(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0, value <= 500 else { return nil }
        return value
    }

    public static func acceptingAdapterInput(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0, value <= 500 else { return nil }
        return value
    }

    /// Positive watts charge the battery. Negative watts discharge it.
    /// The two readings are multiplied only when both were actually read.
    public static func batteryNetWatts(voltageMillivolts: Int?, amperageMilliamps: Int?) -> Double? {
        guard let voltageMillivolts, voltageMillivolts > 0,
              let amperageMilliamps, (-100_000...100_000).contains(amperageMilliamps) else {
            return nil
        }
        let watts = (Double(voltageMillivolts) * Double(amperageMilliamps)) / 1_000_000
        guard watts.isFinite, abs(watts) <= 500 else { return nil }
        return watts
    }

    public static func batteryNetWatts(from battery: BatteryLongevitySnapshot) -> Double? {
        guard battery.availability == .present else { return nil }
        return batteryNetWatts(
            voltageMillivolts: battery.voltageMillivolts,
            amperageMilliamps: battery.amperageMilliamps
        )
    }

    public var jsonValue: JSONValue {
        .object([
            "system_load_watts": systemLoadWatts.map(JSONValue.number) ?? .null,
            "system_load_source": systemLoadSource.map(JSONValue.string) ?? .null,
            "adapter_input_watts": adapterInputWatts.map(JSONValue.number) ?? .null,
            "adapter_input_source": adapterInputSource.map(JSONValue.string) ?? .null,
            "battery_net_watts": batteryNetWatts.map(JSONValue.number) ?? .null,
            "battery_net_source": batteryNetSource.map(JSONValue.string) ?? .null,
            "adapter_connected": adapterConnected.map(JSONValue.bool) ?? .null
        ])
    }
}

public enum CPUClusterRole: String, Codable, Equatable, Sendable {
    case efficiency
    case performance
    case performanceSuper = "super"
}

public struct CPUClusterFrequencyReading: Equatable, Sendable {
    public let role: CPUClusterRole
    public let name: String
    public let currentHertz: Double?
    public let maximumHertz: Double
    public let activeStateCount: Int

    public init(
        role: CPUClusterRole,
        name: String,
        currentHertz: Double?,
        maximumHertz: Double,
        activeStateCount: Int
    ) {
        self.role = role
        self.name = name
        self.currentHertz = currentHertz
        self.maximumHertz = maximumHertz
        self.activeStateCount = activeStateCount
    }
}

public struct CPUClusterFrequencySnapshot: Equatable, Sendable {
    public let source: String
    public let clusters: [CPUClusterFrequencyReading]

    public init(source: String, clusters: [CPUClusterFrequencyReading]) {
        self.source = source
        self.clusters = clusters
    }

    public var jsonValue: JSONValue {
        .object([
            "source": .string(source),
            "clusters": .array(clusters.map { cluster in
                .object([
                    "role": .string(cluster.role.rawValue),
                    "name": .string(cluster.name),
                    "current_hertz": cluster.currentHertz.map(JSONValue.number) ?? .null,
                    "maximum_hertz": .number(cluster.maximumHertz),
                    "active_state_count": .number(Double(cluster.activeStateCount))
                ])
            })
        ])
    }
}

public struct ClusterResidencyState: Equatable, Sendable {
    public let name: String
    public let residency: UInt64

    public init(name: String, residency: UInt64) {
        self.name = name
        self.residency = residency
    }
}

public struct ClusterResidencyChannel: Equatable, Sendable {
    public let name: String
    public let states: [ClusterResidencyState]

    public init(name: String, states: [ClusterResidencyState]) {
        self.name = name
        self.states = states
    }
}

public enum ClusterFrequencyCalculator {
    public static let sourceLabel = "ioreport_residency_delta"

    /// `intervalResidencies` must already be a delta between two samples.
    /// Returns nil when there is no cluster, a state name cannot be indexed,
    /// or a frequency table does not uniquely match the active state count.
    public static func snapshot(
        intervalResidencies: [ClusterResidencyChannel],
        frequencyTablesHertz: [[Double]]
    ) -> CPUClusterFrequencySnapshot? {
        let selected = intervalResidencies.filter { isPerformanceClusterChannel($0.name) }
        guard !selected.isEmpty else { return nil }
        var readings: [CPUClusterFrequencyReading] = []
        for channel in selected.sorted(by: { $0.name < $1.name }) {
            guard let reading = reading(for: channel, tables: frequencyTablesHertz) else {
                return nil
            }
            readings.append(reading)
        }
        return CPUClusterFrequencySnapshot(source: sourceLabel, clusters: readings)
    }

    public static func isPerformanceClusterChannel(_ name: String) -> Bool {
        if name == "ECPU" || name == "PCPU" { return true }
        guard name.hasPrefix("PCPU"), name.count > 4 else { return false }
        return name.dropFirst(4).allSatisfy(\.isNumber)
    }

    public static func role(forChannelName name: String) -> CPUClusterRole {
        if name == "ECPU" { return .efficiency }
        if name == "PCPU" { return .performance }
        return .performanceSuper
    }

    public static func hertzTable(fromSRAM data: Data) -> [Double]? {
        guard data.count >= 8, data.count.isMultiple(of: 8) else { return nil }
        var raw: [UInt32] = []
        raw.reserveCapacity(data.count / 8)
        for offset in stride(from: data.startIndex, to: data.endIndex, by: 8) {
            let freq = UInt32(data[offset])
                | (UInt32(data[offset + 1]) << 8)
                | (UInt32(data[offset + 2]) << 16)
                | (UInt32(data[offset + 3]) << 24)
            raw.append(freq)
        }
        guard let maxValue = raw.max(), maxValue > 0 else { return nil }
        let scale: Double
        if maxValue >= 100_000_000 {
            scale = 1
        } else if maxValue >= 100_000 {
            scale = 1_000
        } else {
            return nil
        }
        let hertz = raw.map { Double($0) * scale }
        guard hertz.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        for index in 1..<hertz.count where hertz[index] < hertz[index - 1] {
            return nil
        }
        return hertz
    }

    public static func selectTable(activeCount: Int, tables: [[Double]]) -> [Double]? {
        guard activeCount > 0 else { return nil }
        let matches = tables.filter { $0.count == activeCount }
        guard let first = matches.first else { return nil }
        guard matches.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    private static func reading(
        for channel: ClusterResidencyChannel,
        tables: [[Double]]
    ) -> CPUClusterFrequencyReading? {
        var indexed: [(index: Int, residency: UInt64)] = []
        for state in channel.states where !isIdleOrOff(state.name) {
            guard let index = voltageIndex(state.name) else { return nil }
            indexed.append((index, state.residency))
        }
        indexed.sort { $0.index < $1.index }
        guard indexed.map(\.index) == Array(0..<indexed.count) else { return nil }
        guard let table = selectTable(activeCount: indexed.count, tables: tables),
              let maximum = table.max() else {
            return nil
        }
        var weighted = 0.0
        var total = 0.0
        for (state, hertz) in zip(indexed, table) {
            let residency = Double(state.residency)
            weighted += residency * hertz
            total += residency
        }
        let current = total > 0 ? weighted / total : nil
        return CPUClusterFrequencyReading(
            role: role(forChannelName: channel.name),
            name: channel.name,
            currentHertz: current,
            maximumHertz: maximum,
            activeStateCount: indexed.count
        )
    }

    static func isIdleOrOff(_ name: String) -> Bool {
        let token = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if token.isEmpty { return true }
        return token == "IDLE" || token == "DOWN" || token == "OFF"
            || token.contains("IDLE") || token.contains("DOWN") || token.contains("OFF")
    }

    static func voltageIndex(_ name: String) -> Int? {
        guard name.count >= 4, name.first == "V", let separator = name.firstIndex(of: "P") else {
            return nil
        }
        let low = name[name.index(after: name.startIndex)..<separator]
        let high = name[name.index(after: separator)...]
        guard !low.isEmpty, !high.isEmpty,
              low.allSatisfy(\.isNumber), high.allSatisfy(\.isNumber),
              let index = Int(low) else {
            return nil
        }
        return index
    }
}

public struct ThermalThrottleAttribution: Equatable, Sendable {
    public let thermalState: NativeThermalState
    public let isThrottling: Bool
    public let activeLocalInferenceCount: Int
    public let attributesToLocalInference: Bool
    public let summary: String

    public init(
        thermalState: NativeThermalState,
        isThrottling: Bool,
        activeLocalInferenceCount: Int,
        attributesToLocalInference: Bool,
        summary: String
    ) {
        self.thermalState = thermalState
        self.isThrottling = isThrottling
        self.activeLocalInferenceCount = activeLocalInferenceCount
        self.attributesToLocalInference = attributesToLocalInference
        self.summary = summary
    }

    public static func make(
        thermalState: NativeThermalState,
        activeLocalInferenceCount: Int
    ) -> ThermalThrottleAttribution {
        let count = max(0, activeLocalInferenceCount)
        let throttling = thermalState == .fair || thermalState == .serious || thermalState == .critical
        let attributes = throttling && count > 0
        let summary: String
        if attributes {
            summary = "Thermal state \(thermalState.rawValue) while \(count) local inference instance(s) are running."
        } else if throttling {
            summary = "Thermal state \(thermalState.rawValue). No active local inference instance was found."
        } else {
            summary = "Thermal state \(thermalState.rawValue). The system is not in a throttling state."
        }
        return ThermalThrottleAttribution(
            thermalState: thermalState,
            isThrottling: throttling,
            activeLocalInferenceCount: count,
            attributesToLocalInference: attributes,
            summary: summary
        )
    }

    public var jsonValue: JSONValue {
        .object([
            "thermal_state": .string(thermalState.rawValue),
            "is_throttling": .bool(isThrottling),
            "active_local_inference_count": .number(Double(activeLocalInferenceCount)),
            "attributes_to_local_inference": .bool(attributesToLocalInference),
            "summary": .string(summary)
        ])
    }
}

public struct ThermalSeriesSample: Equatable, Sendable {
    public var cpuCelsius: Double?
    public var gpuCelsius: Double?
    public var nvmeCelsius: Double?
    public var batteryCelsius: Double?
    public var fanRPM: Double?
    public var thermalState: NativeThermalState

    public init(
        cpuCelsius: Double? = nil,
        gpuCelsius: Double? = nil,
        nvmeCelsius: Double? = nil,
        batteryCelsius: Double? = nil,
        fanRPM: Double? = nil,
        thermalState: NativeThermalState = .unknown
    ) {
        self.cpuCelsius = cpuCelsius
        self.gpuCelsius = gpuCelsius
        self.nvmeCelsius = nvmeCelsius
        self.batteryCelsius = batteryCelsius
        self.fanRPM = fanRPM
        self.thermalState = thermalState
    }
}

public enum ThermalSeriesWindow: String, Equatable, Sendable {
    case tenMinutes = "10m"
    case thirtyMinutes = "30m"
    case oneHour = "1h"

    public var duration: TimeInterval {
        switch self {
        case .tenMinutes: return 600
        case .thirtyMinutes: return 1_800
        case .oneHour: return 3_600
        }
    }
}

public struct ThermalSeriesBucket: Equatable, Sendable {
    public let startedAt: Date
    public let sampleCount: Int
    public let cpuCelsiusMean: Double?
    public let cpuCelsiusPeak: Double?
    public let gpuCelsiusMean: Double?
    public let gpuCelsiusPeak: Double?
    public let nvmeCelsiusMean: Double?
    public let nvmeCelsiusPeak: Double?
    public let batteryCelsiusMean: Double?
    public let batteryCelsiusPeak: Double?
    public let fanRPMMean: Double?
    public let fanRPMPeak: Double?
    public let thermalState: NativeThermalState

    public init(
        startedAt: Date,
        sampleCount: Int,
        cpuCelsiusMean: Double?,
        cpuCelsiusPeak: Double?,
        gpuCelsiusMean: Double?,
        gpuCelsiusPeak: Double?,
        nvmeCelsiusMean: Double?,
        nvmeCelsiusPeak: Double?,
        batteryCelsiusMean: Double?,
        batteryCelsiusPeak: Double?,
        fanRPMMean: Double?,
        fanRPMPeak: Double?,
        thermalState: NativeThermalState
    ) {
        self.startedAt = startedAt
        self.sampleCount = sampleCount
        self.cpuCelsiusMean = cpuCelsiusMean
        self.cpuCelsiusPeak = cpuCelsiusPeak
        self.gpuCelsiusMean = gpuCelsiusMean
        self.gpuCelsiusPeak = gpuCelsiusPeak
        self.nvmeCelsiusMean = nvmeCelsiusMean
        self.nvmeCelsiusPeak = nvmeCelsiusPeak
        self.batteryCelsiusMean = batteryCelsiusMean
        self.batteryCelsiusPeak = batteryCelsiusPeak
        self.fanRPMMean = fanRPMMean
        self.fanRPMPeak = fanRPMPeak
        self.thermalState = thermalState
    }
}

public struct ThermalSeriesSlice: Equatable, Sendable {
    public let window: ThermalSeriesWindow
    public let buckets: [ThermalSeriesBucket]

    public init(window: ThermalSeriesWindow, buckets: [ThermalSeriesBucket]) {
        self.window = window
        self.buckets = buckets
    }

    public static let empty = ThermalSeriesSlice(window: .tenMinutes, buckets: [])

    public var jsonValue: JSONValue {
        .object([
            "window": .string(window.rawValue),
            "bucket_seconds": .number(ThermalTimeSeriesBuffer.bucketSeconds),
            "capacity": .number(Double(ThermalTimeSeriesBuffer.capacity)),
            "buckets": .array(buckets.map { bucket in
                .object([
                    "started_at": .string(ThermalTimeSeriesBuffer.iso8601(bucket.startedAt)),
                    "sample_count": .number(Double(bucket.sampleCount)),
                    "cpu_celsius_mean": bucket.cpuCelsiusMean.map(JSONValue.number) ?? .null,
                    "cpu_celsius_peak": bucket.cpuCelsiusPeak.map(JSONValue.number) ?? .null,
                    "gpu_celsius_mean": bucket.gpuCelsiusMean.map(JSONValue.number) ?? .null,
                    "gpu_celsius_peak": bucket.gpuCelsiusPeak.map(JSONValue.number) ?? .null,
                    "nvme_celsius_mean": bucket.nvmeCelsiusMean.map(JSONValue.number) ?? .null,
                    "nvme_celsius_peak": bucket.nvmeCelsiusPeak.map(JSONValue.number) ?? .null,
                    "battery_celsius_mean": bucket.batteryCelsiusMean.map(JSONValue.number) ?? .null,
                    "battery_celsius_peak": bucket.batteryCelsiusPeak.map(JSONValue.number) ?? .null,
                    "fan_rpm_mean": bucket.fanRPMMean.map(JSONValue.number) ?? .null,
                    "fan_rpm_peak": bucket.fanRPMPeak.map(JSONValue.number) ?? .null,
                    "thermal_state": .string(bucket.thermalState.rawValue)
                ])
            })
        ])
    }
}

/// Fixed 5-second buckets. Missing time is left absent; nothing is interpolated.
public struct ThermalTimeSeriesBuffer: Equatable, Sendable {
    public static let bucketSeconds: Double = 5
    public static let capacity = 720
    public static let maximumStorageBytes = 64 * 1_024

    private struct Slot: Equatable {
        var start: Int64 = 0
        var count: UInt16 = 0
        var cpuN: UInt16 = 0
        var gpuN: UInt16 = 0
        var nvmeN: UInt16 = 0
        var batteryN: UInt16 = 0
        var fanN: UInt16 = 0
        var thermalRank: UInt8 = 0
        var cpuSum: Float = 0
        var cpuPeak: Float = 0
        var gpuSum: Float = 0
        var gpuPeak: Float = 0
        var nvmeSum: Float = 0
        var nvmePeak: Float = 0
        var batterySum: Float = 0
        var batteryPeak: Float = 0
        var fanSum: Float = 0
        var fanPeak: Float = 0

        mutating func add(_ sample: ThermalSeriesSample) {
            count = count &+ 1
            Self.accumulate(sample.cpuCelsius, sum: &cpuSum, peak: &cpuPeak, n: &cpuN)
            Self.accumulate(sample.gpuCelsius, sum: &gpuSum, peak: &gpuPeak, n: &gpuN)
            Self.accumulate(sample.nvmeCelsius, sum: &nvmeSum, peak: &nvmePeak, n: &nvmeN)
            Self.accumulate(sample.batteryCelsius, sum: &batterySum, peak: &batteryPeak, n: &batteryN)
            Self.accumulate(sample.fanRPM, sum: &fanSum, peak: &fanPeak, n: &fanN)
            thermalRank = max(thermalRank, Self.rank(sample.thermalState))
        }

        var bucket: ThermalSeriesBucket {
            ThermalSeriesBucket(
                startedAt: Date(timeIntervalSince1970: TimeInterval(start)),
                sampleCount: Int(count),
                cpuCelsiusMean: mean(cpuSum, cpuN),
                cpuCelsiusPeak: peak(cpuPeak, cpuN),
                gpuCelsiusMean: mean(gpuSum, gpuN),
                gpuCelsiusPeak: peak(gpuPeak, gpuN),
                nvmeCelsiusMean: mean(nvmeSum, nvmeN),
                nvmeCelsiusPeak: peak(nvmePeak, nvmeN),
                batteryCelsiusMean: mean(batterySum, batteryN),
                batteryCelsiusPeak: peak(batteryPeak, batteryN),
                fanRPMMean: mean(fanSum, fanN),
                fanRPMPeak: peak(fanPeak, fanN),
                thermalState: Self.state(thermalRank)
            )
        }

        private func mean(_ sum: Float, _ count: UInt16) -> Double? {
            guard count > 0 else { return nil }
            return Double(sum) / Double(count)
        }

        private func peak(_ peak: Float, _ count: UInt16) -> Double? {
            guard count > 0 else { return nil }
            return Double(peak)
        }

        private static func accumulate(
            _ value: Double?,
            sum: inout Float,
            peak: inout Float,
            n: inout UInt16
        ) {
            guard let value, value.isFinite else { return }
            if n == 0 {
                peak = Float(value)
            } else {
                peak = max(peak, Float(value))
            }
            sum += Float(value)
            n = n &+ 1
        }

        private static func rank(_ state: NativeThermalState) -> UInt8 {
            switch state {
            case .unknown: return 0
            case .nominal: return 1
            case .fair: return 2
            case .serious: return 3
            case .critical: return 4
            }
        }

        private static func state(_ rank: UInt8) -> NativeThermalState {
            switch rank {
            case 4: return .critical
            case 3: return .serious
            case 2: return .fair
            case 1: return .nominal
            default: return .unknown
            }
        }
    }

    private var slots: [Slot]
    private var head = 0
    private var count = 0

    public init() {
        slots = Array(repeating: Slot(), count: Self.capacity)
    }

    public static var storageBytes: Int {
        MemoryLayout<Slot>.stride * capacity
    }

    public var occupiedCount: Int { count }

    public mutating func record(_ sample: ThermalSeriesSample, at date: Date) {
        let timestamp = date.timeIntervalSince1970
        guard timestamp.isFinite else { return }
        let units = (timestamp / Self.bucketSeconds).rounded(.down)
        guard units.isFinite, let unitCount = Int64(exactly: units) else { return }
        let (start, overflow) = unitCount.multipliedReportingOverflow(by: Int64(Self.bucketSeconds))
        guard !overflow else { return }
        if count > 0 {
            let last = (head - 1 + Self.capacity) % Self.capacity
            if slots[last].start == start {
                slots[last].add(sample)
                return
            }
            if start < slots[last].start {
                let first = (head - count + Self.capacity) % Self.capacity
                for offset in 0..<count {
                    let index = (first + offset) % Self.capacity
                    if slots[index].start == start {
                        slots[index].add(sample)
                        return
                    }
                }
                return
            }
        }
        slots[head] = Slot(start: start)
        slots[head].add(sample)
        head = (head + 1) % Self.capacity
        if count < Self.capacity {
            count += 1
        }
    }

    public func slice(window: ThermalSeriesWindow, now: Date = Date()) -> ThermalSeriesSlice {
        let cutoff = now.timeIntervalSince1970 - window.duration
        let nowSeconds = now.timeIntervalSince1970
        var buckets: [ThermalSeriesBucket] = []
        buckets.reserveCapacity(min(count, Self.capacity))
        if count > 0 {
            let first = (head - count + Self.capacity) % Self.capacity
            for offset in 0..<count {
                let slot = slots[(first + offset) % Self.capacity]
                guard slot.count > 0 else { continue }
                let start = TimeInterval(slot.start)
                let overlaps = start <= nowSeconds && start + Self.bucketSeconds > cutoff
                if overlaps {
                    buckets.append(slot.bucket)
                }
            }
        }
        return ThermalSeriesSlice(window: window, buckets: buckets)
    }

    static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

/// Dynamic, read-only bridge. It is not linked, and it returns nil instead of guessing.
final class AppleSiliconClusterFrequencyProbe {
    private var opened = false
    private var unavailable = false
    private var handle: UnsafeMutableRawPointer?
    private var channels: CFDictionary?
    private var subscription: UnsafeMutableRawPointer?
    private var previousSample: CFDictionary?
    private var frequencyTables: [[Double]]?

    #if arch(arm64)
    private typealias CopyChannelsFn = @convention(c) (
        CFString, CFString, UInt64, UInt64, UInt64
    ) -> Unmanaged<CFDictionary>?
    private typealias CreateSubscriptionFn = @convention(c) (
        UnsafeMutableRawPointer?,
        CFDictionary,
        UnsafeMutablePointer<Unmanaged<CFDictionary>?>,
        UInt64,
        UnsafeMutableRawPointer?
    ) -> UnsafeMutableRawPointer?
    private typealias CreateSamplesFn = @convention(c) (
        UnsafeMutableRawPointer?,
        CFDictionary,
        UnsafeMutableRawPointer?
    ) -> Unmanaged<CFDictionary>?
    private typealias CreateSamplesDeltaFn = @convention(c) (
        CFDictionary, CFDictionary, UnsafeMutableRawPointer?
    ) -> Unmanaged<CFDictionary>?
    private typealias ChannelNameFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias StateCountFn = @convention(c) (CFDictionary) -> Int32
    private typealias StateNameFn = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    private typealias StateResidencyFn = @convention(c) (CFDictionary, Int32) -> UInt64

    private var copyChannels: CopyChannelsFn?
    private var createSubscription: CreateSubscriptionFn?
    private var createSamples: CreateSamplesFn?
    private var createSamplesDelta: CreateSamplesDeltaFn?
    private var channelName: ChannelNameFn?
    private var stateCount: StateCountFn?
    private var stateName: StateNameFn?
    private var stateResidency: StateResidencyFn?
    #endif

    func sampleSnapshot() -> CPUClusterFrequencySnapshot? {
        #if arch(arm64)
        guard prepare() else { return nil }
        guard let current = absoluteSample() else { return nil }
        guard let previousSample else {
            self.retainPreviousSample(current)
            return nil
        }
        guard let delta = deltaSample(previous: previousSample, current: current) else {
            return nil
        }
        let interval = residencies(from: delta)
        self.retainPreviousSample(current)
        guard let interval else { return nil }
        return ClusterFrequencyCalculator.snapshot(
            intervalResidencies: interval,
            frequencyTablesHertz: loadFrequencyTables()
        )
        #else
        return nil
        #endif
    }

    deinit {
        if previousSample != nil {
            Self.changeOwnedCoreFoundationObjects(-1)
            previousSample = nil
        }
        if channels != nil {
            Self.changeOwnedCoreFoundationObjects(-1)
            channels = nil
        }
        if let subscription {
            Unmanaged<AnyObject>.fromOpaque(subscription).release()
            Self.changeOwnedCoreFoundationObjects(-1)
        }
        if let handle { dlclose(handle) }
    }

    /// Balances one unbalanced retain, including a `nil` out-parameter.
    static func consumeRetained<T: AnyObject>(_ value: Unmanaged<T>?) -> T? {
        value?.takeRetainedValue()
    }

    /// Balances the +1 retain written through `IOReportCreateSubscription`'s channel out-parameter.
    static func consumeRetainedSubscription(
        _ subscribed: Unmanaged<CFDictionary>?
    ) -> CFDictionary? {
        consumeRetained(subscribed)
    }

    private static let coreFoundationOwnershipLock = NSLock()
    private static var coreFoundationOwnershipCount = 0

    static var ownedCoreFoundationObjects: Int {
        coreFoundationOwnershipLock.lock()
        defer { coreFoundationOwnershipLock.unlock() }
        return coreFoundationOwnershipCount
    }

    /// True when this host publishes both pmgr frequency tables and an IOReport CPU Stats group.
    static func hostExposesClusterFrequencyChannels() -> Bool {
        #if arch(arm64)
        guard !pmgrFrequencyTables().isEmpty else { return false }
        return autoreleasepool { cpuStatsChannelGroupIsPresent() }
        #else
        return false
        #endif
    }

    static func changeOwnedCoreFoundationObjects(_ delta: Int) {
        coreFoundationOwnershipLock.lock()
        coreFoundationOwnershipCount += delta
        coreFoundationOwnershipLock.unlock()
    }

    static func ioReportChannelArray(in dictionary: CFDictionary) -> CFArray? {
        let key = "IOReportChannels" as CFString
        return withExtendedLifetime(key) { key in
            guard let raw = CFDictionaryGetValue(
                dictionary,
                Unmanaged.passUnretained(key).toOpaque()
            ) else {
                return nil
            }
            guard coreFoundationTypeID(raw) == CFArrayGetTypeID() else { return nil }
            return Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue()
        }
    }

    static func residencyDictionary(at index: CFIndex, in array: CFArray) -> CFDictionary? {
        guard index >= 0, index < CFArrayGetCount(array),
              let pointer = CFArrayGetValueAtIndex(array, index) else { return nil }
        guard coreFoundationTypeID(pointer) == CFDictionaryGetTypeID() else { return nil }
        return Unmanaged<CFDictionary>.fromOpaque(pointer).takeUnretainedValue()
    }

    static func channelDictionaries(in dictionary: CFDictionary) -> [CFDictionary]? {
        guard let array = ioReportChannelArray(in: dictionary) else { return nil }
        let count = CFArrayGetCount(array)
        guard count > 0, count < 64 else { return nil }
        var dictionaries: [CFDictionary] = []
        dictionaries.reserveCapacity(count)
        for index in 0..<count {
            guard let channel = residencyDictionary(at: index, in: array) else { return nil }
            dictionaries.append(channel)
        }
        return dictionaries
    }

    private static func coreFoundationTypeID(_ pointer: UnsafeRawPointer) -> CFTypeID {
        CFGetTypeID(Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue())
    }

    #if arch(arm64)
    private func prepare() -> Bool {
        if unavailable { return false }
        if opened { return copyChannels != nil && channels != nil && subscription != nil }
        opened = true
        guard !loadFrequencyTables().isEmpty else {
            unavailable = true
            return false
        }
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY) else {
            unavailable = true
            return false
        }
        self.handle = handle
        guard
            let copyChannels: CopyChannelsFn = symbol("IOReportCopyChannelsInGroup"),
            let createSubscription: CreateSubscriptionFn = symbol("IOReportCreateSubscription"),
            let createSamples: CreateSamplesFn = symbol("IOReportCreateSamples"),
            let createSamplesDelta: CreateSamplesDeltaFn = symbol("IOReportCreateSamplesDelta"),
            let channelName: ChannelNameFn = symbol("IOReportChannelGetChannelName"),
            let stateCount: StateCountFn = symbol("IOReportStateGetCount"),
            let stateName: StateNameFn = symbol("IOReportStateGetNameForIndex"),
            let stateResidency: StateResidencyFn = symbol("IOReportStateGetResidency")
        else {
            unavailable = true
            return false
        }
        self.copyChannels = copyChannels
        self.createSubscription = createSubscription
        self.createSamples = createSamples
        self.createSamplesDelta = createSamplesDelta
        self.channelName = channelName
        self.stateCount = stateCount
        self.stateName = stateName
        self.stateResidency = stateResidency

        let subscribedChannels = subscribeToCPUStats(copyChannels: copyChannels, createSubscription: createSubscription)
        // The temporary group dictionary is released inside `subscribeToCPUStats`.
        // Hand the freed heap pages back before the silent process settles.
        malloc_zone_pressure_relief(nil, 0)
        guard let created = subscribedChannels.subscription, let subbed = subscribedChannels.channels else {
            if let created = subscribedChannels.subscription {
                Unmanaged<AnyObject>.fromOpaque(created).release()
            }
            unavailable = true
            return false
        }
        channels = subbed
        subscription = created
        Self.changeOwnedCoreFoundationObjects(2)
        return true
    }

    private func subscribeToCPUStats(
        copyChannels: CopyChannelsFn,
        createSubscription: CreateSubscriptionFn
    ) -> (subscription: UnsafeMutableRawPointer?, channels: CFDictionary?) {
        guard let copied = copyChannels(
            "CPU Stats" as CFString,
            "CPU Complex Performance States" as CFString,
            0, 0, 0
        )?.takeRetainedValue() else {
            return (nil, nil)
        }
        var subscribed: Unmanaged<CFDictionary>?
        let created = createSubscription(nil, copied, &subscribed, 0, nil)
        let subbed = Self.consumeRetainedSubscription(subscribed)
        return (created, subbed)
    }

    private func retainPreviousSample(_ sample: CFDictionary) {
        if previousSample == nil {
            Self.changeOwnedCoreFoundationObjects(1)
        }
        previousSample = sample
    }

    private func symbol<T>(_ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    private func absoluteSample() -> CFDictionary? {
        guard let createSamples, let subscription, let channels else { return nil }
        return createSamples(subscription, channels, nil)?.takeRetainedValue()
    }

    private func deltaSample(previous: CFDictionary, current: CFDictionary) -> CFDictionary? {
        guard let createSamplesDelta else { return nil }
        return createSamplesDelta(previous, current, nil)?.takeRetainedValue()
    }

    private func residencies(from delta: CFDictionary) -> [ClusterResidencyChannel]? {
        guard let channelName, let stateCount, let stateName, let stateResidency else { return nil }
        guard let channelDictionaries = Self.channelDictionaries(in: delta) else { return nil }
        var channels: [ClusterResidencyChannel] = []
        for channel in channelDictionaries {
            guard let nameRef = channelName(channel)?.takeUnretainedValue() else { return nil }
            let name = nameRef as String
            guard ClusterFrequencyCalculator.isPerformanceClusterChannel(name) else { continue }
            let states = Int(stateCount(channel))
            guard states > 0, states < 64 else { return nil }
            var readings: [ClusterResidencyState] = []
            readings.reserveCapacity(states)
            for stateIndex in 0..<states {
                let label: String
                if let labelRef = stateName(channel, Int32(stateIndex))?.takeUnretainedValue() {
                    label = labelRef as String
                } else {
                    label = ""
                }
                readings.append(ClusterResidencyState(
                    name: label,
                    residency: stateResidency(channel, Int32(stateIndex))
                ))
            }
            channels.append(ClusterResidencyChannel(name: name, states: readings))
        }
        return channels
    }

    private func loadFrequencyTables() -> [[Double]] {
        if let frequencyTables { return frequencyTables }
        let loaded = Self.pmgrFrequencyTables()
        frequencyTables = loaded
        return loaded
    }

    private static func cpuStatsChannelGroupIsPresent() -> Bool {
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY) else { return false }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "IOReportCopyChannelsInGroup") else { return false }
        let copyChannels = unsafeBitCast(symbol, to: CopyChannelsFn.self)
        guard let copied = copyChannels(
            "CPU Stats" as CFString,
            "CPU Complex Performance States" as CFString,
            0, 0, 0
        )?.takeRetainedValue() else {
            return false
        }
        guard let channels = ioReportChannelArray(in: copied) else { return false }
        return CFArrayGetCount(channels) > 0
    }

    private static func pmgrFrequencyTables() -> [[Double]] {
        guard let entry = findRegistryEntry(named: "pmgr") else { return [] }
        defer { IOObjectRelease(entry) }
        var tables: [[Double]] = []
        for index in 0...24 {
            let key = "voltage-states\(index)-sram" as CFString
            guard let property = IORegistryEntryCreateCFProperty(
                entry,
                key,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() else { continue }
            let data: Data?
            if let bytes = property as? Data {
                data = bytes
            } else if let bytes = property as? NSData {
                data = bytes as Data
            } else {
                data = nil
            }
            if let data, let table = ClusterFrequencyCalculator.hertzTable(fromSRAM: data) {
                tables.append(table)
            }
        }
        return tables
    }

    private static func findRegistryEntry(named target: String) -> io_registry_entry_t? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        var found: io_registry_entry_t = 0
        var visited = 0
        func walk(_ entry: io_registry_entry_t, depth: Int) {
            if found != 0 || depth > 8 || visited > 2_000 { return }
            visited += 1
            var name = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(entry, &name)
            if String(cString: name) == target {
                IOObjectRetain(entry)
                found = entry
                return
            }
            var iterator: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(entry, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else {
                return
            }
            defer { IOObjectRelease(iterator) }
            var children = 0
            while children < 80 && found == 0 {
                let child = IOIteratorNext(iterator)
                if child == 0 { break }
                walk(child, depth: depth + 1)
                IOObjectRelease(child)
                children += 1
            }
        }
        walk(root, depth: 0)
        return found == 0 ? nil : found
    }
    #endif
}

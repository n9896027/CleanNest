import Darwin
import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration

public enum MenuBarMetric: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpu
    case memory
    case temperature
    case network
    case disk
    case gpu
    case fan
    case battery

    public var id: String { rawValue }
}

public enum NativeMetricHealthLevel: Int, Comparable, Codable, Sendable {
    case normal
    case warning
    case critical

    public static func < (lhs: NativeMetricHealthLevel, rhs: NativeMetricHealthLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum NativeMetricRiskDirection: String, Codable, Sendable {
    case higherIsWorse
    case lowerIsWorse
}

public struct NativeMetricHealthAssessment: Equatable, Sendable {
    public let metric: MenuBarMetric
    public let level: NativeMetricHealthLevel
    public let reason: String
    public let observedValue: Double?
    public let observedDescription: String
    public let riskDirection: NativeMetricRiskDirection

    public init(
        metric: MenuBarMetric,
        level: NativeMetricHealthLevel,
        reason: String,
        observedValue: Double?,
        observedDescription: String,
        riskDirection: NativeMetricRiskDirection
    ) {
        self.metric = metric
        self.level = level
        self.reason = reason
        self.observedValue = observedValue
        self.observedDescription = observedDescription
        self.riskDirection = riskDirection
    }
}

public enum NativeThermalState: String, Codable, Sendable {
    case nominal
    case fair
    case serious
    case critical
    case unknown

    public var displayName: String {
        switch self {
        case .nominal: return "未触发降频"
        case .fair: return "温升"
        case .serious: return "高温降频"
        case .critical: return "严重过热"
        case .unknown: return "未知"
        }
    }

    var healthLevel: NativeMetricHealthLevel {
        switch self {
        case .nominal, .unknown: return .normal
        case .fair: return .warning
        case .serious, .critical: return .critical
        }
    }
}

public enum MenuBarMetricStyle: String, CaseIterable, Codable, Sendable {
    case text
    case graph
}

public enum MenuBarPresentationMode: String, CaseIterable, Codable, Sendable {
    case compact
    case separate
}

public enum MenuBarGroupingMode: String, CaseIterable, Codable, Sendable {
    case unified
    case individual
}

public enum MenuBarDiskDisplayMode: String, CaseIterable, Codable, Sendable {
    case freeSpace
    case usedPercent
}

public enum MenuBarTemperatureUnit: String, CaseIterable, Codable, Sendable {
    case celsius
    case fahrenheit
}

public enum MenuBarRefreshInterval: Int, CaseIterable, Codable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
}

public enum MenuBarNetworkMode: String, CaseIterable, Codable, Sendable {
    case automatic
    case physicalAggregate
    case specific
}

public struct MenuBarMetricPreference: Codable, Equatable, Sendable {
    public let metric: MenuBarMetric
    public var isEnabled: Bool
    public var style: MenuBarMetricStyle

    public init(metric: MenuBarMetric, isEnabled: Bool, style: MenuBarMetricStyle) {
        self.metric = metric
        self.isEnabled = isEnabled
        self.style = style
    }
}

public struct NativeAlertThresholds: Codable, Equatable, Sendable {
    public var cpuTemperatureWarningCelsius: Double
    public var cpuTemperatureCriticalCelsius: Double
    public var batteryTemperatureWarningCelsius: Double
    public var batteryTemperatureCriticalCelsius: Double
    public var diskFreeWarningPercent: Double
    public var diskFreeCriticalPercent: Double
    public var batteryLowWarningPercent: Double
    public var batteryLowCriticalPercent: Double
    public var fanLoadWarningPercent: Double
    public var memoryPressureWarningEnabled: Bool

    public init(
        cpuTemperatureWarningCelsius: Double = 85,
        cpuTemperatureCriticalCelsius: Double = 95,
        batteryTemperatureWarningCelsius: Double = 40,
        batteryTemperatureCriticalCelsius: Double = 45,
        diskFreeWarningPercent: Double = 10,
        diskFreeCriticalPercent: Double = 3,
        batteryLowWarningPercent: Double = 20,
        batteryLowCriticalPercent: Double = 10,
        fanLoadWarningPercent: Double = 85,
        memoryPressureWarningEnabled: Bool = true
    ) {
        self.cpuTemperatureWarningCelsius = cpuTemperatureWarningCelsius
        self.cpuTemperatureCriticalCelsius = cpuTemperatureCriticalCelsius
        self.batteryTemperatureWarningCelsius = batteryTemperatureWarningCelsius
        self.batteryTemperatureCriticalCelsius = batteryTemperatureCriticalCelsius
        self.diskFreeWarningPercent = diskFreeWarningPercent
        self.diskFreeCriticalPercent = diskFreeCriticalPercent
        self.batteryLowWarningPercent = batteryLowWarningPercent
        self.batteryLowCriticalPercent = batteryLowCriticalPercent
        self.fanLoadWarningPercent = fanLoadWarningPercent
        self.memoryPressureWarningEnabled = memoryPressureWarningEnabled
    }

    public static let defaults = NativeAlertThresholds()

    public var normalized: NativeAlertThresholds {
        let cpuWarning = cpuTemperatureWarningCelsius.clamped(to: 60...103)
        let cpuCritical = cpuTemperatureCriticalCelsius.clamped(
            to: (cpuWarning + 2)...110
        )
        let batteryWarning = batteryTemperatureWarningCelsius.clamped(to: 30...54)
        let batteryCritical = batteryTemperatureCriticalCelsius.clamped(
            to: (batteryWarning + 1)...60
        )
        let diskWarning = diskFreeWarningPercent.clamped(to: 5...30)
        let diskCritical = diskFreeCriticalPercent.clamped(
            to: 1...max(1, diskWarning - 1)
        )
        let batteryLowWarning = batteryLowWarningPercent.clamped(to: 15...40)
        let batteryLowCritical = batteryLowCriticalPercent.clamped(
            to: 2...max(2, batteryLowWarning - 1)
        )
        return NativeAlertThresholds(
            cpuTemperatureWarningCelsius: cpuWarning,
            cpuTemperatureCriticalCelsius: cpuCritical,
            batteryTemperatureWarningCelsius: batteryWarning,
            batteryTemperatureCriticalCelsius: batteryCritical,
            diskFreeWarningPercent: diskWarning,
            diskFreeCriticalPercent: diskCritical,
            batteryLowWarningPercent: batteryLowWarning,
            batteryLowCriticalPercent: batteryLowCritical,
            fanLoadWarningPercent: fanLoadWarningPercent.clamped(to: 60...100),
            memoryPressureWarningEnabled: memoryPressureWarningEnabled
        )
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, self))
    }
}

public struct MenuBarMonitorConfiguration: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var metrics: [MenuBarMetricPreference]
    public var presentationMode: MenuBarPresentationMode
    public var groupingMode: MenuBarGroupingMode
    public var autoHideIdleMetrics: Bool
    public var showLoadMicroBars: Bool
    public var showRuntimeGuardBadge: Bool
    public var diskDisplayMode: MenuBarDiskDisplayMode
    public var compactMetric: MenuBarMetric
    public var temperatureUnit: MenuBarTemperatureUnit
    public var refreshInterval: MenuBarRefreshInterval
    public var networkMode: MenuBarNetworkMode
    public var selectedNetworkInterface: String?
    public var globalHotKeyEnabled: Bool
    public var alertThresholds: NativeAlertThresholds

    public init(
        isEnabled: Bool,
        metrics: [MenuBarMetricPreference],
        presentationMode: MenuBarPresentationMode = .compact,
        groupingMode: MenuBarGroupingMode = .unified,
        autoHideIdleMetrics: Bool = true,
        showLoadMicroBars: Bool = true,
        showRuntimeGuardBadge: Bool = true,
        diskDisplayMode: MenuBarDiskDisplayMode = .freeSpace,
        compactMetric: MenuBarMetric = .cpu,
        temperatureUnit: MenuBarTemperatureUnit = .celsius,
        refreshInterval: MenuBarRefreshInterval = .twoSeconds,
        networkMode: MenuBarNetworkMode = .physicalAggregate,
        selectedNetworkInterface: String? = nil,
        globalHotKeyEnabled: Bool = true,
        alertThresholds: NativeAlertThresholds = .defaults
    ) {
        self.isEnabled = isEnabled
        self.metrics = metrics
        self.presentationMode = presentationMode
        self.groupingMode = groupingMode
        self.autoHideIdleMetrics = autoHideIdleMetrics
        self.showLoadMicroBars = showLoadMicroBars
        self.showRuntimeGuardBadge = showRuntimeGuardBadge
        self.diskDisplayMode = diskDisplayMode
        self.compactMetric = compactMetric
        self.temperatureUnit = temperatureUnit
        self.refreshInterval = refreshInterval
        self.networkMode = networkMode
        self.selectedNetworkInterface = selectedNetworkInterface
        self.globalHotKeyEnabled = globalHotKeyEnabled
        self.alertThresholds = alertThresholds.normalized
    }

    public static let defaults = MenuBarMonitorConfiguration(
        isEnabled: true,
        metrics: [
            MenuBarMetricPreference(metric: .cpu, isEnabled: true, style: .text),
            MenuBarMetricPreference(metric: .memory, isEnabled: true, style: .text),
            MenuBarMetricPreference(metric: .temperature, isEnabled: true, style: .text),
            MenuBarMetricPreference(metric: .network, isEnabled: true, style: .text),
            MenuBarMetricPreference(metric: .disk, isEnabled: true, style: .text),
            MenuBarMetricPreference(metric: .gpu, isEnabled: false, style: .text),
            MenuBarMetricPreference(metric: .fan, isEnabled: true, style: .text),
            MenuBarMetricPreference(metric: .battery, isEnabled: false, style: .text)
        ],
        presentationMode: .compact,
        groupingMode: .unified,
        autoHideIdleMetrics: true,
        showLoadMicroBars: true,
        showRuntimeGuardBadge: true,
        diskDisplayMode: .freeSpace,
        compactMetric: .cpu,
        temperatureUnit: .celsius,
        refreshInterval: .twoSeconds,
        networkMode: .physicalAggregate,
        selectedNetworkInterface: nil,
        globalHotKeyEnabled: true,
        alertThresholds: .defaults
    )

    public var normalized: MenuBarMonitorConfiguration {
        var seen = Set<MenuBarMetric>()
        let orderedSaved = metrics.filter { seen.insert($0.metric).inserted }
        let savedMetrics = Set(orderedSaved.map(\.metric))
        let completed = orderedSaved + MenuBarMetric.allCases
            .filter { !savedMetrics.contains($0) }
            .map { Self.defaults.preference(for: $0) }
        let enabled = completed.filter(\.isEnabled).map(\.metric)
        let validCompactMetric = enabled.contains(compactMetric)
            ? compactMetric
            : (enabled.first ?? .cpu)
        return MenuBarMonitorConfiguration(
            isEnabled: isEnabled,
            metrics: completed,
            presentationMode: presentationMode,
            groupingMode: groupingMode,
            autoHideIdleMetrics: autoHideIdleMetrics,
            showLoadMicroBars: showLoadMicroBars,
            showRuntimeGuardBadge: showRuntimeGuardBadge,
            diskDisplayMode: diskDisplayMode,
            compactMetric: validCompactMetric,
            temperatureUnit: temperatureUnit,
            refreshInterval: refreshInterval,
            networkMode: networkMode,
            selectedNetworkInterface: selectedNetworkInterface?.isEmpty == false
                ? selectedNetworkInterface
                : nil,
            globalHotKeyEnabled: globalHotKeyEnabled,
            alertThresholds: alertThresholds.normalized
        )
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case metrics
        case presentationMode
        case groupingMode
        case autoHideIdleMetrics
        case showLoadMicroBars
        case showRuntimeGuardBadge
        case diskDisplayMode
        case compactMetric
        case temperatureUnit
        case refreshInterval
        case networkMode
        case selectedNetworkInterface
        case globalHotKeyEnabled
        case alertThresholds
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try values.decodeIfPresent(Bool.self, forKey: .isEnabled)
            ?? Self.defaults.isEnabled
        metrics = try values.decodeIfPresent([MenuBarMetricPreference].self, forKey: .metrics)
            ?? Self.defaults.metrics
        presentationMode = try values.decodeIfPresent(
            MenuBarPresentationMode.self,
            forKey: .presentationMode
        ) ?? Self.defaults.presentationMode
        groupingMode = try values.decodeIfPresent(
            MenuBarGroupingMode.self,
            forKey: .groupingMode
        ) ?? Self.defaults.groupingMode
        autoHideIdleMetrics = try values.decodeIfPresent(
            Bool.self,
            forKey: .autoHideIdleMetrics
        ) ?? Self.defaults.autoHideIdleMetrics
        showLoadMicroBars = try values.decodeIfPresent(
            Bool.self,
            forKey: .showLoadMicroBars
        ) ?? Self.defaults.showLoadMicroBars
        showRuntimeGuardBadge = try values.decodeIfPresent(
            Bool.self,
            forKey: .showRuntimeGuardBadge
        ) ?? Self.defaults.showRuntimeGuardBadge
        diskDisplayMode = try values.decodeIfPresent(
            MenuBarDiskDisplayMode.self,
            forKey: .diskDisplayMode
        ) ?? Self.defaults.diskDisplayMode
        compactMetric = try values.decodeIfPresent(MenuBarMetric.self, forKey: .compactMetric)
            ?? Self.defaults.compactMetric
        temperatureUnit = try values.decodeIfPresent(
            MenuBarTemperatureUnit.self,
            forKey: .temperatureUnit
        ) ?? Self.defaults.temperatureUnit
        refreshInterval = try values.decodeIfPresent(
            MenuBarRefreshInterval.self,
            forKey: .refreshInterval
        ) ?? Self.defaults.refreshInterval
        networkMode = try values.decodeIfPresent(MenuBarNetworkMode.self, forKey: .networkMode)
            ?? Self.defaults.networkMode
        selectedNetworkInterface = try values.decodeIfPresent(
            String.self,
            forKey: .selectedNetworkInterface
        )
        globalHotKeyEnabled = try values.decodeIfPresent(Bool.self, forKey: .globalHotKeyEnabled)
            ?? Self.defaults.globalHotKeyEnabled
        alertThresholds = try values.decodeIfPresent(
            NativeAlertThresholds.self,
            forKey: .alertThresholds
        ) ?? Self.defaults.alertThresholds
    }

    public func preference(for metric: MenuBarMetric) -> MenuBarMetricPreference {
        metrics.first(where: { $0.metric == metric })
            ?? MenuBarMetricPreference(metric: metric, isEnabled: false, style: .text)
    }

    public mutating func setEnabled(_ enabled: Bool, for metric: MenuBarMetric) {
        update(metric) { $0.isEnabled = enabled }
    }

    public mutating func setStyle(_ style: MenuBarMetricStyle, for metric: MenuBarMetric) {
        update(metric) { $0.style = style }
    }

    public mutating func move(_ metric: MenuBarMetric, by offset: Int) {
        guard let source = metrics.firstIndex(where: { $0.metric == metric }) else { return }
        let destination = min(metrics.count - 1, max(0, source + offset))
        guard source != destination else { return }
        let value = metrics.remove(at: source)
        metrics.insert(value, at: destination)
    }

    public mutating func moveMetric(_ sourceMetric: MenuBarMetric, to destinationMetric: MenuBarMetric) {
        guard sourceMetric != destinationMetric,
              let sourceIndex = metrics.firstIndex(where: { $0.metric == sourceMetric }),
              let destIndex = metrics.firstIndex(where: { $0.metric == destinationMetric }) else {
            return
        }
        let item = metrics.remove(at: sourceIndex)
        metrics.insert(item, at: destIndex)
    }

    private mutating func update(
        _ metric: MenuBarMetric,
        change: (inout MenuBarMetricPreference) -> Void
    ) {
        if let index = metrics.firstIndex(where: { $0.metric == metric }) {
            change(&metrics[index])
        } else {
            var value = Self.defaults.preference(for: metric)
            change(&value)
            metrics.append(value)
        }
    }
}

public struct NativeMonitorSample: Equatable, Sendable {
    fileprivate static let noBatteryStatus = "这台 Mac 没有内置电池"
    public var hasCompleteBatteryReading: Bool {
        batteryStatus == Self.noBatteryStatus || (batteryStatus != nil && batteryLevel != nil)
    }

    public let sampledAt: Date
    public let cpuUsage: Double?
    public let cpuUserPercent: Double?
    public let cpuSystemPercent: Double?
    public let cpuIdlePercent: Double?
    public let memoryUsedPercent: Double?
    public let memoryUsedBytes: Int64?
    public let memoryTotalBytes: Int64?
    public let memoryPressureLevel: MemoryPressureLevel
    public let diskUsedPercent: Double?
    public let diskFreeBytes: Int64?
    public let diskReadBytesPerSecond: Double?
    public let diskWriteBytesPerSecond: Double?
    public let networkDownloadBytesPerSecond: Double?
    public let networkUploadBytesPerSecond: Double?
    public let networkInterfaceName: String?
    public let availableNetworkInterfaces: [String]
    public let gpuUsage: Double?
    public let gpuRendererUsage: Double?
    public let gpuTilerUsage: Double?
    public let temperatureCelsius: Double?
    public let temperatureSource: String?
    public let batteryTemperatureCelsius: Double?
    public let batteryTemperatureSource: String?
    public let fanRPM: Double?
    public let fanCount: Int?
    public let fanSpeedsRPM: [Double]
    public let fanLoadPercent: Double?
    public let fanLimits: [ThermalFanHardwareLimit]
    public let batteryLevel: Double?
    public let batteryStatus: String?
    public let batteryIsCharging: Bool?
    public let batteryTimeRemainingMinutes: Int?
    public let thermalState: NativeThermalState
    public let powerFlow: SystemPowerFlowSnapshot
    public let clusterFrequencies: CPUClusterFrequencySnapshot?

    public init(
        sampledAt: Date,
        cpuUsage: Double?,
        cpuUserPercent: Double? = nil,
        cpuSystemPercent: Double? = nil,
        cpuIdlePercent: Double? = nil,
        memoryUsedPercent: Double?,
        memoryUsedBytes: Int64?,
        memoryTotalBytes: Int64?,
        memoryPressureLevel: MemoryPressureLevel,
        diskUsedPercent: Double?,
        diskFreeBytes: Int64?,
        diskReadBytesPerSecond: Double? = nil,
        diskWriteBytesPerSecond: Double? = nil,
        networkDownloadBytesPerSecond: Double?,
        networkUploadBytesPerSecond: Double?,
        networkInterfaceName: String?,
        availableNetworkInterfaces: [String] = [],
        gpuUsage: Double?,
        gpuRendererUsage: Double?,
        gpuTilerUsage: Double?,
        temperatureCelsius: Double?,
        temperatureSource: String?,
        batteryTemperatureCelsius: Double? = nil,
        batteryTemperatureSource: String? = nil,
        fanRPM: Double?,
        fanCount: Int?,
        fanSpeedsRPM: [Double] = [],
        fanLoadPercent: Double? = nil,
        fanLimits: [ThermalFanHardwareLimit] = [],
        batteryLevel: Double? = nil,
        batteryStatus: String? = nil,
        batteryIsCharging: Bool? = nil,
        batteryTimeRemainingMinutes: Int? = nil,
        thermalState: NativeThermalState = .unknown,
        powerFlow: SystemPowerFlowSnapshot = .unavailable,
        clusterFrequencies: CPUClusterFrequencySnapshot? = nil
    ) {
        self.sampledAt = sampledAt
        self.cpuUsage = cpuUsage
        self.cpuUserPercent = cpuUserPercent
        self.cpuSystemPercent = cpuSystemPercent
        self.cpuIdlePercent = cpuIdlePercent
        self.memoryUsedPercent = memoryUsedPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.memoryPressureLevel = memoryPressureLevel
        self.diskUsedPercent = diskUsedPercent
        self.diskFreeBytes = diskFreeBytes
        self.diskReadBytesPerSecond = diskReadBytesPerSecond
        self.diskWriteBytesPerSecond = diskWriteBytesPerSecond
        self.networkDownloadBytesPerSecond = networkDownloadBytesPerSecond
        self.networkUploadBytesPerSecond = networkUploadBytesPerSecond
        self.networkInterfaceName = networkInterfaceName
        self.availableNetworkInterfaces = availableNetworkInterfaces
        self.gpuUsage = gpuUsage
        self.gpuRendererUsage = gpuRendererUsage
        self.gpuTilerUsage = gpuTilerUsage
        self.temperatureCelsius = temperatureCelsius
        self.temperatureSource = temperatureSource
        self.batteryTemperatureCelsius = batteryTemperatureCelsius
        self.batteryTemperatureSource = batteryTemperatureSource
        self.fanRPM = fanRPM
        self.fanCount = fanCount
        self.fanSpeedsRPM = fanSpeedsRPM
        self.fanLoadPercent = fanLoadPercent
        self.fanLimits = fanLimits
        self.batteryLevel = batteryLevel
        self.batteryStatus = batteryStatus
        self.batteryIsCharging = batteryIsCharging
        self.batteryTimeRemainingMinutes = batteryTimeRemainingMinutes
        self.thermalState = thermalState
        self.powerFlow = powerFlow
        self.clusterFrequencies = clusterFrequencies
    }

    public func value(for metric: MenuBarMetric) -> Double? {
        switch metric {
        case .cpu: return cpuUsage
        case .memory: return memoryUsedPercent
        case .temperature: return temperatureCelsius ?? batteryTemperatureCelsius
        case .network:
            guard networkDownloadBytesPerSecond != nil || networkUploadBytesPerSecond != nil else {
                return nil
            }
            return (networkDownloadBytesPerSecond ?? 0) + (networkUploadBytesPerSecond ?? 0)
        case .disk: return diskUsedPercent
        case .gpu: return gpuUsage
        case .fan: return fanRPM
        case .battery: return batteryLevel
        }
    }

    public func healthLevel(
        for metric: MenuBarMetric,
        thresholds: NativeAlertThresholds = .defaults
    ) -> NativeMetricHealthLevel {
        healthAssessment(for: metric, thresholds: thresholds)?.level ?? .normal
    }

    public func healthAssessment(
        for metric: MenuBarMetric,
        thresholds rawThresholds: NativeAlertThresholds = .defaults
    ) -> NativeMetricHealthAssessment? {
        let thresholds = rawThresholds.normalized
        switch metric {
        case .memory:
            let level: NativeMetricHealthLevel
            let reason: String
            switch memoryPressureLevel {
            case .normal:
                level = .normal
                reason = "macOS 内存压力正常。"
            case .warning:
                level = thresholds.memoryPressureWarningEnabled ? .warning : .normal
                reason = thresholds.memoryPressureWarningEnabled
                    ? "macOS 已报告内存压力警告。"
                    : "macOS 报告警告压力；当前设置只在严重压力时提醒。"
            case .critical:
                level = .critical
                reason = "macOS 已报告严重内存压力。"
            case .unknown:
                return nil
            }
            return NativeMetricHealthAssessment(
                metric: metric,
                level: level,
                reason: reason,
                observedValue: Double(level.rawValue),
                observedDescription: memoryPressureLevel.displayName,
                riskDirection: .higherIsWorse
            )
        case .temperature:
            guard temperatureCelsius != nil
                    || batteryTemperatureCelsius != nil
                    || thermalState != .unknown else { return nil }
            let level = temperatureHealthLevel(thresholds: thresholds)
            let cpuLevel = sensorTemperatureLevel(
                temperatureCelsius,
                warning: thresholds.cpuTemperatureWarningCelsius,
                critical: thresholds.cpuTemperatureCriticalCelsius
            )
            let batteryLevel = sensorTemperatureLevel(
                batteryTemperatureCelsius,
                warning: thresholds.batteryTemperatureWarningCelsius,
                critical: thresholds.batteryTemperatureCriticalCelsius
            )
            let observed: Double?
            let description: String
            let reason: String
            if thermalState.healthLevel >= max(cpuLevel, batteryLevel),
               thermalState.healthLevel != .normal {
                observed = temperatureCelsius ?? batteryTemperatureCelsius
                description = "macOS 热状态：" + thermalState.displayName
                reason = "macOS 热状态已达到“" + thermalState.displayName + "”。"
            } else if batteryLevel > cpuLevel, let batteryTemperatureCelsius {
                observed = batteryTemperatureCelsius
                description = String(format: "电池 %.1f°C", batteryTemperatureCelsius)
                reason = temperatureReason(
                    name: "电池",
                    value: batteryTemperatureCelsius,
                    level: level,
                    warning: thresholds.batteryTemperatureWarningCelsius,
                    critical: thresholds.batteryTemperatureCriticalCelsius
                )
            } else if let temperatureCelsius {
                observed = temperatureCelsius
                description = String(format: "CPU %.1f°C", temperatureCelsius)
                reason = temperatureReason(
                    name: "CPU",
                    value: temperatureCelsius,
                    level: level,
                    warning: thresholds.cpuTemperatureWarningCelsius,
                    critical: thresholds.cpuTemperatureCriticalCelsius
                )
            } else if let batteryTemperatureCelsius {
                observed = batteryTemperatureCelsius
                description = String(format: "电池 %.1f°C", batteryTemperatureCelsius)
                reason = temperatureReason(
                    name: "电池",
                    value: batteryTemperatureCelsius,
                    level: level,
                    warning: thresholds.batteryTemperatureWarningCelsius,
                    critical: thresholds.batteryTemperatureCriticalCelsius
                )
            } else {
                observed = nil
                description = "macOS 热状态：" + thermalState.displayName
                reason = level == .normal ? "macOS 热状态正常。" : "macOS 热状态异常。"
            }
            return NativeMetricHealthAssessment(
                metric: metric,
                level: level,
                reason: reason,
                observedValue: observed,
                observedDescription: description,
                riskDirection: .higherIsWorse
            )
        case .disk:
            guard let diskUsedPercent else { return nil }
            let freePercent = max(0, 100 - diskUsedPercent)
            let level: NativeMetricHealthLevel
            if freePercent <= thresholds.diskFreeCriticalPercent {
                level = .critical
            } else if freePercent <= thresholds.diskFreeWarningPercent {
                level = .warning
            } else {
                level = .normal
            }
            let reason: String
            switch level {
            case .normal:
                reason = String(format: "启动卷剩余 %.1f%%，高于 %.0f%% 提醒线。", freePercent, thresholds.diskFreeWarningPercent)
            case .warning:
                reason = String(format: "启动卷只剩 %.1f%%，已低于 %.0f%% 提醒线。", freePercent, thresholds.diskFreeWarningPercent)
            case .critical:
                reason = String(format: "启动卷只剩 %.1f%%，已低于 %.0f%% 严重线。", freePercent, thresholds.diskFreeCriticalPercent)
            }
            return NativeMetricHealthAssessment(
                metric: metric,
                level: level,
                reason: reason,
                observedValue: freePercent,
                observedDescription: String(format: "剩余 %.1f%%", freePercent),
                riskDirection: .lowerIsWorse
            )
        case .fan:
            guard fanCount.map({ $0 > 0 }) == true, let fanRPM else { return nil }
            if fanRPM <= 0 {
                return NativeMetricHealthAssessment(
                    metric: metric,
                    level: .normal,
                    reason: "风扇处于静音停转状态（0 RPM）。",
                    observedValue: fanLoadPercent ?? 0,
                    observedDescription: "静音停转（0 RPM）",
                    riskDirection: .higherIsWorse
                )
            }
            let temperatureLevel = temperatureHealthLevel(thresholds: thresholds)
            let isSubstantiallySpinning = fanLoadPercent.map { $0 >= 50 } ?? (fanRPM >= 2_500)
            let level: NativeMetricHealthLevel
            if isSubstantiallySpinning, temperatureLevel == .critical {
                level = .critical
            } else if isSubstantiallySpinning, temperatureLevel == .warning {
                level = .warning
            } else if let fanLoadPercent,
                      fanLoadPercent.rounded() >= thresholds.fanLoadWarningPercent {
                level = .warning
            } else {
                level = .normal
            }
            let description = fanLoadPercent.map {
                String(format: "约 %.0f%% 最大转速", $0)
            } ?? "没有相对最大转速证据"
            let reason: String
            if isSubstantiallySpinning, temperatureLevel == .critical {
                reason = "风扇高负载运转，同时温度或 macOS 热状态已严重。"
            } else if isSubstantiallySpinning, temperatureLevel == .warning {
                reason = "风扇较高负载运转，同时温度或 macOS 热状态需要留意。"
            } else if level == .warning, let fanLoadPercent {
                reason = String(
                    format: "风扇约为最大转速的 %.0f%%，达到 %.0f%% 提醒线。",
                    fanLoadPercent,
                    thresholds.fanLoadWarningPercent
                )
            } else if fanLoadPercent == nil {
                reason = "当前硬件只返回 RPM，没有相对最大转速；不会套用通用 RPM 告警线。"
            } else {
                reason = "风扇相对转速与热状态正常。"
            }
            return NativeMetricHealthAssessment(
                metric: metric,
                level: level,
                reason: reason,
                observedValue: fanLoadPercent,
                observedDescription: description,
                riskDirection: .higherIsWorse
            )
        case .battery:
            guard batteryIsCharging != true,
                  batteryStatus != "连接电源",
                  let batteryLevel else {
                guard let batteryLevel else { return nil }
                return NativeMetricHealthAssessment(
                    metric: metric,
                    level: .normal,
                    reason: "电池正在充电或连接电源。",
                    observedValue: batteryLevel,
                    observedDescription: String(format: "%.0f%%", batteryLevel),
                    riskDirection: .lowerIsWorse
                )
            }
            let level: NativeMetricHealthLevel
            if batteryLevel <= thresholds.batteryLowCriticalPercent {
                level = .critical
            } else if batteryLevel <= thresholds.batteryLowWarningPercent {
                level = .warning
            } else {
                level = .normal
            }
            let reason: String
            switch level {
            case .normal:
                reason = String(format: "电量 %.0f%%，高于 %.0f%% 提醒线。", batteryLevel, thresholds.batteryLowWarningPercent)
            case .warning:
                reason = String(format: "电量 %.0f%%，已低于 %.0f%% 提醒线。", batteryLevel, thresholds.batteryLowWarningPercent)
            case .critical:
                reason = String(format: "电量 %.0f%%，已低于 %.0f%% 严重线。", batteryLevel, thresholds.batteryLowCriticalPercent)
            }
            return NativeMetricHealthAssessment(
                metric: metric,
                level: level,
                reason: reason,
                observedValue: batteryLevel,
                observedDescription: String(format: "%.0f%%", batteryLevel),
                riskDirection: .lowerIsWorse
            )
        case .cpu, .network, .gpu:
            // High utilization or throughput is workload, not evidence of a hardware problem.
            return nil
        }
    }

    public func shouldAutoHideWhenIdle(
        _ metric: MenuBarMetric,
        thresholds: NativeAlertThresholds = .defaults
    ) -> Bool {
        switch metric {
        case .fan:
            guard let fanRPM, fanRPM <= 0 else { return false }
            return healthLevel(for: .fan, thresholds: thresholds) == .normal
                && healthLevel(for: .temperature, thresholds: thresholds) == .normal
        default:
            return false
        }
    }

    public func normalizedLoadFraction(
        for metric: MenuBarMetric
    ) -> Double? {
        switch metric {
        case .cpu:
            return cpuUsage.map { ($0 / 100).clamped(to: 0...1) }
        case .memory:
            switch memoryPressureLevel {
            case .critical:
                return 1.0
            case .warning:
                return max(0.76, (memoryUsedPercent ?? 76) / 100).clamped(to: 0...1)
            case .normal, .unknown:
                return memoryUsedPercent.map { ($0 / 100).clamped(to: 0...1) }
            }
        case .disk:
            return diskUsedPercent.map { ($0 / 100).clamped(to: 0...1) }
        case .gpu:
            return gpuUsage.map { ($0 / 100).clamped(to: 0...1) }
        case .battery:
            return batteryLevel.map { ($0 / 100).clamped(to: 0...1) }
        case .temperature:
            guard let celsius = temperatureCelsius ?? batteryTemperatureCelsius else { return nil }
            return ((celsius - 30) / 70).clamped(to: 0.08...1)
        case .fan:
            if let fanLoadPercent {
                return (fanLoadPercent / 100).clamped(to: 0...1)
            }
            if let fanRPM, fanRPM > 0 {
                return (fanRPM / 5_500).clamped(to: 0.10...1)
            }
            return nil
        case .network:
            return nil
        }
    }

    public func compactDiskText(mode: MenuBarDiskDisplayMode) -> String {
        switch mode {
        case .freeSpace:
            if let free = diskFreeBytes {
                let bytes = max(0, Double(free))
                if bytes >= 1_000_000_000_000 {
                    return String(format: "%.1fT", bytes / 1_000_000_000_000)
                }
                if bytes >= 10_000_000_000 {
                    return String(format: "%.0fG", bytes / 1_000_000_000)
                }
                if bytes >= 1_000_000_000 {
                    return String(format: "%.1fG", bytes / 1_000_000_000)
                }
                return String(format: "%.0fM", bytes / 1_000_000)
            }
            return diskUsedPercent.map { String(Int($0.rounded())) + "%" } ?? "—"
        case .usedPercent:
            return diskUsedPercent.map { String(Int($0.rounded())) + "%" } ?? "—"
        }
    }

    private func temperatureHealthLevel(
        thresholds: NativeAlertThresholds
    ) -> NativeMetricHealthLevel {
        var level = thermalState.healthLevel
        level = max(level, sensorTemperatureLevel(
            temperatureCelsius,
            warning: thresholds.cpuTemperatureWarningCelsius,
            critical: thresholds.cpuTemperatureCriticalCelsius
        ))
        level = max(level, sensorTemperatureLevel(
            batteryTemperatureCelsius,
            warning: thresholds.batteryTemperatureWarningCelsius,
            critical: thresholds.batteryTemperatureCriticalCelsius
        ))
        return level
    }

    private func sensorTemperatureLevel(
        _ value: Double?,
        warning: Double,
        critical: Double
    ) -> NativeMetricHealthLevel {
        guard let value else { return .normal }
        if value >= critical { return .critical }
        if value >= warning { return .warning }
        return .normal
    }

    private func temperatureReason(
        name: String,
        value: Double,
        level: NativeMetricHealthLevel,
        warning: Double,
        critical: Double
    ) -> String {
        switch level {
        case .normal:
            return String(format: "%@ %.1f°C，低于 %.0f°C 提醒线。", name, value, warning)
        case .warning:
            return String(format: "%@ %.1f°C，达到 %.0f°C 提醒线。", name, value, warning)
        case .critical:
            return String(format: "%@ %.1f°C，达到 %.0f°C 严重线。", name, value, critical)
        }
    }
}

public struct NativeCPUUsageBreakdown: Equatable, Sendable {
    public let total: Double
    public let user: Double
    public let system: Double
    public let idle: Double
}

public struct NativeCPUTicks: Equatable, Sendable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

public enum NativeMonitorMath {
    public static func cpuBreakdown(
        previous: NativeCPUTicks,
        current: NativeCPUTicks
    ) -> NativeCPUUsageBreakdown? {
        guard current.user >= previous.user,
              current.system >= previous.system,
              current.idle >= previous.idle,
              current.nice >= previous.nice else { return nil }

        let user = (current.user - previous.user) + (current.nice - previous.nice)
        let system = current.system - previous.system
        let idle = current.idle - previous.idle
        let total = user + system + idle
        guard total > 0 else { return nil }
        let scale = 100 / Double(total)
        return NativeCPUUsageBreakdown(
            total: min(100, max(0, Double(user + system) * scale)),
            user: min(100, max(0, Double(user) * scale)),
            system: min(100, max(0, Double(system) * scale)),
            idle: min(100, max(0, Double(idle) * scale))
        )
    }

    public static func cpuUsage(
        previous: NativeCPUTicks,
        current: NativeCPUTicks
    ) -> Double? {
        cpuBreakdown(previous: previous, current: current)?.total
    }

    public static func bytesPerSecond(
        previousBytes: UInt64,
        currentBytes: UInt64,
        elapsed: TimeInterval
    ) -> Double? {
        guard elapsed > 0, currentBytes >= previousBytes else { return nil }
        return Double(currentBytes - previousBytes) / elapsed
    }
}

public actor NativeSystemMonitor {
    private struct NetworkCounters {
        let sampledAt: Date
        let signature: String
        let interfaceName: String
        let availableInterfaces: [String]
        let downloadBytes: UInt64
        let uploadBytes: UInt64
    }

    private struct DiskCounters {
        let sampledAt: Date
        let readBytes: UInt64
        let writeBytes: UInt64
    }

    private var previousCPUTicks: NativeCPUTicks?
    private var previousNetworkCounters: NetworkCounters?
    private var previousDiskCounters: DiskCounters?
    private let smc: ReadOnlyAppleSMC?
    private let dynamicStore: SCDynamicStore?
    private var workingTemperatureKeys: [String]?
    private var cachedFanCount: Int?
    /// Created only after the main window or menu-bar popover asks for cluster
    /// frequencies. `IOReport` channel dictionaries dirty several megabytes, so
    /// a silent `--menubar-only` process must not construct this probe.
    private var clusterProbe: AppleSiliconClusterFrequencyProbe?
    private var clusterFrequencySamplingEnabled = false
    private var thermalSeriesBuffer = ThermalTimeSeriesBuffer()

    public init() {
        smc = ReadOnlyAppleSMC()
        dynamicStore = SCDynamicStoreCreate(nil, "CleanNestMonitor" as CFString, nil, nil)
    }

    public func sample(
        at sampledAt: Date = Date(),
        configuration: MenuBarMonitorConfiguration = .defaults
    ) -> NativeMonitorSample {
        let currentTicks = Self.cpuTicks()
        let cpu: NativeCPUUsageBreakdown?
        if let previousCPUTicks, let currentTicks {
            cpu = NativeMonitorMath.cpuBreakdown(previous: previousCPUTicks, current: currentTicks)
        } else {
            cpu = nil
        }
        if let currentTicks { previousCPUTicks = currentTicks }

        let memory = Self.memorySample()
        let disk = Self.diskSample()
        let diskThroughput = diskThroughputSample(at: sampledAt)
        let gpu = Self.gpuSample()
        let network = networkSample(at: sampledAt, configuration: configuration)
        let temperature = temperatureSample()
        let fan = fanSample()
        let battery = Self.batterySample()
        let thermalState = Self.thermalState()
        let detail = clusterFrequencySamplingEnabled
        let batteryTemperature = detail ? batteryTemperatureSample() : (value: nil, source: nil)
        let gpuTemperature = detail ? gpuTemperatureSample() : nil
        let nvmeTemperature = detail ? nvmeTemperatureSample() : nil
        let powerFlow = detail ? powerFlowSample() : .unavailable
        let clusterFrequencies = detail ? clusterFrequencySnapshot() : nil
        if detail {
            thermalSeriesBuffer.record(
                ThermalSeriesSample(
                    cpuCelsius: temperature.value,
                    gpuCelsius: gpuTemperature,
                    nvmeCelsius: nvmeTemperature,
                    batteryCelsius: batteryTemperature.value,
                    fanRPM: fan.rpm,
                    thermalState: thermalState
                ),
                at: sampledAt
            )
        }

        return NativeMonitorSample(
            sampledAt: sampledAt,
            cpuUsage: cpu?.total,
            cpuUserPercent: cpu?.user,
            cpuSystemPercent: cpu?.system,
            cpuIdlePercent: cpu?.idle,
            memoryUsedPercent: memory?.usedPercent,
            memoryUsedBytes: memory?.usedBytes,
            memoryTotalBytes: memory?.totalBytes,
            memoryPressureLevel: memory?.pressure ?? .unknown,
            diskUsedPercent: disk?.usedPercent,
            diskFreeBytes: disk?.freeBytes,
            diskReadBytesPerSecond: diskThroughput.read,
            diskWriteBytesPerSecond: diskThroughput.write,
            networkDownloadBytesPerSecond: network.download,
            networkUploadBytesPerSecond: network.upload,
            networkInterfaceName: network.interfaceName,
            availableNetworkInterfaces: network.availableInterfaces,
            gpuUsage: gpu.usage,
            gpuRendererUsage: gpu.renderer,
            gpuTilerUsage: gpu.tiler,
            temperatureCelsius: temperature.value,
            temperatureSource: temperature.source,
            batteryTemperatureCelsius: batteryTemperature.value,
            batteryTemperatureSource: batteryTemperature.source,
            fanRPM: fan.rpm,
            fanCount: fan.count,
            fanSpeedsRPM: fan.speeds,
            fanLoadPercent: fan.loadPercent,
            fanLimits: fan.limits,
            batteryLevel: battery.level,
            batteryStatus: battery.status,
            batteryIsCharging: battery.isCharging,
            batteryTimeRemainingMinutes: battery.timeRemainingMinutes,
            thermalState: thermalState,
            powerFlow: powerFlow,
            clusterFrequencies: clusterFrequencies
        )
    }

    public func thermalSeries(window: ThermalSeriesWindow, now: Date = Date()) -> ThermalSeriesSlice {
        thermalSeriesBuffer.slice(window: window, now: now)
    }

    /// Thermal-power and cluster-frequency sampling stay off until the main
    /// window is visible or the menu-bar popover has opened.
    public func setClusterFrequencySamplingEnabled(_ enabled: Bool) {
        guard clusterFrequencySamplingEnabled != enabled else { return }
        clusterFrequencySamplingEnabled = enabled
        if !enabled {
            clusterProbe = nil
        }
    }

    private func clusterFrequencySnapshot() -> CPUClusterFrequencySnapshot? {
        if clusterProbe == nil {
            clusterProbe = AppleSiliconClusterFrequencyProbe()
        }
        return clusterProbe?.sampleSnapshot()
    }

    private static func thermalState() -> NativeThermalState {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .unknown
        }
    }

    private static func cpuTicks() -> NativeCPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(CleanNestMachHost.port, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return NativeCPUTicks(
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )
    }

    private static func memorySample() -> (
        usedPercent: Double,
        usedBytes: Int64,
        totalBytes: Int64,
        pressure: MemoryPressureLevel
    )? {
        guard let breakdown = UnifiedMemorySandboxCalculator.vmMemoryBreakdown() else {
            return nil
        }

        let totalBytes = UnifiedMemorySandboxCalculator.physicalMemoryBytes()
        guard totalBytes > 0 else { return nil }

        // Align with macOS Activity Monitor "Memory Used":
        // App Memory (internal - purgeable) + Wired + Compressed, excluding clean file caches.
        let boundedUsed = min(totalBytes, max(0, breakdown.systemUsedBytes))
        let pressure = SystemMemoryProbe.pressureLevel()
        return (
            Double(boundedUsed) / Double(totalBytes) * 100,
            boundedUsed,
            totalBytes,
            pressure
        )
    }

    private static func diskSample() -> (usedPercent: Double, freeBytes: Int64)? {
        guard let attributes = try? FileManager.default.attributesOfFileSystem(forPath: "/"),
              let size = (attributes[.systemSize] as? NSNumber)?.int64Value,
              let free = (attributes[.systemFreeSize] as? NSNumber)?.int64Value,
              size > 0 else { return nil }
        let used = max(0, size - max(0, free))
        return (Double(used) / Double(size) * 100, free)
    }

    private func diskThroughputSample(at sampledAt: Date) -> (read: Double?, write: Double?) {
        guard let currentValues = Self.diskCounters() else {
            previousDiskCounters = nil
            return (nil, nil)
        }
        let current = DiskCounters(
            sampledAt: sampledAt,
            readBytes: currentValues.read,
            writeBytes: currentValues.write
        )
        defer { previousDiskCounters = current }
        guard let previousDiskCounters else { return (0, 0) }
        let elapsed = sampledAt.timeIntervalSince(previousDiskCounters.sampledAt)
        return (
            NativeMonitorMath.bytesPerSecond(
                previousBytes: previousDiskCounters.readBytes,
                currentBytes: current.readBytes,
                elapsed: elapsed
            ),
            NativeMonitorMath.bytesPerSecond(
                previousBytes: previousDiskCounters.writeBytes,
                currentBytes: current.writeBytes,
                elapsed: elapsed
            )
        )
    }

    private static func diskCounters() -> (read: UInt64, write: UInt64)? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOBlockStorageDriver"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var read: UInt64 = 0
        var write: UInt64 = 0
        var found = false
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let statistics = IORegistryEntryCreateCFProperty(
                service,
                "Statistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] {
                if let value = statistics["Bytes (Read)"] as? NSNumber {
                    read &+= value.uint64Value
                    found = true
                }
                if let value = statistics["Bytes (Write)"] as? NSNumber {
                    write &+= value.uint64Value
                    found = true
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return found ? (read, write) : nil
    }

    private func networkSample(
        at sampledAt: Date,
        configuration: MenuBarMonitorConfiguration
    ) -> (
        download: Double?,
        upload: Double?,
        interfaceName: String?,
        availableInterfaces: [String]
    ) {
        guard let current = Self.networkCounters(
            at: sampledAt,
            mode: configuration.networkMode,
            selectedInterface: configuration.selectedNetworkInterface,
            preferredInterface: { [dynamicStore] in Self.primaryNetworkInterface(store: dynamicStore) }
        ) else {
            previousNetworkCounters = nil
            return (nil, nil, nil, Self.availableNetworkInterfaceNames())
        }
        defer { previousNetworkCounters = current }
        guard let previousNetworkCounters,
              previousNetworkCounters.signature == current.signature else {
            return (0, 0, current.interfaceName, current.availableInterfaces)
        }
        let elapsed = current.sampledAt.timeIntervalSince(previousNetworkCounters.sampledAt)
        return (
            NativeMonitorMath.bytesPerSecond(
                previousBytes: previousNetworkCounters.downloadBytes,
                currentBytes: current.downloadBytes,
                elapsed: elapsed
            ),
            NativeMonitorMath.bytesPerSecond(
                previousBytes: previousNetworkCounters.uploadBytes,
                currentBytes: current.uploadBytes,
                elapsed: elapsed
            ),
            current.interfaceName,
            current.availableInterfaces
        )
    }

    private static func networkCounters(
        at sampledAt: Date,
        mode: MenuBarNetworkMode,
        selectedInterface: String?,
        preferredInterface: () -> String?
    ) -> NetworkCounters? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }

        var countersByName: [String: (download: UInt64, upload: UInt64)] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let address = cursor {
            defer { cursor = address.pointee.ifa_next }
            guard let socketAddress = address.pointee.ifa_addr,
                  Int32(socketAddress.pointee.sa_family) == AF_LINK,
                  let rawData = address.pointee.ifa_data else { continue }
            let name = String(cString: address.pointee.ifa_name)
            let flags = Int32(address.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            let data = rawData.assumingMemoryBound(to: if_data.self).pointee
            countersByName[name] = (
                UInt64(data.ifi_ibytes),
                UInt64(data.ifi_obytes)
            )
        }
        let available = countersByName.keys.sorted()
        guard !available.isEmpty else { return nil }

        let selectedNames: [String]
        switch mode {
        case .automatic:
            if let preferred = preferredInterface(), countersByName[preferred] != nil {
                selectedNames = [preferred]
            } else if let fallback = available.first(where: { $0.hasPrefix("en") }) {
                selectedNames = [fallback]
            } else {
                selectedNames = [available[0]]
            }
        case .physicalAggregate:
            let physical = available.filter(isPhysicalNetworkInterface)
            if !physical.isEmpty {
                selectedNames = physical
            } else if let preferred = preferredInterface(), countersByName[preferred] != nil {
                selectedNames = [preferred]
            } else {
                selectedNames = [available[0]]
            }
        case .specific:
            if let selectedInterface, countersByName[selectedInterface] != nil {
                selectedNames = [selectedInterface]
            } else {
                return nil
            }
        }

        let totals = selectedNames.reduce(into: (download: UInt64(0), upload: UInt64(0))) {
            partial, name in
            guard let value = countersByName[name] else { return }
            partial.download &+= value.download
            partial.upload &+= value.upload
        }
        let label = selectedNames.count == 1
            ? selectedNames[0]
            : selectedNames.joined(separator: " + ")
        return NetworkCounters(
            sampledAt: sampledAt,
            signature: mode.rawValue + ":" + selectedNames.joined(separator: ","),
            interfaceName: label,
            availableInterfaces: available,
            downloadBytes: totals.download,
            uploadBytes: totals.upload
        )
    }

    private static func availableNetworkInterfaceNames() -> [String] {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return [] }
        defer { freeifaddrs(addresses) }
        var result = Set<String>()
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let address = cursor {
            defer { cursor = address.pointee.ifa_next }
            guard let socketAddress = address.pointee.ifa_addr,
                  Int32(socketAddress.pointee.sa_family) == AF_LINK else { continue }
            let flags = Int32(address.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            result.insert(String(cString: address.pointee.ifa_name))
        }
        return result.sorted()
    }

    private static func isPhysicalNetworkInterface(_ name: String) -> Bool {
        name.hasPrefix("en") || name.hasPrefix("pdp_ip")
    }

    private static func primaryNetworkInterface(store existingStore: SCDynamicStore? = nil) -> String? {
        guard let store = existingStore ?? SCDynamicStoreCreate(nil, "CleanNestMonitor" as CFString, nil, nil),
              let value = SCDynamicStoreCopyValue(
                store,
                "State:/Network/Global/IPv4" as CFString
              ) as? [String: Any] else { return nil }
        return value["PrimaryInterface"] as? String
    }

    private static func gpuSample() -> (usage: Double?, renderer: Double?, tiler: Double?) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else { return (nil, nil, nil) }
        defer { IOObjectRelease(iterator) }

        var usageValues: [Double] = []
        var rendererValues: [Double] = []
        var tilerValues: [Double] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let property = IORegistryEntryCreateCFProperty(
                service,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] {
                if let value = number(in: property, keys: ["Device Utilization %", "GPU Activity(%)"]) {
                    usageValues.append(value)
                }
                if let value = number(in: property, keys: ["Renderer Utilization %"]) {
                    rendererValues.append(value)
                }
                if let value = number(in: property, keys: ["Tiler Utilization %"]) {
                    tilerValues.append(value)
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return (
            usageValues.max().map(clampedPercent),
            rendererValues.max().map(clampedPercent),
            tilerValues.max().map(clampedPercent)
        )
    }

    private static func number(in dictionary: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let value = dictionary[key] as? NSNumber { return value.doubleValue }
        }
        return nil
    }

    private static func clampedPercent(_ value: Double) -> Double {
        min(100, max(0, value))
    }

    private static let cachedProcessorTemperatureKeys: [String] = temperatureKeysForCurrentProcessor()

    private func powerFlowSample() -> SystemPowerFlowSnapshot {
        let system = SystemPowerFlowSnapshot.acceptingSystemLoad(smc?.value(for: "PSTR"))
        let adapterPDTR = SystemPowerFlowSnapshot.acceptingAdapterInput(smc?.value(for: "PDTR", allowZero: true))
        let adapterPPBR = SystemPowerFlowSnapshot.acceptingAdapterInput(smc?.value(for: "PPBR", allowZero: true))
        let adapter = adapterPDTR ?? adapterPPBR
        let adapterSource: String?
        if adapterPDTR != nil {
            adapterSource = "AppleSMC PDTR"
        } else if adapterPPBR != nil {
            adapterSource = "AppleSMC PPBR"
        } else {
            adapterSource = nil
        }
        let battery = HardwareLongevityProbe.sampleBattery()
        let batteryNet = SystemPowerFlowSnapshot.batteryNetWatts(from: battery)
        let adapterConnected: Bool?
        if battery.availability == .present {
            adapterConnected = battery.isExternalConnected
        } else {
            adapterConnected = adapter.map { $0 > 0 }
        }
        return SystemPowerFlowSnapshot(
            systemLoadWatts: system,
            systemLoadSource: system == nil ? nil : "AppleSMC PSTR",
            adapterInputWatts: adapter,
            adapterInputSource: adapterSource,
            batteryNetWatts: batteryNet,
            batteryNetSource: batteryNet == nil ? nil : "AppleSmartBattery",
            adapterConnected: adapterConnected
        )
    }

    private func gpuTemperatureSample() -> Double? {
        guard let smc else { return nil }
        let keys = ["Tg0D", "Tg0P", "Tg0H", "Tg0T", "Tg0G", "Tg0L", "Tg0E", "Tg1D", "Tg1P"]
        let values = keys.compactMap { key -> Double? in
            guard let value = smc.value(for: key), (10...120).contains(value) else { return nil }
            return value
        }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func nvmeTemperatureSample() -> Double? {
        if let value = Self.nvmeControllerTemperature() { return value }
        guard let smc else { return nil }
        let keys = ["TH0a", "TH0b", "TH0x", "TH0c", "THSP"]
        let values = keys.compactMap { key -> Double? in
            guard let value = smc.value(for: key) else { return nil }
            return Self.normalizedStorageTemperature(value)
        }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func nvmeControllerTemperature() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IONVMeController"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var readings: [Double] = []
        var seen = 0
        while seen < 8 {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            seen += 1
            defer { IOObjectRelease(service) }
            if let property = IORegistryEntryCreateCFProperty(
                service,
                "Temperature" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? NSNumber,
               let value = normalizedStorageTemperature(property.doubleValue) {
                readings.append(value)
            }
        }
        guard !readings.isEmpty else { return nil }
        return readings.reduce(0, +) / Double(readings.count)
    }

    static func normalizedStorageTemperature(_ rawValue: Double) -> Double? {
        guard rawValue.isFinite, rawValue > 0 else { return nil }
        let value = rawValue > 115 && rawValue <= 11_500 ? rawValue / 100 : rawValue
        guard (0...115).contains(value) else { return nil }
        return value
    }

    private func temperatureSample() -> (value: Double?, source: String?) {
        guard let smc else { return (nil, nil) }
        let keys = workingTemperatureKeys ?? Self.cachedProcessorTemperatureKeys
        var values: [(String, Double)] = []
        for key in keys {
            if let value = smc.value(for: key), (10...120).contains(value) {
                values.append((key, value))
            }
        }
        // Cache all supported hardware keys first so a real core temporarily at 40.0°C is never permanently dropped.
        if workingTemperatureKeys == nil, !values.isEmpty {
            workingTemperatureKeys = values.map(\.0)
        }
        let filtered = Self.filterPlausibleProcessorTemperatures(values)
        guard !filtered.isEmpty else { return (nil, nil) }
        return (
            filtered.map(\.1).reduce(0, +) / Double(filtered.count),
            "AppleSMC CPU 核心"
        )
    }

    static func filterPlausibleProcessorTemperatures(
        _ samples: [(String, Double)]
    ) -> [(String, Double)] {
        guard samples.count >= 3 else { return samples }
        let stuckAtForty = samples.filter { abs($0.1 - 40.0) < 0.001 }
        let nonForty = samples.filter { abs($0.1 - 40.0) >= 0.001 }
        // Apple M4+ firmware reports an exact 40.0°C floor on unused Tp* sensors;
        // discard those constant placeholders whenever active sensors diverge from 40°C.
        if stuckAtForty.count >= 2,
           !nonForty.isEmpty,
           nonForty.contains(where: { abs($0.1 - 40.0) >= 2.0 }) {
            return nonForty
        }
        return samples
    }

    private func fanSample() -> (
        rpm: Double?,
        count: Int?,
        speeds: [Double],
        loadPercent: Double?,
        limits: [ThermalFanHardwareLimit]
    ) {
        guard let smc else { return (nil, nil, [], nil, []) }
        let count: Int
        if let cachedFanCount {
            count = cachedFanCount
        } else if let reported = smc.value(for: "FNum", allowZero: true), reported >= 0, reported <= 16 {
            count = Int(reported.rounded())
            cachedFanCount = count
        } else {
            let probed = (0..<4).filter { smc.value(for: "F\($0)Ac", allowZero: true) != nil }.count
            guard probed > 0 else { return (nil, nil, [], nil, []) }
            count = probed
            cachedFanCount = count
        }
        guard count > 0 else { return (nil, 0, [], nil, []) }
        var speeds: [Double] = []
        var loads: [Double] = []
        var limits: [ThermalFanHardwareLimit] = []
        for index in 0..<min(count, 10) {
            if let minimum = smc.value(for: "F\(index)Mn"),
               let maximum = smc.value(for: "F\(index)Mx") {
                let limit = ThermalFanHardwareLimit(index: index, minRPM: minimum, maxRPM: maximum)
                if limit.isUsable { limits.append(limit) }
            }
            guard let actual = smc.value(for: "F\(index)Ac", allowZero: true),
                  actual.isFinite,
                  actual >= 0,
                  actual < 20_000 else { continue }
            speeds.append(actual)
            if let maximum = limits.last(where: { $0.index == index })?.maxRPM, maximum > 0 {
                loads.append(min(100, max(0, actual / maximum * 100)))
            }
        }
        return (speeds.max(), count, speeds, loads.max(), limits)
    }

    private static func batterySample() -> (
        level: Double?,
        status: String?,
        isCharging: Bool?,
        timeRemainingMinutes: Int?
    ) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return (nil, nil, nil, nil) }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(
                info,
                source
            )?.takeUnretainedValue() as? [String: Any],
                  (description["Type"] as? String) == "InternalBattery"
            else { continue }

            let current = (description["Current Capacity"] as? NSNumber)?.doubleValue
            let maximum = (description["Max Capacity"] as? NSNumber)?.doubleValue
            let level: Double?
            if let current, let maximum, maximum > 0 {
                level = min(100, max(0, current / maximum * 100))
            } else {
                level = nil
            }
            let charging = (description["Is Charging"] as? NSNumber)?.boolValue
            let state = description["Power Source State"] as? String
            let status: String?
            if charging == true {
                status = "正在充电"
            } else if state == "AC Power" {
                status = "连接电源"
            } else if state == "Battery Power" || state == "Off Line" {
                status = "使用电池"
            } else {
                status = "电源状态未知"
            }
            let rawMinutes: Int?
            if charging == true {
                rawMinutes = (description["Time to Full Charge"] as? NSNumber)?.intValue
            } else {
                rawMinutes = (description["Time to Empty"] as? NSNumber)?.intValue
            }
            let minutes = rawMinutes.flatMap { $0 > 0 ? $0 : nil }
            return (level, status, charging, minutes)
        }
        return (nil, NativeMonitorSample.noBatteryStatus, nil, nil)
    }

    private func batteryTemperatureSample() -> (value: Double?, source: String?) {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSmartBattery")
        )
        if service != 0 {
            defer { IOObjectRelease(service) }
            if let property = IORegistryEntryCreateCFProperty(
                service,
                "Temperature" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? NSNumber,
               let value = Self.normalizedBatteryTemperature(property.doubleValue) {
                return (value, "IOKit 电池传感器")
            }
        }
        guard let smc else { return (nil, nil) }
        let smcReadings = ["TB0T", "TB1T", "TB2T"].compactMap { key -> Double? in
            guard let value = smc.value(for: key), (-20...100).contains(value) else { return nil }
            return value
        }
        guard !smcReadings.isEmpty else { return (nil, nil) }
        return (
            smcReadings.reduce(0, +) / Double(smcReadings.count),
            "AppleSMC 电池传感器"
        )
    }

    static func normalizedBatteryTemperature(_ rawValue: Double) -> Double? {
        guard rawValue.isFinite, abs(rawValue) > 0.001 else { return nil }
        let value = rawValue > 120 ? rawValue / 100 : rawValue
        guard (-20...100).contains(value) else { return nil }
        return value
    }

    private static func temperatureKeysForCurrentProcessor() -> [String] {
        let brand = processorBrand().lowercased()
        if brand.contains("m5") {
            return ["Tp00", "Tp04", "Tp08", "Tp0C", "Tp0G", "Tp0K", "Tp0O", "Tp0R", "Tp0U", "Tp0X", "Tp0a", "Tp0d", "Tp0g", "Tp0j", "Tp0m", "Tp0p", "Tp0u", "Tp0y"]
        }
        if brand.contains("m4") {
            return ["Te04", "Te05", "Te06", "Te09", "Te0H", "Te0R", "Te0S", "Te0T", "Tex0", "Tex1", "Tex2", "Tex3"]
        }
        if brand.contains("m3") {
            return ["Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E", "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E"]
        }
        if brand.contains("m2") {
            return ["Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"]
        }
        if brand.contains("m1") {
            return ["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"]
        }
        return ["TC0D", "TC0E", "TC0F", "TC0H", "TC0P", "TCAD"]
    }

    private static func processorBrand() -> String {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0,
              size > 1 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else {
            return ""
        }
        return String(cString: buffer)
    }
}

// Read-only AppleSMC access. The struct layout and decoding strategy are adapted
// from the MIT-licensed Stats project by Serhiy Mytrovtsiy. CleanNest deliberately
// contains no SMC write method and cannot control fan modes or fan speed.
private final class ReadOnlyAppleSMC {
    private enum Command: UInt8 {
        case kernelIndex = 2
        case readBytes = 5
        case readKeyInfo = 9
    }

    private struct KeyData {
        typealias Bytes = (
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
        )

        struct Version {
            var major: UInt8 = 0
            var minor: UInt8 = 0
            var build: UInt8 = 0
            var reserved: UInt8 = 0
            var release: UInt16 = 0
        }

        struct LimitData {
            var version: UInt16 = 0
            var length: UInt16 = 0
            var cpuPLimit: UInt32 = 0
            var gpuPLimit: UInt32 = 0
            var memPLimit: UInt32 = 0
        }

        struct KeyInfo {
            var dataSize: IOByteCount32 = 0
            var dataType: UInt32 = 0
            var dataAttributes: UInt8 = 0
        }

        var key: UInt32 = 0
        var version = Version()
        var limitData = LimitData()
        var keyInfo = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes = (
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0
        )
    }

    private enum DataType {
        static let ui8: UInt32 = 0x7569_3820   // "ui8 "
        static let ui16: UInt32 = 0x7569_3136  // "ui16"
        static let ui32: UInt32 = 0x7569_3332  // "ui32"
        static let sp78: UInt32 = 0x7370_3738  // "sp78"
        static let fpe2: UInt32 = 0x6670_6532  // "fpe2"
        static let flt: UInt32 = 0x666c_7420   // "flt "
        static let fnumKey: UInt32 = 0x464e_756d // "FNum"
    }

    private var connection: io_connect_t = 0
    private var keyInfoCache: [UInt32: KeyData.KeyInfo] = [:]

    init?() {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSMC")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else {
            return nil
        }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func value(for key: String, allowZero: Bool = false) -> Double? {
        guard key.utf8.count == 4 else { return nil }
        let encodedKey = Self.fourCC(key)
        let keyInfo: KeyData.KeyInfo
        if let cached = keyInfoCache[encodedKey] {
            keyInfo = cached
        } else {
            var infoInput = KeyData()
            var infoOutput = KeyData()
            infoInput.key = encodedKey
            infoInput.data8 = Command.readKeyInfo.rawValue
            guard call(input: &infoInput, output: &infoOutput) == KERN_SUCCESS,
                  infoOutput.result == 0 else { return nil }
            keyInfo = infoOutput.keyInfo
            keyInfoCache[encodedKey] = keyInfo
        }

        let dataSize = Int(keyInfo.dataSize)
        guard dataSize > 0, dataSize <= 32 else { return nil }
        var input = KeyData()
        var output = KeyData()
        input.key = encodedKey
        input.keyInfo.dataSize = keyInfo.dataSize
        input.data8 = Command.readBytes.rawValue
        guard call(input: &input, output: &output) == KERN_SUCCESS,
              output.result == 0 else { return nil }

        return withUnsafeBytes(of: output.bytes) { rawBuffer -> Double? in
            let bytes = UnsafeRawBufferPointer(rebasing: rawBuffer.prefix(dataSize))
            if !allowZero && encodedKey != DataType.fnumKey {
                var hasNonZero = false
                for index in 0..<dataSize where bytes[index] != 0 {
                    hasNonZero = true
                    break
                }
                guard hasNonZero else { return nil }
            }

            switch keyInfo.dataType {
            case DataType.ui8:
                return Double(bytes[0])
            case DataType.ui16 where dataSize >= 2:
                return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
            case DataType.ui32 where dataSize >= 4:
                let value = UInt32(bytes[0]) << 24
                    | UInt32(bytes[1]) << 16
                    | UInt32(bytes[2]) << 8
                    | UInt32(bytes[3])
                return Double(value)
            case DataType.sp78 where dataSize >= 2:
                let raw = Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
                return Double(raw) / 256
            case DataType.fpe2 where dataSize >= 2:
                return Double((Int(bytes[0]) << 6) + (Int(bytes[1]) >> 2))
            case DataType.flt where dataSize >= 4:
                var value: Float = 0
                withUnsafeMutableBytes(of: &value) { destination in
                    destination.copyBytes(from: UnsafeRawBufferPointer(rebasing: bytes.prefix(4)))
                }
                return value.isFinite ? Double(value) : nil
            default:
                return nil
            }
        }
    }

    private func call(input: inout KeyData, output: inout KeyData) -> kern_return_t {
        let inputSize = MemoryLayout<KeyData>.stride
        var outputSize = MemoryLayout<KeyData>.stride
        return IOConnectCallStructMethod(
            connection,
            UInt32(Command.kernelIndex.rawValue),
            &input,
            inputSize,
            &output,
            &outputSize
        )
    }

    private static func fourCC(_ value: String) -> UInt32 {
        value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

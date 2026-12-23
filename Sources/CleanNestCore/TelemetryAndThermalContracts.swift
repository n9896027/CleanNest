import Foundation

// MARK: - Shared Hardware Telemetry & Fallback Contracts

public enum TelemetryReadingSource: String, Codable, Equatable, Sendable {
    case liveSensor
    case cachedSnapshot
    case theoreticalSpec
    case unavailable
}

/// Cohesive display reading bundling label, formatted value, unit, source, and estimation flag
/// so fallback transitions always update label, value, and unit together.
public struct HardwareDisplayReading: Equatable, Sendable {
    public let labelKey: String
    public let formattedValue: String
    public let unit: String?
    public let source: TelemetryReadingSource
    public let isEstimated: Bool
    public let isAvailable: Bool
    public let sampledAt: Date?

    public init(
        labelKey: String,
        formattedValue: String,
        unit: String?,
        source: TelemetryReadingSource,
        isEstimated: Bool,
        isAvailable: Bool,
        sampledAt: Date?
    ) {
        self.labelKey = labelKey
        self.formattedValue = formattedValue
        self.unit = unit
        self.source = source
        self.isEstimated = isEstimated
        self.isAvailable = isAvailable
        self.sampledAt = sampledAt
    }
}

/// Single shared sampling cycle snapshot consumed by Overview, System Status, Pro Workbench,
/// Menu Bar, Desktop Cards, and the Floating Telemetry Capsule.
public struct SharedHardwareTelemetrySnapshot: Equatable, Sendable {
    public let cycleNumber: UInt64
    public let sampledAt: Date
    public let memoryBandwidthGBps: Double?
    public let theoreticalPeakBandwidthGBps: Double?
    public let peakClusterFrequencyGHz: Double?
    public let temperatureCelsius: Double?
    public let systemLoadWatts: Double?
    public let unifiedMemoryUsedBytes: Int64?
    public let unifiedMemoryTotalBytes: Int64?

    public init(
        cycleNumber: UInt64,
        sampledAt: Date,
        memoryBandwidthGBps: Double? = nil,
        theoreticalPeakBandwidthGBps: Double? = nil,
        peakClusterFrequencyGHz: Double? = nil,
        temperatureCelsius: Double? = nil,
        systemLoadWatts: Double? = nil,
        unifiedMemoryUsedBytes: Int64? = nil,
        unifiedMemoryTotalBytes: Int64? = nil
    ) {
        self.cycleNumber = cycleNumber
        self.sampledAt = sampledAt
        self.memoryBandwidthGBps = memoryBandwidthGBps
        self.theoreticalPeakBandwidthGBps = theoreticalPeakBandwidthGBps
        self.peakClusterFrequencyGHz = peakClusterFrequencyGHz
        self.temperatureCelsius = temperatureCelsius
        self.systemLoadWatts = systemLoadWatts
        self.unifiedMemoryUsedBytes = unifiedMemoryUsedBytes
        self.unifiedMemoryTotalBytes = unifiedMemoryTotalBytes
    }

    public func isStale(at now: Date, maxAgeSeconds: TimeInterval = 15) -> Bool {
        now.timeIntervalSince(sampledAt) > maxAgeSeconds
    }
}

public enum HardwareMetricFallbackResolver {
    /// Resolves the floating capsule's secondary metric slot across all three fallback tiers:
    /// 1. Live memory bandwidth ("带宽", GB/s)
    /// 2. Missing bandwidth -> Peak cluster frequency ("峰值频", GHz)
    /// 3. Missing bandwidth & frequency -> Temperature ("温度", °C)
    /// 4. All three missing -> Unavailable ("实时读数", "—")
    public static func resolveCapsuleSecondaryMetric(
        liveBandwidthGBps: Double?,
        peakClusterFrequencyGHz: Double?,
        temperatureCelsius: Double?,
        sampledAt: Date?
    ) -> HardwareDisplayReading {
        if let bw = liveBandwidthGBps, bw.isFinite, bw >= 0 {
            return HardwareDisplayReading(
                labelKey: "带宽",
                formattedValue: String(format: "%.0f GB/s", bw),
                unit: "GB/s",
                source: .liveSensor,
                isEstimated: false,
                isAvailable: true,
                sampledAt: sampledAt
            )
        }
        if let freq = peakClusterFrequencyGHz, freq.isFinite, freq > 0 {
            return HardwareDisplayReading(
                labelKey: "峰值频",
                formattedValue: String(format: "%.2f GHz", freq),
                unit: "GHz",
                source: .liveSensor,
                isEstimated: false,
                isAvailable: true,
                sampledAt: sampledAt
            )
        }
        if let temp = temperatureCelsius, temp.isFinite {
            return HardwareDisplayReading(
                labelKey: "温度",
                formattedValue: String(format: "%.0f°C", temp),
                unit: "°C",
                source: .liveSensor,
                isEstimated: false,
                isAvailable: true,
                sampledAt: sampledAt
            )
        }
        return HardwareDisplayReading(
            labelKey: "实时读数",
            formattedValue: "—",
            unit: nil,
            source: .unavailable,
            isEstimated: false,
            isAvailable: false,
            sampledAt: sampledAt
        )
    }

    /// Resolves the Pro Workbench bandwidth headline chip.
    /// Invariant: theoretical hardware peak NEVER occupies the "实时内存带宽" live-reading label.
    public static func resolveBandwidthHeadline(
        liveBandwidthGBps: Double?,
        theoreticalPeakBandwidthGBps: Double?,
        sampledAt: Date?
    ) -> HardwareDisplayReading {
        if let bw = liveBandwidthGBps, bw.isFinite, bw >= 0 {
            return HardwareDisplayReading(
                labelKey: "实时内存带宽",
                formattedValue: String(format: "%.1f GB/s", bw),
                unit: "GB/s",
                source: .liveSensor,
                isEstimated: false,
                isAvailable: true,
                sampledAt: sampledAt
            )
        }
        if let peak = theoreticalPeakBandwidthGBps, peak.isFinite, peak > 0 {
            return HardwareDisplayReading(
                labelKey: "理论峰值带宽",
                formattedValue: String(format: "%.0f GB/s", peak),
                unit: "GB/s",
                source: .theoreticalSpec,
                isEstimated: true,
                isAvailable: true,
                sampledAt: nil
            )
        }
        return HardwareDisplayReading(
            labelKey: "实时内存带宽",
            formattedValue: "—",
            unit: nil,
            source: .unavailable,
            isEstimated: false,
            isAvailable: false,
            sampledAt: sampledAt
        )
    }
}

// MARK: - Single Thermal Control Arbitration Contract

public enum ThermalControlEntrySurface: String, Codable, Equatable, Sendable {
    case proWorkbench
    case systemStatusQuickStrip
    case settingsShortcut
    case proPerformanceLink
}

public enum ThermalControlOperation: String, Codable, Equatable, Sendable {
    case handBackToSystem
    case applyPreset
    case enableAutopilotEscort
    case editCustomFanCurve
    case toggleTurboThermalLink
}

public enum ThermalArbitrationDenialReason: String, Codable, Equatable, Sendable {
    case fanlessHardwareReadOnly
    case helperNotInstalledOrNotReady
    case proLicenseRequired
    case systemSleepingFailClosed
    case curveEditingRestrictedToProWorkbench
}

public enum ThermalArbitrationDecision: Equatable, Sendable {
    case allowed
    case denied(ThermalArbitrationDenialReason)

    public var isAllowed: Bool {
        self == .allowed
    }
}

public struct ThermalCustomCurveConfig: Codable, Equatable, Sendable {
    public let pointsCelsiusToPercent: [Int: Int]

    public init(pointsCelsiusToPercent: [Int: Int]) {
        self.pointsCelsiusToPercent = pointsCelsiusToPercent
    }
}

public struct ThermalControlStateSnapshot: Equatable, Sendable {
    public var isFanless: Bool
    public var fanCount: Int
    public var helperInstalledAndReady: Bool
    public var isProLicensed: Bool
    public var isSystemSleeping: Bool
    public var isCurrentlyManagedByCleanNest: Bool
    public var activePreset: ProThermalPreset?
    public var turboThermalLinkEnabled: Bool
    public var customCurve: ThermalCustomCurveConfig?

    public init(
        isFanless: Bool,
        fanCount: Int,
        helperInstalledAndReady: Bool,
        isProLicensed: Bool,
        isSystemSleeping: Bool = false,
        isCurrentlyManagedByCleanNest: Bool = false,
        activePreset: ProThermalPreset? = nil,
        turboThermalLinkEnabled: Bool = false,
        customCurve: ThermalCustomCurveConfig? = nil
    ) {
        self.isFanless = isFanless
        self.fanCount = max(0, fanCount)
        self.helperInstalledAndReady = helperInstalledAndReady
        self.isProLicensed = isProLicensed
        self.isSystemSleeping = isSystemSleeping
        self.isCurrentlyManagedByCleanNest = isCurrentlyManagedByCleanNest
        self.activePreset = activePreset
        self.turboThermalLinkEnabled = turboThermalLinkEnabled
        self.customCurve = customCurve
    }
}

public struct ThermalLinkChangePreview: Equatable, Sendable {
    public let previousPreset: ProThermalPreset?
    public let proposedPreset: ProThermalPreset
    public let leaseDurationSeconds: Int
    public let preservesCustomCurve: Bool

    public init(
        previousPreset: ProThermalPreset?,
        proposedPreset: ProThermalPreset,
        leaseDurationSeconds: Int,
        preservesCustomCurve: Bool = true
    ) {
        self.previousPreset = previousPreset
        self.proposedPreset = proposedPreset
        self.leaseDurationSeconds = max(0, leaseDurationSeconds)
        self.preservesCustomCurve = preservesCustomCurve
    }
}

/// Single arbitration gate governing all thermal control writes across System Status,
/// Pro Workbench, Settings, and Turbo session linkage.
public enum ThermalControlArbitrator {
    public static func evaluate(
        operation: ThermalControlOperation,
        from surface: ThermalControlEntrySurface,
        state: ThermalControlStateSnapshot
    ) -> ThermalArbitrationDecision {
        // Handing control back to macOS NEVER depends on Pro purchase, helper readiness, or fan state.
        if operation == .handBackToSystem {
            return .allowed
        }

        // Fail-closed hardware, helper, license, and sleep guards for all write/escort operations.
        if state.isFanless || state.fanCount == 0 {
            return .denied(.fanlessHardwareReadOnly)
        }
        if !state.helperInstalledAndReady {
            return .denied(.helperNotInstalledOrNotReady)
        }
        if !state.isProLicensed {
            return .denied(.proLicenseRequired)
        }
        if state.isSystemSleeping {
            return .denied(.systemSleepingFailClosed)
        }
        if operation == .editCustomFanCurve && surface != .proWorkbench {
            return .denied(.curveEditingRestrictedToProWorkbench)
        }
        return .allowed
    }

    /// Disabling Turbo-to-Thermal linkage never overwrites or deletes the user's custom fan curve.
    public static func disableTurboLink(in state: ThermalControlStateSnapshot) -> ThermalControlStateSnapshot {
        var next = state
        next.turboThermalLinkEnabled = false
        return next
    }

    public static func previewTurboLinkActivation(
        state: ThermalControlStateSnapshot,
        targetPreset: ProThermalPreset = .strong,
        leaseDurationSeconds: Int = 1_800
    ) -> ThermalLinkChangePreview {
        ThermalLinkChangePreview(
            previousPreset: state.activePreset,
            proposedPreset: targetPreset,
            leaseDurationSeconds: leaseDurationSeconds,
            preservesCustomCurve: true
        )
    }
}

// MARK: - High-Frequency Surface Visibility & Silent Resource Budget Contracts

public enum TelemetryConsumerSurface: String, CaseIterable, Codable, Hashable, Sendable {
    case mainWindowProWorkbench
    case mainWindowSystemStatus
    case menuBarPopover
    case desktopCardHUD
    case proFloatingCapsule
}

public enum SurfaceVisibilityState: String, Codable, Equatable, Sendable {
    case visibleUnoccluded
    case occluded
    case hidden
    case closedReleased
}

public struct SilentResourceBudgetSpec: Equatable, Sendable {
    public static let standard = SilentResourceBudgetSpec(
        idleMenuBarMaxFPS: 0,
        idleMenuBarMaxPhysicalFootprintMiB: 50
    )

    public let idleMenuBarMaxFPS: Int
    public let idleMenuBarMaxPhysicalFootprintMiB: Int

    public init(idleMenuBarMaxFPS: Int, idleMenuBarMaxPhysicalFootprintMiB: Int) {
        self.idleMenuBarMaxFPS = max(0, idleMenuBarMaxFPS)
        self.idleMenuBarMaxPhysicalFootprintMiB = max(1, idleMenuBarMaxPhysicalFootprintMiB)
    }

    public func satisfiesBudget(observedIdleFPS: Int, peakPhysicalFootprintMiB: Double) -> Bool {
        observedIdleFPS <= idleMenuBarMaxFPS
            && peakPhysicalFootprintMiB.isFinite
            && peakPhysicalFootprintMiB < Double(idleMenuBarMaxPhysicalFootprintMiB)
    }
}

/// Coordinates visibility and sampling subscriptions across the main window, menu bar popover,
/// desktop cards, and floating telemetry capsule.
public struct TelemetrySurfaceVisibilityCoordinator: Equatable, Sendable {
    private var states: [TelemetryConsumerSurface: SurfaceVisibilityState] = [:]
    private var activeSnapshot: SharedHardwareTelemetrySnapshot?

    public init() {}

    @discardableResult
    public mutating func setVisibility(
        _ state: SurfaceVisibilityState,
        for surface: TelemetryConsumerSurface
    ) -> Bool {
        guard visibility(for: surface) != state else {
            return false
        }
        if state == .closedReleased {
            states.removeValue(forKey: surface)
        } else {
            states[surface] = state
        }
        return true
    }

    public func visibility(for surface: TelemetryConsumerSurface) -> SurfaceVisibilityState {
        states[surface] ?? .closedReleased
    }

    public mutating func publishSharedSnapshot(_ snapshot: SharedHardwareTelemetrySnapshot) {
        activeSnapshot = snapshot
    }

    /// Returns the same shared snapshot cycle across all surfaces so numbers never drift within a cycle.
    public func sharedSnapshot(for surface: TelemetryConsumerSurface) -> SharedHardwareTelemetrySnapshot? {
        guard visibility(for: surface) != .closedReleased else { return nil }
        return activeSnapshot
    }

    /// Extra bandwidth / high-frequency sampling remains active ONLY while at least one
    /// high-frequency consumer is visibly unoccluded.
    public var requiresHighFrequencyBandwidthSampling: Bool {
        visibility(for: .mainWindowProWorkbench) == .visibleUnoccluded
            || visibility(for: .proFloatingCapsule) == .visibleUnoccluded
    }

    public var hasAnyVisibleConsumer: Bool {
        states.values.contains(.visibleUnoccluded)
    }

    /// Stops all extra high-frequency sampling immediately once the last visible consumer closes or hides.
    public var shouldStopExtraSampling: Bool {
        !hasAnyVisibleConsumer
    }

    /// Indicates whether the floating capsule window handle should be deallocated completely.
    public var shouldReleaseCapsuleWindow: Bool {
        visibility(for: .proFloatingCapsule) == .closedReleased
    }

    /// Continuous animations are strictly forbidden when hidden, occluded, closed, or when Reduce Motion is enabled.
    public func allowsContinuousAnimation(
        for surface: TelemetryConsumerSurface,
        reduceMotion: Bool
    ) -> Bool {
        guard !reduceMotion else { return false }
        return visibility(for: surface) == .visibleUnoccluded
    }

    /// Menu bar idle mode guarantees 0 FPS continuous rendering when no visible surface is active.
    public func effectiveMenuBarIdleFPS(reduceMotion: Bool) -> Int {
        guard hasAnyVisibleConsumer, !reduceMotion else { return 0 }
        return visibility(for: .menuBarPopover) == .visibleUnoccluded ? 1 : 0
    }
}

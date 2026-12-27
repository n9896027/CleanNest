import AppKit
import CleanNestCore
import Foundation
import IOKit.ps
import Observation
import SwiftUI

/// Single source of truth for dual-state motion & GPU power gating across CleanNest.
/// Foreground active window runs at live120 (AC + 120Hz display) or live60;
/// background/resigned (after 2s grace), occluded, minimized, menu-bar-only,
/// low-power, thermally constrained, or Reduce Motion immediately freezes at 0 fps.
@MainActor
@Observable
final class LiveSurfaceGate {
    enum Mode: String, Equatable, Sendable {
        case live120
        case live60
        case frozen
    }

    struct Inputs: Equatable, Sendable {
        var windowVisible: Bool = false
        var unoccluded: Bool = false
        var minimized: Bool = false
        var windowClosed: Bool = false
        var appActive: Bool = false
        var menuBarOnly: Bool = false
        var lowPowerMode: Bool = false
        var thermalState: ProcessInfo.ThermalState = .nominal
        var reduceMotion: Bool = false
        var systemAsleep: Bool = false
        var screenAsleep: Bool = false
        var classicSkinStatic: Bool = false
        var onACPower: Bool = true
        var screenMaxFPS: Int = 60

        var satisfiesHardLiveRequirements: Bool {
            windowVisible
                && unoccluded
                && !minimized
                && !windowClosed
                && !menuBarOnly
                && !lowPowerMode
                && thermalState != .serious
                && thermalState != .critical
                && !reduceMotion
                && !systemAsleep
                && !screenAsleep
                && !classicSkinStatic
        }

        var targetLiveMode: Mode {
            (onACPower && screenMaxFPS >= 120) ? .live120 : .live60
        }
    }

    private(set) var mode: Mode = .frozen
    private(set) var inputs: Inputs = Inputs()
    private(set) var isInResignGracePeriod: Bool = false
    var auroraMotionTier: AuroraMotionTier = .cosmicSovereign

    /// Deterministic override used exclusively by unit tests and offscreen 60fps demo capture.
    private var modeOverride: Mode?

    /// Grace duration after `didResignActive` before downgrading from live to frozen.
    let resignGraceDuration: TimeInterval

    @ObservationIgnored
    private var resignGraceTask: Task<Void, Never>?

    @ObservationIgnored
    private var systemObservers: [(NotificationCenter, NSObjectProtocol)] = []

    var isLive: Bool {
        mode != .frozen
    }

    var reduceMotionActive: Bool {
        inputs.reduceMotion
    }

    /// Target render FPS honoring `LiveSurfaceGate.mode` and `AuroraMotionTier`.
    /// - `.frozen` -> 0 FPS
    /// - `.cosmicSovereign` / `.hypernova` -> native 120 FPS (`.live120`) or 60 FPS (`.live60`)
    /// - `.serene` -> calm 24 FPS flowing nebula
    var effectiveRenderFPS: Int {
        switch mode {
        case .frozen:
            return 0
        case .live120:
            return auroraMotionTier == .serene ? 24 : 120
        case .live60:
            return auroraMotionTier == .serene ? 24 : 60
        }
    }

    var preferredFrameInterval: TimeInterval {
        let fps = effectiveRenderFPS
        guard fps > 0 else { return 1.0 }
        return 1.0 / Double(fps)
    }

    init(resignGraceDuration: TimeInterval = 2.0, observeSystem: Bool = false) {
        self.resignGraceDuration = resignGraceDuration
        if observeSystem {
            startSystemObservers()
        }
    }

    deinit {
        resignGraceTask?.cancel()
        for (center, token) in systemObservers {
            center.removeObserver(token)
        }
    }

    /// Directly sets a deterministic mode override (pass `nil` to return to live evaluation).
    func setOverrideMode(_ overrideMode: Mode?) {
        modeOverride = overrideMode
        if let overrideMode {
            cancelResignGrace()
            if mode != overrideMode {
                mode = overrideMode
            }
        } else {
            evaluate(nowAllowGrace: false)
        }
    }

    /// Updates inputs from `WindowVisibilityProbe`'s `MotionEnvironment` plus hardware power/display context.
    func update(
        from environment: MotionEnvironment,
        menuBarOnly: Bool = CleanNestLaunchContext.menuBarOnly,
        classicSkinStatic: Bool? = nil,
        screenMaxFPS: Int? = nil,
        onACPower: Bool? = nil
    ) {
        var next = inputs
        next.windowVisible = environment.visible && environment.mounted && environment.inViewport && environment.currentRoute
        next.unoccluded = environment.unoccluded
        next.minimized = environment.minimized
        next.windowClosed = environment.closed || environment.terminating || !environment.enabled
        next.appActive = environment.active
        next.menuBarOnly = menuBarOnly
        next.lowPowerMode = environment.lowPower
        next.thermalState = environment.severeHeat ? .serious : ProcessInfo.processInfo.thermalState
        next.reduceMotion = environment.reduceMotion || environment.swiftReduceMotion
        next.systemAsleep = environment.systemAsleep
        next.screenAsleep = environment.screenAsleep
        if let classicSkinStatic {
            next.classicSkinStatic = classicSkinStatic
        }
        next.onACPower = onACPower ?? Self.isConnectedToACPower()
        next.screenMaxFPS = screenMaxFPS ?? Self.currentMaxDisplayFPS()
        apply(inputs: next)
    }

    func setClassicSkinStatic(_ isClassic: Bool) {
        guard inputs.classicSkinStatic != isClassic else { return }
        var next = inputs
        next.classicSkinStatic = isClassic
        apply(inputs: next)
    }

    /// Primary state-machine transition entry point (also exercised directly by `LiveSurfaceGateTests`).
    func apply(inputs next: Inputs) {
        let previous = inputs
        inputs = next

        guard modeOverride == nil else { return }

        // Hard freeze triggers: immediate transition to .frozen with zero grace delay.
        guard next.satisfiesHardLiveRequirements else {
            cancelResignGrace()
            if mode != .frozen {
                mode = .frozen
            }
            return
        }

        // Foreground active: immediately cancel any pending resign grace and enter live120/live60.
        if next.appActive {
            cancelResignGrace()
            let target = next.targetLiveMode
            if mode != target {
                mode = target
            }
            return
        }

        // Window lost focus (`appActive == false`) while still visible & unoccluded:
        // If we were live (or already counting down grace), hold current live mode for `resignGraceDuration`.
        let wasLive = (mode != .frozen)
        if wasLive && (previous.appActive || isInResignGracePeriod) {
            if resignGraceTask == nil {
                scheduleResignGrace()
            }
            return
        }

        // Otherwise already frozen and inactive: stay frozen.
        cancelResignGrace()
        if mode != .frozen {
            mode = .frozen
        }
    }

    /// Synchronously completes an active resign grace timer (for deterministic testing).
    func expireResignGraceNowForTesting() {
        guard isInResignGracePeriod else { return }
        cancelResignGrace()
        guard modeOverride == nil else { return }
        if !inputs.appActive || !inputs.satisfiesHardLiveRequirements {
            mode = .frozen
        }
    }

    private func evaluate(nowAllowGrace: Bool) {
        if !inputs.satisfiesHardLiveRequirements {
            cancelResignGrace()
            mode = .frozen
        } else if inputs.appActive {
            cancelResignGrace()
            mode = inputs.targetLiveMode
        } else if nowAllowGrace && mode != .frozen {
            scheduleResignGrace()
        } else {
            cancelResignGrace()
            mode = .frozen
        }
    }

    private func scheduleResignGrace() {
        resignGraceTask?.cancel()
        isInResignGracePeriod = true
        let delay = resignGraceDuration
        resignGraceTask = Task { @MainActor [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard !Task.isCancelled, let self else { return }
            self.isInResignGracePeriod = false
            self.resignGraceTask = nil
            guard self.modeOverride == nil else { return }
            if !self.inputs.appActive || !self.inputs.satisfiesHardLiveRequirements {
                self.mode = .frozen
            }
        }
    }

    private func cancelResignGrace() {
        resignGraceTask?.cancel()
        resignGraceTask = nil
        isInResignGracePeriod = false
    }

    private func startSystemObservers() {
        let defaultCenter = NotificationCenter.default
        let names: [Notification.Name] = [
            .NSProcessInfoPowerStateDidChange,
            ProcessInfo.thermalStateDidChangeNotification,
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification
        ]
        for name in names {
            let token = defaultCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshSystemFlags()
                }
            }
            systemObservers.append((defaultCenter, token))
        }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let wsToken = workspaceCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshSystemFlags()
            }
        }
        systemObservers.append((workspaceCenter, wsToken))
    }

    private func refreshSystemFlags() {
        var next = inputs
        next.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        next.thermalState = ProcessInfo.processInfo.thermalState
        next.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        next.onACPower = Self.isConnectedToACPower()
        next.screenMaxFPS = Self.currentMaxDisplayFPS()
        next.appActive = NSApp.isActive
        apply(inputs: next)
    }

    static func currentMaxDisplayFPS(for window: NSWindow? = nil) -> Int {
        if let screen = window?.screen ?? NSApp.mainWindow?.screen ?? NSScreen.main {
            return max(60, screen.maximumFramesPerSecond)
        }
        return 60
    }

    static func isConnectedToACPower() -> Bool {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return true
        }
        guard let type = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String? else {
            return true
        }
        return type == kIOPSACPowerValue
    }
}

/// Bridges `WindowVisibilityProbe` & `MotionHost` notifications into the shared `LiveSurfaceGate`.
struct LiveSurfaceGateBridge: NSViewRepresentable {
    let gate: LiveSurfaceGate
    var menuBarOnly: Bool = CleanNestLaunchContext.menuBarOnly
    var classicSkinStatic: Bool = false
    @Environment(\.accessibilityReduceMotion) private var swiftReduceMotion

    func makeNSView(context: Context) -> MotionHost {
        let host = MotionHost()
        gate.setClassicSkinStatic(classicSkinStatic)
        attachCallbacks(to: host)
        return host
    }

    func updateNSView(_ host: MotionHost, context: Context) {
        host.reduce = swiftReduceMotion
        host.enabled = !menuBarOnly && !classicSkinStatic
        gate.setClassicSkinStatic(classicSkinStatic)
        attachCallbacks(to: host)
        host.recheck()
    }

    private func attachCallbacks(to host: MotionHost) {
        host.environmentChanged = { [weak gate, weak host] env in
            guard let gate else { return }
            let fps = LiveSurfaceGate.currentMaxDisplayFPS(for: host?.window)
            gate.update(
                from: env,
                menuBarOnly: menuBarOnly,
                classicSkinStatic: classicSkinStatic,
                screenMaxFPS: fps
            )
        }
    }
}

// MARK: - Surface Interaction & Preview Coordination State

@MainActor
@Observable
final class SurfaceInteractionState {
    enum HealthCoreEngine: String, CaseIterable, Identifiable {
        case metal
        case coreAnimation

        var id: String { rawValue }

        var shortLabel: String {
            switch self {
            case .metal: return "Metal"
            case .coreAnimation: return "Core Animation"
            }
        }
    }

    enum IslandOverrideState: Equatable {
        case scanning(progress: Double, examinedCount: Int, currentPath: String)
        case completed(summary: String)
    }

    /// Explicit designated initializer keeps call-site type-checking trivial (< 50 ms guard).
    init() {}

    var healthCoreEngine: HealthCoreEngine = .metal
    var metalShaderLoaded: Bool = false

    /// Optional accessibility simulation overrides for deterministic snapshot verification.
    /// Always `nil` during normal runtime so components follow live system accessibility settings.
    var syntheticReduceMotion: Bool? = nil
    var syntheticReduceTransparency: Bool? = nil
    var syntheticIncreaseContrast: Bool? = nil

    /// Deterministic clock (seconds) injected exclusively during offscreen snapshot verification.
    /// `nil` during normal interactive use so all components use live `TimelineView` / CA clocks.
    var syntheticTime: Double? = nil

    /// Deterministic Cosmic Sovereign leviathan clock inside the 13 s loop (`CLEANNEST_SNAPSHOT_SIM_TIME`).
    /// Rendered through the real `NSWindow` → `MTKView` path; always `nil` in live use.
    var syntheticSimTime: Double? = nil

    /// Snapshot-only: hide every UI layer above the L0 backdrop to capture the bare wallpaper stage.
    var syntheticStageOnly: Bool = false

    /// Synthetic pointer in the RootView coordinate space (`"cn.window"`), used exclusively
    /// during deterministic visual tests so hover/spotlight effects can be tested without
    /// moving the user's real cursor.
    var syntheticCursorPoint: CGPoint?
    var syntheticCursorPressed: Bool = false

    /// Optional scripted overrides for automated UI verification.
    var islandOverride: IslandOverrideState?
    var syntheticHoldProgress: Double?
    var syntheticHoldPressing: Bool = false
    var syntheticHoldCompletedPulse: Int = 0
    var syntheticToastHovered: Bool?

    /// Deterministic snapshot freeze hooks for Cosmic Sovereign 65k Kunpeng & Aurora effects (always `nil` in live use).
    var syntheticShockwaveProgress: Double?
    var syntheticShockwaveOrigin: CGPoint?
    var syntheticShockwaveTargetSkin: CNVisualSkin?
    var syntheticCleanupBurstProgress: Double?
    var syntheticSonarPulseProgress: Double?
    var syntheticGlintPhase: Double?
    var syntheticWarpProgress: Double?
    var syntheticJetBurstProgress: Double?
    var syntheticKunpengPhase: Double?
    var syntheticKunpengSurge: Double?
    var syntheticKunpengCollapse: Double?
    var syntheticKunpengScanRadius: Double?

    /// Live Cosmic Sovereign 65k & Astral Kunpeng camera / phase coordination.
    var singularityNormalizedCenter: CGPoint = CGPoint(x: 0.5, y: 0.44)
    var cosmicFollowKunpeng: Bool = false
    var cosmicCameraYaw: Double = -0.12
    var cosmicCameraPitch: Double = 0.14
    var cosmicCameraDist: Double = 13.4
    var cosmicDragPitchOffset: Double = 0.0
    var cosmicDragYawOffset: Double = 0.0
    var liveHoldChargeProgress: Double = 0.0
    var liveJetBurstStart: Date? = nil
    var liveWarpStart: Date? = nil
    var liveKunpengSurgeStart: Date? = nil
    var liveKunpengCollapseStart: Date? = nil
    var liveKunpengScanStart: Date? = nil
    var isOverviewActive: Bool = true
    var subAttractorWeights: (Double, Double, Double, Double) = (0.82, 0.56, 0.70, 0.90)

    /// Window-space centers registered by SwiftUI controls for deterministic layout verification.
    var recordedAnchors: [String: CGPoint] = [:]

    let toastCenter = CNToastCenter()

    func toggleHealthCoreEngine() {
        healthCoreEngine = (healthCoreEngine == .metal) ? .coreAnimation : .metal
    }
}

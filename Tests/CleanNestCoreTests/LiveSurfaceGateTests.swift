import CleanNestCore
import Foundation
import XCTest
@testable import CleanNest

final class LiveSurfaceGateTests: XCTestCase {
    private func activeLiveInputs(
        onACPower: Bool = true,
        screenMaxFPS: Int = 120
    ) -> LiveSurfaceGate.Inputs {
        LiveSurfaceGate.Inputs(
            windowVisible: true,
            unoccluded: true,
            minimized: false,
            windowClosed: false,
            appActive: true,
            menuBarOnly: false,
            lowPowerMode: false,
            thermalState: .nominal,
            reduceMotion: false,
            systemAsleep: false,
            screenAsleep: false,
            onACPower: onACPower,
            screenMaxFPS: screenMaxFPS
        )
    }

    @MainActor
    func testInitialStateIsFrozenAndPromotesToLive120OrLive60() {
        let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
        XCTAssertEqual(gate.mode, .frozen)
        XCTAssertFalse(gate.isLive)

        // AC power + 120Hz display -> .live120
        gate.apply(inputs: activeLiveInputs(onACPower: true, screenMaxFPS: 120))
        XCTAssertEqual(gate.mode, .live120)
        XCTAssertTrue(gate.isLive)
        XCTAssertEqual(gate.preferredFrameInterval, 1.0 / 120.0, accuracy: 0.0001)

        // Battery power on 120Hz display -> .live60
        gate.apply(inputs: activeLiveInputs(onACPower: false, screenMaxFPS: 120))
        XCTAssertEqual(gate.mode, .live60)

        // AC power on 60Hz display -> .live60
        gate.apply(inputs: activeLiveInputs(onACPower: true, screenMaxFPS: 60))
        XCTAssertEqual(gate.mode, .live60)
        XCTAssertEqual(gate.preferredFrameInterval, 1.0 / 60.0, accuracy: 0.0001)
    }

    @MainActor
    func testResignActiveGracePeriodCancelsOnRefocusAndFreezesOnExpiry() async {
        let gate = LiveSurfaceGate(resignGraceDuration: 0.12, observeSystem: false)
        var inputs = activeLiveInputs(onACPower: true, screenMaxFPS: 120)
        gate.apply(inputs: inputs)
        XCTAssertEqual(gate.mode, .live120)

        // Resign active: stays live during grace period.
        inputs.appActive = false
        gate.apply(inputs: inputs)
        XCTAssertEqual(gate.mode, .live120)
        XCTAssertTrue(gate.isInResignGracePeriod)

        // Regain focus within grace period: cancels downgrade and remains live.
        try? await Task.sleep(for: .milliseconds(40))
        inputs.appActive = true
        gate.apply(inputs: inputs)
        XCTAssertEqual(gate.mode, .live120)
        XCTAssertFalse(gate.isInResignGracePeriod)

        // Wait past original grace duration to confirm timer was genuinely cancelled.
        try? await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(gate.mode, .live120)

        // Now resign again and let grace expire -> downgrades cleanly to .frozen.
        inputs.appActive = false
        gate.apply(inputs: inputs)
        XCTAssertTrue(gate.isInResignGracePeriod)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(gate.mode, .frozen)
        XCTAssertFalse(gate.isInResignGracePeriod)
        XCTAssertFalse(gate.isLive)
    }

    @MainActor
    func testHardFreezeTriggersImmediatelyWithoutGraceDelay() {
        let cases: [(String, (inout LiveSurfaceGate.Inputs) -> Void)] = [
            ("window hidden", { $0.windowVisible = false }),
            ("window occluded", { $0.unoccluded = false }),
            ("window minimized", { $0.minimized = true }),
            ("window closed", { $0.windowClosed = true }),
            ("menubar only", { $0.menuBarOnly = true }),
            ("low power mode", { $0.lowPowerMode = true }),
            ("thermal serious", { $0.thermalState = .serious }),
            ("thermal critical", { $0.thermalState = .critical }),
            ("reduce motion", { $0.reduceMotion = true }),
            ("system asleep", { $0.systemAsleep = true }),
            ("screen asleep", { $0.screenAsleep = true })
        ]

        for (label, mutate) in cases {
            let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
            var inputs = activeLiveInputs(onACPower: true, screenMaxFPS: 120)
            gate.apply(inputs: inputs)
            XCTAssertEqual(gate.mode, .live120, "Precondition live failed for \(label)")

            mutate(&inputs)
            gate.apply(inputs: inputs)
            XCTAssertEqual(gate.mode, .frozen, "Expected immediate freeze for \(label)")
            XCTAssertFalse(gate.isInResignGracePeriod, "Hard trigger \(label) must not enter resign grace")
        }
    }

    @MainActor
    func testMotionResolutionRespectsFrozenAndReduceMotion() {
        let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
        XCTAssertNil(CNMotion.resolved(CNMotion.jelly, gate: gate))

        var inputs = activeLiveInputs()
        gate.apply(inputs: inputs)
        XCTAssertNotNil(CNMotion.resolved(CNMotion.jelly, gate: gate))
        XCTAssertNil(CNMotion.resolved(CNMotion.jelly, gate: gate, reduceMotion: true))

        inputs.reduceMotion = true
        gate.apply(inputs: inputs)
        XCTAssertNil(CNMotion.resolved(CNMotion.jelly, gate: gate))
    }

    @MainActor
    func testDeterministicOverrideAndRestore() {
        let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
        XCTAssertEqual(gate.mode, .frozen)

        gate.setOverrideMode(.live60)
        XCTAssertEqual(gate.mode, .live60)

        gate.setOverrideMode(.frozen)
        XCTAssertEqual(gate.mode, .frozen)

        gate.apply(inputs: activeLiveInputs(onACPower: true, screenMaxFPS: 120))
        XCTAssertEqual(gate.mode, .frozen, "Override must hold until cleared")

        gate.setOverrideMode(nil)
        XCTAssertEqual(gate.mode, .live120)
    }

    @MainActor
    func testMotionEnvironmentBridgeMapping() {
        let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
        var env = MotionEnvironment()
        env.visible = true
        env.mounted = true
        env.unoccluded = true
        env.inViewport = true
        env.active = true
        gate.update(from: env, menuBarOnly: false, screenMaxFPS: 120, onACPower: true)
        XCTAssertEqual(gate.mode, .live120)

        env.lowPower = true
        gate.update(from: env, menuBarOnly: false, screenMaxFPS: 120, onACPower: true)
        XCTAssertEqual(gate.mode, .frozen)
    }

    @MainActor
    func testAuroraMotionTierControlsEffectiveRenderFPSAndFreezeReturnsZero() {
        let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
        XCTAssertEqual(gate.auroraMotionTier, .cosmicSovereign)
        XCTAssertEqual(gate.effectiveRenderFPS, 0)

        // Foreground 120Hz ProMotion + Cosmic Sovereign -> 120 FPS
        var inputs = activeLiveInputs(onACPower: true, screenMaxFPS: 120)
        gate.apply(inputs: inputs)
        XCTAssertEqual(gate.mode, .live120)
        XCTAssertEqual(gate.effectiveRenderFPS, 120)
        XCTAssertEqual(gate.preferredFrameInterval, 1.0 / 120.0, accuracy: 0.0001)

        // Hypernova also supports 120 FPS on ProMotion
        gate.auroraMotionTier = .hypernova
        XCTAssertEqual(gate.effectiveRenderFPS, 120)

        // Switching to Serene lowers cadence to calm 24 FPS flowing nebula
        gate.auroraMotionTier = .serene
        XCTAssertEqual(gate.effectiveRenderFPS, 24)
        XCTAssertEqual(gate.preferredFrameInterval, 1.0 / 24.0, accuracy: 0.0005)

        // 60Hz display + Cosmic Sovereign -> 60 FPS
        gate.auroraMotionTier = .cosmicSovereign
        inputs.screenMaxFPS = 60
        gate.apply(inputs: inputs)
        XCTAssertEqual(gate.mode, .live60)
        XCTAssertEqual(gate.effectiveRenderFPS, 60)

        // Unfocused resign grace expiry immediately returns to 0 FPS
        inputs.appActive = false
        gate.apply(inputs: inputs)
        XCTAssertTrue(gate.isInResignGracePeriod)
        gate.expireResignGraceNowForTesting()
        XCTAssertEqual(gate.mode, .frozen)
        XCTAssertEqual(gate.effectiveRenderFPS, 0)
    }
}

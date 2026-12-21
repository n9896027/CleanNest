import CleanNestCore
import XCTest

final class ResourceStateAndTelemetryContractTests: XCTestCase {
    func testResourceSixStateMachineZeroDisplayAndCancellationPreservation() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let unchecked = ResourceLoadState<[String]>.unchecked
        XCTAssertFalse(unchecked.allowsZeroValueDisplay)
        XCTAssertEqual(unchecked.formattedCount(0), "—")

        let emptyVerified = ResourceLoadState<[String]>.emptyVerified(capturedAt: t0, skippedCount: 0)
        XCTAssertTrue(emptyVerified.allowsZeroValueDisplay)
        XCTAssertEqual(emptyVerified.formattedCount(0), "0")

        let ready = ResourceLoadState<[String]>.ready(snapshot: ["port:3000"], capturedAt: t0, isStale: false)
        let loading = ready.transitioningToLoading(at: t0.addingTimeInterval(5))
        XCTAssertTrue(loading.isLoading)
        XCTAssertEqual(loading.lastValidSnapshot, ["port:3000"])

        // Cancellation NEVER overwrites the last valid snapshot or timestamp.
        let cancelled = loading.transitioningToCancelled()
        XCTAssertEqual(cancelled.lastValidSnapshot, ["port:3000"])
        XCTAssertEqual(cancelled.lastValidTimestamp, t0)

        let failed = loading.transitioningToFailed("timeout")
        XCTAssertEqual(failed.lastValidSnapshot, ["port:3000"])
        XCTAssertEqual(failed.lastValidTimestamp, t0)

        let filteredEmpty = ResourceLoadState<[String]>.filteredEmpty(
            snapshot: ["port:3000"],
            totalUnfilteredCount: 1,
            capturedAt: t0
        )
        XCTAssertTrue(filteredEmpty.allowsZeroValueDisplay)
        XCTAssertEqual(filteredEmpty.formattedCount(0), "0")

        let restricted = ResourceLoadState<[String]>.permissionRestricted(
            skippedCount: 4,
            previousValid: ["port:3000"],
            lastValidAt: t0,
            reason: "Full Disk Access required"
        )
        XCTAssertFalse(restricted.allowsZeroValueDisplay)
        XCTAssertEqual(restricted.skippedItemCount, 4)
        XCTAssertEqual(restricted.lastValidSnapshot, ["port:3000"])
    }

    func testCrossPageRefreshGenerationIsolationAndSegmentSwitchGuard() {
        var coordinator = PageRefreshGenerationCoordinator()
        let first = coordinator.beginRequest(for: .portRadar)
        let second = coordinator.beginRequest(for: .portRadar)

        XCTAssertFalse(coordinator.isTokenCurrent(first))
        XCTAssertTrue(coordinator.isTokenCurrent(second))
        XCTAssertFalse(coordinator.commitResultIfCurrent(for: first))
        XCTAssertTrue(coordinator.commitResultIfCurrent(for: second))

        let third = coordinator.beginRequest(for: .cleanup)
        coordinator.cancelActiveRequest(for: .cleanup)
        XCTAssertFalse(coordinator.commitResultIfCurrent(for: third))

        let cleanupRec = NavigationRoute(destination: .cleanupSpace, segment: .cleanup(.recommended))
        let cleanupAll = NavigationRoute(destination: .cleanupSpace, segment: .cleanup(.allItems))
        XCTAssertFalse(PageRefreshGenerationCoordinator.shouldTriggerFullDiskScan(from: cleanupRec, to: cleanupAll))
    }

    func testSharedHardwareTelemetryFallbacksAndTheoreticalPeakSeparation() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // 1. Live bandwidth available.
        let liveBW = HardwareMetricFallbackResolver.resolveCapsuleSecondaryMetric(
            liveBandwidthGBps: 343.0,
            peakClusterFrequencyGHz: 3.62,
            temperatureCelsius: 58.0,
            sampledAt: t0
        )
        XCTAssertEqual(liveBW.labelKey, "带宽")
        XCTAssertEqual(liveBW.formattedValue, "343 GB/s")
        XCTAssertEqual(liveBW.unit, "GB/s")
        XCTAssertEqual(liveBW.source, .liveSensor)

        // 2. Missing bandwidth -> Peak frequency (label, value, unit switch together).
        let missingBW = HardwareMetricFallbackResolver.resolveCapsuleSecondaryMetric(
            liveBandwidthGBps: nil,
            peakClusterFrequencyGHz: 3.62,
            temperatureCelsius: 58.0,
            sampledAt: t0
        )
        XCTAssertEqual(missingBW.labelKey, "峰值频")
        XCTAssertEqual(missingBW.formattedValue, "3.62 GHz")
        XCTAssertEqual(missingBW.unit, "GHz")

        // 3. Missing bandwidth AND missing frequency -> Temperature (label switches to "温度", never stuck at "峰值频").
        let missingBWAndFreq = HardwareMetricFallbackResolver.resolveCapsuleSecondaryMetric(
            liveBandwidthGBps: nil,
            peakClusterFrequencyGHz: nil,
            temperatureCelsius: 61.0,
            sampledAt: t0
        )
        XCTAssertEqual(missingBWAndFreq.labelKey, "温度")
        XCTAssertEqual(missingBWAndFreq.formattedValue, "61°C")
        XCTAssertEqual(missingBWAndFreq.unit, "°C")

        // 4. All three missing -> Unavailable placeholder.
        let allMissing = HardwareMetricFallbackResolver.resolveCapsuleSecondaryMetric(
            liveBandwidthGBps: nil,
            peakClusterFrequencyGHz: nil,
            temperatureCelsius: nil,
            sampledAt: t0
        )
        XCTAssertEqual(allMissing.labelKey, "实时读数")
        XCTAssertEqual(allMissing.formattedValue, "—")
        XCTAssertFalse(allMissing.isAvailable)

        // 5. Theoretical peak NEVER occupies the "实时内存带宽" label.
        let theoreticalHeadline = HardwareMetricFallbackResolver.resolveBandwidthHeadline(
            liveBandwidthGBps: nil,
            theoreticalPeakBandwidthGBps: 400.0,
            sampledAt: t0
        )
        XCTAssertEqual(theoreticalHeadline.labelKey, "理论峰值带宽")
        XCTAssertEqual(theoreticalHeadline.source, .theoreticalSpec)
        XCTAssertTrue(theoreticalHeadline.isEstimated)
    }

    func testThermalControlSingleArbitratorFailClosedAndUnconditionalHandBack() {
        let customCurve = ThermalCustomCurveConfig(pointsCelsiusToPercent: [60: 45, 80: 85])

        let fanlessState = ThermalControlStateSnapshot(
            isFanless: true,
            fanCount: 0,
            helperInstalledAndReady: true,
            isProLicensed: true,
            customCurve: customCurve
        )
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .applyPreset, from: .proWorkbench, state: fanlessState),
            .denied(.fanlessHardwareReadOnly)
        )
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .handBackToSystem, from: .settingsShortcut, state: fanlessState),
            .allowed
        )

        let missingHelperState = ThermalControlStateSnapshot(
            isFanless: false,
            fanCount: 2,
            helperInstalledAndReady: false,
            isProLicensed: true
        )
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .enableAutopilotEscort, from: .proWorkbench, state: missingHelperState),
            .denied(.helperNotInstalledOrNotReady)
        )

        let unlicensedState = ThermalControlStateSnapshot(
            isFanless: false,
            fanCount: 2,
            helperInstalledAndReady: true,
            isProLicensed: false
        )
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .applyPreset, from: .systemStatusQuickStrip, state: unlicensedState),
            .denied(.proLicenseRequired)
        )
        // Hand-back ALWAYS works even without a license.
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .handBackToSystem, from: .systemStatusQuickStrip, state: unlicensedState),
            .allowed
        )

        let sleepingState = ThermalControlStateSnapshot(
            isFanless: false,
            fanCount: 2,
            helperInstalledAndReady: true,
            isProLicensed: true,
            isSystemSleeping: true
        )
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .applyPreset, from: .proWorkbench, state: sleepingState),
            .denied(.systemSleepingFailClosed)
        )

        let readyState = ThermalControlStateSnapshot(
            isFanless: false,
            fanCount: 2,
            helperInstalledAndReady: true,
            isProLicensed: true,
            turboThermalLinkEnabled: true,
            customCurve: customCurve
        )
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .editCustomFanCurve, from: .systemStatusQuickStrip, state: readyState),
            .denied(.curveEditingRestrictedToProWorkbench)
        )
        XCTAssertEqual(
            ThermalControlArbitrator.evaluate(operation: .editCustomFanCurve, from: .proWorkbench, state: readyState),
            .allowed
        )

        // Disabling Turbo linkage preserves the user's custom fan curve untouched.
        let afterDisableLink = ThermalControlArbitrator.disableTurboLink(in: readyState)
        XCTAssertFalse(afterDisableLink.turboThermalLinkEnabled)
        XCTAssertEqual(afterDisableLink.customCurve, customCurve)
    }

    func testSurfaceVisibilityCapsuleThreeStatesSharedCycleAndSilentBudget() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var coordinator = TelemetrySurfaceVisibilityCoordinator()
        let shared = SharedHardwareTelemetrySnapshot(
            cycleNumber: 77,
            sampledAt: t0,
            memoryBandwidthGBps: 215.5,
            peakClusterFrequencyGHz: 3.5,
            temperatureCelsius: 62.0,
            systemLoadWatts: 28.4
        )
        coordinator.publishSharedSnapshot(shared)

        // State 1: Open capsule, then leave Pro Workbench -> capsule keeps independent subscription & identical cycle data.
        coordinator.setVisibility(.visibleUnoccluded, for: .mainWindowProWorkbench)
        coordinator.setVisibility(.visibleUnoccluded, for: .proFloatingCapsule)
        XCTAssertEqual(
            coordinator.sharedSnapshot(for: .mainWindowProWorkbench),
            coordinator.sharedSnapshot(for: .proFloatingCapsule)
        )
        XCTAssertTrue(shared.isStale(at: t0.addingTimeInterval(20)))

        coordinator.setVisibility(.hidden, for: .mainWindowProWorkbench)
        XCTAssertTrue(coordinator.requiresHighFrequencyBandwidthSampling)
        XCTAssertFalse(coordinator.shouldStopExtraSampling)
        XCTAssertTrue(coordinator.allowsContinuousAnimation(for: .proFloatingCapsule, reduceMotion: false))
        XCTAssertFalse(coordinator.allowsContinuousAnimation(for: .proFloatingCapsule, reduceMotion: true))

        // State 2: Capsule becomes occluded -> pauses continuous animation and extra high-frequency sampling.
        coordinator.setVisibility(.occluded, for: .proFloatingCapsule)
        XCTAssertFalse(coordinator.allowsContinuousAnimation(for: .proFloatingCapsule, reduceMotion: false))
        XCTAssertFalse(coordinator.requiresHighFrequencyBandwidthSampling)
        XCTAssertTrue(coordinator.shouldStopExtraSampling)

        // State 3: Capsule closes -> releases window handle and stops all extra sampling.
        coordinator.setVisibility(.closedReleased, for: .proFloatingCapsule)
        XCTAssertTrue(coordinator.shouldReleaseCapsuleWindow)
        XCTAssertNil(coordinator.sharedSnapshot(for: .proFloatingCapsule))
        XCTAssertTrue(coordinator.shouldStopExtraSampling)
        XCTAssertEqual(coordinator.effectiveMenuBarIdleFPS(reduceMotion: false), 0)

        // Silent menu bar budget check: 0 FPS and < 50 MiB physical footprint.
        XCTAssertTrue(SilentResourceBudgetSpec.standard.satisfiesBudget(observedIdleFPS: 0, peakPhysicalFootprintMiB: 38.5))
        XCTAssertFalse(SilentResourceBudgetSpec.standard.satisfiesBudget(observedIdleFPS: 1, peakPhysicalFootprintMiB: 38.5))
        XCTAssertFalse(SilentResourceBudgetSpec.standard.satisfiesBudget(observedIdleFPS: 0, peakPhysicalFootprintMiB: 52.0))
    }
}

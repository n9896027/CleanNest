import Foundation
import XCTest
@testable import CleanNest

final class IdleTelemetryTests: XCTestCase {
    func testDesktopOcclusionStopsWhenHiddenOrAsleepAndResumesOnlyOnVisibleEvents() {
        for recheck in [false, true] {
            XCTAssertEqual(DesktopWidgetOcclusionProbe.refresh(
                hasVisiblePanel: false, sleeping: false, autoDim: true, isRecheck: recheck
            ), .suspended)
            XCTAssertEqual(DesktopWidgetOcclusionProbe.refresh(
                hasVisiblePanel: true, sleeping: true, autoDim: true, isRecheck: recheck
            ), .suspended)
            XCTAssertEqual(DesktopWidgetOcclusionProbe.refresh(
                hasVisiblePanel: true, sleeping: false, autoDim: false, isRecheck: recheck
            ), .showUndimmed)
            XCTAssertEqual(DesktopWidgetOcclusionProbe.refresh(
                hasVisiblePanel: true, sleeping: false, autoDim: true, isRecheck: recheck
            ), recheck ? .sampleOnce : .sampleAndRecheck)
        }
    }

    @MainActor
    func testDesktopRecheckFiresOnlyOnceAndDoesNotKeepAnIdleTimer() {
        var probes = 0
        let before = Date()
        let timer = DesktopWidgetOcclusionProbe.makeRecheckTimer { probes += 1 }
        defer { timer.invalidate() }
        XCTAssertGreaterThanOrEqual(timer.fireDate, before.addingTimeInterval(1.5))
        XCTAssertLessThanOrEqual(timer.fireDate, Date().addingTimeInterval(1.5))
        timer.fire()
        XCTAssertFalse(timer.isValid)
        timer.fire()
        XCTAssertEqual(probes, 1)
    }

    @MainActor
    func testThermalRimRequiresActiveSceneLiveMonitorAndMotionPermission() async {
        for activity in [
            ThermalRimActivity(sceneActive: false, monitorActive: true, hostAllowsMotion: true),
            ThermalRimActivity(sceneActive: true, monitorActive: false, hostAllowsMotion: true),
            ThermalRimActivity(sceneActive: true, monitorActive: true, hostAllowsMotion: false)
        ] {
            var changes: [Bool] = []
            await activity.run { changes.append($0) }
            XCTAssertFalse(activity.eligible)
            XCTAssertEqual(changes, [false])
        }
    }

    @MainActor
    func testThermalRimStopsAfterActiveIntervalEvenWithNonzeroLoad() async {
        let activity = ThermalRimActivity(sceneActive: true, monitorActive: true, hostAllowsMotion: true)
        var changes: [Bool] = []
        await activity.run { changes.append($0) }
        XCTAssertEqual(changes, [true, false])
    }
}

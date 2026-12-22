import AppKit
import Combine
import XCTest
@testable import CleanNest
@testable import CleanNestCore

final class QuietDesktopSamplingTests: XCTestCase {
    @MainActor
    private func desktop() -> AppStore {
        let store = AppStore(demoModeOverride: true)
        store.isMainWindowVisible = false
        store.desktopWidgetsEnabled = true
        store.proFloatingHUDEnabled = false
        store.thermalAutopilotEnabled = false
        store.thermalEscortActive = false
        store.thermalManualPercent = nil
        store.thermalLeaseDeadline = nil
        store.proLicenseOverview = .unlicensed
        store.proAutopilotEnabled = false
        store.proAutopilotOrphanExitConfirmed = false
        store.phase = .idle
        XCTAssertTrue(store.quietMenuBar)
        return store
    }

    private func reading(at time: Date = Date(), battery: Double? = nil,
                         status: String? = nil) -> NativeMonitorSample {
        NativeMonitorSample(sampledAt: time, cpuUsage: 5, memoryUsedPercent: 30, memoryUsedBytes: nil,
            memoryTotalBytes: nil, memoryPressureLevel: .normal, diskUsedPercent: nil, diskFreeBytes: nil,
            networkDownloadBytesPerSecond: nil, networkUploadBytesPerSecond: nil, networkInterfaceName: nil,
            gpuUsage: nil, gpuRendererUsage: nil, gpuTilerUsage: nil, temperatureCelsius: 42,
            temperatureSource: nil, fanRPM: 950, fanCount: 1, batteryLevel: battery, batteryStatus: status,
            thermalState: .nominal)
    }

    @MainActor
    func testOverlappingPollsShareOneReadOnlyWithinSameSessionWakeAndConfiguration() async {
        var poll = AppStore.QuietNativePoll()
        let start = ContinuousClock.now
        let session = UUID()
        let sample = reading()
        let a = poll.read(session: session, wake: 0, configuration: .defaults, now: start) { sample }
        let b = poll.read(session: session, wake: 0, configuration: .defaults,
                          now: start.advanced(by: .milliseconds(999))) { sample }
        XCTAssertEqual(a, b)
        let end = start.advanced(by: .seconds(1))
        let c = poll.read(session: session, wake: 0, configuration: .defaults, now: end) { sample }
        XCTAssertNotEqual(b, c)
        let wake = poll.read(session: session, wake: 1, configuration: .defaults, now: end) { sample }
        XCTAssertNotEqual(c, wake)
        var config = MenuBarMonitorConfiguration.defaults
        config.networkMode = .automatic
        let changed = poll.read(session: session, wake: 1, configuration: config, now: end) { sample }
        XCTAssertNotEqual(wake, changed)
        let restarted = poll.read(session: UUID(), wake: 1, configuration: config, now: end) { sample }
        XCTAssertNotEqual(changed, restarted)
        for task in [a, b, c, wake, changed, restarted] {
            let value = await task.value
            XCTAssertEqual(value, sample)
        }
    }

    @MainActor
    func testMinuteReadAdvancesQuietDeadlineWithoutDelayingHeatInteractionOrWork() {
        let store = desktop()
        store.applyNativeMonitorSample(reading())
        let deadline = store.nextQuietNativeSample
        let early = deadline.advanced(by: .seconds(-12))
        XCTAssertFalse(store.nativeSampleDue(thermal: .nominal, now: early))
        XCTAssertTrue(store.nativeSampleDue(thermal: .nominal, now: deadline))
        XCTAssertTrue(store.nativeSampleDue(thermal: .serious, now: early))
        XCTAssertTrue(store.nativeSampleDue(thermal: .critical, now: early))
        store.isMenuBarPopoverVisible = true
        XCTAssertTrue(store.nativeSampleDue(thermal: .nominal, now: early))
        store.isMenuBarPopoverVisible = false
        store.phase = .scanning("test")
        XCTAssertTrue(store.nativeSampleDue(thermal: .nominal, now: early))
        store.phase = .idle
        store.thermalEscortActive = true
        XCTAssertTrue(store.nativeSampleDue(thermal: .nominal, now: early))
    }

    @MainActor
    func testQuietSamplesDoNotBroadcastUnchangedThermalSettingsOrDuplicateHistory() {
        let store = desktop()
        let time = Date()
        store.applyNativeMonitorSample(reading(at: time))
        let count = store.nativeMonitorHistory.count
        var redraws = 0
        var samples = 0
        let ui = store.objectWillChange.sink { redraws += 1 }
        let stream = store.nativeMonitorSamplePublisher.dropFirst().sink { _ in samples += 1 }
        let next = reading(at: time.addingTimeInterval(15))
        store.applyNativeMonitorSample(next)
        store.applyNativeMonitorSample(next)
        withExtendedLifetime((ui, stream)) {
            XCTAssertEqual(store.nativeMonitorHistory.count, count + 1)
            XCTAssertEqual(samples, 1)
            XCTAssertEqual(redraws, 0)
        }
    }

    func testQuietBatteryRequiresCompleteIOPSDataBeforeSkippingFallback() {
        XCTAssertFalse(reading().hasCompleteBatteryReading)
        XCTAssertFalse(reading(status: "使用电池").hasCompleteBatteryReading)
        XCTAssertTrue(reading(battery: 74, status: "使用电池").hasCompleteBatteryReading)
        XCTAssertTrue(reading(status: "这台 Mac 没有内置电池").hasCompleteBatteryReading)
    }

    @MainActor
    func testMinuteRecorderSkipsDisplayOnlyFieldsUntilStatusIsNeeded() {
        let store = desktop()
        XCTAssertFalse(store.needsStatusDetails(silent: true, includeProcesses: false, thermal: .nominal))
        XCTAssertTrue(store.needsStatusDetails(silent: false, includeProcesses: false, thermal: .nominal))
        XCTAssertTrue(store.needsStatusDetails(silent: true, includeProcesses: true, thermal: .nominal))
        XCTAssertTrue(store.needsStatusDetails(silent: true, includeProcesses: false, thermal: .serious))
        store.isMainWindowVisible = true
        XCTAssertTrue(store.needsStatusDetails(silent: true, includeProcesses: false, thermal: .nominal))
    }

    func testStatusStripGeometryCannotCoverDesktopButCardsAndNormalWindowsCanMove() {
        XCTAssertFalse(DesktopWidgetOcclusionProbe.affectsCoverage(level: .statusBar, isCard: false, visible: true))
        XCTAssertFalse(DesktopWidgetOcclusionProbe.affectsCoverage(level: .floating, isCard: false, visible: true))
        XCTAssertFalse(DesktopWidgetOcclusionProbe.affectsCoverage(level: .normal, isCard: false, visible: false))
        XCTAssertTrue(DesktopWidgetOcclusionProbe.affectsCoverage(level: .normal, isCard: false, visible: true))
        XCTAssertTrue(DesktopWidgetOcclusionProbe.affectsCoverage(level: .init(rawValue: -1), isCard: true, visible: true))
    }

    @MainActor
    func testSceneRespondsToVisibilityAppearanceAndCommandsButNotDashboardWrites() {
        let store = desktop()
        store.appearancePreference = .light
        store.appUpdateState = .idle
        let scene = CleanNestSceneState(store: store)
        var changes = 0
        let observer = scene.objectWillChange.sink { changes += 1 }
        withExtendedLifetime(observer) {
            store.diskFreeBytes += 1
            store.menuBarVisibilityDiagnostic = "test"
            store.applyNativeMonitorSample(reading())
            store.isMainWindowVisible = false
            XCTAssertEqual(changes, 0)
            store.isMainWindowVisible = true
            store.appearancePreference = .dark
            store.phase = .scanning("first")
            store.phase = .scanning("second")
            store.appUpdateState = .checking(currentVersion: "1")
            XCTAssertEqual(changes, 4)
            store.phase = .idle
            store.appUpdateState = .idle
            store.isMainWindowVisible = false
            XCTAssertEqual(changes, 7)
        }
    }

    @MainActor
    func testCardUpdatesRespectDisplayedMinutePerCardFieldsAndControls() {
        let gib: Int64 = 1 << 30
        func snapshot(seconds: Double = 0, delta: Int64 = 0, ports: Int = 3,
                      headroom: Int64 = 4) -> CleanNestWidgetSnapshot {
            CleanNestWidgetSnapshot(generatedAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds),
                memorySandbox: .init(totalPhysicalBytes: 16 * gib, kernelWiredAndCompressedBytes: 2 * gib,
                    localModelRuntimeBytes: 0, agentAndMCPBytes: 0, containersAndVMsBytes: 0,
                    generalAppsBytes: 4 * gib + delta), safeModelHeadroomBytes: headroom * gib,
                apfsAvailableBytes: 120 * gib + delta, reclaimableCandidateBytes: 0, listeningPortCount: ports)
        }
        let models = DesktopWidgetCardKind.allCases.map {
            DesktopWidgetHUDViewModel(kind: $0, snapshot: snapshot(), diskTotalBytes: 512 * gib,
                                      isLocked: false, appearancePreference: .system)
        }
        var changes: [DesktopWidgetCardKind] = []
        let observers = models.map { model in model.objectWillChange.sink { changes.append(model.kind) } }
        func apply(_ value: CleanNestWidgetSnapshot, locked: Bool = false) {
            changes.removeAll()
            for model in models {
                model.update(snapshot: value, diskTotalBytes: 512 * gib, isLocked: locked, appearancePreference: .system)
            }
        }
        withExtendedLifetime(observers) {
            apply(snapshot(seconds: 5, delta: 1))
            XCTAssertTrue(changes.isEmpty)
            apply(snapshot(ports: 4))
            XCTAssertEqual(changes, [.runtimeGuard])
            apply(snapshot(ports: 4, headroom: 6))
            XCTAssertEqual(changes, [.memoryAndModels])
            apply(snapshot(delta: gib, ports: 4, headroom: 6))
            XCTAssertEqual(changes, [.memoryAndModels, .spaceAndWorkspace])
            apply(snapshot(seconds: 60, delta: gib, ports: 4, headroom: 6))
            XCTAssertEqual(changes, DesktopWidgetCardKind.allCases)
            apply(snapshot(seconds: 60, delta: gib, ports: 4, headroom: 6), locked: true)
            XCTAssertEqual(changes, DesktopWidgetCardKind.allCases)
        }
    }
}

import AppKit
import CleanNestCore
import Combine
import XCTest
@testable import CleanNest

final class VisibilityAndLedgerRegressionTests: XCTestCase {
    private var ready: MotionEnvironment {
        var e = MotionEnvironment()
        e.visible = true
        e.mounted = true
        e.unoccluded = true
        e.inViewport = true
        e.active = true
        return e
    }

    func testVisibilityAndSamplingGates() {
        XCTAssertEqual(ready.visibility, .visibleUnoccluded)
        XCTAssertTrue(ready.allowsSampling)

        for flag in [\MotionEnvironment.closed, \.terminating, \.enabled, \.authorized] {
            var e = ready
            e[keyPath: flag] = flag == \.closed || flag == \.terminating
            XCTAssertEqual(e.visibility, .closedReleased)
            XCTAssertFalse(e.allowsSampling)
        }

        for flag in [\MotionEnvironment.visible, \.mounted, \.inViewport, \.currentRoute] {
            var e = ready
            e[keyPath: flag] = false
            XCTAssertEqual(e.visibility, .hidden)
            XCTAssertFalse(e.allowsSampling)
        }

        var occluded = ready
        occluded.unoccluded = false
        XCTAssertEqual(occluded.visibility, .occluded)
        XCTAssertFalse(occluded.allowsSampling)

        for flag in [\MotionEnvironment.systemAsleep, \.screenAsleep, \.lowPower, \.severeHeat] {
            var e = ready
            e[keyPath: flag] = true
            XCTAssertEqual(e.visibility, .visibleUnoccluded)
            XCTAssertFalse(e.allowsSampling)
        }

        var inactive = ready
        inactive.active = false
        XCTAssertFalse(inactive.allowsSampling)
    }

    @MainActor
    func testLastConsumerOwnsSubscriptionIndependently() {
        let store = AppStore(settings: InMemoryTestDefaults(), demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }
        store.updateTelemetrySurfaceVisibility(.visibleUnoccluded, for: .mainWindowProWorkbench)
        store.updateTelemetrySurfaceVisibility(.visibleUnoccluded, for: .proFloatingCapsule)
        XCTAssertEqual(store.bandwidthConsumers.count, 2)
        store.updateTelemetrySurfaceVisibility(.closedReleased, for: .mainWindowProWorkbench)
        XCTAssertEqual(store.bandwidthConsumers, [.proFloatingCapsule])
        store.updateTelemetrySurfaceVisibility(.visibleUnoccluded, for: .proFloatingCapsule, sampling: false)
        XCTAssertTrue(store.bandwidthConsumers.isEmpty)
        XCTAssertEqual(store.telemetryVisibilityCoordinator.visibility(for: .proFloatingCapsule), .visibleUnoccluded)
    }

    @MainActor
    func testTenThousandEqualVisibilityAndHUDSamplesDoNotBroadcast() async {
        let store = AppStore(settings: InMemoryTestDefaults(), demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }
        let sample = NativeMonitorSample(sampledAt: Date(), cpuUsage: nil, memoryUsedPercent: nil,
            memoryUsedBytes: nil, memoryTotalBytes: nil, memoryPressureLevel: .normal, diskUsedPercent: nil,
            diskFreeBytes: nil, networkDownloadBytesPerSecond: nil, networkUploadBytesPerSecond: nil,
            networkInterfaceName: nil, gpuUsage: nil, gpuRendererUsage: nil, gpuTilerUsage: nil,
            temperatureCelsius: 47, temperatureSource: nil, fanRPM: 0, fanCount: 1, thermalState: .nominal)
        store.nativeMonitorSample = sample
        let model = CapsuleReadoutModel(store)
        var count = 0
        let token = model.objectWillChange.sink { count += 1 }
        let storeToken = store.objectWillChange.sink { count += 1 }
        defer { token.cancel(); storeToken.cancel() }
        for _ in 0..<10_000 {
            store.updateTelemetrySurfaceVisibility(.visibleUnoccluded, for: .proFloatingCapsule)
            store.nativeMonitorSamplePublisher.send(sample)
        }
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        XCTAssertEqual(count, 0)
    }

    @MainActor
    func testDemoCapsuleStartsWithSettledModelCount() async {
        let store = AppStore(settings: InMemoryTestDefaults(), demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }
        let expected = ActiveLocalModelMatcher.descriptors(from: store.localModelRuntimeSnapshot)
        XCTAssertFalse(expected.isEmpty)
        let model = CapsuleReadoutModel(store)
        XCTAssertEqual(model.value.count, expected.count)

        var changes = 0
        let token = store.$cachedActiveLocalModelDescriptors.dropFirst().sink { _ in changes += 1 }
        defer { token.cancel() }
        await store.activeLocalModelDescriptorsRefreshTask?.value
        XCTAssertEqual(store.activeLocalModelDescriptors, expected)
        XCTAssertEqual(changes, 0)
    }

    func testTwoDistinctNormalSamplesClearCriticalHeat() {
        var state = CapsuleThermalState()
        let t = Date()
        state.observe(.critical, at: t)
        state.observe(.fair, at: t.addingTimeInterval(1))
        state.observe(.nominal, at: t.addingTimeInterval(1))
        XCTAssertEqual(state.mode(escort: true), .critical)
        state.observe(.nominal, at: t.addingTimeInterval(2))
        XCTAssertEqual(state.mode(escort: true), .escort)
        XCTAssertEqual(state.mode(escort: false), .idle)
    }

    func testMissingAndSleepRestartRecoveryWithoutClearingAlarm() {
        var state = CapsuleThermalState()
        let t = Date()
        state.observe(.serious, at: t)
        state.observe(.nominal, at: t.addingTimeInterval(1))
        state.observe(.unknown, at: t.addingTimeInterval(2))
        XCTAssertEqual(state.normalCount, 0)
        state.observe(.nominal, at: t.addingTimeInterval(3))
        state.invalidate()
        state.observe(.fair, at: t.addingTimeInterval(4))
        XCTAssertEqual(state.mode(escort: false), .serious)
        state.observe(nil, at: nil)
        XCTAssertEqual(state.normalCount, 0)
        XCTAssertEqual(state.alarmTime, t)
    }

    func testUnknownDoesNotShowEscort() {
        var state = CapsuleThermalState()
        XCTAssertEqual(state.mode(escort: true), .unknown)
        state.observe(.nominal, at: Date())
        state.invalidate()
        XCTAssertEqual(state.mode(escort: true), .unknown)
    }

    private func point(_ t: Double, _ v: Double?) -> SustainedLoadSamplePoint {
        .init(timestamp: Date(timeIntervalSince1970: t), frequencyGHz: nil, temperatureCelsius: nil, watts: v)
    }

    func testFanIdentityAndZeroFrozen() {
        var speeds = [0.0, 1000]
        let point = SustainedLoadSamplePoint(timestamp: Date(), frequencyGHz: nil, temperatureCelsius: nil,
            watts: nil, fanRPM: 0, fanSpeedsRPM: speeds)
        speeds[0] = 888
        XCTAssertEqual(point.fanSpeedsRPM, [0, 1000])
        XCTAssertEqual(point.observedRPM, 0)
        XCTAssertNil(self.point(0, 1).observedRPM)
    }

    func testOverlappingOrDuplicateSamplesAreIncomparable() {
        let base = SustainedLoadWindow(label: "A", workloadKey: "W", samples: [point(0, 1), point(10, 2)])
        for points in [[point(1, 2), point(11, 3)], [point(10, 1), point(20, 3)], [point(20, 1), point(20, 2), point(30, 2)]] {
            let candidate = SustainedLoadWindow(label: "B", workloadKey: "W", samples: points)
            guard case .incomparable(let reason, _) = SustainedLoadComparator.compare(baseline: base, candidate: candidate)
                else { return XCTFail("Overlapping samples accepted") }
            XCTAssertEqual(reason, .overlappingSamples)
        }
    }

    func testVolumeReceiptIdentityKeepsMissingAndNegativeDeltas() {
        let id = UUID()
        let a = VolumeReceipt(volume: "1", group: "g", operation: id, copies: 1, delta: -7)
        XCTAssertEqual(a, VolumeReceipt(volume: "1", group: "g", operation: id, copies: 1, delta: -7))
        XCTAssertNotEqual(a, VolumeReceipt(volume: "2", group: "g", operation: id, copies: 1, delta: -7))
        let b = VolumeReceipt(volume: "1", group: "g", operation: UUID(), copies: 1, delta: nil)
        XCTAssertNotEqual(a, b)
        XCTAssertNil(b.delta)
    }

    @MainActor
    func testLedgerIOAndPresenceNeverExecuteOnMainThread() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let worker = CleanupLedgerWorker(location: {
            XCTAssertFalse(Thread.isMainThread)
            return root.appendingPathComponent("ledger.json")
        }, probe: { item in
            XCTAssertFalse(Thread.isMainThread)
            return item.liveTrashPresence()
        })
        let candidate = CleanupCandidate(name: "a", url: root.appendingPathComponent("a"), kind: .appCache,
            allocatedBytes: 0, modifiedAt: nil, isRecommended: false, detail: "")
        let (record, first) = await worker.begin([candidate])
        XCTAssertTrue(first.saved)
        let valid = try XCTUnwrap(record)
        let (completed, second) = await worker.complete(valid, outcomes: [])
        XCTAssertTrue(second.saved)
        XCTAssertGreaterThan(second.generation, first.generation)
        XCTAssertEqual(second.presence[valid.id]?.attention, 1)
        let store = AppStore(settings: InMemoryTestDefaults(), demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }
        store.publishLedger(second)
        store.publishLedger(first)
        XCTAssertEqual(store.cleanupExecutionLedger.records.first, completed)
    }

    func testLedgerWriteFailurePreventsExecution() async {
        let worker = CleanupLedgerWorker(location: { URL(fileURLWithPath: "/dev/null/invalid") })
        let (record, revision) = await worker.begin([])
        XCTAssertNil(record)
        XCTAssertFalse(revision.saved)
        XCTAssertNotNil(revision.diagnostic)
        XCTAssertTrue(revision.snapshot.records.isEmpty)
    }

    func testMissingFreeCapacityNeverMeansZero() {
        let record = CleanupExecutionRecord(candidates: [], freeBytesBefore: nil)
        let completed = record.applying(outcomes: [], trashDirectory: URL(fileURLWithPath: "/tmp"), freeBytesAfter: 100)
        XCTAssertNil(completed.immediateAPFSFreeBytesDelta)
        XCTAssertNil(completed.confirmingFinalObservation(currentFreeBytes: 200).finalAPFSFreeBytesDelta)
    }

    @MainActor
    func testWrongAndCancelledStageUpdatesRejected() {
        let store = AppStore(settings: InMemoryTestDefaults(), demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }
        store.cleanupScanRequest = "b"
        store.cleanupStage = .init(request: "b", finished: 0, total: 3, examined: 0)
        store.acceptCleanupStage(.init(requestID: "a", operation: .cleanup, stage: .cleanupPersonalFiles))
        XCTAssertEqual(store.cleanupStage?.finished, 0)
        store.acceptCleanupStage(.init(requestID: "b", operation: .cleanup, stage: .cleanupPersonalFiles, scannedCount: 4))
        XCTAssertEqual(store.cleanupStage?.examined, 4)
        store.cancelCleanupScan()
        store.acceptCleanupStage(.init(requestID: "b", operation: .cleanup, stage: .cleanupWorkspaceArtifacts))
        XCTAssertNil(store.cleanupStage)
        XCTAssertNil(CleanupStage(request: "", finished: 1, total: 0, examined: 2).fraction)
    }
}

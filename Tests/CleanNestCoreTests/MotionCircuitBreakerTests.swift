import XCTest
import Combine
@testable import CleanNest
@testable import CleanNestCore

final class MotionCircuitBreakerTests: XCTestCase {
    private var ready: MotionEnvironment {
        var e = MotionEnvironment()
        e.mounted = true
        e.visible = true
        e.inViewport = true
        e.active = true
        e.unoccluded = true
        return e
    }

    private func decide(_ e: MotionEnvironment) -> MotionCircuitBreaker.Decision {
        MotionCircuitBreaker.decide(e, changed: true, expired: false, tripped: false)
    }

    func testReleasePrecedesSleepAndInactivity() {
        for flag in [\MotionEnvironment.closed, \.terminating, \.enabled, \.authorized] {
            var e = ready
            e.systemAsleep = true
            e.active = false
            e[keyPath: flag].toggle()
            XCTAssertEqual(decide(e), .released)
            XCTAssertFalse(e.allowsSampling)
        }
    }

    func testSleepSignalsClearIndependently() {
        var e = ready
        e.screenAsleep = true
        e.systemAsleep = true
        e.lowPower = true
        XCTAssertEqual(decide(e), .stopped)
        e.systemAsleep = false
        XCTAssertEqual(decide(e), .stopped)
        XCTAssertEqual(e.visibility, .visibleUnoccluded)
        e.screenAsleep = false
        XCTAssertEqual(decide(e), .static)
    }

    func testEachVisibilityVetoOverridesBackground() {
        for key in [\MotionEnvironment.visible, \.unoccluded, \.mounted, \.minimized, \.inViewport, \.currentRoute] {
            var e = ready
            e.active = false
            e[keyPath: key].toggle()
            XCTAssertEqual(decide(e), .stopped)
            XCTAssertFalse(e.allowsSampling)
        }
    }

    func testAllStaticGuardsPreserveRawVisibility() {
        for key in [\MotionEnvironment.active, \.lowPower, \.severeHeat, \.swiftReduceMotion, \.reduceMotion] {
            var e = ready
            e[keyPath: key].toggle()
            XCTAssertEqual(decide(e), .static)
            XCTAssertEqual(e.visibility, .visibleUnoccluded)
            XCTAssertEqual(e.allowsSampling, e.reduceMotion || e.swiftReduceMotion)
        }
    }

    func testNoChangeNoCallback() {
        var breaker = MotionCircuitBreaker()
        for _ in 0..<10_000 {
            XCTAssertEqual(breaker.request(.scan, ready, changed: false), .static)
        }
        XCTAssertEqual(breaker.generation, 0)
        XCTAssertNil(breaker.deadline)
    }

    func testHardDeadlineCannotSlideAndOldGenerationCannotRender() {
        var now = 100.0
        var breaker = MotionCircuitBreaker(now: { now })
        XCTAssertEqual(breaker.request(.budget, ready, changed: true), .burst)
        let generation = breaker.generation
        let end = breaker.deadline
        now += 0.11
        XCTAssertEqual(breaker.progress(for: generation), 0.5, accuracy: 0.001)
        breaker.request(.budget, ready, changed: true)
        XCTAssertEqual(breaker.deadline, end)
        XCTAssertEqual(breaker.progress(for: generation), 1)
        now = 100.22
        XCTAssertEqual(breaker.request(.budget, ready, changed: true), .static)
        XCTAssertNil(breaker.deadline)
    }

    func testNewCanvasCannotRenewAnExistingWindowDeadline() {
        var now = 0.0
        var breaker = MotionCircuitBreaker(now: { now })
        breaker.request(.hud, ready, changed: true)
        let original = breaker.deadline
        now = 0.10
        breaker.cancel()
        XCTAssertEqual(breaker.request(.load, ready, changed: true, limit: original), .burst)
        XCTAssertEqual(breaker.deadline, original)
        now = 0.12
        breaker.cancel()
        XCTAssertEqual(breaker.request(.volume, ready, changed: true, limit: original), .static)
        XCTAssertNil(breaker.deadline)
    }

    func testOverrunLocksSessionAtExactBoundary() {
        var breaker = MotionCircuitBreaker()
        breaker.request(.load, ready, changed: true)
        breaker.record(milliseconds: 2.4999)
        XCTAssertFalse(breaker.tripped)
        for cost in [2.5, 2.51, .infinity, .nan] {
            breaker.record(milliseconds: cost)
            XCTAssertNil(breaker.deadline)
            XCTAssertTrue(breaker.tripped)
            XCTAssertEqual(breaker.request(.hud, ready, changed: true), .static)
            breaker.reenter()
            XCTAssertEqual(breaker.request(.hud, ready, changed: true), .burst)
        }
    }

    func testOneHundredOpenCloseCyclesInvalidatePendingFrames() {
        var breaker = MotionCircuitBreaker()
        for _ in 0..<100 {
            var env = ready
            breaker.request(.scan, env, changed: true)
            let old = breaker.generation
            env.closed = true
            XCTAssertEqual(breaker.request(.scan, env, changed: true), .released)
            XCTAssertNil(breaker.deadline)
            XCTAssertEqual(breaker.progress(for: old), 1)
            breaker.reenter()
        }
    }

    func testTwentyThreeExactContracts() {
        let durations = ["overview.scan":140,"activity.receipt":120,"cleanup.scan":120,"cleanup.confirm":120,
                         "cleanup.execute":160,"cleanup.restore":140,"hud.state":120,"pro.budget":220,
                         "pro.contention":160,"pro.load":220,"pro.volume":200]
        let locked = ["analyze","applications","containersAndSimulators","runtimeProcesses","models",
                      "agentWorkspace","status","devDoctor","settings","menuBarPopover","desktopCardHUD","global"]
        XCTAssertEqual(Set(MotionUnit.allCases.map(\.rawValue)), Set(Array(durations.keys) + locked.map { $0 + ".static" }))
        for unit in MotionUnit.allCases {
            let ms = durations[unit.rawValue] ?? 0
            XCTAssertEqual(unit.milliseconds, ms)
            XCTAssertEqual(unit.maxFPS, ms == 0 ? 0 : (ms > 200 ? 120 : 60))
            var breaker = MotionCircuitBreaker()
            XCTAssertEqual(breaker.request(unit, ready, changed: true), ms == 0 ? .static : .burst)
        }
    }

    @MainActor
    func testLastConsumerOwnsSubscriptionIndependently() {
        let store = AppStore(demoModeOverride: true)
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
        let store = AppStore(demoModeOverride: true)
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
        let store = AppStore(demoModeOverride: true)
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

    func testEscortTransitionsNeverAnimateAnAlarmOrAnUnknownValue() {
        typealias Mode = CapsuleThermalState.Mode
        XCTAssertTrue(Mode.isEscortTransition(.idle, .escort))
        XCTAssertTrue(Mode.isEscortTransition(.escort, .idle))
        for other in [Mode.unknown, .serious, .critical, .escort] {
            XCTAssertFalse(Mode.isEscortTransition(other, .escort))
            XCTAssertFalse(Mode.isEscortTransition(.escort, other))
        }
    }

    func testUnknownDoesNotShowEscort() {
        var state = CapsuleThermalState()
        XCTAssertEqual(state.mode(escort: true), .unknown)
        state.observe(.nominal, at: Date())
        state.invalidate()
        XCTAssertEqual(state.mode(escort: true), .unknown)
    }

    func testDampedProgressBoundedAndNormalized() {
        let values = (-1...1001).map { MotionCircuitBreaker.damped(Double($0)/1000) }
        XCTAssertEqual(values.first, 0)
        XCTAssertEqual(values.last, 1)
        XCTAssertEqual(values, values.sorted())
    }

    func testBudgetUsesSharedScaleAndMemoizedInput() {
        let input = ModelLoadBudgetInput(modelLabel: "A", baseWeightBytes: 10_000_000_000, contextLengthTokens: 8192,
            concurrentInstances: 2, availableHeadroomBytes: 15_000_000_000, selectedAppsReclaimableBytes: 2_000_000_000)
        let cache = BudgetCache()
        let report = cache.report(input)
        XCTAssertEqual(report, cache.report(input))
        let rows = BudgetLevel.rows(report)
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[0].water/rows[3].water, 15.0/17.0, accuracy: 0.0001)
        XCTAssertTrue(rows.allSatisfy { $0.lower <= $0.upper && $0.upper <= 1 })
    }

    func testNoUnknownOrSubpixelWater() {
        let report = ModelLoadBudgetPlanner.evaluate(.init(modelLabel: "?", baseWeightBytes: nil, contextLengthTokens: 4096,
            concurrentInstances: 1, availableHeadroomBytes: 10))
        XCTAssertTrue(BudgetLevel.rows(report).isEmpty)
        let row = BudgetLevel(water: 0.5, lower: 0.3, upper: 0.4, risk: .likelyFits)
        var next = row
        next.water += 0.004
        XCTAssertFalse(BudgetLevel.changes([row], [next], CGSize(width: 100, height: 10), 2))
        next.water += 0.002
        XCTAssertTrue(BudgetLevel.changes([row], [next], CGSize(width: 100, height: 10), 2))
    }

    func testHistoryUsesRealTimestampAndStopsAtTwenty() {
        var history = ContentionHistory()
        for index in 1...25 {
            let t = Date(timeIntervalSince1970: Double(index))
            let report = MultiAssistantConcurrencyAuditor.audit(topology: .init(capturedAt: t, nodes: [], hostGroups: [], totalScannedProcessCount: 0, launchAgentQuerySucceeded: true,
                diagnostic: ""), portRadar: .empty, sharedModelServices: [], generation: UInt64(index))
            history.append(report)
            history.append(report)
            XCTAssertEqual(report.sampledAt, t)
        }
        XCTAssertEqual(history.points.count, 20)
        XCTAssertEqual(history.points.first?.generation, 6)
        history.release()
        XCTAssertTrue(history.points.isEmpty)
    }

    func testServiceEndpointDeduplication() {
        let report = MultiAssistantConcurrencyAuditor.audit(topology: .empty, portRadar: .empty,
            sharedModelServices: [.init(id: "A", serviceName: "S", endpoint: "Host:2", physicalMemoryBytes: 8),
                                  .init(id: "B", serviceName: "S", endpoint: "host:2", physicalMemoryBytes: 8)])
        XCTAssertEqual(report.totalDeduplicatedMemoryBytes, 8)
        XCTAssertEqual(report.connections.count, 1)
    }

    private func point(_ t: Double, _ v: Double?) -> SustainedLoadSamplePoint {
        .init(timestamp: Date(timeIntervalSince1970: t), frequencyGHz: nil, temperatureCelsius: nil, watts: v)
    }

    func testFanIdentityAndZeroFrozen() {
        var speeds = [0.0, 1000]
        let point = SustainedLoadSamplePoint(timestamp: Date(), frequencyGHz: nil, temperatureCelsius: nil,
            watts: nil, fanRPM: 0, fanSpeedsRPM: speeds)
        speeds[0] = 888
        XCTAssertEqual(point.fanSpeedsRPM, [0,1000])
        XCTAssertEqual(point.observedRPM, 0)
        XCTAssertNil(self.point(0, 1).observedRPM)
    }

    func testOverlappingOrDuplicateSamplesAreIncomparable() {
        let base = SustainedLoadWindow(label: "A", workloadKey: "W", samples: [point(0, 1),point(10, 2)])
        for points in [[point(1, 2),point(11, 3)], [point(10, 1),point(20, 3)], [point(20, 1),point(20, 2),point(30, 2)]] {
            let candidate = SustainedLoadWindow(label: "B", workloadKey: "W", samples: points)
            guard case .incomparable(let reason, _) = SustainedLoadComparator.compare(baseline: base, candidate: candidate)
                else { return XCTFail("Overlapping samples accepted") }
            XCTAssertEqual(reason, .overlappingSamples)
        }
    }

    func testMissingDataAndLongGapsBreakCurve() {
        let segments = LoadSegment.segments([point(0, 1),point(1, 2),point(2, nil),point(3, 4),point(35, 9)], metric: \.watts)
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(segments[0].end.x, 1)
    }

    func testSplineCannotOvershootIrregularExtrema() {
        let segments = LoadSegment.segments([point(0, 1),point(2, 5),point(2.1, 8),point(6, 0)], metric: \.watts)
        XCTAssertEqual(segments.count, 3)
        for segment in segments {
            let range = min(segment.start.y,segment.end.y)...max(segment.start.y,segment.end.y)
            XCTAssertTrue(range.contains(segment.control1.y))
            XCTAssertTrue(range.contains(segment.control2.y))
        }
        XCTAssertEqual(segments[1].control2.y, 8)
        XCTAssertEqual(segments[2].control1.y, 8)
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
        let store = AppStore(demoModeOverride: true)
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
        let store = AppStore(demoModeOverride: true)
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

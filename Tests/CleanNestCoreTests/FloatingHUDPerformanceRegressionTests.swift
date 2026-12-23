import Combine
import XCTest
@testable import CleanNest
@testable import CleanNestCore

final class FloatingHUDPerformanceRegressionTests: XCTestCase {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.zone.cleannest.hud-perf.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }

    func testTelemetryVisibilityCoordinatorShortCircuitsIdenticalStates() {
        var coordinator = TelemetrySurfaceVisibilityCoordinator()

        XCTAssertFalse(coordinator.setVisibility(.closedReleased, for: .proFloatingCapsule))
        XCTAssertTrue(coordinator.setVisibility(.visibleUnoccluded, for: .proFloatingCapsule))
        XCTAssertFalse(coordinator.setVisibility(.visibleUnoccluded, for: .proFloatingCapsule))
        XCTAssertTrue(coordinator.setVisibility(.occluded, for: .proFloatingCapsule))
        XCTAssertFalse(coordinator.setVisibility(.occluded, for: .proFloatingCapsule))
        XCTAssertTrue(coordinator.setVisibility(.closedReleased, for: .proFloatingCapsule))
        XCTAssertFalse(coordinator.setVisibility(.closedReleased, for: .proFloatingCapsule))
    }

    @MainActor
    func testRepeatedUpdateTelemetrySurfaceVisibilityEmitsZeroObjectWillChange() {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        var changeCount = 0
        let cancellable = store.objectWillChange.sink { _ in
            changeCount += 1
        }
        defer { cancellable.cancel() }

        store.updateTelemetrySurfaceVisibility(.visibleUnoccluded, for: .proFloatingCapsule)
        let afterFirst = changeCount

        for _ in 0..<50 {
            store.updateTelemetrySurfaceVisibility(.visibleUnoccluded, for: .proFloatingCapsule)
        }
        XCTAssertEqual(changeCount, afterFirst)
        XCTAssertEqual(changeCount, 0)

        store.updateTelemetrySurfaceVisibility(.occluded, for: .proFloatingCapsule)
        store.updateTelemetrySurfaceVisibility(.occluded, for: .proFloatingCapsule)
        store.updateTelemetrySurfaceVisibility(.closedReleased, for: .proFloatingCapsule)
        store.updateTelemetrySurfaceVisibility(.closedReleased, for: .proFloatingCapsule)
        XCTAssertEqual(changeCount, 0)
    }

    @MainActor
    func testThermalHostProbeDeduplicatesUnchangedStates() {
        let probeView = ThermalHostProbe.ProbeView()
        var received: [(Bool, Bool)] = []
        probeView.onChange = { visible, occlusion in
            received.append((visible, occlusion))
        }

        XCTAssertTrue(probeView.publishIfNeeded(visible: false, occlusion: false))
        XCTAssertFalse(probeView.publishIfNeeded(visible: false, occlusion: false))
        XCTAssertFalse(probeView.publishIfNeeded(visible: false, occlusion: false))
        XCTAssertEqual(received.count, 1)

        XCTAssertTrue(probeView.publishIfNeeded(visible: true, occlusion: true))
        XCTAssertFalse(probeView.publishIfNeeded(visible: true, occlusion: true))
        XCTAssertEqual(received.count, 2)

        XCTAssertTrue(probeView.publishIfNeeded(visible: true, occlusion: false))
        XCTAssertFalse(probeView.publishIfNeeded(visible: true, occlusion: false))
        XCTAssertEqual(received.count, 3)

        // Repeated schedulePublishIfStateChanged when detached (state == (false, false) after reset)
        XCTAssertTrue(probeView.publishIfNeeded(visible: false, occlusion: false))
        XCTAssertEqual(received.count, 4)

        let expectation = expectation(description: "No extra callback after unchanged schedulePublishIfStateChanged")
        for _ in 0..<10 {
            probeView.schedulePublishIfStateChanged()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 1.0)
        XCTAssertEqual(received.count, 4)
    }

    @MainActor
    func testActiveLocalModelDescriptorsAsyncPrecomputeAndEqualityDedup() async throws {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        let runtime = LocalModelRuntimeInstance(
            id: "ollama-test",
            platform: .ollama,
            phase: .runningHealthy,
            modelIDs: ["qwen3:8b"],
            defaultModelID: "qwen3:8b",
            modelPaths: [],
            process: nil,
            listeners: [],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [],
            diagnostic: "running"
        )
        let snapshot1 = LocalModelRuntimeSnapshot(
            capturedAt: Date(),
            instances: [runtime],
            diagnostic: "1 active"
        )

        store.localModelRuntimeSnapshot = snapshot1
        let computedResult = await store.refreshActiveLocalModelDescriptorsNow()
        let computed = try XCTUnwrap(computedResult)
        XCTAssertEqual(computed.count, 1)
        XCTAssertEqual(store.activeLocalModelDescriptors, computed)

        var descriptorPublishes = 0
        let cancellable = store.$cachedActiveLocalModelDescriptors
            .dropFirst()
            .sink { _ in
                descriptorPublishes += 1
            }
        defer { cancellable.cancel() }

        // A newer timestamp with identical active model descriptors must not re-publish.
        let snapshot2 = LocalModelRuntimeSnapshot(
            capturedAt: Date().addingTimeInterval(5),
            instances: [runtime],
            diagnostic: "1 active refreshed"
        )
        store.localModelRuntimeSnapshot = snapshot2
        let recomputed = await store.refreshActiveLocalModelDescriptorsNow()
        XCTAssertEqual(recomputed, computed)
        XCTAssertEqual(descriptorPublishes, 0)

        // Changing to empty runtime must publish once.
        store.localModelRuntimeSnapshot = LocalModelRuntimeSnapshot(
            capturedAt: Date().addingTimeInterval(10),
            instances: [],
            diagnostic: "none"
        )
        let clearedResult = await store.refreshActiveLocalModelDescriptorsNow()
        let cleared = try XCTUnwrap(clearedResult)
        XCTAssertTrue(cleared.isEmpty)
        XCTAssertEqual(descriptorPublishes, 1)
    }

    @MainActor
    func testThermalContextsReadOnlyThePublishedCacheWhilePathResolutionIsPending() async throws {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let target = root.appendingPathComponent("model.gguf")
        let alias = root.appendingPathComponent("current.gguf")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([1]).write(to: target)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
        let runtime = LocalModelRuntimeInstance(
            id: "test", platform: .ollama, phase: .runningHealthy, modelIDs: [],
            defaultModelID: nil, modelPaths: [alias.path], process: nil, listeners: [],
            exposure: .localOnly, localNetworkAddresses: [], evidence: [], diagnostic: "running"
        )
        let sample = NativeMonitorSample(
            sampledAt: Date(), cpuUsage: nil, memoryUsedPercent: nil, memoryUsedBytes: nil,
            memoryTotalBytes: nil, memoryPressureLevel: .normal, diskUsedPercent: nil,
            diskFreeBytes: nil, networkDownloadBytesPerSecond: nil, networkUploadBytesPerSecond: nil,
            networkInterfaceName: nil, gpuUsage: nil, gpuRendererUsage: nil, gpuTilerUsage: nil,
            temperatureCelsius: 50, temperatureSource: nil, fanRPM: nil, fanCount: 1
        )
        store.localModelRuntimeSnapshot = LocalModelRuntimeSnapshot(instances: [runtime], diagnostic: "active")
        // Before yielding MainActor the live snapshot and the published cache disagree.
        // A synchronous matcher on either path would return true here, then false below.
        let generation = store.activeLocalModelDescriptorsGeneration
        XCTAssertFalse(store.currentThermalSampleContext(for: sample).activeInference)
        XCTAssertFalse(store.currentThermalSampleContext().activeInference)
        XCTAssertEqual(store.activeLocalModelDescriptorsGeneration, generation)
        let resolved = await store.refreshActiveLocalModelDescriptorsNow()
        XCTAssertEqual(resolved?.first?.modelPath, target.resolvingSymlinksInPath().path)
        store.localModelRuntimeSnapshot = .empty
        XCTAssertTrue(store.currentThermalSampleContext(for: sample).activeInference)
        XCTAssertTrue(store.currentThermalSampleContext().activeInference)
        let cleared = await store.refreshActiveLocalModelDescriptorsNow()
        XCTAssertEqual(cleared, [])
        XCTAssertFalse(store.currentThermalSampleContext().activeInference)
    }

    @MainActor
    func testImmediateRefreshWaitsAcrossSuccessiveReplacementsForLatestGeneration() async {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        store.cachedActiveLocalModelDescriptors = [.init(modelID: "old")]
        let latest = [ActiveLocalModelDescriptor(modelID: "latest")]
        // Each predecessor finishes only after installing its successor, just like a
        // superseded snapshot. No filesystem timing or sleeps determine the order.
        store.activeLocalModelDescriptorsRefreshTask = Task { @MainActor in
            store.activeLocalModelDescriptorsGeneration &+= 1
            store.activeLocalModelDescriptorsRefreshTask = Task { @MainActor in
                await Task.yield()
                store.activeLocalModelDescriptorsGeneration &+= 1
                store.activeLocalModelDescriptorsRefreshTask = Task { @MainActor in
                    await Task.yield()
                    store.cachedActiveLocalModelDescriptors = latest
                    store.activeLocalModelDescriptorsRefreshTask = nil
                }
            }
        }
        let result = await store.refreshActiveLocalModelDescriptorsNow()
        XCTAssertEqual(result, latest)
        XCTAssertEqual(store.activeLocalModelDescriptorsGeneration, 2)
        XCTAssertNil(store.activeLocalModelDescriptorsRefreshTask)
    }

    @MainActor
    func testImmediateRefreshRejectsCancelledGenerationInsteadOfReturningOldCache() async {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        store.cachedActiveLocalModelDescriptors = [.init(modelID: "old")]
        let pending = Task { @MainActor in await Task.yield() }
        store.activeLocalModelDescriptorsRefreshTask = pending
        pending.cancel()
        let result = await store.refreshActiveLocalModelDescriptorsNow()
        XCTAssertNil(result)
    }

    @MainActor
    func testEnablingCapsuleWaitsForUnoccludedWindowAndClosingReleasesSampling() {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        store.isMainWindowVisible = false
        store.proLicenseOverview = ProLicenseOverview(tier: .foundingPro, seats: 1, maskedLicenseID: nil)
        store.setProFloatingHUDEnabled(true)
        XCTAssertTrue(store.proFloatingHUDEnabled)
        XCTAssertFalse(store.telemetryVisibilityCoordinator.requiresHighFrequencyBandwidthSampling)
        XCTAssertNil(store.proBandwidthSamplingTask)

        for (visible, unoccluded, expected) in [
            (false, false, SurfaceVisibilityState.hidden), (false, true, .hidden),
            (true, false, .occluded), (true, true, .visibleUnoccluded),
            (true, false, .occluded), (true, true, .visibleUnoccluded)
        ] {
            let state = SurfaceVisibilityState.floatingCapsule(windowVisible: visible, occlusionVisible: unoccluded)
            XCTAssertEqual(state, expected)
            store.updateTelemetrySurfaceVisibility(state, for: .proFloatingCapsule)
            XCTAssertEqual(store.telemetryVisibilityCoordinator.requiresHighFrequencyBandwidthSampling,
                           expected == .visibleUnoccluded)
        }
        store.setProFloatingHUDEnabled(false)
        XCTAssertEqual(store.telemetryVisibilityCoordinator.visibility(for: .proFloatingCapsule), .closedReleased)
        XCTAssertNil(store.proBandwidthSamplingTask)
    }
}

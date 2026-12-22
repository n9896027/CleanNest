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
    func testActiveLocalModelDescriptorsAsyncPrecomputeAndEqualityDedup() async {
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
        let computed = await store.refreshActiveLocalModelDescriptorsNow()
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
        let cleared = await store.refreshActiveLocalModelDescriptorsNow()
        XCTAssertTrue(cleared.isEmpty)
        XCTAssertEqual(descriptorPublishes, 1)
    }
}

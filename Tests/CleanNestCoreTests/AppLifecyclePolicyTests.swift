import XCTest
@testable import CleanNestCore

final class AppLifecyclePolicyTests: XCTestCase {
    func testColdStartNeverIncludesPageScopedHeavyScanners() {
        let workloads = AppLifecyclePolicy.bootstrapWorkloads(
            menuBarMonitoringEnabled: true,
            localModelMenuBarEnabled: true
        )

        XCTAssertTrue(workloads.contains(.nativeMenuBarMonitor))
        XCTAssertTrue(workloads.contains(.metricsStorage))
        XCTAssertTrue(workloads.contains(.localModelRuntimeDiscovery))
        XCTAssertFalse(workloads.contains(.agentWorkspaceScan))
        XCTAssertFalse(workloads.contains(.agentDependencyGraph))
        XCTAssertFalse(workloads.contains(.nativeDeveloperStorage))
        XCTAssertFalse(workloads.contains(.localModelCatalog))
        XCTAssertFalse(workloads.contains(.fullDiskAccessProbe))
        XCTAssertFalse(workloads.contains(.processInspection))
        XCTAssertFalse(workloads.contains(.agentProcessTopology))
        XCTAssertFalse(workloads.contains(.localPortRadar))
        XCTAssertFalse(workloads.contains(.unifiedMemorySandbox))
        XCTAssertFalse(workloads.contains(.macDevDoctor))
        XCTAssertFalse(workloads.contains(.hardwareLongevity))
        XCTAssertFalse(workloads.contains(.containerSimulatorAudit))
        XCTAssertFalse(workloads.contains(.proCockpitTelemetry))
    }

    func testAgentAndSystemWorkloadsAreBoundToTheirOwnPages() {
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .containersAndSimulators),
            [.containerSimulatorAudit]
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .spaceAdvisor),
            [.fullDiskAccessProbe]
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .agentWorkspace),
            [.agentWorkspaceScan, .agentDependencyGraph, .nativeDeveloperStorage]
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .systemStatus),
            [.metricHistory, .processInspection]
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .runtimeProcesses),
            [.agentProcessTopology]
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .portRadar),
            [.localPortRadar]
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .devDoctor),
            [.macDevDoctor, .hardwareLongevity]
        )
        XCTAssertTrue(
            AppLifecyclePolicy.foregroundWorkloads(for: .desktopWidgets).isEmpty
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(for: .proCockpit),
            [.proCockpitTelemetry]
        )
        XCTAssertTrue(
            AppLifecyclePolicy.foregroundWorkloads(for: .overview).isEmpty
        )
        XCTAssertTrue(
            AppLifecyclePolicy.foregroundWorkloads(for: .settings).isEmpty
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(forSettingsSection: .scanAndPrivacy),
            [.fullDiskAccessProbe]
        )
        XCTAssertEqual(
            AppLifecyclePolicy.foregroundWorkloads(forSettingsSection: .localAI),
            [.localModelCatalog, .localModelRuntimeDiscovery, .localAIProbe]
        )
        XCTAssertTrue(
            AppLifecyclePolicy.foregroundWorkloads(forSettingsSection: .general).isEmpty
        )
    }

    func testOnlyHeavyPresentationPagesRequestRelease() {
        XCTAssertTrue(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .agentWorkspace))
        XCTAssertTrue(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .systemStatus))
        XCTAssertTrue(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .runtimeProcesses))
        XCTAssertTrue(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .portRadar))
        XCTAssertTrue(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .proCockpit))
        XCTAssertFalse(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .activity))
        XCTAssertFalse(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .overview))
        XCTAssertFalse(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .cleanup))
        XCTAssertFalse(AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: .desktopWidgets))
    }
}

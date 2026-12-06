import XCTest
@testable import CleanNestCore

final class SystemStatusPolicyTests: XCTestCase {
    func testWidthBudgetAlwaysKeepsAbnormalAndPreferredMetrics() {
        let candidates = [
            MenuBarWidthCandidate(metric: .cpu, width: 50, healthLevel: .normal),
            MenuBarWidthCandidate(metric: .memory, width: 50, healthLevel: .critical),
            MenuBarWidthCandidate(metric: .temperature, width: 50, healthLevel: .warning),
            MenuBarWidthCandidate(metric: .network, width: 80, healthLevel: .normal),
            MenuBarWidthCandidate(metric: .disk, width: 50, healthLevel: .normal)
        ]

        let result = MenuBarWidthPolicy.select(
            candidates: candidates,
            budget: 120,
            preferredMetric: .cpu
        )

        XCTAssertEqual(result.visible, [.cpu, .memory, .temperature])
        XCTAssertEqual(result.collapsed, [.network, .disk])
        XCTAssertEqual(result.usedWidth, 150)
    }

    func testWidthBudgetKeepsAtLeastOneMetric() {
        let result = MenuBarWidthPolicy.select(
            candidates: [
                MenuBarWidthCandidate(metric: .network, width: 80, healthLevel: .normal),
                MenuBarWidthCandidate(metric: .disk, width: 50, healthLevel: .normal)
            ],
            budget: 0,
            preferredMetric: nil
        )
        XCTAssertEqual(result.visible, [.network])
        XCTAssertEqual(result.collapsed, [.disk])
    }

    func testUnifiedStripLayoutComputesCompactWidthAndAccurateHitTesting() throws {
        let layout = MenuBarUnifiedStripLayout(
            metrics: [
                (.cpu, 30),
                (.memory, 30),
                (.temperature, 30),
                (.network, 46),
                (.disk, 32),
                (.gpu, 30)
            ],
            horizontalPadding: 3,
            interItemSpacing: 5
        )
        XCTAssertEqual(layout.segments.count, 6)
        XCTAssertEqual(layout.dividerPositionsX.count, 5)
        XCTAssertEqual(layout.totalWidth, 229)

        XCTAssertEqual(layout.segment(atX: 10)?.metric, .cpu)
        XCTAssertEqual(layout.segment(atX: 50)?.metric, .memory)
        XCTAssertEqual(layout.segment(atX: 130)?.metric, .network)
        XCTAssertEqual(layout.segment(atX: 215)?.metric, .gpu)
        // Clicking near leading/trailing padding snaps cleanly to nearest segment
        XCTAssertEqual(layout.segment(atX: 0.5)?.metric, .cpu)
        XCTAssertEqual(layout.segment(atX: 228.5)?.metric, .gpu)
    }

    func testAlertTimelineOpensPeaksRecoversAndBreaksAcrossSleepGap() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var timeline = SystemAlertTimeline(maximumEventCount: 20, maximumContinuousSampleGap: 60)

        XCTAssertTrue(timeline.record(
            sample: sample(at: start, temperature: 86),
            thresholds: .defaults
        ))
        XCTAssertTrue(timeline.record(
            sample: sample(at: start.addingTimeInterval(10), temperature: 87),
            thresholds: .defaults
        ))
        XCTAssertEqual(timeline.events.filter { $0.metric == .temperature }.count, 1)
        XCTAssertEqual(
            timeline.events.first { $0.metric == .temperature }?.peakValue,
            87
        )

        XCTAssertTrue(timeline.record(
            sample: sample(at: start.addingTimeInterval(20), temperature: 96),
            thresholds: .defaults
        ))
        XCTAssertEqual(
            timeline.events.first { $0.metric == .temperature }?.level,
            .critical
        )
        XCTAssertEqual(
            timeline.events.first { $0.metric == .temperature }?.peakValue,
            96
        )

        XCTAssertTrue(timeline.record(
            sample: sample(at: start.addingTimeInterval(30), temperature: 70),
            thresholds: .defaults
        ))
        XCTAssertNotNil(
            timeline.events.first { $0.metric == .temperature }?.endedAt
        )

        XCTAssertTrue(timeline.record(
            sample: sample(at: start.addingTimeInterval(40), temperature: 86),
            thresholds: .defaults
        ))
        XCTAssertTrue(timeline.record(
            sample: sample(at: start.addingTimeInterval(200), temperature: 87),
            thresholds: .defaults
        ))
        XCTAssertEqual(timeline.events.filter { $0.metric == .temperature }.count, 3)
        XCTAssertEqual(
            timeline.events.filter { $0.metric == .temperature && $0.isActive }.count,
            1
        )
    }

    func testAlertPersistenceClosesOpenEventAtLastObservation() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("alerts.json")
        defer { try? FileManager.default.removeItem(at: directory) }

        var timeline = SystemAlertTimeline()
        let date = Date(timeIntervalSince1970: 2_000)
        timeline.record(sample: sample(at: date, diskUsed: 98), thresholds: .defaults)
        try SystemAlertTimelinePersistence.save(timeline, to: url)
        var loaded = try SystemAlertTimelinePersistence.load(from: url)
        XCTAssertTrue(loaded.closeUnfinishedEventsFromPreviousRun())
        XCTAssertEqual(loaded.events.first?.endedAt, date)
    }

    func testMemoryProcessesAreGroupedByOwningApplication() throws {
        let processes = [
            process(pid: 10, name: "Browser", app: "Browser", footprint: 400, cpuPercent: 12.5),
            process(pid: 11, name: "Browser Helper", app: "Browser", footprint: 200, cpuPercent: 17.5),
            process(pid: 12, name: "worker", app: nil, footprint: 300, cpuPercent: 65.0)
        ]
        let byMemory = MemoryApplicationGrouper.groups(processes, sortedBy: .memory)
        XCTAssertEqual(byMemory.map(\.displayName), ["Browser", "worker"])
        XCTAssertEqual(byMemory[0].processes.count, 2)
        XCTAssertEqual(byMemory[0].physicalFootprintBytes, 600)
        XCTAssertEqual(try XCTUnwrap(byMemory[0].cpuPercent), 30.0, accuracy: 0.01)

        let byCPU = MemoryApplicationGrouper.groups(processes, sortedBy: .cpu)
        XCTAssertEqual(byCPU.map(\.displayName), ["worker", "Browser"])
        XCTAssertEqual(try XCTUnwrap(byCPU[0].cpuPercent), 65.0, accuracy: 0.01)
        XCTAssertEqual(byCPU[1].processes.map(\.pid), [11, 10])
    }

    func testAcceleratedFortyEightHourAlertSoakRemainsBounded() {
        let start = Date(timeIntervalSince1970: 10_000)
        var timeline = SystemAlertTimeline(maximumEventCount: 200)
        let sampleCount = 48 * 60 * 30 // one sample every two seconds

        for offset in 0..<sampleCount {
            let cycle = offset % (6 * 60 * 30)
            let temperature = cycle < 5 * 30 ? 86.0 : 70.0
            timeline.record(
                sample: sample(
                    at: start.addingTimeInterval(Double(offset * 2)),
                    temperature: temperature
                ),
                thresholds: .defaults
            )
        }

        XCTAssertLessThanOrEqual(timeline.events.count, 200)
        XCTAssertTrue(timeline.events.allSatisfy { $0.duration(at: start.addingTimeInterval(48 * 3_600)) >= 0 })
        XCTAssertLessThanOrEqual(timeline.events.filter(\.isActive).count, 2)
    }

    func testRefreshPhaseLockProtectsActiveBusyOperationsFromSilentTicks() {
        var lock = SystemStatusRefreshPhaseLock()
        let silentID = UUID()

        // Silent 60s refresh never claims or resets an active cleanup/maintenance busy phase.
        XCTAssertFalse(lock.begin(requestID: silentID, silent: true, currentPhaseIsBusy: true))
        XCTAssertNil(lock.activeRequestID)
        XCTAssertFalse(
            lock.end(
                requestID: silentID,
                didClaimPhase: false,
                currentPhaseMatchesOwnedScanningPhase: true
            )
        )

        // Foreground refresh also does not clobber an unrelated busy phase.
        let fgID1 = UUID()
        XCTAssertFalse(lock.begin(requestID: fgID1, silent: false, currentPhaseIsBusy: true))
        XCTAssertNil(lock.activeRequestID)

        // Foreground refresh when idle claims phase, and supersedes cleanly on concurrent refresh.
        let fgID2 = UUID()
        XCTAssertTrue(lock.begin(requestID: fgID1, silent: false, currentPhaseIsBusy: false))
        XCTAssertEqual(lock.activeRequestID, fgID1)
        XCTAssertTrue(lock.begin(requestID: fgID2, silent: false, currentPhaseIsBusy: true))
        XCTAssertEqual(lock.activeRequestID, fgID2)

        // Earlier request finishing/cancelling must not reset phase owned by newer request.
        XCTAssertFalse(
            lock.end(
                requestID: fgID1,
                didClaimPhase: true,
                currentPhaseMatchesOwnedScanningPhase: true
            )
        )
        XCTAssertEqual(lock.activeRequestID, fgID2)

        // Matching request restores idle when phase still matches owned scanning phase.
        XCTAssertTrue(
            lock.end(
                requestID: fgID2,
                didClaimPhase: true,
                currentPhaseMatchesOwnedScanningPhase: true
            )
        )
        XCTAssertNil(lock.activeRequestID)

        // If another operation overwrote phase mid-flight, ending clears ownership without resetting.
        let fgID3 = UUID()
        XCTAssertTrue(lock.begin(requestID: fgID3, silent: false, currentPhaseIsBusy: false))
        XCTAssertFalse(
            lock.end(
                requestID: fgID3,
                didClaimPhase: true,
                currentPhaseMatchesOwnedScanningPhase: false
            )
        )
        XCTAssertNil(lock.activeRequestID)
    }
}

private func sample(
    at date: Date,
    temperature: Double = 70,
    diskUsed: Double = 60
) -> NativeMonitorSample {
    NativeMonitorSample(
        sampledAt: date,
        cpuUsage: 10,
        memoryUsedPercent: 40,
        memoryUsedBytes: 4_000,
        memoryTotalBytes: 10_000,
        memoryPressureLevel: .normal,
        diskUsedPercent: diskUsed,
        diskFreeBytes: 4_000,
        networkDownloadBytesPerSecond: 10,
        networkUploadBytesPerSecond: 5,
        networkInterfaceName: "en0",
        gpuUsage: 10,
        gpuRendererUsage: 10,
        gpuTilerUsage: 10,
        temperatureCelsius: temperature,
        temperatureSource: "test",
        batteryTemperatureCelsius: 30,
        batteryTemperatureSource: "test",
        fanRPM: 2_000,
        fanCount: 1,
        fanLoadPercent: 30,
        batteryLevel: 80,
        batteryStatus: "使用电池",
        batteryIsCharging: false,
        thermalState: .nominal
    )
}

private func process(
    pid: Int32,
    name: String,
    app: String?,
    footprint: Int64,
    cpuPercent: Double? = nil
) -> MemoryProcessSnapshot {
    MemoryProcessSnapshot(
        pid: pid,
        parentPID: 1,
        name: name,
        applicationName: app,
        executablePath: nil,
        physicalFootprintBytes: footprint,
        residentBytes: footprint,
        cpuPercent: cpuPercent,
        ownerUserID: 501,
        startSeconds: 1,
        startMicroseconds: 0,
        purpose: "test",
        terminationImpact: "test",
        protectionReason: nil
    )
}

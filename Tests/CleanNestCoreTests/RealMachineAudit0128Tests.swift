import Foundation
import XCTest
@testable import CleanNestCore

final class RealMachineAudit0128Tests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-0128-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func makeSample(
        temperatureCelsius: Double? = 48,
        fanRPM: Double? = 0,
        fanCount: Int? = 2,
        fanLoadPercent: Double? = 0,
        thermalState: NativeThermalState = .nominal
    ) -> NativeMonitorSample {
        NativeMonitorSample(
            sampledAt: Date(),
            cpuUsage: 25,
            memoryUsedPercent: 50,
            memoryUsedBytes: 18_000_000_000,
            memoryTotalBytes: 36_000_000_000,
            memoryPressureLevel: .normal,
            diskUsedPercent: 60,
            diskFreeBytes: 150_000_000_000,
            networkDownloadBytesPerSecond: 1_000,
            networkUploadBytesPerSecond: 1_000,
            networkInterfaceName: "en0",
            gpuUsage: 15,
            gpuRendererUsage: 15,
            gpuTilerUsage: 10,
            temperatureCelsius: temperatureCelsius,
            temperatureSource: "测试 CPU 温度",
            batteryTemperatureCelsius: 28,
            batteryTemperatureSource: "AppleSMC 电池传感器",
            fanRPM: fanRPM,
            fanCount: fanCount,
            fanLoadPercent: fanLoadPercent,
            batteryLevel: 80,
            batteryStatus: "使用电池",
            batteryIsCharging: false,
            thermalState: thermalState
        )
    }

    func testFilterPlausibleProcessorTemperaturesDropsFirmwareFloorPlaceholders() {
        let readings: [(String, Double)] = [
            ("Tp01", 40.0),
            ("Tp05", 40.0),
            ("Tp09", 40.0),
            ("Te04", 46.8),
            ("Te05", 48.2),
            ("Te06", 49.5)
        ]
        let filtered = NativeSystemMonitor.filterPlausibleProcessorTemperatures(readings)
        XCTAssertEqual(filtered.map(\.0), ["Te04", "Te05", "Te06"])
        XCTAssertEqual(filtered.map(\.1), [46.8, 48.2, 49.5])

        // Genuine 40°C idle when all sensors sit near 40°C must NOT be dropped.
        let genuineCool: [(String, Double)] = [
            ("Te04", 39.8),
            ("Te05", 40.0),
            ("Te06", 40.3),
            ("Te09", 40.5)
        ]
        let coolFiltered = NativeSystemMonitor.filterPlausibleProcessorTemperatures(genuineCool)
        XCTAssertEqual(coolFiltered.map(\.1), genuineCool.map(\.1))
    }

    func testFanHealthAssessmentHandlesSilentIdleAndSuppressesLowLoadThermalNoise() throws {
        let silentIdle = makeSample(
            temperatureCelsius: 48,
            fanRPM: 0,
            fanCount: 2,
            fanLoadPercent: 0,
            thermalState: .nominal
        )
        let silentAssessment = try XCTUnwrap(silentIdle.healthAssessment(for: .fan))
        XCTAssertEqual(silentAssessment.level, .normal)
        XCTAssertTrue(silentAssessment.reason.contains("0 RPM"))

        // Low fan load (e.g. 32%) during a thermal spike must not spam duplicate fan alerts.
        let lowLoadWarm = makeSample(
            temperatureCelsius: 90,
            fanRPM: 2_500,
            fanCount: 2,
            fanLoadPercent: 32,
            thermalState: .serious
        )
        XCTAssertEqual(lowLoadWarm.healthLevel(for: .fan), .normal)

        // Substantial fan load + critical temperature still escalates to critical.
        let highLoadHot = makeSample(
            temperatureCelsius: 96,
            fanRPM: 4_100,
            fanCount: 2,
            fanLoadPercent: 70,
            thermalState: .nominal
        )
        XCTAssertEqual(highLoadHot.healthLevel(for: .fan), .critical)
    }

    func testHostHardwareSummaryCurrentPopulatesRealMachineFields() {
        let summary = HostHardwareSummary.current
        XCTAssertFalse(summary.chipModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertFalse(summary.hardwareModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertFalse(summary.osVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertGreaterThan(summary.physicalMemoryBytes, 0)
        XCTAssertGreaterThan(summary.logicalCPUCount, 0)
    }

    func testSystemAlertTimelineClearRemovesAllRecordedEventsAndState() {
        var timeline = SystemAlertTimeline()
        let warningSample = makeSample(
            temperatureCelsius: 88,
            thermalState: .serious
        )
        XCTAssertTrue(timeline.record(sample: warningSample, thresholds: .defaults))
        XCTAssertFalse(timeline.events.isEmpty)

        timeline.clear()
        XCTAssertTrue(timeline.events.isEmpty)

        // Recording another warning sample immediately after clear works cleanly.
        XCTAssertTrue(timeline.record(sample: warningSample, thresholds: .defaults))
        XCTAssertFalse(timeline.events.isEmpty)
    }

    func testCleanupExecutionLedgerLiveTrashPresenceAndPruning() throws {
        let root = try makeTempDirectory()
        let trash = root.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)

        let sourceA = root.appendingPathComponent("alpha.log")
        let sourceB = root.appendingPathComponent("beta.log")
        try Data("alpha".utf8).write(to: sourceA)
        try Data("beta".utf8).write(to: sourceB)

        let candidateA = CleanupCandidate(
            name: "alpha.log",
            url: sourceA,
            kind: .logs,
            allocatedBytes: 4_096,
            modifiedAt: Date(),
            isRecommended: true,
            detail: "测试日志 A"
        )
        let candidateB = CleanupCandidate(
            name: "beta.log",
            url: sourceB,
            kind: .logs,
            allocatedBytes: 4_096,
            modifiedAt: Date(),
            isRecommended: true,
            detail: "测试日志 B"
        )

        var record = CleanupExecutionRecord(
            id: "12345678-aaaa-bbbb-cccc-1234567890ab",
            candidates: [candidateA, candidateB],
            freeBytesBefore: 100_000
        )
        XCTAssertEqual(record.shortID, "12345678")

        let trashedA = trash.appendingPathComponent("alpha.log")
        let trashedB = trash.appendingPathComponent("beta.log")
        try FileManager.default.moveItem(at: sourceA, to: trashedA)
        try FileManager.default.moveItem(at: sourceB, to: trashedB)

        record = record.applying(
            outcomes: [
                TrashOutcome(source: sourceA, trashedURL: trashedA, errorDescription: nil, technicalDescription: nil),
                TrashOutcome(source: sourceB, trashedURL: trashedB, errorDescription: nil, technicalDescription: nil)
            ],
            trashDirectory: trash,
            freeBytesAfter: 100_000
        )
        XCTAssertEqual(record.liveRestorableItems().count, 2)
        XCTAssertEqual(record.liveEmptiedItemCount(), 0)

        // Emptying one file from Trash updates live presence accurately.
        try FileManager.default.removeItem(at: trashedA)
        XCTAssertEqual(record.liveRestorableItems().count, 1)
        XCTAssertEqual(record.liveEmptiedItemCount(), 1)
        XCTAssertEqual(record.items[0].liveTrashPresence(), .emptiedFromTrash)
        XCTAssertEqual(record.items[1].liveTrashPresence(), .inTrash)

        var snapshot = CleanupExecutionLedgerSnapshot(records: [record])
        // Record still has 1 restorable item, so prune keeps it.
        XCTAssertEqual(snapshot.pruneCompletedWithoutRestorableItems(), 0)
        XCTAssertEqual(snapshot.records.count, 1)

        // Emptying the remaining file makes the record eligible for pruning.
        try FileManager.default.removeItem(at: trashedB)
        XCTAssertEqual(record.liveRestorableItems().count, 0)
        XCTAssertEqual(record.liveEmptiedItemCount(), 2)
        XCTAssertEqual(snapshot.pruneCompletedWithoutRestorableItems(), 1)
        XCTAssertTrue(snapshot.records.isEmpty)

        // Direct removal by ID works.
        snapshot.insert(record)
        XCTAssertEqual(snapshot.records.count, 1)
        snapshot.remove(recordID: record.id)
        XCTAssertTrue(snapshot.records.isEmpty)
    }

    func testEvolutionMemoryClusterFallbackAppliesToNewEphemeralFilesAndRespectsConflicts() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let oldScreenshot = CleanupCandidate(
            name: "ScreenShot-01.png",
            url: URL(fileURLWithPath: "/private/home/Desktop/ScreenShot-01.png"),
            kind: .screenshot,
            allocatedBytes: 4_096,
            modifiedAt: now.addingTimeInterval(-45 * 86_400),
            isRecommended: false,
            detail: "截图"
        )
        let newScreenshot = CleanupCandidate(
            name: "ScreenShot-02.png",
            url: URL(fileURLWithPath: "/private/home/Desktop/ScreenShot-02.png"),
            kind: .screenshot,
            allocatedBytes: 4_096,
            modifiedAt: now.addingTimeInterval(-40 * 86_400),
            isRecommended: false,
            detail: "截图"
        )

        var memory = EvolutionMemory()
        memory.proposeCleanupPreference(
            for: oldScreenshot,
            preference: .preferCleanup,
            reason: "用户确认",
            now: now
        )
        // Pending proposals never apply.
        XCTAssertNil(memory.cleanupPreference(for: newScreenshot, now: now))

        let proposalID = try XCTUnwrap(memory.ruleProposal(for: oldScreenshot)?.id)
        memory.enableRuleProposal(id: proposalID, now: now)
        // Enabled cluster preference generalizes to newly scanned screenshots in the same cluster.
        XCTAssertEqual(memory.cleanupPreference(for: newScreenshot, now: now), .preferCleanup)

        // Different age band does NOT match.
        let recentScreenshot = CleanupCandidate(
            name: "ScreenShot-03.png",
            url: URL(fileURLWithPath: "/private/home/Desktop/ScreenShot-03.png"),
            kind: .screenshot,
            allocatedBytes: 4_096,
            modifiedAt: now.addingTimeInterval(-3600),
            isRecommended: false,
            detail: "截图"
        )
        XCTAssertNil(memory.cleanupPreference(for: recentScreenshot, now: now))

        // Conflicting enabled preference in the same cluster fails closed for unseen files.
        let keepScreenshot = CleanupCandidate(
            name: "ScreenShot-keep.png",
            url: URL(fileURLWithPath: "/private/home/Desktop/ScreenShot-keep.png"),
            kind: .screenshot,
            allocatedBytes: 4_096,
            modifiedAt: now.addingTimeInterval(-45 * 86_400),
            isRecommended: false,
            detail: "截图"
        )
        memory.proposeCleanupPreference(
            for: keepScreenshot,
            preference: .preferKeep,
            reason: "保留",
            now: now
        )
        let keepID = try XCTUnwrap(memory.ruleProposal(for: keepScreenshot)?.id)
        memory.enableRuleProposal(id: keepID, now: now)
        XCTAssertNil(memory.cleanupPreference(for: newScreenshot, now: now))
        // Exact keys still win.
        XCTAssertEqual(memory.cleanupPreference(for: keepScreenshot, now: now), .preferKeep)
        XCTAssertEqual(memory.cleanupPreference(for: oldScreenshot, now: now), .preferCleanup)
    }

    func testEvolutionMemoryPruneExcessPendingProposalsFoldsEvidenceAndCapsCount() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        var memory = EvolutionMemory()
        for index in 0..<55 {
            let candidate = CleanupCandidate(
                name: "clip-\(index).mp3",
                url: URL(fileURLWithPath: "/private/home/Music/clip-\(index).mp3"),
                kind: .audio,
                allocatedBytes: 4_096,
                modifiedAt: now.addingTimeInterval(-60 * 86_400),
                isRecommended: false,
                detail: "音频"
            )
            memory.recordCleanup(
                candidate,
                decision: .cleaned,
                now: now.addingTimeInterval(TimeInterval(index))
            )
        }
        // Auto-trim during recordCleanup caps pending proposals at maxPendingProposalsPerCluster (40).
        XCTAssertEqual(memory.pendingRuleCount, EvolutionMemory.maxPendingProposalsPerCluster)

        // Manual prune reduces to 20 and preserves folded evidenceCount.
        let removed = memory.pruneExcessPendingProposals(maxPerCluster: 20, now: now.addingTimeInterval(100))
        XCTAssertEqual(removed, 20)
        XCTAssertEqual(memory.pendingRuleCount, 20)
        let cluster = try XCTUnwrap(memory.ruleClusters(now: now.addingTimeInterval(100)).first)
        XCTAssertEqual(cluster.evidenceCount, 55)
    }

    func testModelConfigurationReferenceStatusDisplayNamesAreHumanReadable() {
        let statuses: [ModelConfigurationReferenceStatus] = [
            .existingTarget,
            .missingTarget,
            .directoryTraversal,
            .externalTarget,
            .unresolvedText
        ]
        for status in statuses {
            XCTAssertFalse(status.displayName.isEmpty)
            XCTAssertNotEqual(status.displayName, status.rawValue)
        }
    }

    func testMemoryBytesUsesBinaryUnitsMatchingMacOSPhysicalRAM() {
        let ram128GiB: Int64 = 128 * 1_073_741_824
        let formatted = CleanNestFormatting.memoryBytes(ram128GiB)
        XCTAssertTrue(formatted.contains("128"), "Expected 128 GB binary RAM format, got: \(formatted)")
        XCTAssertFalse(formatted.contains("137"))
    }

    func testAgentDesktopStandardLocationFiltersOutDocumentsSamples() {
        let home = URL(fileURLWithPath: "/Users/demo", isDirectory: true)
        XCTAssertTrue(AgentDesktopProductInventory.isStandardApplicationLocation(
            URL(fileURLWithPath: "/Applications/ChatGPT.app"),
            homeDirectory: home
        ))
        XCTAssertTrue(AgentDesktopProductInventory.isStandardApplicationLocation(
            home.appendingPathComponent("Applications/Antigravity.app"),
            homeDirectory: home
        ))
        XCTAssertFalse(AgentDesktopProductInventory.isStandardApplicationLocation(
            home.appendingPathComponent("Documents/kimi/tasks/2026-11-20/samples/ChatGPT.app"),
            homeDirectory: home
        ))
        XCTAssertFalse(AgentDesktopProductInventory.isStandardApplicationLocation(
            home.appendingPathComponent("Downloads/ChatGPT.app"),
            homeDirectory: home
        ))
    }

    func testEvolutionMemoryClusterDeduplicatesIdenticalExampleNames() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        var memory = EvolutionMemory()
        for index in 0..<4 {
            let candidate = CleanupCandidate(
                name: "adapters.safetensors",
                url: URL(fileURLWithPath: "/private/home/Downloads/run-\(index)/adapters.safetensors"),
                kind: .duplicate,
                allocatedBytes: 4_096,
                modifiedAt: nil,
                isRecommended: false,
                detail: "重复文件"
            )
            memory.recordCleanup(candidate, decision: .cleaned, now: now.addingTimeInterval(TimeInterval(index)))
        }
        let cluster = try XCTUnwrap(memory.ruleClusters(now: now).first)
        XCTAssertEqual(cluster.proposalCount, 4)
        XCTAssertEqual(cluster.exampleNames, ["adapters.safetensors"])
    }

    func testActivityEntryDisplayDetailStripsLegacyUUIDPrefix() {
        let legacy = "执行 6FFB47EA-68C5-47A2-A641-2C293F0B6B4D · 已移到废纸篓；最终 APFS 释放量待清空后复核"
        XCTAssertEqual(
            ActivityEntry.cleanedDisplayDetail(legacy),
            "已移到废纸篓；最终 APFS 释放量待清空后复核"
        )
        let normal = "已将 3 项移入废纸篓"
        XCTAssertEqual(ActivityEntry.cleanedDisplayDetail(normal), normal)
    }
}

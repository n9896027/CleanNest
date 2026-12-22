import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class WidgetSnapshotStoreTests: XCTestCase {
    private let giB = UnifiedMemorySandboxCalculator.giB

    private func makeSandbox(
        pressure: MemoryPressureLevel = .normal,
        capturedAt: Date = Date(timeIntervalSince1970: 1_700_200_000)
    ) -> UnifiedMemorySandboxSnapshot {
        UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 64 * giB,
            wiredBytes: 6 * giB,
            compressedBytes: 2 * giB,
            processes: [
                .init(pid: 101, name: "ollama", physicalFootprintBytes: 18 * giB),
                .init(pid: 201, name: "Claude", applicationName: "Claude", physicalFootprintBytes: 3 * giB),
                .init(pid: 301, name: "OrbStack", applicationName: "OrbStack", physicalFootprintBytes: 2 * giB),
                .init(pid: 401, name: "Xcode", applicationName: "Xcode", physicalFootprintBytes: 5 * giB)
            ],
            pressureLevel: pressure,
            capturedAt: capturedAt
        )
    }

    private func makeTemporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestWidgetTests-\(UUID().uuidString)", isDirectory: true)
    }

    func testRoundTripPersistenceAndSchemaVersionOne() throws {
        let dir = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let primaryURL = dir.appendingPathComponent("widget-snapshot.json", isDirectory: false)
        let timestamp = Date(timeIntervalSince1970: 1_700_200_000)

        let sandbox = makeSandbox(pressure: .warning, capturedAt: timestamp)
        let incident = IncidentSnapshot(
            capturedAt: timestamp.addingTimeInterval(-120),
            trigger: .memoryPressureEscalation,
            triggerSummary: "内存压力升至警告 · Swap 4.5 GB",
            totalPhysicalBytes: sandbox.totalPhysicalBytes,
            memoryBreakdown: IncidentMemoryBreakdown(sandbox: sandbox),
            memoryPressureLevel: .warning,
            swapUsedBytes: 4 * giB
        )

        let snapshot = CleanNestWidgetSnapshot(
            generatedAt: timestamp,
            sandbox: sandbox,
            activeLocalModelNames: ["mlx-community/Qwen2.5-32B-Instruct-4bit", "qwen2.5:14b"],
            apfsAvailableBytes: 240 * giB,
            reclaimableCandidateBytes: 18 * giB,
            orphanMCPCount: 2,
            listeningPortCount: 7,
            latestIncident: incident
        )

        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertEqual(snapshot.safeModelHeadroomBytes, sandbox.safeModelHeadroomBytes)
        XCTAssertEqual(snapshot.pressureLevel, .warning)
        XCTAssertEqual(snapshot.memorySandbox.localModelRuntimeBytes, 18 * giB)
        XCTAssertEqual(snapshot.memorySandbox.highestComfortableTier, sandbox.highestComfortableTier)

        let store = WidgetSnapshotStore(primaryURL: primaryURL)
        let byteCount = try store.save(snapshot)
        XCTAssertGreaterThan(byteCount, 0)
        XCTAssertLessThan(byteCount, CleanNestWidgetSnapshot.maximumSerializedBytes)

        let loaded = try store.load()
        XCTAssertEqual(loaded, snapshot)
        XCTAssertEqual(try WidgetSnapshotStore.load(from: primaryURL), snapshot)
    }

    func testDualWriteToExplicitAppGroupMirrorAndFallbackLoad() throws {
        let dir = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let primaryURL = dir.appendingPathComponent("primary/widget-snapshot.json", isDirectory: false)
        let mirrorURL = dir.appendingPathComponent("group-container/widget-snapshot.json", isDirectory: false)

        let snapshot = CleanNestWidgetSnapshot(
            generatedAt: Date(timeIntervalSince1970: 1_700_210_000),
            sandbox: makeSandbox(),
            activeLocalModelNames: ["llama3.3:70b"],
            apfsAvailableBytes: 180 * giB,
            reclaimableCandidateBytes: 9 * giB,
            orphanMCPCount: 1,
            listeningPortCount: 4,
            latestIncident: nil
        )

        let store = WidgetSnapshotStore(primaryURL: primaryURL, appGroupMirrorURL: mirrorURL)
        try store.save(snapshot)

        let primaryBytes = try Data(contentsOf: primaryURL)
        let mirrorBytes = try Data(contentsOf: mirrorURL)
        XCTAssertEqual(primaryBytes, mirrorBytes)

        // If primary is deleted, store gracefully falls back to explicit mirror URL.
        try FileManager.default.removeItem(at: primaryURL)
        XCTAssertEqual(try store.load(), snapshot)

        // Clear removes both locations.
        try store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: primaryURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: mirrorURL.path))
        XCTAssertNil(try store.load())
    }

    func testLoadReturnsNilWhenMissingAndWithoutMirrorWritesPrimaryOnly() throws {
        let dir = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let primaryURL = dir.appendingPathComponent("widget-snapshot.json", isDirectory: false)
        let store = WidgetSnapshotStore(primaryURL: primaryURL)

        XCTAssertNil(try store.load())

        let snapshot = CleanNestWidgetSnapshot(
            generatedAt: Date(timeIntervalSince1970: 1_700_220_000),
            sandbox: makeSandbox(),
            apfsAvailableBytes: 100 * giB,
            reclaimableCandidateBytes: 0
        )
        try store.save(snapshot)
        XCTAssertTrue(FileManager.default.fileExists(atPath: primaryURL.path))
        XCTAssertNil(store.appGroupMirrorURL)
    }

    func testStrictRedactionAndUnderFourKilobyteBudgetEvenAtWorstCase() throws {
        let syntheticKey = "sk" + "-leaked999"
        let dir = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let primaryURL = dir.appendingPathComponent("widget-snapshot.json", isDirectory: false)

        let longCJKModel = String(repeating: "本地模型", count: 30)
        let snapshot = CleanNestWidgetSnapshot(
            generatedAt: Date(timeIntervalSince1970: 1_700_230_000),
            memorySandbox: WidgetMemorySandboxSummary(sandbox: makeSandbox(pressure: .critical)),
            activeLocalModelNames: [
                "/Users/alice/private/model.gguf",
                "~/secret/weights.safetensors",
                "file:///Volumes/Data/model",
                "https://user:pass@internal.host/v1",
                "qwen --api-key \(syntheticKey)",
                "mlx-community/Qwen2.5-14B-Instruct-4bit",
                "llama3.2:latest",
                "m1-\(longCJKModel)",
                "m2-\(longCJKModel)",
                "m3-\(longCJKModel)",
                "m4-\(longCJKModel)",
                "m5-\(longCJKModel)"
            ],
            safeModelHeadroomBytes: 12 * giB,
            apfsAvailableBytes: 512 * giB,
            reclaimableCandidateBytes: 24 * giB,
            orphanMCPCount: 4,
            listeningPortCount: 11,
            latestIncidentSummary: "Incident at /Users/alice/app.py --token secretToken42 " + String(repeating: "摘要", count: 80),
            latestIncidentAt: Date(timeIntervalSince1970: 1_700_229_900),
            pressureLevel: .critical
        )

        XCTAssertEqual(snapshot.activeLocalModelNames.count, CleanNestWidgetSnapshot.maximumActiveModelCount)
        XCTAssertEqual(snapshot.activeLocalModelNames.first, "mlx-community/Qwen2.5-14B-Instruct-4bit")

        let byteCount = try WidgetSnapshotStore.save(snapshot, to: primaryURL)
        XCTAssertLessThan(byteCount, CleanNestWidgetSnapshot.maximumSerializedBytes)

        let json = try String(contentsOf: primaryURL, encoding: .utf8)
        XCTAssertFalse(json.contains("/Users/alice"))
        XCTAssertFalse(json.contains("weights.safetensors"))
        XCTAssertFalse(json.contains("user:pass"))
        XCTAssertFalse(json.contains(syntheticKey))
        XCTAssertFalse(json.contains("secretToken42"))
    }

    func testRejectsUnsupportedSchemaVersionAndOversizedFiles() throws {
        let dir = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let futureURL = dir.appendingPathComponent("future.json", isDirectory: false)
        let futureJSON = """
        {
          "apfsAvailableBytes": 1024,
          "generatedAt": "2025-01-01T00:00:00Z",
          "memorySandbox": {
            "agentAndMCPBytes": 0,
            "containersAndVMsBytes": 0,
            "freeAndReclaimableBytes": 1024,
            "generalAppsBytes": 0,
            "kernelWiredAndCompressedBytes": 0,
            "localModelRuntimeBytes": 0,
            "totalPhysicalBytes": 1024
          },
          "reclaimableCandidateBytes": 0,
          "safeModelHeadroomBytes": 0,
          "schemaVersion": 99
        }
        """
        try Data(futureJSON.utf8).write(to: futureURL, options: .atomic)

        XCTAssertThrowsError(try WidgetSnapshotStore.load(from: futureURL)) { error in
            XCTAssertEqual(error as? WidgetSnapshotStoreError, .unsupportedSchemaVersion(99))
        }

        let hugeURL = dir.appendingPathComponent("huge.json", isDirectory: false)
        let hugeData = Data(repeating: 0x20, count: WidgetSnapshotStore.maximumReadableFileBytes + 1)
        try hugeData.write(to: hugeURL, options: .atomic)

        XCTAssertThrowsError(try WidgetSnapshotStore.load(from: hugeURL)) { error in
            XCTAssertEqual(
                error as? WidgetSnapshotStoreError,
                .fileTooLarge(
                    actualBytes: WidgetSnapshotStore.maximumReadableFileBytes + 1,
                    maximumBytes: WidgetSnapshotStore.maximumReadableFileBytes
                )
            )
        }
    }

    func testWidgetMemorySummaryClampsOverlappingInputsAndDataPathMatchesContract() {
        let summary = WidgetMemorySandboxSummary(
            totalPhysicalBytes: 16 * giB,
            kernelWiredAndCompressedBytes: 8 * giB,
            localModelRuntimeBytes: 8 * giB,
            agentAndMCPBytes: 8 * giB,
            containersAndVMsBytes: 8 * giB,
            generalAppsBytes: -5 * giB
        )

        XCTAssertEqual(summary.generalAppsBytes, 0)
        XCTAssertEqual(summary.totalUsedBytes, 16 * giB)
        XCTAssertEqual(summary.freeAndReclaimableBytes, 0)
        XCTAssertEqual(summary.usedPercent, 100, accuracy: 0.0001)
        XCTAssertEqual(
            CleanNestDataPaths.widgetSnapshot().lastPathComponent,
            "widget-snapshot.json"
        )
    }

    func testRuntimeGuardSummaryRetainsCountsAcrossHeavySnapshotReleaseAndPopulatesWidgetAndTelemetry() throws {
        let dir = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let primaryURL = dir.appendingPathComponent("widget-snapshot.json", isDirectory: false)
        let sampledAt = Date(timeIntervalSince1970: 1_750_000_000)

        let portSnapshot = LocalPortRadarSnapshot(
            capturedAt: sampledAt,
            entries: [
                ListeningPortEntry(port: 3_773, bindAddress: "127.0.0.1", addressFamily: .ipv4, pid: 48_658, processName: "node"),
                ListeningPortEntry(port: 5_432, bindAddress: "127.0.0.1", addressFamily: .ipv4, pid: 42_332, processName: "postgres"),
                ListeningPortEntry(port: 5_432, bindAddress: "::1", addressFamily: .ipv6, pid: 42_332, processName: "postgres"),
                ListeningPortEntry(port: 8_080, bindAddress: "0.0.0.0", addressFamily: .ipv4, pid: 48_134, processName: "omlx")
            ],
            inspectedProcessCount: 120,
            diagnostic: "test"
        )
        let orphanOne = AgentProcessNode(
            pid: 51_001,
            parentPID: 1,
            ownerUserID: 501,
            startSeconds: 1_749_990_000,
            name: "node",
            executablePath: "/opt/homebrew/bin/node",
            role: .mcpServer,
            disposition: .orphanedCandidate,
            matchedSignature: "@modelcontextprotocol/server-filesystem",
            redactedCommandSummary: "node mcp-server",
            physicalFootprintBytes: 96 * 1_024 * 1_024,
            ageSeconds: 2_400,
            reason: "orphaned",
            terminationImpact: "safe"
        )
        let orphanTwo = AgentProcessNode(
            pid: 51_002,
            parentPID: 1,
            ownerUserID: 501,
            startSeconds: 1_749_990_500,
            name: "chrome-headless",
            executablePath: "/opt/homebrew/bin/playwright",
            role: .headlessBrowser,
            disposition: .orphanedCandidate,
            matchedSignature: "playwright --headless",
            redactedCommandSummary: "playwright --headless",
            physicalFootprintBytes: 180 * 1_024 * 1_024,
            ageSeconds: 1_900,
            reason: "orphaned",
            terminationImpact: "safe"
        )
        let topologySnapshot = AgentProcessTopologySnapshot(
            capturedAt: sampledAt,
            nodes: [orphanOne, orphanTwo],
            hostGroups: [],
            totalScannedProcessCount: 120,
            launchAgentQuerySucceeded: true,
            diagnostic: "test"
        )

        var cache = RuntimeGuardSummaryCache()
        cache.record(portRadar: portSnapshot)
        cache.record(processTopology: topologySnapshot)

        // Simulate 15-second delayed release resetting heavy arrays to `.empty`.
        let releasedPorts = LocalPortRadarSnapshot.empty
        let releasedTopology = AgentProcessTopologySnapshot.empty
        cache.record(portRadar: releasedPorts)
        cache.record(processTopology: releasedTopology)

        XCTAssertEqual(cache.resolvedListeningPortCount(activeSnapshot: releasedPorts), 3)
        XCTAssertEqual(cache.resolvedLANExposedPortCount(activeSnapshot: releasedPorts), 1)
        XCTAssertEqual(cache.resolvedOrphanMCPCount(activeSnapshot: releasedTopology), 2)

        let sandbox = makeSandbox(capturedAt: sampledAt.addingTimeInterval(20))
        let telemetry = IncidentTelemetrySample(
            sampledAt: sampledAt.addingTimeInterval(20),
            memorySandbox: sandbox,
            orphanMCPCount: cache.resolvedOrphanMCPCount(activeSnapshot: releasedTopology)
        )
        XCTAssertEqual(telemetry.orphanMCPCount, 2)

        let widget = CleanNestWidgetSnapshot(
            generatedAt: sampledAt.addingTimeInterval(20),
            sandbox: sandbox,
            apfsAvailableBytes: 256 * giB,
            reclaimableCandidateBytes: 12 * giB,
            orphanMCPCount: cache.resolvedOrphanMCPCount(activeSnapshot: releasedTopology),
            listeningPortCount: cache.resolvedListeningPortCount(activeSnapshot: releasedPorts)
        )
        let store = WidgetSnapshotStore(primaryURL: primaryURL)
        try store.save(widget)
        let reloaded = try store.load()
        XCTAssertEqual(reloaded?.listeningPortCount, 3)
        XCTAssertEqual(reloaded?.orphanMCPCount, 2)

        // A genuine live scan with 0 ports (capturedAt != .distantPast) must update the retained count to 0.
        let genuineZeroPorts = LocalPortRadarSnapshot(
            capturedAt: sampledAt.addingTimeInterval(40),
            entries: [],
            inspectedProcessCount: 115,
            diagnostic: "none"
        )
        cache.record(portRadar: genuineZeroPorts)
        XCTAssertEqual(cache.resolvedListeningPortCount(activeSnapshot: .empty), 0)
        XCTAssertEqual(cache.resolvedLANExposedPortCount(activeSnapshot: .empty), 0)
    }

    func testRuntimeGuardSummarySeedPreservesStalenessAndAppliesFresherProbeToWidgetSnapshot() {
        let baseTime = Date(timeIntervalSince1970: 1_750_010_000)
        let staleDiskSnapshot = CleanNestWidgetSnapshot(
            generatedAt: baseTime,
            sandbox: makeSandbox(capturedAt: baseTime),
            apfsAvailableBytes: 128 * giB,
            reclaimableCandidateBytes: 4 * giB,
            orphanMCPCount: 0,
            listeningPortCount: 0
        )

        var cache = RuntimeGuardSummaryCache()
        cache.seedIfUninitialized(from: staleDiskSnapshot)
        XCTAssertEqual(cache.listeningPortCount, 0)
        XCTAssertTrue(cache.isPortSampleStale(now: baseTime, maxAge: 30))
        XCTAssertTrue(cache.isOrphanSampleStale(now: baseTime, maxAge: 60))

        // Live lightweight probe finds 31 unique listening ports (7 LAN-exposed).
        let liveProbeTime = baseTime.addingTimeInterval(15)
        let liveSummary = LocalPortRadarScanner.ListeningPortSummary(
            capturedAt: liveProbeTime,
            uniquePortCount: 31,
            endpointCount: 35,
            lanExposedCount: 7
        )
        cache.record(portSummary: liveSummary)
        XCTAssertFalse(cache.isPortSampleStale(now: liveProbeTime.addingTimeInterval(5), maxAge: 30))
        XCTAssertTrue(cache.isPortSampleStale(now: liveProbeTime.addingTimeInterval(35), maxAge: 30))

        // Older disk snapshot must never overwrite live observations.
        cache.seedIfUninitialized(from: staleDiskSnapshot)
        XCTAssertEqual(cache.listeningPortCount, 31)
        XCTAssertEqual(cache.lanExposedPortCount, 7)

        // Even if an older active PortRadar snapshot is still in memory, fresher lightweight probe wins.
        let olderActivePorts = LocalPortRadarSnapshot(
            capturedAt: baseTime.addingTimeInterval(-60),
            entries: [
                ListeningPortEntry(port: 3_000, bindAddress: "127.0.0.1", addressFamily: .ipv4, pid: 900, processName: "node")
            ],
            inspectedProcessCount: 50,
            diagnostic: "older"
        )
        XCTAssertEqual(cache.resolvedListeningPortCount(activeSnapshot: olderActivePorts), 31)

        // Cached widget snapshot immediately reflects fresher retained probe counts.
        let upgraded = staleDiskSnapshot.applyingRetainedRuntimeSummary(
            cache: cache,
            activePortRadar: .empty,
            activeProcessTopology: .empty
        )
        XCTAssertEqual(upgraded.listeningPortCount, 31)
        XCTAssertEqual(upgraded.generatedAt, liveProbeTime)
    }

    func testLightweightListeningPortSummaryProbeDetectsLiveListenerAndPopulatesWidgetSnapshot() async throws {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }

        var reuse: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)

        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(Darwin.listen(fd, 4), 0)

        let scanner = LocalPortRadarScanner()
        let summary = await scanner.scanListeningSummaryAsync(currentUserOnly: true)
        XCTAssertGreaterThanOrEqual(summary.uniquePortCount, 1)
        XCTAssertGreaterThanOrEqual(summary.endpointCount, summary.uniquePortCount)
        XCTAssertLessThanOrEqual(summary.lanExposedCount, summary.endpointCount)

        var cache = RuntimeGuardSummaryCache()
        cache.record(portSummary: summary)
        let widget = CleanNestWidgetSnapshot(
            generatedAt: summary.capturedAt,
            sandbox: makeSandbox(capturedAt: summary.capturedAt),
            apfsAvailableBytes: 200 * giB,
            reclaimableCandidateBytes: 8 * giB,
            orphanMCPCount: cache.resolvedOrphanMCPCount(activeSnapshot: .empty),
            listeningPortCount: cache.resolvedListeningPortCount(activeSnapshot: .empty)
        )
        XCTAssertEqual(widget.listeningPortCount, summary.uniquePortCount)
    }

    func testColdStartGuardSummaryRequiresSingleInitialPortProbeAndPreservesSeededCounts() {
        let seededAt = Date(timeIntervalSince1970: 1_750_020_000)
        let persistedSnapshot = CleanNestWidgetSnapshot(
            generatedAt: seededAt,
            sandbox: makeSandbox(capturedAt: seededAt),
            apfsAvailableBytes: 180 * giB,
            reclaimableCandidateBytes: 6 * giB,
            orphanMCPCount: 3,
            listeningPortCount: 27
        )

        var cache = RuntimeGuardSummaryCache()
        XCTAssertTrue(cache.needsInitialPortProbe(activeSnapshot: .empty))

        // Seeding from previously persisted disk snapshot restores counts immediately
        // while keeping needsInitialPortProbe == true for a single cold-start live probe.
        cache.seedIfUninitialized(from: persistedSnapshot)
        XCTAssertEqual(cache.resolvedListeningPortCount(activeSnapshot: .empty), 27)
        XCTAssertEqual(cache.resolvedOrphanMCPCount(activeSnapshot: .empty), 3)
        XCTAssertTrue(cache.needsInitialPortProbe(activeSnapshot: .empty))

        // Recording the single cold-start lightweight probe satisfies needsInitialPortProbe
        // while preserving the seeded orphan count until a process topology scan runs.
        let liveSummary = LocalPortRadarScanner.ListeningPortSummary(
            capturedAt: seededAt.addingTimeInterval(30),
            uniquePortCount: 29,
            endpointCount: 33,
            lanExposedCount: 7
        )
        cache.record(portSummary: liveSummary)
        XCTAssertFalse(cache.needsInitialPortProbe(activeSnapshot: .empty))
        XCTAssertEqual(cache.resolvedListeningPortCount(activeSnapshot: .empty), 29)
        XCTAssertEqual(cache.resolvedLANExposedPortCount(activeSnapshot: .empty), 7)
        XCTAssertEqual(cache.resolvedOrphanMCPCount(activeSnapshot: .empty), 3)
    }

    func testBackgroundWidgetRefreshPolicyThrottlesAppGroupWritesWhenHUDDisabled() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)

        // When Desktop HUD is off and App Group mirror exists, first tick writes immediately.
        XCTAssertTrue(
            WidgetBackgroundRefreshPolicy.shouldRefreshAppGroupSnapshot(
                desktopWidgetsEnabled: false,
                hasAppGroupMirror: true,
                lastSnapshotAt: nil,
                now: start
            )
        )
        // Within throttle window (60s < 300s), skip redundant heavy snapshot.
        XCTAssertFalse(
            WidgetBackgroundRefreshPolicy.shouldRefreshAppGroupSnapshot(
                desktopWidgetsEnabled: false,
                hasAppGroupMirror: true,
                lastSnapshotAt: start,
                now: start.addingTimeInterval(60)
            )
        )
        // At or beyond throttle window (300s), refresh App Group snapshot.
        XCTAssertTrue(
            WidgetBackgroundRefreshPolicy.shouldRefreshAppGroupSnapshot(
                desktopWidgetsEnabled: false,
                hasAppGroupMirror: true,
                lastSnapshotAt: start,
                now: start.addingTimeInterval(300)
            )
        )
        // Without App Group mirror, background refresh stays off.
        XCTAssertFalse(
            WidgetBackgroundRefreshPolicy.shouldRefreshAppGroupSnapshot(
                desktopWidgetsEnabled: false,
                hasAppGroupMirror: false,
                lastSnapshotAt: nil,
                now: start
            )
        )
        // Timeline reload policy honors App Group mirror presence and throttle window.
        XCTAssertFalse(
            WidgetBackgroundRefreshPolicy.shouldReloadWidgetKitTimelines(
                hasAppGroupMirror: false,
                lastReloadAt: nil,
                now: start
            )
        )
        XCTAssertTrue(
            WidgetBackgroundRefreshPolicy.shouldReloadWidgetKitTimelines(
                hasAppGroupMirror: true,
                lastReloadAt: nil,
                now: start
            )
        )
        XCTAssertFalse(
            WidgetBackgroundRefreshPolicy.shouldReloadWidgetKitTimelines(
                hasAppGroupMirror: true,
                lastReloadAt: start,
                now: start.addingTimeInterval(120)
            )
        )
        XCTAssertTrue(
            WidgetBackgroundRefreshPolicy.shouldReloadWidgetKitTimelines(
                hasAppGroupMirror: true,
                lastReloadAt: start,
                now: start.addingTimeInterval(300)
            )
        )
    }
}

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
                "qwen --api-key sk-leaked999",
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
        XCTAssertFalse(json.contains("sk-leaked999"))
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
}

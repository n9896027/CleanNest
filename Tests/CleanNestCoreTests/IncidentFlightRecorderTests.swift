import Foundation
import XCTest
@testable import CleanNestCore

final class IncidentFlightRecorderTests: XCTestCase {
    private let giB = UnifiedMemorySandboxCalculator.giB

    private func makeSandbox(
        pressure: MemoryPressureLevel = .normal,
        swapUsedBytes: Int64 = 0,
        capturedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> UnifiedMemorySandboxSnapshot {
        UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 32 * giB,
            wiredBytes: 4 * giB,
            compressedBytes: 2 * giB,
            processes: [
                .init(pid: 101, name: "ollama", physicalFootprintBytes: 8 * giB),
                .init(pid: 201, name: "Claude", applicationName: "Claude", physicalFootprintBytes: 2 * giB)
            ],
            swapUsedBytes: swapUsedBytes,
            swapTotalBytes: 8 * giB,
            pressureLevel: pressure,
            capturedAt: capturedAt
        )
    }

    private func makeTemporaryFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestIncidentTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("incident-snapshots.json", isDirectory: false)
    }

    func testMemoryPressureEscalationIsEdgeTriggeredWithTenMinuteCooldown() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let recorder = IncidentFlightRecorder(storageURL: fileURL)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // First observation already at `.warning` establishes baseline only (no normal->warning edge).
        let initial = try await recorder.evaluate(
            IncidentTelemetrySample(sampledAt: t0, memorySandbox: makeSandbox(pressure: .warning, capturedAt: t0))
        )
        XCTAssertTrue(initial.isEmpty)

        // Drop back to `.normal` -> no trigger.
        let normal = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(30),
                memorySandbox: makeSandbox(pressure: .normal, capturedAt: t0.addingTimeInterval(30))
            )
        )
        XCTAssertTrue(normal.isEmpty)

        // Transition `.normal` -> `.warning` -> fires once!
        let firstFire = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(60),
                memorySandbox: makeSandbox(pressure: .warning, capturedAt: t0.addingTimeInterval(60))
            )
        )
        XCTAssertEqual(firstFire.map(\.trigger), [.memoryPressureEscalation])

        // Staying `.warning` 15 minutes later must NOT re-trigger (edge-triggered).
        let steadyWarning = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_000),
                memorySandbox: makeSandbox(pressure: .warning, capturedAt: t0.addingTimeInterval(1_000))
            )
        )
        XCTAssertTrue(steadyWarning.isEmpty)

        // Escalate `.warning` -> `.critical` after cooldown -> fires!
        let criticalFire = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_060),
                memorySandbox: makeSandbox(pressure: .critical, capturedAt: t0.addingTimeInterval(1_060))
            )
        )
        XCTAssertEqual(criticalFire.map(\.trigger), [.memoryPressureEscalation])

        // Recover to `.normal` and bounce back to `.warning` within 5 minutes -> suppressed by 10-min cooldown!
        _ = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_200),
                memorySandbox: makeSandbox(pressure: .normal, capturedAt: t0.addingTimeInterval(1_200))
            )
        )
        let suppressed = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_360), // only 300s after 1_060
                memorySandbox: makeSandbox(pressure: .warning, capturedAt: t0.addingTimeInterval(1_360))
            )
        )
        XCTAssertTrue(suppressed.isEmpty)

        // Recover and re-escalate at exact 600s cooldown boundary -> fires!
        _ = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_600),
                memorySandbox: makeSandbox(pressure: .normal, capturedAt: t0.addingTimeInterval(1_600))
            )
        )
        let afterCooldown = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_660), // 600s after 1_060
                memorySandbox: makeSandbox(pressure: .warning, capturedAt: t0.addingTimeInterval(1_660))
            )
        )
        XCTAssertEqual(afterCooldown.map(\.trigger), [.memoryPressureEscalation])
    }

    func testSwapSpikeChecksFourGiBFiveMinuteDeltaAndRespectsCooldown() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let recorder = IncidentFlightRecorder(storageURL: fileURL)
        let t0 = Date(timeIntervalSince1970: 1_700_010_000)

        // Baseline: 1 GiB swap
        let s0 = try await recorder.evaluate(
            IncidentTelemetrySample(sampledAt: t0, memorySandbox: makeSandbox(swapUsedBytes: 1 * giB, capturedAt: t0))
        )
        XCTAssertTrue(s0.isEmpty)

        // +4 GiB - 1 byte in 2 minutes -> below threshold
        let s1 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(120),
                memorySandbox: makeSandbox(swapUsedBytes: 5 * giB - 1, capturedAt: t0.addingTimeInterval(120))
            )
        )
        XCTAssertTrue(s1.isEmpty)

        // Exact +4 GiB within 3 minutes -> fires `.swapSpike`!
        let s2 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(180),
                memorySandbox: makeSandbox(swapUsedBytes: 5 * giB, capturedAt: t0.addingTimeInterval(180))
            )
        )
        XCTAssertEqual(s2.map(\.trigger), [.swapSpike])
        XCTAssertEqual(s2.first?.swapDelta5MinBytes, 4 * giB)

        // Flat plateau after cooldown expires -> window delta is 0 -> must NOT fire.
        let s3 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(800),
                memorySandbox: makeSandbox(swapUsedBytes: 5 * giB, capturedAt: t0.addingTimeInterval(800))
            )
        )
        XCTAssertTrue(s3.isEmpty)

        // Jump +5 GiB after > 5 minutes (301s gap with no sample inside window) -> outside 5-min window.
        let s4 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_101),
                memorySandbox: makeSandbox(swapUsedBytes: 10 * giB, capturedAt: t0.addingTimeInterval(1_101))
            )
        )
        XCTAssertTrue(s4.isEmpty)

        // Another +4.5 GiB within 2 minutes -> fires `.swapSpike` again!
        let s5 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_220),
                memorySandbox: makeSandbox(swapUsedBytes: 14 * giB + giB / 2, capturedAt: t0.addingTimeInterval(1_220))
            )
        )
        XCTAssertEqual(s5.map(\.trigger), [.swapSpike])
        XCTAssertEqual(s5.first?.swapDelta5MinBytes, 4 * giB + giB / 2)
    }

    func testThermalEscalationTriggersOnNinetyCelsiusOrSeriousCriticalState() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let recorder = IncidentFlightRecorder(storageURL: fileURL)
        let t0 = Date(timeIntervalSince1970: 1_700_020_000)

        // 89.9°C + `.fair` -> below threshold
        let cool = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0,
                memorySandbox: makeSandbox(capturedAt: t0),
                cpuTemperatureCelsius: 89.9,
                thermalState: .fair
            )
        )
        XCTAssertTrue(cool.isEmpty)

        // 90.0°C -> triggers `.thermalEscalation`
        let hot = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(10),
                memorySandbox: makeSandbox(capturedAt: t0.addingTimeInterval(10)),
                cpuTemperatureCelsius: 90.0,
                thermalState: .nominal,
                fanRPM: 4_200
            )
        )
        XCTAssertEqual(hot.map(\.trigger), [.thermalEscalation])
        XCTAssertEqual(hot.first?.cpuTemperatureCelsius, 90.0)
        XCTAssertEqual(hot.first?.fanRPM, 4_200)

        // Still hot 15 minutes later -> edge already high, must NOT re-trigger
        let stillHot = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(950),
                memorySandbox: makeSandbox(capturedAt: t0.addingTimeInterval(950)),
                cpuTemperatureCelsius: 95.0,
                thermalState: .serious
            )
        )
        XCTAssertTrue(stillHot.isEmpty)

        // Cool down then enter `.serious` without CPU temp sensor -> fires!
        _ = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_000),
                memorySandbox: makeSandbox(capturedAt: t0.addingTimeInterval(1_000)),
                cpuTemperatureCelsius: 70.0,
                thermalState: .nominal
            )
        )
        let serious = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(1_020),
                memorySandbox: makeSandbox(capturedAt: t0.addingTimeInterval(1_020)),
                cpuTemperatureCelsius: nil,
                thermalState: .serious
            )
        )
        XCTAssertEqual(serious.map(\.trigger), [.thermalEscalation])
        XCTAssertEqual(serious.first?.thermalState, .serious)
    }

    func testPerTriggerCooldownsOperateIndependently() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let recorder = IncidentFlightRecorder(storageURL: fileURL)
        let t0 = Date(timeIntervalSince1970: 1_700_030_000)

        _ = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0,
                memorySandbox: makeSandbox(pressure: .normal, swapUsedBytes: 0, capturedAt: t0),
                cpuTemperatureCelsius: 60,
                thermalState: .nominal
            )
        )

        // Memory pressure fires at t+30s
        let r1 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(30),
                memorySandbox: makeSandbox(pressure: .warning, swapUsedBytes: 1 * giB, capturedAt: t0.addingTimeInterval(30)),
                cpuTemperatureCelsius: 65,
                thermalState: .nominal
            )
        )
        XCTAssertEqual(r1.map(\.trigger), [.memoryPressureEscalation])

        // Thermal fires independently at t+60s
        let r2 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(60),
                memorySandbox: makeSandbox(pressure: .warning, swapUsedBytes: 1 * giB, capturedAt: t0.addingTimeInterval(60)),
                cpuTemperatureCelsius: 93,
                thermalState: .nominal
            )
        )
        XCTAssertEqual(r2.map(\.trigger), [.thermalEscalation])

        // Swap spike fires independently at t+90s
        let r3 = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(90),
                memorySandbox: makeSandbox(pressure: .warning, swapUsedBytes: 5 * giB, capturedAt: t0.addingTimeInterval(90)),
                cpuTemperatureCelsius: 93,
                thermalState: .nominal
            )
        )
        XCTAssertEqual(r3.map(\.trigger), [.swapSpike])
    }

    func testStrictRedactionEliminatesPathsCLIArgsAndSecretsAndCapsTopSixCulprits() throws {
        let syntheticKey = "sk" + "-secret123"
        let syntheticToken = "ghp" + "_secret999"
        let syntheticValue = "sk" + "-leakedvalue"
        let culprits: [IncidentCulpritProcess] = [
            .init(
                displayName: "/Users/alice/private/python3 --api-key=\(syntheticKey) /Users/alice/train.py",
                pid: 1,
                category: .localModelRuntime,
                physicalFootprintBytes: 9 * giB,
                cpuPercent: 120.5
            ),
            .init(
                displayName: "node --token \(syntheticToken) server.js",
                pid: 2,
                category: .agentAndMCPStack,
                physicalFootprintBytes: 8 * giB,
                cpuPercent: 45.0
            ),
            .init(
                displayName: "OPENAI_API_KEY=\(syntheticValue)",
                pid: 3,
                category: .generalApps,
                physicalFootprintBytes: 7 * giB,
                cpuPercent: 10.0
            ),
            .init(
                displayName: "/Applications/LM Studio.app/Contents/MacOS/LM Studio",
                pid: 4,
                category: .localModelRuntime,
                physicalFootprintBytes: 6 * giB
            ),
            .init(
                displayName: "Google Chrome Helper (Renderer)",
                pid: 5,
                category: .generalApps,
                physicalFootprintBytes: 5 * giB
            ),
            .init(
                displayName: "OrbStack Helper",
                pid: 6,
                category: .containersAndVMs,
                physicalFootprintBytes: 4 * giB
            ),
            // 7th culprit (smallest) must be trimmed to Top 6
            .init(
                displayName: "SmallApp",
                pid: 7,
                category: .generalApps,
                physicalFootprintBytes: 1 * giB
            )
        ]

        let snapshot = IncidentSnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_700_040_000),
            trigger: .memoryPressureEscalation,
            triggerSummary: "Alert from /Users/alice/secret.sh --token superSecretVal https://user:pass@internal.local/api",
            totalPhysicalBytes: 64 * giB,
            memoryBreakdown: IncidentMemoryBreakdown(sandbox: makeSandbox()),
            memoryPressureLevel: .critical,
            swapUsedBytes: 6 * giB,
            swapDelta5MinBytes: 4 * giB,
            cpuTemperatureCelsius: 92.5,
            thermalState: .serious,
            fanRPM: 3_800,
            topCulprits: culprits,
            activeModelNames: [
                "/Users/alice/Models/secret-model.gguf",
                "~/Models/local.bin",
                "file:///Users/alice/model",
                "https://token:abc@example.com/model",
                "model --api-key sk-999",
                "mlx-community/Qwen2.5-32B-Instruct-4bit",
                "qwen2.5:14b"
            ],
            orphanMCPCount: 3
        )

        XCTAssertEqual(snapshot.topCulprits.count, 6)
        XCTAssertFalse(snapshot.topCulprits.contains { $0.pid == 7 })
        XCTAssertEqual(snapshot.topCulprits[0].displayName, "python3")
        XCTAssertEqual(snapshot.topCulprits[1].displayName, "node")
        XCTAssertEqual(snapshot.topCulprits[2].displayName, "<redacted>")
        XCTAssertEqual(snapshot.topCulprits[3].displayName, "LM Studio")
        XCTAssertEqual(snapshot.topCulprits[4].displayName, "Google Chrome Helper (Renderer)")
        XCTAssertEqual(
            snapshot.activeModelNames,
            ["mlx-community/Qwen2.5-32B-Instruct-4bit", "qwen2.5:14b"]
        )

        let data = try snapshot.encodedJSONData()
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("/Users/alice"))
        XCTAssertFalse(json.contains(syntheticKey))
        XCTAssertFalse(json.contains(syntheticToken))
        XCTAssertFalse(json.contains(syntheticValue))
        XCTAssertFalse(json.contains("superSecretVal"))
        XCTAssertFalse(json.contains("user:pass"))
        XCTAssertFalse(json.contains("train.py"))
        XCTAssertFalse(json.contains("executablePath"))
    }

    func testWorstCaseIncidentSnapshotAlwaysSerializesUnderEightKilobytes() throws {
        let longCJKName = String(repeating: "模型进程", count: 30)
        let longCJKModel = String(repeating: "通义千问", count: 40)
        let culprits = (1...12).map { index in
            IncidentCulpritProcess(
                displayName: "p\(index)-\(longCJKName)",
                pid: Int32(index),
                category: .localModelRuntime,
                physicalFootprintBytes: Int64(index) * giB,
                cpuPercent: 99.9
            )
        }
        let models = (1...15).map { "m\($0)-\(longCJKModel)" }

        let snapshot = IncidentSnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_700_050_000),
            trigger: .thermalEscalation,
            triggerSummary: String(repeating: "高温与内存压力告警摘要", count: 40),
            totalPhysicalBytes: 128 * giB,
            memoryBreakdown: IncidentMemoryBreakdown(sandbox: makeSandbox()),
            memoryPressureLevel: .critical,
            swapUsedBytes: 12 * giB,
            swapDelta5MinBytes: 6 * giB,
            cpuTemperatureCelsius: 98.4,
            thermalState: .critical,
            fanRPM: 5_800,
            topCulprits: culprits,
            activeModelNames: models,
            orphanMCPCount: 9
        )

        let data = try snapshot.encodedJSONData()
        XCTAssertLessThan(data.count, IncidentSnapshot.maximumSerializedBytes)
        XCTAssertEqual(snapshot.topCulprits.count, IncidentSnapshot.maximumCulpritCount)
        XCTAssertEqual(snapshot.activeModelNames.count, IncidentSnapshot.maximumActiveModelCount)
    }

    func testFIFOCapAtFiftyAtomicPersistenceReloadAndClear() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let recorder = IncidentFlightRecorder(storageURL: fileURL)
        let base = Date(timeIntervalSince1970: 1_700_100_000)

        // Generate 55 thermal escalation incidents spaced 15 minutes apart.
        for index in 0..<55 {
            let coolAt = base.addingTimeInterval(Double(index) * 900)
            let hotAt = coolAt.addingTimeInterval(60)
            _ = try await recorder.evaluate(
                IncidentTelemetrySample(
                    sampledAt: coolAt,
                    memorySandbox: makeSandbox(capturedAt: coolAt),
                    cpuTemperatureCelsius: 60.0,
                    thermalState: .nominal
                )
            )
            let fired = try await recorder.evaluate(
                IncidentTelemetrySample(
                    sampledAt: hotAt,
                    memorySandbox: makeSandbox(capturedAt: hotAt),
                    cpuTemperatureCelsius: 92.0,
                    thermalState: .serious,
                    orphanMCPCount: index
                )
            )
            XCTAssertEqual(fired.count, 1)
        }

        let inMemory = await recorder.currentSnapshots()
        XCTAssertEqual(inMemory.count, 50)
        // FIFO eviction dropped indices 0..4, leaving 5..54
        XCTAssertEqual(inMemory.first?.orphanMCPCount, 5)
        XCTAssertEqual(inMemory.last?.orphanMCPCount, 54)

        // Reload via fresh recorder instance & static read-only load
        let freshRecorder = IncidentFlightRecorder(storageURL: fileURL)
        let reloaded = try await freshRecorder.load()
        XCTAssertEqual(reloaded, inMemory)
        XCTAssertEqual(try IncidentFlightRecorder.load(from: fileURL), inMemory)

        // Clear removes persisted file and empties recorder state
        try await freshRecorder.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        let afterClear = try await freshRecorder.load()
        XCTAssertEqual(afterClear, [])
        let latest = await freshRecorder.latestSnapshot()
        XCTAssertNil(latest)
    }

    func testNonFiniteNumbersSanitizeCleanlyAndDataPathMatchesContract() throws {
        let snapshot = IncidentSnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_700_060_000),
            trigger: .thermalEscalation,
            triggerSummary: "温度读数测试",
            totalPhysicalBytes: 32 * giB,
            memoryBreakdown: IncidentMemoryBreakdown(sandbox: makeSandbox()),
            memoryPressureLevel: .normal,
            swapUsedBytes: -500,
            swapDelta5MinBytes: -100,
            cpuTemperatureCelsius: .nan,
            thermalState: .critical,
            fanRPM: .infinity,
            topCulprits: [
                .init(
                    displayName: "Worker",
                    pid: 42,
                    category: .generalApps,
                    physicalFootprintBytes: -10,
                    cpuPercent: .nan
                )
            ],
            orphanMCPCount: -3
        )

        XCTAssertNil(snapshot.cpuTemperatureCelsius)
        XCTAssertNil(snapshot.fanRPM)
        XCTAssertNil(snapshot.topCulprits.first?.cpuPercent)
        XCTAssertEqual(snapshot.swapUsedBytes, 0)
        XCTAssertEqual(snapshot.swapDelta5MinBytes, 0)
        XCTAssertEqual(snapshot.orphanMCPCount, 0)

        let data = try snapshot.encodedJSONData()
        XCTAssertFalse(data.isEmpty)

        XCTAssertEqual(
            CleanNestDataPaths.incidentSnapshots().lastPathComponent,
            "incident-snapshots.json"
        )
    }

    func testQuietBackgroundPreGateTracksSwapAndTriggersExactEscalationEdge() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let recorder = IncidentFlightRecorder(storageURL: fileURL)
        let t0 = Date(timeIntervalSince1970: 1_700_100_000)

        let fire0 = await recorder.recordQuietSampleIfNoTrigger(
            sampledAt: t0,
            pressureLevel: .normal,
            swapUsedBytes: 1 * giB,
            cpuTemperatureCelsius: 48,
            thermalState: .nominal
        )
        XCTAssertFalse(fire0)

        // Quiet 4.5 GiB swap jump within 5m returns true without consuming the edge
        let t1 = t0.addingTimeInterval(60)
        let fire1 = await recorder.recordQuietSampleIfNoTrigger(
            sampledAt: t1,
            pressureLevel: .warning,
            swapUsedBytes: 6 * giB,
            cpuTemperatureCelsius: 52,
            thermalState: .nominal
        )
        XCTAssertTrue(fire1)

        // Subsequent full evaluate captures both memoryPressureEscalation & swapSpike
        let captured = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t1,
                memorySandbox: makeSandbox(pressure: .warning, swapUsedBytes: 6 * giB, capturedAt: t1),
                cpuTemperatureCelsius: 52,
                thermalState: .nominal
            )
        )
        XCTAssertEqual(Set(captured.map(\.trigger)), [.memoryPressureEscalation, .swapSpike])
    }

    func testThermalSummaryLocalizesThermalStateAndHealsLegacyRawNominalText() async throws {
        let fileURL = makeTemporaryFileURL()
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        let recorder = IncidentFlightRecorder(storageURL: fileURL)
        let t0 = Date(timeIntervalSince1970: 1_700_200_000)

        _ = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0,
                memorySandbox: makeSandbox(capturedAt: t0),
                cpuTemperatureCelsius: 55.0,
                thermalState: .nominal
            )
        )
        let fired = try await recorder.evaluate(
            IncidentTelemetrySample(
                sampledAt: t0.addingTimeInterval(30),
                memorySandbox: makeSandbox(capturedAt: t0.addingTimeInterval(30)),
                cpuTemperatureCelsius: 91.1,
                thermalState: .nominal
            )
        )
        XCTAssertEqual(fired.count, 1)
        XCTAssertEqual(fired.first?.triggerSummary, "CPU 瞬时峰值 91.1°C（未触发系统降频）")
        XCTAssertFalse(fired.first?.triggerSummary.contains("nominal") ?? true)

        // Legacy persisted snapshot text healing
        let healed = IncidentSummaryNormalizer.humanized("CPU 温度达 91.1°C (热状态: nominal)")
        XCTAssertEqual(healed, "CPU 温度达 91.1°C （未触发系统降频）")
        XCTAssertFalse(healed.contains("nominal"))
    }
}

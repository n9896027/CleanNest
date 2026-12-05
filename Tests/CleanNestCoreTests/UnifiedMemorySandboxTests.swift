import Foundation
import XCTest
@testable import CleanNestCore

final class UnifiedMemorySandboxTests: XCTestCase {
    private let giB = UnifiedMemorySandboxCalculator.giB

    func testMutuallyExclusiveBucketingAndPIDDeduplication() {
        let total = 64 * giB
        let processes: [MemorySandboxProcessInput] = [
            // PID 0 kernel_task must be excluded from user-space buckets
            .init(pid: 0, name: "kernel_task", physicalFootprintBytes: 10 * giB),
            // Local model PID also listed in agentPIDs -> must belong ONLY to localModelRuntime
            .init(pid: 101, name: "ollama", executablePath: "/usr/local/bin/ollama", physicalFootprintBytes: 12 * giB),
            // Duplicate PID 101 with smaller footprint -> must be deduplicated, never double-counted
            .init(pid: 101, name: "ollama", executablePath: "/usr/local/bin/ollama", physicalFootprintBytes: 2 * giB),
            // Explicit agent PID
            .init(pid: 201, name: "node", executablePath: "/opt/homebrew/bin/node", physicalFootprintBytes: 3 * giB),
            // Heuristic VM
            .init(pid: 301, name: "com.apple.Virtualization.VirtualMachine", physicalFootprintBytes: 4 * giB),
            // General app
            .init(pid: 401, name: "Safari", applicationName: "Safari", physicalFootprintBytes: 5 * giB)
        ]

        let snapshot = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: total,
            wiredBytes: 5 * giB,
            compressedBytes: 3 * giB,
            processes: processes,
            localModelPIDs: [101],
            agentPIDs: [101, 201],
            swapUsedBytes: 1 * giB,
            swapTotalBytes: 4 * giB,
            pressureLevel: .normal,
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        XCTAssertEqual(snapshot.kernelWiredAndCompressedBytes, 8 * giB)
        XCTAssertEqual(snapshot.wiredBytes, 5 * giB)
        XCTAssertEqual(snapshot.compressedBytes, 3 * giB)
        XCTAssertEqual(snapshot.localModelRuntimeBytes, 12 * giB)
        XCTAssertEqual(snapshot.agentAndMCPBytes, 3 * giB)
        XCTAssertEqual(snapshot.containersAndVMsBytes, 4 * giB)
        XCTAssertEqual(snapshot.generalAppsBytes, 5 * giB)
        XCTAssertEqual(snapshot.totalUsedBytes, 32 * giB)
        XCTAssertEqual(snapshot.freeAndReclaimableBytes, 32 * giB)
        XCTAssertEqual(snapshot.overlapClampedBytes, 0)
        XCTAssertLessThanOrEqual(snapshot.totalUsedBytes, snapshot.totalPhysicalBytes)
        XCTAssertEqual(
            snapshot.buckets.reduce(0) { $0 + $1.bytes },
            snapshot.totalPhysicalBytes
        )
        XCTAssertEqual(snapshot.bucket(for: .localModelRuntime)?.processCount, 1)
        XCTAssertEqual(snapshot.bucket(for: .agentAndMCPStack)?.processCount, 1)
        XCTAssertEqual(snapshot.bucket(for: .containersAndVMs)?.processCount, 1)
        XCTAssertEqual(snapshot.bucket(for: .generalApps)?.processCount, 1)
    }

    func testHeuristicBucketClassificationDistinguishesModelsAgentsVMsAndApps() {
        let modelCases: [MemorySandboxProcessInput] = [
            .init(pid: 1, name: "ollama_llama_server", physicalFootprintBytes: 1),
            .init(pid: 2, name: "omlx", executablePath: "/opt/homebrew/bin/omlx", physicalFootprintBytes: 1),
            .init(pid: 3, name: "LM Studio", applicationName: "LM Studio", physicalFootprintBytes: 1),
            .init(pid: 4, name: "llama-server", physicalFootprintBytes: 1),
            .init(pid: 5, name: "python3", executablePath: "/Users/dev/.mlx-env/bin/python3", physicalFootprintBytes: 1)
        ]
        for input in modelCases {
            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.classifyBucket(process: input),
                .localModelRuntime,
                "Expected localModelRuntime for \(input.name)"
            )
        }

        let vmCases: [MemorySandboxProcessInput] = [
            .init(pid: 10, name: "com.apple.Virtualization.VirtualMachine", physicalFootprintBytes: 1),
            .init(pid: 11, name: "Claude VM", applicationName: "Claude", physicalFootprintBytes: 1),
            .init(pid: 12, name: "OrbStack Helper", applicationName: "OrbStack", physicalFootprintBytes: 1),
            .init(pid: 13, name: "com.docker.backend", applicationName: "Docker Desktop", physicalFootprintBytes: 1),
            .init(pid: 14, name: "qemu-system-aarch64", physicalFootprintBytes: 1)
        ]
        for input in vmCases {
            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.classifyBucket(process: input),
                .containersAndVMs,
                "Expected containersAndVMs for \(input.name)"
            )
        }

        let agentCases: [MemorySandboxProcessInput] = [
            .init(pid: 20, name: "Claude Helper (Renderer)", applicationName: "Claude", physicalFootprintBytes: 1),
            .init(pid: 21, name: "Cursor", applicationName: "Cursor", physicalFootprintBytes: 1),
            .init(pid: 22, name: "codex", physicalFootprintBytes: 1),
            .init(pid: 23, name: "mcp-server-filesystem", physicalFootprintBytes: 1),
            .init(pid: 24, name: "CleanNestMCP", physicalFootprintBytes: 1)
        ]
        for input in agentCases {
            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.classifyBucket(process: input),
                .agentAndMCPStack,
                "Expected agentAndMCPStack for \(input.name)"
            )
        }

        let generalCases: [MemorySandboxProcessInput] = [
            .init(pid: 30, name: "Safari", applicationName: "Safari", physicalFootprintBytes: 1),
            .init(pid: 31, name: "Xcode", applicationName: "Xcode", physicalFootprintBytes: 1),
            .init(pid: 32, name: "python3", executablePath: "/usr/bin/python3", physicalFootprintBytes: 1),
            .init(pid: 33, name: "node", executablePath: "/opt/homebrew/bin/node", physicalFootprintBytes: 1)
        ]
        for input in generalCases {
            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.classifyBucket(process: input),
                .generalApps,
                "Expected generalApps for \(input.name)"
            )
        }
    }

    func testOverlappingProcessFootprintsClampProportionallyToPhysicalTotal() {
        let total = 32 * giB
        // Kernel uses 12 GiB -> remaining budget is 20 GiB.
        // Raw user process footprints total 40 GiB (2x remaining budget).
        let processes: [MemorySandboxProcessInput] = [
            .init(pid: 10, name: "ollama", physicalFootprintBytes: 20 * giB),
            .init(pid: 20, name: "Claude", applicationName: "Claude", physicalFootprintBytes: 8 * giB),
            .init(pid: 30, name: "OrbStack", applicationName: "OrbStack", physicalFootprintBytes: 4 * giB),
            .init(pid: 40, name: "Safari", applicationName: "Safari", physicalFootprintBytes: 8 * giB)
        ]

        let snapshot = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: total,
            wiredBytes: 6 * giB,
            compressedBytes: 6 * giB,
            processes: processes
        )

        XCTAssertEqual(snapshot.kernelWiredAndCompressedBytes, 12 * giB)
        XCTAssertEqual(snapshot.localModelRuntimeBytes, 10 * giB)
        XCTAssertEqual(snapshot.agentAndMCPBytes, 4 * giB)
        XCTAssertEqual(snapshot.containersAndVMsBytes, 2 * giB)
        XCTAssertEqual(snapshot.generalAppsBytes, 4 * giB)
        XCTAssertEqual(snapshot.totalUsedBytes, total)
        XCTAssertEqual(snapshot.freeAndReclaimableBytes, 0)
        XCTAssertEqual(snapshot.overlapClampedBytes, 20 * giB)
        XCTAssertEqual(snapshot.safeModelHeadroomBytes, 0)
        // Even if models unload (freeing 10 GiB), safety reserve is 6 GiB -> 4 GiB headroom.
        XCTAssertEqual(snapshot.headroomIfModelsUnloadedBytes, 4 * giB)
        for bucket in snapshot.buckets {
            XCTAssertTrue(bucket.shareOfTotal.isFinite)
            XCTAssertGreaterThanOrEqual(bucket.shareOfTotal, 0)
            XCTAssertLessThanOrEqual(bucket.shareOfTotal, 1)
        }
    }

    func testExtremeKernelOverlapAndZeroPhysicalMemoryStayFiniteAndClamped() {
        let clamped = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 16 * giB,
            wiredBytes: 12 * giB,
            compressedBytes: 12 * giB,
            processes: [.init(pid: 5, name: "Safari", physicalFootprintBytes: 4 * giB)]
        )
        XCTAssertEqual(clamped.kernelWiredAndCompressedBytes, 16 * giB)
        XCTAssertEqual(clamped.wiredBytes, 8 * giB)
        XCTAssertEqual(clamped.compressedBytes, 8 * giB)
        XCTAssertEqual(clamped.generalAppsBytes, 0)
        XCTAssertEqual(clamped.totalUsedBytes, 16 * giB)
        XCTAssertEqual(clamped.freeAndReclaimableBytes, 0)
        XCTAssertEqual(clamped.overlapClampedBytes, 12 * giB)

        let zero = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 0,
            wiredBytes: 0,
            compressedBytes: 0,
            processes: []
        )
        XCTAssertEqual(zero.totalPhysicalBytes, 0)
        XCTAssertEqual(zero.safetyReserveBytes, 0)
        XCTAssertEqual(zero.safeModelHeadroomBytes, 0)
        XCTAssertEqual(zero.headroomIfModelsUnloadedBytes, 0)
        XCTAssertEqual(zero.usedPercent, 0)
        XCTAssertTrue(zero.usedPercent.isFinite)
        XCTAssertTrue(zero.modelFitAssessments.allSatisfy { $0.currentVerdict == .insufficient })
    }

    func testSafetyReserveFormulaMatchesMaxOfSixGiBOrFifteenPercent() {
        XCTAssertEqual(UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: 16 * giB), 6 * giB)
        XCTAssertEqual(UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: 24 * giB), 6 * giB)
        XCTAssertEqual(UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: 32 * giB), 6 * giB)
        XCTAssertEqual(UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: 36 * giB), 6 * giB)

        let reserve64 = UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: 64 * giB)
        XCTAssertEqual(reserve64, Int64((Double(64 * giB) * 0.15).rounded(.down)))

        let reserve128 = UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: 128 * giB)
        XCTAssertEqual(reserve128, Int64((Double(128 * giB) * 0.15).rounded(.down)))
    }

    func testSafeModelHeadroomAndUnloadedHeadroomDriveModelFitVerdicts() {
        let total = 64 * giB
        let processes: [MemorySandboxProcessInput] = [
            .init(pid: 101, name: "ollama", physicalFootprintBytes: 20 * giB),
            .init(pid: 201, name: "Claude", applicationName: "Claude", physicalFootprintBytes: 4 * giB),
            .init(pid: 301, name: "OrbStack", applicationName: "OrbStack", physicalFootprintBytes: 2 * giB),
            .init(pid: 401, name: "Xcode", applicationName: "Xcode", physicalFootprintBytes: 6 * giB)
        ]

        let snapshot = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: total,
            wiredBytes: 5 * giB,
            compressedBytes: 3 * giB,
            processes: processes
        )

        let reserve = UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: total)
        // Used = 8 + 20 + 4 + 2 + 6 = 40 GiB; reserve = 9.6 GiB -> current headroom = 14.4 GiB
        XCTAssertEqual(snapshot.safeModelHeadroomBytes, total - (40 * giB) - reserve)
        // Unloaded non-model used = 20 GiB -> unloaded headroom = 34.4 GiB
        XCTAssertEqual(snapshot.headroomIfModelsUnloadedBytes, total - (20 * giB) - reserve)

        let assessment14B = try? XCTUnwrap(snapshot.modelFitAssessments.first { $0.tier == .q4_14B })
        XCTAssertEqual(assessment14B?.currentVerdict, .comfortable)
        XCTAssertEqual(assessment14B?.verdictIfModelsUnloaded, .comfortable)

        let assessment32B = try? XCTUnwrap(snapshot.modelFitAssessments.first { $0.tier == .q4_32B })
        XCTAssertEqual(assessment32B?.currentVerdict, .insufficient)
        XCTAssertEqual(assessment32B?.verdictIfModelsUnloaded, .comfortable)
        XCTAssertEqual(assessment32B?.verdict(unloadingCurrentModels: false), .insufficient)
        XCTAssertEqual(assessment32B?.verdict(unloadingCurrentModels: true), .comfortable)

        let assessment70B = try? XCTUnwrap(snapshot.modelFitAssessments.first { $0.tier == .q4_70B })
        XCTAssertEqual(assessment70B?.currentVerdict, .insufficient)
        XCTAssertEqual(assessment70B?.verdictIfModelsUnloaded, .insufficient)

        XCTAssertEqual(snapshot.highestComfortableTier, .q4_14B)
        XCTAssertEqual(snapshot.highestComfortableTierIfUnloaded, .q4_32B)
    }

    func testAllModelFitTiersAndVerdictBoundaryTransitions() {
        let expectedGiB: [(ModelFitTier, Double)] = [
            (.q4_3B, 2.5),
            (.q4_7B, 5.5),
            (.q4_14B, 9.5),
            (.q4_32B, 20.5),
            (.q4_70B, 42.0),
            (.q4_120B, 72.0)
        ]

        XCTAssertEqual(ModelFitTier.allCases.count, expectedGiB.count)
        for (tier, expected) in expectedGiB {
            XCTAssertEqual(tier.estimatedGiB, expected, accuracy: 0.0001)
            XCTAssertEqual(tier.estimatedFootprintBytes, Int64(expected * Double(giB)))

            let required = tier.estimatedFootprintBytes
            let comfortable = tier.comfortableThresholdBytes
            XCTAssertGreaterThan(comfortable, required)

            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.verdict(for: tier, availableHeadroomBytes: required - 1),
                .insufficient
            )
            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.verdict(for: tier, availableHeadroomBytes: required),
                .tight
            )
            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.verdict(for: tier, availableHeadroomBytes: comfortable - 1),
                .tight
            )
            XCTAssertEqual(
                UnifiedMemorySandboxCalculator.verdict(for: tier, availableHeadroomBytes: comfortable),
                .comfortable
            )
        }
    }

    func testLiveSampleProducesBoundedSnapshotAndCodableRoundTrip() throws {
        let capturedAt = Date(timeIntervalSince1970: 1_735_689_600)
        let snapshot = UnifiedMemorySandboxCalculator.sample(capturedAt: capturedAt)

        XCTAssertGreaterThan(snapshot.totalPhysicalBytes, 0)
        XCTAssertEqual(snapshot.buckets.count, MemorySandboxBucketKind.allCases.count)
        XCTAssertEqual(snapshot.usedBuckets.count, 5)
        XCTAssertEqual(snapshot.modelFitAssessments.count, ModelFitTier.allCases.count)
        XCTAssertLessThanOrEqual(snapshot.totalUsedBytes, snapshot.totalPhysicalBytes)
        XCTAssertEqual(
            snapshot.totalUsedBytes + snapshot.freeAndReclaimableBytes,
            snapshot.totalPhysicalBytes
        )
        XCTAssertGreaterThanOrEqual(snapshot.headroomIfModelsUnloadedBytes, snapshot.safeModelHeadroomBytes)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(UnifiedMemorySandboxSnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
    }

    func testAppleSiliconMetalWiredMemoryIsNotDoubleCountedAgainstKernelBucket() throws {
        let total = 128 * giB
        let reserve = UnifiedMemorySandboxCalculator.safetyReserveBytes(forTotalPhysicalBytes: total)
        let processes: [MemorySandboxProcessInput] = [
            .init(
                pid: 42_415,
                name: "mlx-serve",
                executablePath: "/Users/example/.mlx-serve/bin/mlx-serve",
                physicalFootprintBytes: 71 * giB,
                wiredBytes: 70 * giB
            ),
            .init(
                pid: 901,
                name: "Safari",
                applicationName: "Safari",
                physicalFootprintBytes: 13 * giB,
                wiredBytes: 1 * giB
            )
        ]

        let snapshot = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: total,
            wiredBytes: 77 * giB,
            compressedBytes: 2 * giB,
            processes: processes,
            localModelPIDs: [42_415],
            pressureLevel: .normal,
            systemUsedBytes: 101 * giB
        )

        XCTAssertEqual(snapshot.totalUsedBytes, 101 * giB)
        XCTAssertEqual(snapshot.localModelRuntimeBytes, 71 * giB)
        XCTAssertEqual(snapshot.generalAppsBytes, 13 * giB)
        XCTAssertEqual(snapshot.freeAndReclaimableBytes, 27 * giB)
        XCTAssertEqual(snapshot.safeModelHeadroomBytes, total - (101 * giB) - reserve)
        XCTAssertGreaterThan(snapshot.safeModelHeadroomBytes, 7 * giB)
        XCTAssertEqual(snapshot.highestComfortableTier, .q4_7B)
        XCTAssertEqual(snapshot.highestComfortableTierIfUnloaded, .q4_70B)
    }
}

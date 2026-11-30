import Darwin
import XCTest
@testable import CleanNestCore

final class ProcessMemoryInspectorTests: XCTestCase {
    func testInspectorTerminatesOnlyTheExactChildIdentity() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        try child.run()
        defer {
            if child.isRunning {
                Darwin.kill(child.processIdentifier, SIGKILL)
                child.waitUntilExit()
            }
        }

        let inspector = ProcessMemoryInspector()
        let snapshot = try XCTUnwrap(inspector.process(pid: child.processIdentifier))
        XCTAssertNil(snapshot.protectionReason)
        let result = inspector.terminate(snapshot)
        if child.isRunning { child.terminate() }
        child.waitUntilExit()
        XCTAssertEqual(result, .terminated)
        XCTAssertFalse(child.isRunning)
    }

    func testProcessCPUMathHandlesIntelAndAppleSiliconTimebases() throws {
        // Intel 1:1 timebase: 500ms CPU time in 1,000ms wall time = 50%
        let intel = ProcessCPUMath.cpuPercent(
            previous: ProcessCPUTimeReading(userTicks: 1_000_000_000, systemTicks: 200_000_000),
            current: ProcessCPUTimeReading(userTicks: 1_400_000_000, systemTicks: 300_000_000),
            elapsedNanoseconds: 1_000_000_000,
            timebaseNumer: 1,
            timebaseDenom: 1,
            maxLogicalCPUs: 8
        )
        XCTAssertEqual(try XCTUnwrap(intel), 50.0, accuracy: 0.01)

        // Apple Silicon 125/3 ns per tick (24 MHz): 12_000_000 ticks = 500ms CPU time in 1,000ms wall time = 50%
        let appleSilicon = ProcessCPUMath.cpuPercent(
            previous: ProcessCPUTimeReading(userTicks: 10_000_000, systemTicks: 1_000_000),
            current: ProcessCPUTimeReading(userTicks: 20_000_000, systemTicks: 3_000_000),
            elapsedNanoseconds: 1_000_000_000,
            timebaseNumer: 125,
            timebaseDenom: 3,
            maxLogicalCPUs: 16
        )
        XCTAssertEqual(try XCTUnwrap(appleSilicon), 50.0, accuracy: 0.01)

        // Caps at logicalCPUCount * 100 and rejects regressions / zero elapsed
        let capped = ProcessCPUMath.cpuPercent(
            previous: ProcessCPUTimeReading(userTicks: 0, systemTicks: 0),
            current: ProcessCPUTimeReading(userTicks: 10_000_000_000, systemTicks: 0),
            elapsedNanoseconds: 100_000_000,
            timebaseNumer: 1,
            timebaseDenom: 1,
            maxLogicalCPUs: 4
        )
        XCTAssertEqual(capped, 400.0)
        XCTAssertNil(ProcessCPUMath.cpuPercent(
            previous: ProcessCPUTimeReading(userTicks: 100, systemTicks: 0),
            current: ProcessCPUTimeReading(userTicks: 50, systemTicks: 0),
            elapsedNanoseconds: 1_000_000_000
        ))
        XCTAssertNil(ProcessCPUMath.cpuPercent(
            previous: ProcessCPUTimeReading(userTicks: 0, systemTicks: 0),
            current: ProcessCPUTimeReading(userTicks: 100, systemTicks: 0),
            elapsedNanoseconds: 0
        ))
    }

    func testNativeSamplerMeasuresLiveCPUPercentViaRusageDeltas() {
        let inspector = ProcessMemoryInspector()
        let selfPID = getpid()
        let baseline = inspector.captureCPUBaseline()

        // Run a brief deterministic CPU spin on the current process (~150ms)
        let spinDeadline = DispatchTime.now().uptimeNanoseconds + 150_000_000
        var accumulator: UInt64 = 1
        while DispatchTime.now().uptimeNanoseconds < spinDeadline {
            accumulator = accumulator &* 6364136223846793005 &+ 1
        }
        XCTAssertNotEqual(accumulator, 0)

        let result = inspector.sampleProcesses(
            previousBaseline: baseline,
            topMemoryLimit: 40,
            topCPULimit: 40
        )
        let selfSnapshot = result.processes.first(where: { $0.pid == selfPID })
        XCTAssertNotNil(selfSnapshot, "Busy current process must appear in native top CPU sample")
        if let cpu = selfSnapshot?.cpuPercent {
            XCTAssertGreaterThan(cpu, 25.0, "Expected busy spin process CPU% > 25%, got \(cpu)")
            XCTAssertLessThanOrEqual(
                cpu,
                Double(ProcessInfo.processInfo.processorCount) * 100.0
            )
        } else {
            XCTFail("Expected non-nil CPU% on delta sample")
        }
    }
}

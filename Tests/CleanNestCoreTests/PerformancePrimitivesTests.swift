import CryptoKit
import Foundation
import XCTest
@testable import CleanNestCore

final class PerformancePrimitivesTests: XCTestCase {
    func testFastNormalizedMatchesStandardizedFileURLAcrossCommonAndEdgePaths() {
        let samples = [
            "/",
            "//",
            "///Users///example//Library/Caches",
            "/Users/example/Library/Caches",
            "/Users/example/Library/Caches/",
            "/Users/example/Documents/示例项目/CleanNest",
            "/Users/example/./Library/../Library/Application Support/CleanNest",
            "/var/folders/zz/zyxvpxvq6csfxvn_n0000000000000/T/sample.tmp",
            "/tmp/cleannest-fast-norm-check",
            "/etc/hosts",
            "/Applications/CleanNest.app/Contents/MacOS/CleanNest",
            "/System/Volumes/Data/Users/example/.codex/skills"
        ]

        for sample in samples {
            let expected = URL(fileURLWithPath: sample).standardizedFileURL.path
            let actual = CleanNestPath.fastNormalized(sample)
            XCTAssertEqual(actual, expected, "Mismatch for path: \(sample)")
        }
    }

    func testSHA256HexMatchesReferenceFormatting() {
        let payloads: [Data] = [
            Data(),
            Data("CleanNest 0.12.5".utf8),
            Data((0...255).map(UInt8.init)),
            Data(repeating: 0xAB, count: 4096)
        ]

        for payload in payloads {
            let digest = SHA256.hash(data: payload)
            let expected = digest.map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(CleanNestHex.sha256(digest), expected)
            XCTAssertEqual(CleanNestHex.sha256(payload), expected)
            XCTAssertEqual(expected.count, 64)
        }
    }

    func testCleanupActivityPreflightIndexMatchesDirectValidationAndTieBreaking() {
        let records = [
            AgentWorkspaceOpenFile(processID: 420, commandName: "helper-b", path: "/Users/test/Library/Caches/App/db.sqlite"),
            AgentWorkspaceOpenFile(processID: 105, commandName: "helper-a", path: "/Users/test/Library/Caches/App/db.sqlite"),
            AgentWorkspaceOpenFile(processID: 310, commandName: "reader", path: "/Users/test/Library/Caches/App-Other/lock"),
            AgentWorkspaceOpenFile(processID: 512, commandName: "editor", path: "/Users/test/Downloads/archive.zip")
        ]
        let snapshot = AgentWorkspaceOpenFileProbe.Result(
            records: records,
            succeeded: true,
            diagnostic: "fixture: complete open-file table"
        )
        let index = CleanupActivityPreflight.Index(snapshot: snapshot)

        let probes = [
            URL(fileURLWithPath: "/Users/test/Library/Caches/App"),
            URL(fileURLWithPath: "/Users/test/Library/Caches/App/db.sqlite"),
            URL(fileURLWithPath: "/Users/test/Library/Caches/App/subdir"),
            URL(fileURLWithPath: "/Users/test/Library/Caches/Ap"),
            URL(fileURLWithPath: "/Users/test/Downloads/archive.zip"),
            URL(fileURLWithPath: "/Users/test/Downloads/unused.dmg")
        ]

        for url in probes {
            let indexedError = capturePreflightError { try index.validate(target: url) }
            let directError = capturePreflightError {
                try CleanupActivityPreflight.validate(target: url, snapshot: snapshot)
            }
            XCTAssertEqual(indexedError, directError, "Preflight mismatch for \(url.path)")
        }

        // Deterministic tie-breaking: lowest PID on the earliest sorted path wins.
        let parentError = capturePreflightError {
            try index.validate(target: URL(fileURLWithPath: "/Users/test/Library/Caches/App"))
        }
        XCTAssertEqual(
            parentError,
            .activeFile(
                path: "/Users/test/Library/Caches/App/db.sqlite",
                processName: "helper-a",
                processID: 105
            )
        )

        // Fail-closed parity when inventory is unavailable.
        let unavailable = CleanupActivityPreflight.Index(
            snapshot: AgentWorkspaceOpenFileProbe.Result(
                records: [],
                succeeded: false,
                diagnostic: "lsof timed out"
            )
        )
        let unavailableError = capturePreflightError {
            try unavailable.validate(target: URL(fileURLWithPath: "/Users/test/Downloads/unused.dmg"))
        }
        XCTAssertEqual(unavailableError, .probeUnavailable(diagnostic: "lsof timed out"))
    }

    func testFormattingBytesConcurrentConsistency() async {
        let values: [Int64] = [0, 512, 4_096, 1_048_576, 1_073_741_824, 42_949_672_960]
        let baseline = values.map(CleanNestFormatting.bytes)

        await withTaskGroup(of: [String].self) { group in
            for _ in 0..<16 {
                group.addTask {
                    values.map(CleanNestFormatting.bytes)
                }
            }
            for await result in group {
                XCTAssertEqual(result, baseline)
            }
        }
    }

    private func capturePreflightError(_ work: () throws -> Void) -> CleanupActivityError? {
        do {
            try work()
            return nil
        } catch let error as CleanupActivityError {
            return error
        } catch {
            XCTFail("Unexpected error: \(error)")
            return nil
        }
    }
}

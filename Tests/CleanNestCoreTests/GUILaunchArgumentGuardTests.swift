import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class GUILaunchArgumentGuardTests: XCTestCase {
    private let expectedCLIPath = "/Applications/CleanNest.app/Contents/Helpers/cleannest"

    // MARK: - Pure Guard: Rejections (10 CLI Verbs + 5 Common CLI Flags)

    func testRejectsAllTenKnownCLIVerbsIndividually() {
        let expectedVerbs = [
            "status",
            "ports",
            "orphans",
            "doctor",
            "containers",
            "advisor",
            "scan",
            "ade",
            "version",
            "help"
        ]
        XCTAssertEqual(GUILaunchArgumentGuard.cliVerbs, CleanNestCLIParser.supportedVerbs)
        XCTAssertEqual(CleanNestCLIParser.supportedVerbs, Set(expectedVerbs))
        XCTAssertEqual(GUILaunchArgumentGuard.cliVerbs, Set(expectedVerbs))

        for verb in expectedVerbs {
            XCTAssertNoThrow(
                try CleanNestCLIParser.parse([verb]),
                "Every guarded CLI verb '\(verb)' must stay aligned with CleanNestCLIParser"
            )
            let decision = GUILaunchArgumentGuard.evaluate(arguments: ["CleanNest", verb])
            guard case .reject(let rejection) = decision else {
                XCTFail("Expected CLI verb '\(verb)' to be rejected, got \(decision)")
                continue
            }
            XCTAssertEqual(rejection.matchedToken, verb)
            XCTAssertEqual(rejection.matchKind, .cliVerb)
            XCTAssertEqual(rejection.exitCode, 64)
            XCTAssertEqual(rejection.exitCode, Int32(EX_USAGE))
            XCTAssertTrue(
                rejection.stderrMessage.contains(expectedCLIPath),
                "Expected stderr message for '\(verb)' to point to \(expectedCLIPath)"
            )
            XCTAssertTrue(rejection.stderrMessage.contains("'\(verb)'"))
        }
    }

    func testRejectsCLIVerbsWithSubargumentsAndLeadingSystemTokens() {
        let cases: [(args: [String], expectedToken: String)] = [
            (["CleanNest", "status", "--json"], "status"),
            (["CleanNest", "ports", "--port", "3000", "--worktrees-only", "--json"], "ports"),
            (["CleanNest", "ade", "scan"], "ade"),
            (["CleanNest", "scan", "--dry-run", "--json"], "scan"),
            (["CleanNest", "help", "status"], "help"),
            (["CleanNest", "version", "--json"], "version"),
            (["CleanNest", "-psn_0_12345", "status"], "status"),
            (["CleanNest", "-psn_0_987654", "doctor", "--json"], "doctor"),
            (["CleanNest", "-AppleLanguages", "(en)", "status"], "status"),
            (["CleanNest", "-NSDocumentRevisionsDebugMode", "YES", "orphans"], "orphans"),
            (["CleanNest", "--dry-run", "scan"], "scan"),
            (["CleanNest", "--worktrees-only", "ports"], "ports"),
            (["CleanNest", "--lan-only", "ports"], "ports"),
            (["CleanNest", "--quiet", "status"], "status")
        ]

        for testCase in cases {
            let decision = GUILaunchArgumentGuard.evaluate(arguments: testCase.args)
            guard case .reject(let rejection) = decision else {
                XCTFail("Expected \(testCase.args) to be rejected")
                continue
            }
            XCTAssertEqual(rejection.matchedToken, testCase.expectedToken, "Args: \(testCase.args)")
            XCTAssertEqual(rejection.matchKind, .cliVerb, "Args: \(testCase.args)")
            XCTAssertEqual(rejection.exitCode, 64)
            XCTAssertTrue(rejection.stderrMessage.contains(expectedCLIPath))
        }
    }

    func testRejectsAllFiveCommonCLIFlags() {
        let expectedFlags = ["--help", "-h", "--version", "-v", "--json", "--fast"]
        XCTAssertEqual(GUILaunchArgumentGuard.cliFlags, Set(expectedFlags))

        for flag in expectedFlags {
            let decision = GUILaunchArgumentGuard.evaluate(arguments: ["CleanNest", flag])
            guard case .reject(let rejection) = decision else {
                XCTFail("Expected CLI flag '\(flag)' to be rejected, got \(decision)")
                continue
            }
            XCTAssertEqual(rejection.matchedToken, flag)
            XCTAssertEqual(rejection.matchKind, .cliFlag)
            XCTAssertEqual(rejection.exitCode, 64)
            XCTAssertTrue(rejection.stderrMessage.contains(expectedCLIPath))
            XCTAssertTrue(rejection.stderrMessage.contains("'\(flag)'"))
        }
    }

    func testRejectsCommonCLIFlagsEvenAfterSystemOrGUIFlags() {
        let cases: [(args: [String], expectedToken: String)] = [
            (["CleanNest", "-psn_0_12345", "--help"], "--help"),
            (["CleanNest", "-AppleLanguages", "(zh-Hans)", "--version"], "--version"),
            (["CleanNest", "-AppleLanguages", "--json"], "--json"),
            (["CleanNest", "-SomeFlag", "-h"], "-h"),
            (["CleanNest", "--menubar-only", "--help"], "--help"),
            (["CleanNest", "--json", "status"], "--json")
        ]

        for testCase in cases {
            let decision = GUILaunchArgumentGuard.evaluate(arguments: testCase.args)
            guard case .reject(let rejection) = decision else {
                XCTFail("Expected \(testCase.args) to be rejected")
                continue
            }
            XCTAssertEqual(rejection.matchedToken, testCase.expectedToken, "Args: \(testCase.args)")
            XCTAssertEqual(rejection.matchKind, .cliFlag, "Args: \(testCase.args)")
            XCTAssertEqual(rejection.exitCode, 64)
            XCTAssertTrue(rejection.stderrMessage.contains(expectedCLIPath))
        }
    }

    // MARK: - Pure Guard: Allowances (GUI, LaunchServices, AppKit/Cocoa, UI Regression, Non-Whitelist)

    func testAllowsEmptyAndExecutableOnlyArguments() {
        XCTAssertEqual(GUILaunchArgumentGuard.evaluate(arguments: []), .allow)
        XCTAssertEqual(
            GUILaunchArgumentGuard.evaluate(arguments: ["/Applications/CleanNest.app/Contents/MacOS/CleanNest"]),
            .allow
        )
        // Must ignore argv[0] even if its basename happens to match a CLI verb.
        XCTAssertEqual(GUILaunchArgumentGuard.evaluate(arguments: ["status"]), .allow)
        XCTAssertEqual(GUILaunchArgumentGuard.evaluate(arguments: ["--help"]), .allow)
    }

    func testAllowsLegitimateGUILaunchAndCocoaSystemArguments() {
        let allowedCases: [[String]] = [
            // macOS LaunchServices process serial number
            ["CleanNest", "-psn_0_12345"],
            // CleanNestLoginItem & scripts/measure-idle-footprint.sh
            ["CleanNest", "--menubar-only"],
            ["CleanNest", "-psn_0_12345", "--menubar-only"],
            ["CleanNest", "--menubar-only", "-psn_0_12345"],
            // Xcode / AppKit / Cocoa debug defaults
            ["CleanNest", "-NSDocumentRevisionsDebugMode", "YES"],
            ["CleanNest", "-NSDocumentRevisionsDebugMode", "YES", "--menubar-only"],
            ["CleanNest", "-NSConstraintBasedLayoutVisualizeMutuallyExclusiveConstraints", "YES"],
            // scripts/capture-ui-regression.sh real UI snapshot launch arguments
            ["CleanNest", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"],
            ["CleanNest", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"],
            ["CleanNest", "-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW"],
            ["CleanNest", "-psn_0_12345", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--menubar-only"]
        ]

        for args in allowedCases {
            XCTAssertEqual(
                GUILaunchArgumentGuard.evaluate(arguments: args),
                .allow,
                "Expected legitimate GUI arguments to be allowed: \(args)"
            )
        }
    }

    func testAllowsOptionValuesThatCoincidentallyMatchCLIVerbs() {
        let allowedCases: [[String]] = [
            // Cocoa -Key <value> where <value> matches a CLI verb
            ["CleanNest", "-AppleLanguages", "status"],
            ["CleanNest", "-AppleLocale", "help"],
            ["CleanNest", "-NSDocumentRevisionsDebugMode", "YES"],
            ["CleanNest", "-NSDocumentRevisionsDebugMode", "doctor"],
            // Inline double-dash options (--flag=<value>) do not leak their value as a positional verb
            ["CleanNest", "--demo-tab=doctor"],
            ["CleanNest", "--snapshot-page=status"],
            // Explicit known GUI flag present alongside positional word
            ["CleanNest", "--menubar-only", "status"],
            ["CleanNest", "status", "--menubar-only"],
            // Option terminator --
            ["CleanNest", "--", "status"],
            ["CleanNest", "--", "--help"]
        ]

        for args in allowedCases {
            XCTAssertEqual(
                GUILaunchArgumentGuard.evaluate(arguments: args),
                .allow,
                "Expected option value / guarded GUI arguments to be allowed: \(args)"
            )
        }
    }

    func testAllowsSimilarNonWhitelistTokensAndFilePaths() {
        let allowedCases: [[String]] = [
            ["CleanNest", "--helpful"],
            ["CleanNest", "statuses"],
            ["CleanNest", "--json-path", "/tmp/report.json"],
            ["CleanNest", "--json=true"],
            ["CleanNest", "-version"],
            ["CleanNest", "-help"],
            ["CleanNest", "STATUS"],
            ["CleanNest", "--HELP"],
            ["CleanNest", "/tmp/status"],
            ["CleanNest", "/Users/example/document.txt"],
            ["CleanNest", "/Users/example/document.txt", "status"],
            ["CleanNest", "-"]
        ]

        for args in allowedCases {
            XCTAssertEqual(
                GUILaunchArgumentGuard.evaluate(arguments: args),
                .allow,
                "Expected non-whitelist arguments to be allowed: \(args)"
            )
        }
    }

    // MARK: - Live Binary Subprocess Integration Tests (Fail-Fast CLI Arguments Only)

    func testCleanNestBinaryFailsFastWithExit64ForCLIVerbsAndFlags() throws {
        let executableURL = try builtCleanNestExecutableURL()
        let cases: [(args: [String], expectedToken: String)] = [
            (["status"], "status"),
            (["status", "--json"], "status"),
            (["--help"], "--help"),
            (["--json"], "--json"),
            (["-v"], "-v")
        ]

        for testCase in cases {
            let result = try runCleanNestSubprocess(executableURL: executableURL, arguments: testCase.args)
            XCTAssertFalse(
                result.timedOut,
                "CleanNest binary timed out for args \(testCase.args); it must fail fast before NSApplication starts"
            )
            XCTAssertEqual(
                result.terminationReason,
                .exit,
                "Expected normal exit for args \(testCase.args)"
            )
            XCTAssertEqual(
                result.exitCode,
                64,
                "Expected exit(64) for args \(testCase.args), stderr: \(result.stderr)"
            )
            XCTAssertTrue(
                result.stdout.isEmpty,
                "Expected empty stdout for args \(testCase.args), got: \(result.stdout)"
            )
            XCTAssertTrue(
                result.stderr.contains(expectedCLIPath),
                "Expected stderr to reference \(expectedCLIPath) for args \(testCase.args), got: \(result.stderr)"
            )
            XCTAssertTrue(
                result.stderr.contains("'\(testCase.expectedToken)'"),
                "Expected stderr to identify matched token '\(testCase.expectedToken)', got: \(result.stderr)"
            )
        }
    }

    // MARK: - Subprocess Helpers

    private struct SubprocessResult {
        let exitCode: Int32
        let terminationReason: Process.TerminationReason?
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    /// Locates the `CleanNest` GUI executable built alongside the test bundle.
    /// Note: This subprocess test relies on full-package `swift test` building the `CleanNest`
    /// product into the same build products directory; building only the `CleanNestCoreTests`
    /// scheme or running with `--skip-build` may fail to find the binary or hit a stale copy.
    private func builtCleanNestExecutableURL() throws -> URL {
        let fileManager = FileManager.default
        var candidateDirectories: [URL] = [
            Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        ]
        for bundle in Bundle.allBundles where bundle.bundlePath.hasSuffix(".xctest") {
            candidateDirectories.append(bundle.bundleURL.deletingLastPathComponent())
        }

        for directory in candidateDirectories {
            let executable = directory.appendingPathComponent("CleanNest", isDirectory: false)
            if fileManager.isExecutableFile(atPath: executable.path) {
                return executable
            }
        }

        throw NSError(
            domain: "GUILaunchArgumentGuardTests",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "Could not locate built CleanNest executable in \(candidateDirectories.map(\.path))"
            ]
        )
    }

    private func runCleanNestSubprocess(
        executableURL: URL,
        arguments: [String],
        timeoutSeconds: Int = 5
    ) throws -> SubprocessResult {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let stdoutReadHandle = stdoutPipe.fileHandleForReading
        let stderrReadHandle = stderrPipe.fileHandleForReading
        let stdoutWriteHandle = stdoutPipe.fileHandleForWriting
        let stderrWriteHandle = stderrPipe.fileHandleForWriting

        var parentWriteEndsClosed = false
        let closeParentWriteEnds = {
            guard !parentWriteEndsClosed else { return }
            parentWriteEndsClosed = true
            try? stdoutWriteHandle.close()
            try? stderrWriteHandle.close()
        }
        defer {
            closeParentWriteEnds()
            try? stdoutReadHandle.close()
            try? stderrReadHandle.close()
        }

        let exitedSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            exitedSemaphore.signal()
        }

        try process.run()
        closeParentWriteEnds()

        final class PipeAccumulator: @unchecked Sendable {
            private let lock = NSLock()
            private var stdoutStorage = Data()
            private var stderrStorage = Data()

            func setStdout(_ data: Data) {
                lock.lock()
                stdoutStorage = data
                lock.unlock()
            }

            func setStderr(_ data: Data) {
                lock.lock()
                stderrStorage = data
                lock.unlock()
            }

            func snapshot() -> (stdout: Data, stderr: Data) {
                lock.lock()
                defer { lock.unlock() }
                return (stdoutStorage, stderrStorage)
            }
        }
        let accumulator = PipeAccumulator()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer {
                try? stdoutReadHandle.close()
                readGroup.leave()
            }
            accumulator.setStdout(stdoutReadHandle.readDataToEndOfFile())
        }

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer {
                try? stderrReadHandle.close()
                readGroup.leave()
            }
            accumulator.setStderr(stderrReadHandle.readDataToEndOfFile())
        }

        let waitResult = exitedSemaphore.wait(timeout: .now() + .seconds(timeoutSeconds))
        var timedOut = (waitResult == .timedOut)
        if timedOut {
            process.terminate()
            if exitedSemaphore.wait(timeout: .now() + .seconds(1)) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exitedSemaphore.wait(timeout: .now() + .seconds(1))
            }
        }

        let exitCode: Int32
        let terminationReason: Process.TerminationReason?
        if !process.isRunning {
            exitCode = process.terminationStatus
            terminationReason = process.terminationReason
        } else {
            timedOut = true
            exitCode = -1
            terminationReason = nil
        }

        _ = readGroup.wait(timeout: .now() + .seconds(2))
        let captured = accumulator.snapshot()

        return SubprocessResult(
            exitCode: exitCode,
            terminationReason: terminationReason,
            stdout: String(decoding: captured.stdout, as: UTF8.self),
            stderr: String(decoding: captured.stderr, as: UTF8.self),
            timedOut: timedOut
        )
    }
}

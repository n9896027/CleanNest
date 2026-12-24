import Foundation
import XCTest
import CleanNestCore

final class ReleaseScriptTests: XCTestCase {
    private func runFixture(_ group: String) async throws {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ReleaseFixtures/offline.py")
        let result = try await CommandRunner().run(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-O", "-I", script.path, group],
            environment: ["PYTHONOPTIMIZE": "1"], timeout: 240)
        XCTAssertEqual(result.exitCode, 0, result.standardOutput + result.standardError)
        XCTAssertTrue(result.standardOutput.contains(group + " OK"), result.standardError)
    }

    func testReleaseScriptInputsSharedSignerSamplesAndStrictChecksums() async throws {
        try await runFixture("gates")
    }

    // Exercise the real local-build branch without building an app or consulting a keychain.
    private func checkAutomaticIdentity(listed: String, status: Int, expected: String) async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("build.sh")
        let build = try String(contentsOf: url, encoding: .utf8)
        let start = try XCTUnwrap(build.range(of: #"if [[ "${CLEANNEST_CODESIGN_IDENTITY+x}" == "x" ]]; then"#))
        let end = try XCTUnwrap(build.range(of: "\nfi\n", range: start.upperBound..<build.endIndex))
        let branch = build[start.lowerBound..<end.upperBound]
        let script = #"""
        set -euo pipefail
        PREFERRED_SIGNING_IDENTITY=Fixture
        security() {
            [[ "$*" == "find-identity -v -p codesigning" ]] || return 2
            printf '"%s"\n' "$LISTED"
            # Exceed the pipe buffer after the first line, even when it matched.
            printf '%262144s\n' ''
            return "$STATUS"
        }
        grep() { /usr/bin/grep "$@"; }
        \#(branch)
        printf '%s\n' "$SIGN_IDENTITY"
        """#
        let result = try await CommandRunner().run(
            executable: URL(fileURLWithPath: "/usr/bin/env"),
            arguments: ["-i", "PATH=/dev/null", "LISTED=\(listed)", "STATUS=\(status)", "/bin/bash", "-c", script],
            timeout: 15)
        XCTAssertEqual(result.exitCode, 0, result.standardError)
        XCTAssertEqual(result.standardOutput, expected + "\n", result.standardError)
    }

    func testLocalBuildSelectsExactIdentityBeforeLongOutput() async throws {
        try await checkAutomaticIdentity(listed: "Fixture", status: 0, expected: "Fixture")
    }

    func testLocalBuildRejectsIdentityWithExtraSuffix() async throws {
        try await checkAutomaticIdentity(listed: "Fixture Other", status: 0, expected: "-")
    }

    func testLocalBuildRejectsMatchingIdentityFromFailedProducer() async throws {
        try await checkAutomaticIdentity(listed: "Fixture", status: 7, expected: "-")
    }

    func testReleaseCandidateSnapshotProvenanceAndLateGitChanges() async throws {
        try await runFixture("archive")
    }

    func testReleaseMirrorEveryPutGetCompareFailureAndConditionalRecovery() async throws {
        try await runFixture("mirror")
    }

    func testLivecheckTransitionsAndRejectionDiagnostics() async throws {
        try await runFixture("livecheck")
    }

    func testCodesignTestRequirementInlinePrefixRegression() async throws {
        try await runFixture("codesign_requirement")
    }

    func testMetalShaderLibraryBuildAndPkgPayloadGates() async throws {
        try await runFixture("metallib")
    }
}

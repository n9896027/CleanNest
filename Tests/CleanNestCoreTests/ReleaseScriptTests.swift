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
}

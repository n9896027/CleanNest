import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class AutomationPrecheckAdvisorTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-AutomationPrecheck-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    // MARK: - 1. Constant Path & Three JSON Envelopes + Canary Zero-Leak

    func testFixedOrcaPathAndThreeJSONEnvelopesWithCanaryZeroLeak() async throws {
        XCTAssertEqual(
            AutomationPrecheckAdvisor.orcaExecutablePath,
            "/Applications/Orca.app/Contents/Resources/bin/orca"
        )

        let canary = "CANARY_ORCA_PROMPT_DO_NOT_LEAK_8a2f"
        let itemJSON = """
        {
          "id": "auto_hourly_gated",
          "name": "Hourly Triage",
          "enabled": true,
          "rrule": "FREQ=HOURLY",
          "precheck": { "command": "check-queue --token \(canary)", "timeoutSeconds": 60 },
          "prompt": "Secret prompt body \(canary)"
        }
        """

        let payloads: [String] = [
            "[\(itemJSON)]",
            "{\"automations\": [\(itemJSON)]}",
            "{\"result\": {\"automations\": [\(itemJSON)]}}"
        ]

        for payload in payloads {
            let data = Data(payload.utf8)
            let advisor = AutomationPrecheckAdvisor(inventoryProvider: { .data(data) })
            let report = await advisor.audit()

            XCTAssertEqual(report.availability, .available)
            XCTAssertEqual(report.findings.count, 1)
            XCTAssertEqual(report.missingPrecheckCount, 0)

            let finding = try XCTUnwrap(report.findings.first)
            XCTAssertEqual(finding.id, "auto_hourly_gated")
            XCTAssertEqual(finding.displayName, "Hourly Triage")
            XCTAssertEqual(finding.minimumIntervalSeconds, 3_600)
            XCTAssertEqual(finding.state, .gated)
            XCTAssertTrue(finding.reasons.isEmpty)

            let encoded = try String(decoding: JSONEncoder().encode(report), as: UTF8.self)
            XCTAssertFalse(encoded.contains(canary), "prompt / precheck.command canary must never leak")
        }
    }

    // MARK: - 2. Full Schedule Matrix (RRULE, Cron, Event/Once, Precheck Shapes, Disabled)

    func testScheduleEvaluationMatrix() async throws {
        let canary = "CANARY_ORCA_PROMPT_DO_NOT_LEAK_8a2f"
        let json = """
        {
          "result": {
            "automations": [
              { "id": "a01_min15", "name": "Every 15m", "enabled": true, "rrule": "FREQ=MINUTELY;INTERVAL=15", "precheck": null, "prompt": "\(canary)" },
              { "id": "a02_hourly", "name": "Hourly", "enabled": true, "rrule": "RRULE:FREQ=HOURLY", "precheck": "", "prompt": "\(canary)" },
              { "id": "a03_hourly_gated_str", "name": "Hourly Str Gate", "enabled": true, "rrule": "FREQ=HOURLY", "precheck": "/usr/local/bin/gate.sh", "prompt": "\(canary)" },
              { "id": "a04_hourly_dict_empty", "name": "Hourly Empty Cmd", "enabled": true, "rrule": "FREQ=HOURLY", "precheck": { "command": "   " }, "prompt": "\(canary)" },
              { "id": "a05_hourly_dict_ok", "name": "Hourly Dict Gate", "enabled": true, "rrule": "FREQ=HOURLY", "precheck": { "command": "git status --porcelain" }, "prompt": "\(canary)" },
              { "id": "a06_hourly2", "name": "Every 2h", "enabled": true, "rrule": "FREQ=HOURLY;INTERVAL=2", "precheck": null },
              { "id": "a07_daily_adjacent", "name": "Daily 9 & 10", "enabled": true, "rrule": "FREQ=DAILY;BYHOUR=9,10;BYMINUTE=0", "precheck": null },
              { "id": "a08_daily_midnight", "name": "Daily Midnight Wrap", "enabled": true, "rrule": "FREQ=DAILY;BYHOUR=23,0;BYMINUTE=30,15", "precheck": null },
              { "id": "a09_weekly", "name": "Weekly", "enabled": true, "rrule": "FREQ=WEEKLY", "precheck": null },
              { "id": "a10_cron_30m", "name": "Cron 30m", "enabled": true, "rrule": "*/30 * * * *", "precheck": null },
              { "id": "a11_cron_1h", "name": "Cron 1h", "enabled": true, "rrule": "0 * * * *", "precheck": null },
              { "id": "a12_cron_daily", "name": "Cron Daily", "enabled": true, "rrule": "0 10 * * *", "precheck": null },
              { "id": "a13_unknown", "name": "Weird Schedule", "enabled": true, "rrule": "every full moon", "precheck": null },
              { "id": "a14_event_on", "name": "Event Triggered", "enabled": true, "on": [{"event": "pr.opened"}], "rrule": null },
              { "id": "a15_once", "name": "One Shot", "enabled": true, "once": {"by": "2026-12-31T00:00:00Z"}, "rrule": null },
              { "id": "a16_disabled", "name": "Disabled Hourly", "enabled": false, "rrule": "FREQ=HOURLY", "precheck": null }
            ]
          }
        }
        """

        let report = await AutomationPrecheckAdvisor(inventoryProvider: { .data(Data(json.utf8)) }).audit()
        XCTAssertEqual(report.availability, .available)

        let byID = Dictionary(uniqueKeysWithValues: report.findings.map { ($0.id, $0) })

        XCTAssertEqual(byID["a01_min15"]?.minimumIntervalSeconds, 900)
        XCTAssertEqual(byID["a01_min15"]?.state, .missingPrecheck)

        XCTAssertEqual(byID["a02_hourly"]?.minimumIntervalSeconds, 3_600)
        XCTAssertEqual(byID["a02_hourly"]?.state, .missingPrecheck)

        XCTAssertEqual(byID["a03_hourly_gated_str"]?.minimumIntervalSeconds, 3_600)
        XCTAssertEqual(byID["a03_hourly_gated_str"]?.state, .gated)

        XCTAssertEqual(byID["a04_hourly_dict_empty"]?.state, .missingPrecheck)
        XCTAssertEqual(byID["a05_hourly_dict_ok"]?.state, .gated)

        XCTAssertEqual(byID["a06_hourly2"]?.minimumIntervalSeconds, 7_200)
        XCTAssertEqual(byID["a06_hourly2"]?.state, .notApplicable)

        XCTAssertEqual(byID["a07_daily_adjacent"]?.minimumIntervalSeconds, 3_600)
        XCTAssertEqual(byID["a07_daily_adjacent"]?.state, .missingPrecheck)

        // 23:15, 23:30, 00:15, 00:30 -> min cyclic gap is 15 min = 900s
        XCTAssertEqual(byID["a08_daily_midnight"]?.minimumIntervalSeconds, 900)
        XCTAssertEqual(byID["a08_daily_midnight"]?.state, .missingPrecheck)

        XCTAssertEqual(byID["a09_weekly"]?.minimumIntervalSeconds, 604_800)
        XCTAssertEqual(byID["a09_weekly"]?.state, .notApplicable)

        XCTAssertEqual(byID["a10_cron_30m"]?.minimumIntervalSeconds, 1_800)
        XCTAssertEqual(byID["a10_cron_30m"]?.state, .missingPrecheck)

        XCTAssertEqual(byID["a11_cron_1h"]?.minimumIntervalSeconds, 3_600)
        XCTAssertEqual(byID["a11_cron_1h"]?.state, .missingPrecheck)

        XCTAssertEqual(byID["a12_cron_daily"]?.minimumIntervalSeconds, 86_400)
        XCTAssertEqual(byID["a12_cron_daily"]?.state, .notApplicable)

        XCTAssertNil(byID["a13_unknown"]?.minimumIntervalSeconds)
        XCTAssertEqual(byID["a13_unknown"]?.state, .uncertain)
        XCTAssertEqual(byID["a13_unknown"]?.reasons, [.unrecognizedSchedule])

        XCTAssertNil(byID["a14_event_on"]?.minimumIntervalSeconds)
        XCTAssertEqual(byID["a14_event_on"]?.state, .notApplicable)

        XCTAssertNil(byID["a15_once"]?.minimumIntervalSeconds)
        XCTAssertEqual(byID["a15_once"]?.state, .notApplicable)

        XCTAssertEqual(byID["a16_disabled"]?.minimumIntervalSeconds, 3_600)
        XCTAssertEqual(byID["a16_disabled"]?.state, .notApplicable)

        // Missing count: a01, a02, a04, a07, a08, a10, a11 = 7
        XCTAssertEqual(report.missingPrecheckCount, 7)

        let encoded = try String(decoding: JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains(canary))
    }

    // MARK: - 3. Executable Trust Checks & Subprocess Failure Boundaries

    func testExecutableTrustChecks() throws {
        // Missing path -> .orcaNotInstalled
        let missingPath = tempDir.appendingPathComponent("missing-orca").path
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(atPath: missingPath),
            .orcaNotInstalled
        )

        // Trusted regular executable (0o755, owned by current user) -> nil (trusted)
        let goodBin = tempDir.appendingPathComponent("good-orca")
        try Data("#!/bin/sh\necho '[]'\n".utf8).write(to: goodBin)
        XCTAssertEqual(Darwin.chmod(goodBin.path, 0o755), 0)
        XCTAssertNil(AutomationPrecheckAdvisor.checkExecutableTrust(atPath: goodBin.path))

        // Symlink executable -> .untrustedExecutable
        let symBin = tempDir.appendingPathComponent("sym-orca")
        try FileManager.default.createSymbolicLink(at: symBin, withDestinationURL: goodBin)
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(atPath: symBin.path),
            .untrustedExecutable
        )

        // Group-writable (0o775) -> .untrustedExecutable
        let writableBin = tempDir.appendingPathComponent("group-writable-orca")
        try Data("#!/bin/sh\necho '[]'\n".utf8).write(to: writableBin)
        XCTAssertEqual(Darwin.chmod(writableBin.path, 0o775), 0)
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(atPath: writableBin.path),
            .untrustedExecutable
        )
    }

    func testSubprocessBoundariesNonZeroTimeoutInvalidJSONAndOversizedStdout() async throws {
        // 1) Non-zero exit -> .commandFailed
        let failingScript = try makeExecutableScript(name: "fail.sh", body: "#!/bin/sh\nexit 2\n")
        let failResult = await AutomationPrecheckAdvisor.fetchInventoryFromFixedExecutable(
            executablePath: failingScript.path,
            arguments: [],
            timeout: 2.0,
            maximumStdoutBytes: 1_048_576
        )
        XCTAssertEqual(failResult, .unavailable(.commandFailed))

        // 2) Timeout -> .commandFailed
        let slowScript = try makeExecutableScript(name: "slow.sh", body: "#!/bin/sh\nsleep 5\n")
        let timeoutResult = await AutomationPrecheckAdvisor.fetchInventoryFromFixedExecutable(
            executablePath: slowScript.path,
            arguments: [],
            timeout: 0.25,
            maximumStdoutBytes: 1_048_576
        )
        XCTAssertEqual(timeoutResult, .unavailable(.commandFailed))

        // 3) Stdout > cap -> .malformedOutput
        let noisyScript = try makeExecutableScript(
            name: "noisy.sh",
            body: "#!/bin/sh\nhead -c 2048 /dev/zero | tr '\\0' 'a'\n"
        )
        let overflowResult = await AutomationPrecheckAdvisor.fetchInventoryFromFixedExecutable(
            executablePath: noisyScript.path,
            arguments: [],
            timeout: 2.0,
            maximumStdoutBytes: 512
        )
        XCTAssertEqual(overflowResult, .unavailable(.malformedOutput))

        // 4) Non-JSON stdout -> .malformedOutput via advisor
        let badJSONAdvisor = AutomationPrecheckAdvisor(inventoryProvider: {
            .data(Data("not valid json {{{".utf8))
        })
        let badJSONReport = await badJSONAdvisor.audit()
        XCTAssertEqual(badJSONReport.availability, .malformedOutput)
        XCTAssertTrue(badJSONReport.findings.isEmpty)

        // 5) Oversized data (> 1 MiB) injected directly -> .malformedOutput
        let hugeData = Data(repeating: UInt8(ascii: " "), count: AutomationPrecheckAdvisor.maximumStdoutBytes + 1)
        let hugeAdvisor = AutomationPrecheckAdvisor(inventoryProvider: { .data(hugeData) })
        let hugeReport = await hugeAdvisor.audit()
        XCTAssertEqual(hugeReport.availability, .malformedOutput)
    }

    // MARK: - 4. Template Sanitization & Zero Disk Side-Effects

    func testFingerprintGateTemplateSanitizesStateKeyAndPerformsZeroDiskWrites() throws {
        let beforeFiles = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)

        let maliciousKey = "../escape space; rm -rf / && $(id)"
        let script = AutomationPrecheckTemplate.fingerprintGate(stateKey: maliciousKey)

        // Only [A-Za-z0-9_-] survive in the state file key.
        XCTAssertTrue(script.contains("STATE_FILE=\"$STATE_DIR/escapespacerm-rfid.sha256\""))
        XCTAssertFalse(script.contains("__STATE_KEY__"))
        XCTAssertFalse(script.contains("../"))
        XCTAssertFalse(script.contains("; rm"))

        // Must contain skip branch (`exit 1`) and fail-open probe fallback (`exit 0`).
        XCTAssertTrue(script.contains("exit 1"))
        XCTAssertTrue(script.contains("probe failed, running anyway"))
        XCTAssertTrue(script.contains("exit 0"))

        // Completely invalid key falls back to "default".
        let fallbackScript = AutomationPrecheckTemplate.fingerprintGate(stateKey: "../ ; $()")
        XCTAssertTrue(fallbackScript.contains("STATE_FILE=\"$STATE_DIR/default.sha256\""))

        let afterFiles = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(beforeFiles, afterFiles)
    }

    // MARK: - Helpers

    private func makeExecutableScript(name: String, body: String) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try Data(body.utf8).write(to: url)
        XCTAssertEqual(Darwin.chmod(url.path, 0o755), 0)
        return url
    }
}

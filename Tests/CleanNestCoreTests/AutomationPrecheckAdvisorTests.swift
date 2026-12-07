import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class AutomationPrecheckAdvisorTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let trustedBase = Self.makeTrustedTempBaseDirectory()
        tempDir = trustedBase
            .appendingPathComponent("CleanNest-AutomationPrecheck-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        XCTAssertEqual(Darwin.chmod(tempDir.path, 0o700), 0)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            Self.restorePermissionsRecursively(at: tempDir)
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

        // Group-writable (0o775) leaf -> .untrustedExecutable
        let writableBin = tempDir.appendingPathComponent("group-writable-orca")
        try Data("#!/bin/sh\necho '[]'\n".utf8).write(to: writableBin)
        XCTAssertEqual(Darwin.chmod(writableBin.path, 0o775), 0)
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(atPath: writableBin.path),
            .untrustedExecutable
        )

        // Ancestor symlink -> .untrustedExecutable
        let realParent = tempDir.appendingPathComponent("real-parent", isDirectory: true)
        try FileManager.default.createDirectory(at: realParent, withIntermediateDirectories: true)
        XCTAssertEqual(Darwin.chmod(realParent.path, 0o755), 0)
        let nestedGoodBin = realParent.appendingPathComponent("orca")
        try Data("#!/bin/sh\necho '[]'\n".utf8).write(to: nestedGoodBin)
        XCTAssertEqual(Darwin.chmod(nestedGoodBin.path, 0o755), 0)
        XCTAssertNil(AutomationPrecheckAdvisor.checkExecutableTrust(atPath: nestedGoodBin.path))

        let symParent = tempDir.appendingPathComponent("sym-parent", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symParent, withDestinationURL: realParent)
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(atPath: symParent.appendingPathComponent("orca").path),
            .untrustedExecutable
        )

        // Group-writable / world-writable parent directory -> .untrustedExecutable
        let writableParent = tempDir.appendingPathComponent("writable-parent", isDirectory: true)
        try FileManager.default.createDirectory(at: writableParent, withIntermediateDirectories: true)
        let binInWritableParent = writableParent.appendingPathComponent("orca")
        try Data("#!/bin/sh\necho '[]'\n".utf8).write(to: binInWritableParent)
        XCTAssertEqual(Darwin.chmod(binInWritableParent.path, 0o755), 0)
        XCTAssertEqual(Darwin.chmod(writableParent.path, 0o775), 0)
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(atPath: binInWritableParent.path),
            .untrustedExecutable
        )
        XCTAssertEqual(Darwin.chmod(writableParent.path, 0o777), 0)
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(atPath: binInWritableParent.path),
            .untrustedExecutable
        )
        XCTAssertEqual(Darwin.chmod(writableParent.path, 0o755), 0)

        // Fake unsigned `.app` bundle with strict bundle signature requirement -> .untrustedExecutable
        let fakeAppBinDir = tempDir.appendingPathComponent("FakeOrca.app/Contents/Resources/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeAppBinDir, withIntermediateDirectories: true)
        for rel in ["FakeOrca.app", "FakeOrca.app/Contents", "FakeOrca.app/Contents/Resources", "FakeOrca.app/Contents/Resources/bin"] {
            XCTAssertEqual(Darwin.chmod(tempDir.appendingPathComponent(rel).path, 0o755), 0)
        }
        let fakeOrcaBin = fakeAppBinDir.appendingPathComponent("orca")
        try Data("#!/bin/sh\necho '[]'\n".utf8).write(to: fakeOrcaBin)
        XCTAssertEqual(Darwin.chmod(fakeOrcaBin.path, 0o755), 0)
        XCTAssertNil(
            AutomationPrecheckAdvisor.checkExecutableTrust(
                atPath: fakeOrcaBin.path,
                requireOrcaBundleSignature: false
            )
        )
        XCTAssertEqual(
            AutomationPrecheckAdvisor.checkExecutableTrust(
                atPath: fakeOrcaBin.path,
                requireOrcaBundleSignature: true
            ),
            .untrustedExecutable
        )

        // If real `/Applications/Orca.app` exists on this host, verify production SecStaticCode passes;
        // otherwise verify missing binary fails closed to `.orcaNotInstalled`.
        if FileManager.default.fileExists(atPath: AutomationPrecheckAdvisor.orcaExecutablePath) {
            XCTAssertNil(
                AutomationPrecheckAdvisor.checkExecutableTrust(
                    atPath: AutomationPrecheckAdvisor.orcaExecutablePath,
                    requireOrcaBundleSignature: true
                ),
                "Production SecStaticCode validation should pass on authentic /Applications/Orca.app"
            )
        } else {
            XCTAssertEqual(
                AutomationPrecheckAdvisor.checkExecutableTrust(
                    atPath: AutomationPrecheckAdvisor.orcaExecutablePath,
                    requireOrcaBundleSignature: true
                ),
                .orcaNotInstalled
            )
        }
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

        // Must use `mktemp`, cleanup `trap`, and atomic `mv -f` instead of fixed `.tmp`.
        XCTAssertTrue(script.contains("mktemp \"${STATE_FILE}.tmp.XXXXXXXXXX\""))
        XCTAssertTrue(script.contains("trap 'rm -f \"${TMP_FILE:-}\"' EXIT HUP INT TERM"))
        XCTAssertTrue(script.contains("mv -f \"$TMP_FILE\" \"$STATE_FILE\""))
        XCTAssertFalse(script.contains("> \"$STATE_FILE.tmp\""))

        // Completely invalid key falls back to "default".
        let fallbackScript = AutomationPrecheckTemplate.fingerprintGate(stateKey: "../ ; $()")
        XCTAssertTrue(fallbackScript.contains("STATE_FILE=\"$STATE_DIR/default.sha256\""))

        let afterFiles = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(beforeFiles, afterFiles)
    }

    // MARK: - 5. Arithmetic Overflow Defense (RRULE INTERVAL & Cron Step)

    func testRRuleIntervalAndCronStepOverflowFailClosedToUncertain() async {
        let pathologicalSchedules: [String] = [
            "FREQ=SECONDLY;INTERVAL=99999999999999999999999",
            "FREQ=MINUTELY;INTERVAL=9223372036854775807",
            "FREQ=HOURLY;INTERVAL=9223372036854775807",
            "FREQ=DAILY;INTERVAL=9223372036854775807",
            "FREQ=WEEKLY;INTERVAL=9223372036854775807",
            "FREQ=SECONDLY;INTERVAL=3153600001",
            "FREQ=MINUTELY;INTERVAL=0",
            "FREQ=MINUTELY;INTERVAL=-5",
            "1/9223372036854775807 * * * *",
            "*/9223372036854775807 * * * *",
            "0-59/9223372036854775807 * * * *",
            "*/99999999999999999999999 * * * *",
            "*/10001 * * * *"
        ]

        for schedule in pathologicalSchedules {
            XCTAssertNil(
                AutomationPrecheckAdvisor.minimumIntervalSeconds(forSchedule: schedule),
                "Overflowing or out-of-bounds schedule must return nil: \(schedule)"
            )
        }

        let items = pathologicalSchedules.enumerated().map { idx, sched in
            """
            { "id": "ovf_\(idx)", "name": "Overflow \(idx)", "enabled": true, "rrule": "\(sched)", "precheck": null }
            """
        }.joined(separator: ",")
        let payload = "[\(items)]"
        let report = await AutomationPrecheckAdvisor(inventoryProvider: { .data(Data(payload.utf8)) }).audit()
        XCTAssertEqual(report.availability, .available)
        XCTAssertEqual(report.findings.count, pathologicalSchedules.count)
        XCTAssertTrue(report.findings.allSatisfy { $0.state == .uncertain && $0.reasons == [.unrecognizedSchedule] })
    }

    // MARK: - 6. Parsing Edge Cases (`enabled == nil`, `FREQ=HOURLY;BYHOUR`, Precheck Object Without Command, In-Place Redaction)

    func testEnabledNilHourlyByHourPrecheckWithoutCommandAndInPlaceRedaction() async throws {
        let canaryPrompt = "CANARY_SECRET_PROMPT_ZERO_MAT_91aa"
        let canaryCmd = "CANARY_SECRET_PRECHECK_CMD_77bb"
        let json = """
        {
          "automations": [
            { "id": "e01_enabled_nil", "name": "Implicit Enabled", "rrule": "FREQ=HOURLY", "precheck": null, "prompt": "\(canaryPrompt)" },
            { "id": "e02_status_disabled", "name": "Status Disabled", "status": "disabled", "rrule": "FREQ=HOURLY", "precheck": null },
            { "id": "e03_hourly_byhour_9_17", "name": "Hourly 9 & 17", "enabled": true, "rrule": "FREQ=HOURLY;BYHOUR=9,17", "precheck": null },
            { "id": "e04_hourly_byhour_9", "name": "Hourly 9 Only", "enabled": true, "rrule": "FREQ=HOURLY;BYHOUR=9", "precheck": null },
            { "id": "e05_hourly_byhour_9_10", "name": "Hourly 9 & 10", "enabled": true, "rrule": "FREQ=HOURLY;BYHOUR=9,10", "precheck": null },
            { "id": "e06_hourly_byhour_interval2", "name": "Hourly Interval 2 ByHour", "enabled": true, "rrule": "FREQ=HOURLY;INTERVAL=2;BYHOUR=9,17", "precheck": null },
            { "id": "e07_precheck_timeout_only", "name": "Timeout Only Obj", "enabled": true, "rrule": "FREQ=HOURLY", "precheck": { "timeout": 30 } },
            { "id": "e08_precheck_empty_obj", "name": "Empty Obj", "enabled": true, "rrule": "FREQ=HOURLY", "precheck": {} },
            { "id": "e09_precheck_null_cmd", "name": "Null Cmd Obj", "enabled": true, "rrule": "FREQ=HOURLY", "precheck": { "command": null } },
            { "id": "e10_precheck_nested_prompt", "name": "Nested Prompt", "enabled": true, "rrule": "FREQ=HOURLY", "precheck": { "command": "run \(canaryCmd)" }, "prompt": { "system": "\(canaryPrompt)" } }
          ]
        }
        """

        // Direct in-place redaction verification on raw UTF-8 buffer.
        var rawBytes = Array(json.utf8)
        let originalLen = rawBytes.count
        let redactedOK = rawBytes.withUnsafeMutableBufferPointer { buf in
            AutomationPrecheckAdvisor.redactSensitiveJSONBytesInPlace(buf)
        }
        XCTAssertTrue(redactedOK)
        XCTAssertEqual(rawBytes.count, originalLen)
        let redactedText = String(decoding: rawBytes, as: UTF8.self)
        XCTAssertFalse(redactedText.contains(canaryPrompt), "prompt canary must be overwritten in place before decode")
        XCTAssertFalse(redactedText.contains(canaryCmd), "precheck.command canary must be overwritten in place before decode")

        let report = await AutomationPrecheckAdvisor(inventoryProvider: { .data(Data(json.utf8)) }).audit()
        XCTAssertEqual(report.availability, .available)
        let byID = Dictionary(uniqueKeysWithValues: report.findings.map { ($0.id, $0) })

        XCTAssertEqual(byID["e01_enabled_nil"]?.state, .missingPrecheck)
        XCTAssertEqual(byID["e02_status_disabled"]?.state, .notApplicable)

        XCTAssertEqual(byID["e03_hourly_byhour_9_17"]?.minimumIntervalSeconds, 28_800)
        XCTAssertEqual(byID["e03_hourly_byhour_9_17"]?.state, .notApplicable)

        XCTAssertEqual(byID["e04_hourly_byhour_9"]?.minimumIntervalSeconds, 86_400)
        XCTAssertEqual(byID["e04_hourly_byhour_9"]?.state, .notApplicable)

        XCTAssertEqual(byID["e05_hourly_byhour_9_10"]?.minimumIntervalSeconds, 3_600)
        XCTAssertEqual(byID["e05_hourly_byhour_9_10"]?.state, .missingPrecheck)

        XCTAssertNil(byID["e06_hourly_byhour_interval2"]?.minimumIntervalSeconds)
        XCTAssertEqual(byID["e06_hourly_byhour_interval2"]?.state, .uncertain)

        XCTAssertEqual(byID["e07_precheck_timeout_only"]?.state, .missingPrecheck)
        XCTAssertEqual(byID["e08_precheck_empty_obj"]?.state, .missingPrecheck)
        XCTAssertEqual(byID["e09_precheck_null_cmd"]?.state, .missingPrecheck)
        XCTAssertEqual(byID["e10_precheck_nested_prompt"]?.state, .gated)
    }

    // MARK: - 7. Task Cancellation Aborts Promptly

    func testTaskCancellationAbortsAuditAndRunningSubprocessPromptly() async throws {
        // 1) Pre-cancelled task returns `.commandFailed` immediately.
        let preCancelledTask = Task { () -> AutomationPrecheckReport in
            withUnsafeCurrentTask { $0?.cancel() }
            return await AutomationPrecheckAdvisor(inventoryProvider: {
                .data(Data("[]".utf8))
            }).audit()
        }
        let preCancelledReport = await preCancelledTask.value
        XCTAssertEqual(preCancelledReport.availability, .commandFailed)

        // 2) Active slow subprocess cancelled mid-flight aborts well before its sleep finishes.
        let slowScript = try makeExecutableScript(name: "cancel-slow.sh", body: "#!/bin/sh\nsleep 10\n")
        let start = Date()
        let runningTask = Task {
            await AutomationPrecheckAdvisor.fetchInventoryFromFixedExecutable(
                executablePath: slowScript.path,
                arguments: [],
                timeout: 10.0,
                maximumStdoutBytes: 1_048_576
            )
        }
        try await Task.sleep(for: .milliseconds(100))
        runningTask.cancel()
        let result = await runningTask.value
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(result, .unavailable(.commandFailed))
        XCTAssertLessThan(elapsed, 3.0, "Cancelling task should promptly terminate subprocess")
    }

    // MARK: - 8. Round-2 Regression: Leaf FIFO Non-Blocking Trust Rejection

    func testExecutableTrustRejectsFIFONamedPipeWithoutBlocking() {
        let fifoPath = tempDir.appendingPathComponent("fifo-orca").path
        XCTAssertEqual(fifoPath.withCString { Darwin.mkfifo($0, 0o755) }, 0)

        let start = Date()
        let trustResult = AutomationPrecheckAdvisor.checkExecutableTrust(atPath: fifoPath)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertEqual(trustResult, .untrustedExecutable)
        XCTAssertLessThan(elapsed, 1.0, "openat with O_NONBLOCK must reject writerless FIFO immediately without blocking")
    }

    // MARK: - Helpers

    private func makeExecutableScript(name: String, body: String) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try Data(body.utf8).write(to: url)
        XCTAssertEqual(Darwin.chmod(url.path, 0o755), 0)
        return url
    }

    private static func makeTrustedTempBaseDirectory() -> URL {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let len = Darwin.confstr(_CS_DARWIN_USER_TEMP_DIR, &buf, buf.count)
        let candidatePath: String
        if len > 0 && len < buf.count {
            candidatePath = String(cString: buf)
        } else {
            candidatePath = FileManager.default.temporaryDirectory.path
        }
        if let resolved = candidatePath.withCString({ Darwin.realpath($0, nil) }) {
            defer { Darwin.free(resolved) }
            let realURL = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
            if FileManager.default.isWritableFile(atPath: realURL.path) {
                return realURL
            }
        }
        return FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    }

    private static func restorePermissionsRecursively(at root: URL) {
        var st = stat()
        if root.path.withCString({ Darwin.lstat($0, &st) }) == 0,
           (st.st_mode & S_IFMT) == S_IFDIR {
            _ = Darwin.chmod(root.path, 0o755)
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for child in children {
            var childStat = stat()
            if child.path.withCString({ Darwin.lstat($0, &childStat) }) == 0 {
                let type = childStat.st_mode & S_IFMT
                if type == S_IFDIR {
                    restorePermissionsRecursively(at: child)
                } else if type != S_IFLNK {
                    _ = Darwin.chmod(child.path, 0o644)
                }
            }
        }
    }
}

import Foundation
import XCTest
@testable import CleanNestCore

final class CleanNestCLITests: XCTestCase {
    private let orphanToken = "sk-live-example-0000"

    func testParserSupportsAllReadOnlyCommandsAndRejectsDestructiveVerbs() throws {
        XCTAssertEqual(try CleanNestCLIParser.parse([]), .help(topic: nil))
        XCTAssertEqual(try CleanNestCLIParser.parse(["--help"]), .help(topic: nil))
        XCTAssertEqual(try CleanNestCLIParser.parse(["version"]), .version(json: false))
        XCTAssertEqual(try CleanNestCLIParser.parse(["--version", "--json"]), .version(json: true))
        XCTAssertEqual(try CleanNestCLIParser.parse(["status"]), .status(json: false))
        XCTAssertEqual(try CleanNestCLIParser.parse(["status", "--json"]), .status(json: true))
        XCTAssertEqual(
            try CleanNestCLIParser.parse(["ports", "--port", "5173", "--worktrees-only", "--json"]),
            .ports(port: 5173, worktreesOnly: true, lanOnly: false, json: true)
        )
        XCTAssertEqual(
            try CleanNestCLIParser.parse(["ports", "--port=8080", "--lan-only"]),
            .ports(port: 8080, worktreesOnly: false, lanOnly: true, json: false)
        )
        XCTAssertEqual(try CleanNestCLIParser.parse(["orphans", "--json"]), .orphans(json: true))
        XCTAssertEqual(try CleanNestCLIParser.parse(["doctor", "--json"]), .doctor(json: true))
        XCTAssertEqual(try CleanNestCLIParser.parse(["containers"]), .containers(json: false))
        XCTAssertEqual(try CleanNestCLIParser.parse(["containers", "--json"]), .containers(json: true))
        XCTAssertEqual(try CleanNestCLIParser.parse(["advisor"]), .advisor(json: false, fast: false))
        XCTAssertEqual(try CleanNestCLIParser.parse(["advisor", "--json"]), .advisor(json: true, fast: false))
        XCTAssertEqual(try CleanNestCLIParser.parse(["advisor", "--fast", "--json"]), .advisor(json: true, fast: true))
        XCTAssertEqual(try CleanNestCLIParser.parse(["ade"]), .ade(json: false))
        XCTAssertEqual(try CleanNestCLIParser.parse(["ade", "--json"]), .ade(json: true))
        XCTAssertEqual(try CleanNestCLIParser.parse(["ade", "--help"]), .help(topic: "ade"))
        XCTAssertEqual(try CleanNestCLIParser.parse(["ade", "-h"]), .help(topic: "ade"))
        XCTAssertEqual(try CleanNestCLIParser.parse(["scan", "--dry-run", "--json"]), .scan(dryRun: true, json: true))
        XCTAssertEqual(try CleanNestCLIParser.parse(["scan", "--json"]), .scan(dryRun: false, json: true))

        // Destructive verbs must always be rejected
        for forbidden in ["clean", "delete", "rm", "trash", "kill", "reap", "uninstall", "stop", "fix"] {
            XCTAssertThrowsError(try CleanNestCLIParser.parse([forbidden])) { error in
                XCTAssertEqual(error as? CleanNestCLIParseError, .unknownCommand(forbidden))
            }
        }

        // Invalid ports and unknown flags must fail cleanly
        XCTAssertThrowsError(try CleanNestCLIParser.parse(["ports", "--port", "0"]))
        XCTAssertThrowsError(try CleanNestCLIParser.parse(["ports", "--port", "70000"]))
        XCTAssertThrowsError(try CleanNestCLIParser.parse(["ports", "--port", "abc"]))
        XCTAssertThrowsError(try CleanNestCLIParser.parse(["ports", "--port"]))
        XCTAssertThrowsError(try CleanNestCLIParser.parse(["scan", "--force"]))
        XCTAssertThrowsError(try CleanNestCLIParser.parse(["ade", "--fix"])) { error in
            XCTAssertEqual(error as? CleanNestCLIParseError, .unknownFlag(command: "ade", flag: "--fix"))
        }
        XCTAssertThrowsError(try CleanNestCLIParser.parse(["ade", "extra"])) { error in
            XCTAssertEqual(error as? CleanNestCLIParseError, .unexpectedArgument(command: "ade", argument: "extra"))
        }
    }

    func testJSONSchemasHaveZeroStderrNoiseAndRedactHomePaths() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestCLITests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let runner = makeFixtureRunner(home: root)

        // 1. version --json
        let versionRes = await runner.run(arguments: ["version", "--json"])
        XCTAssertEqual(versionRes.exitCode, 0)
        XCTAssertTrue(versionRes.stderr.isEmpty)
        let versionJSON = try decodeJSONObject(versionRes.stdout)
        XCTAssertEqual(versionJSON["version"], .string(CleanNestVersion.current))
        XCTAssertEqual(versionJSON["build"], .string(CleanNestVersion.build))
        XCTAssertEqual(versionJSON["read_only"], .bool(true))

        // 2. status --json
        let statusRes = await runner.run(arguments: ["status", "--json"])
        XCTAssertEqual(statusRes.exitCode, 0)
        XCTAssertTrue(statusRes.stderr.isEmpty)
        XCTAssertFalse(statusRes.stdout.contains(root.path))
        let statusJSON = try decodeJSONObject(statusRes.stdout)
        XCTAssertEqual(statusJSON["schema_version"], .number(1))
        XCTAssertEqual(statusJSON["read_only"], .bool(true))
        XCTAssertNotNil(statusJSON["system"]?.objectValue)
        XCTAssertNotNil(statusJSON["apfs"]?.objectValue)
        let memSandbox = try XCTUnwrap(statusJSON["memory_sandbox"]?.objectValue)
        XCTAssertEqual(memSandbox["buckets"]?.arrayValue?.count, 6)
        XCTAssertEqual(memSandbox["model_fit_assessments"]?.arrayValue?.count, ModelFitTier.allCases.count)
        let localModels = try XCTUnwrap(statusJSON["local_models"]?.objectValue)
        XCTAssertEqual(localModels["running_count"], .number(1))

        // 3. ports --json & filtered ports
        let portsRes = await runner.run(arguments: ["ports", "--json"])
        XCTAssertEqual(portsRes.exitCode, 0)
        XCTAssertTrue(portsRes.stderr.isEmpty)
        XCTAssertFalse(portsRes.stdout.contains(root.path))
        let portsJSON = try decodeJSONObject(portsRes.stdout)
        XCTAssertEqual(portsJSON["total_count"], .number(2))
        XCTAssertEqual(portsJSON["git_worktree_count"], .number(1))
        XCTAssertEqual(portsJSON["lan_exposed_count"], .number(1))

        let portsFiltered = await runner.run(arguments: ["ports", "--port", "5173", "--worktrees-only", "--json"])
        XCTAssertEqual(portsFiltered.exitCode, 0)
        XCTAssertTrue(portsFiltered.stderr.isEmpty)
        let portsFilteredJSON = try decodeJSONObject(portsFiltered.stdout)
        XCTAssertEqual(portsFilteredJSON["total_count"], .number(1))
        let entry = try XCTUnwrap(portsFilteredJSON["entries"]?.arrayValue?.first?.objectValue)
        XCTAssertEqual(entry["port"], .number(5173))
        XCTAssertEqual(entry["git_attribution"]?.objectValue?["is_worktree"], .bool(true))

        // 4. orphans --json
        let orphansRes = await runner.run(arguments: ["orphans", "--json"])
        XCTAssertEqual(orphansRes.exitCode, 0)
        XCTAssertTrue(orphansRes.stderr.isEmpty)
        XCTAssertFalse(orphansRes.stdout.contains(root.path))
        XCTAssertFalse(orphansRes.stdout.contains("sk-live-"))
        let orphansJSON = try decodeJSONObject(orphansRes.stdout)
        XCTAssertEqual(orphansJSON["read_only"], .bool(true))
        XCTAssertEqual(orphansJSON["orphan_count"], .number(1))
        XCTAssertEqual(orphansJSON["orphans"]?.arrayValue?.count, 1)
        let orphan = try XCTUnwrap(orphansJSON["orphans"]?.arrayValue?.first?.objectValue)
        let command = try XCTUnwrap(orphan["redacted_command_summary"]?.stringValue)
        XCTAssertTrue(command.contains("--token=<redacted>"))

        // 5. doctor --json
        let doctorRes = await runner.run(arguments: ["doctor", "--json"])
        XCTAssertEqual(doctorRes.exitCode, 0)
        XCTAssertTrue(doctorRes.stderr.isEmpty)
        XCTAssertFalse(doctorRes.stdout.contains(root.path))
        let doctorJSON = try decodeJSONObject(doctorRes.stdout)
        XCTAssertEqual(doctorJSON["read_only"], .bool(true))
        XCTAssertEqual(doctorJSON["health_score"], .number(91))
        XCTAssertNotNil(doctorJSON["hardware_longevity"]?.objectValue)
        XCTAssertNotNil(doctorJSON["architecture_audit"]?.objectValue)
        XCTAssertNotNil(doctorJSON["launch_agents"]?.objectValue)
        let doctorDeepAudit = try XCTUnwrap(doctorJSON["launch_agent_deep_audit"]?.objectValue)
        XCTAssertEqual(doctorDeepAudit["verified_finding_count"], .number(1))
        XCTAssertEqual(doctorDeepAudit["uncertain_finding_count"], .number(0))
        let doctorDeepFindings = try XCTUnwrap(doctorDeepAudit["findings"]?.arrayValue)
        XCTAssertEqual(doctorDeepFindings.count, 1)
        XCTAssertTrue(doctorDeepFindings.first?.objectValue?["plist_path"]?.stringValue?.hasPrefix("~/Library/LaunchAgents/") == true)
        XCTAssertNotNil(doctorJSON["toolchain_health"]?.objectValue)

        // 6. scan --dry-run --json
        let scanRes = await runner.run(arguments: ["scan", "--dry-run", "--json"])
        XCTAssertEqual(scanRes.exitCode, 0)
        XCTAssertTrue(scanRes.stderr.isEmpty)
        XCTAssertFalse(scanRes.stdout.contains(root.path))
        let scanJSON = try decodeJSONObject(scanRes.stdout)
        XCTAssertEqual(scanJSON["read_only"], .bool(true))
        XCTAssertEqual(scanJSON["dry_run"], .bool(true))
        XCTAssertEqual(scanJSON["requested_dry_run"], .bool(true))
        XCTAssertEqual(scanJSON["candidate_count"], .number(1))

        // 6b. containers --json
        let containersRes = await runner.run(arguments: ["containers", "--json"])
        XCTAssertEqual(containersRes.exitCode, 0)
        XCTAssertTrue(containersRes.stderr.isEmpty)
        XCTAssertFalse(containersRes.stdout.contains(root.path))
        let containersJSON = try decodeJSONObject(containersRes.stdout)
        XCTAssertEqual(containersJSON["read_only"], .bool(true))
        XCTAssertEqual(containersJSON["virtual_disks"]?.arrayValue?.count, ContainerEngineKind.allCases.count)

        // 6c. advisor --json
        let advisorRes = await runner.run(arguments: ["advisor", "--json"])
        XCTAssertEqual(advisorRes.exitCode, 0)
        XCTAssertTrue(advisorRes.stderr.isEmpty)
        XCTAssertFalse(advisorRes.stdout.contains(root.path))
        let advisorJSON = try decodeJSONObject(advisorRes.stdout)
        XCTAssertEqual(advisorJSON["read_only"], .bool(true))
        XCTAssertEqual(advisorJSON["summary"]?.objectValue?["safe_immediate_bytes"], .number(4_000_000_000))

        // 6d. ade --json
        let adeRes = await runner.run(arguments: ["ade", "--json"])
        XCTAssertEqual(adeRes.exitCode, 0)
        XCTAssertTrue(adeRes.stderr.isEmpty)
        XCTAssertFalse(adeRes.stdout.contains(root.path))
        let adeJSON = try decodeJSONObject(adeRes.stdout)
        XCTAssertEqual(Set(adeJSON.keys), Set(["context_tax", "automation_precheck", "ci_workflows"]))
        let autoObj = try XCTUnwrap(adeJSON["automation_precheck"]?.objectValue)
        XCTAssertEqual(Set(autoObj.keys), Set(["captured_at", "availability", "missing_precheck_count", "automations"]))
        XCTAssertEqual(autoObj["availability"], .string("available"))
        XCTAssertEqual(autoObj["missing_precheck_count"], .number(1))
        let firstAuto = try XCTUnwrap(autoObj["automations"]?.arrayValue?.first?.objectValue)
        XCTAssertEqual(Set(firstAuto.keys), Set(["id", "name", "minimum_interval_seconds", "state"]))
        let ciObj = try XCTUnwrap(adeJSON["ci_workflows"]?.objectValue)
        XCTAssertEqual(ciObj["status"], .string("complete"))

        // 6e. ade invalid flags & extra args exit 64
        let adeFixRes = await runner.run(arguments: ["ade", "--fix"])
        XCTAssertEqual(adeFixRes.exitCode, 64)
        XCTAssertTrue(adeFixRes.stdout.isEmpty)
        let adeExtraRes = await runner.run(arguments: ["ade", "extra"])
        XCTAssertEqual(adeExtraRes.exitCode, 64)
        XCTAssertTrue(adeExtraRes.stdout.isEmpty)

        // 7. Unknown command returns exit code 64 and writes to stderr
        let invalidRes = await runner.run(arguments: ["delete"])
        XCTAssertEqual(invalidRes.exitCode, 64)
        XCTAssertTrue(invalidRes.stdout.isEmpty)
        XCTAssertTrue(invalidRes.stderr.contains("read-only"))
    }

    func testHumanOutputTablesRenderCleanly() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestCLIHumanTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let runner = makeFixtureRunner(home: root)

        let versionOut = await runner.run(arguments: ["version"])
        XCTAssertEqual(versionOut.exitCode, 0)
        XCTAssertTrue(versionOut.stdout.contains("CleanNest \(CleanNestVersion.current) (Build \(CleanNestVersion.build))"))

        let helpOut = await runner.run(arguments: ["--help"])
        XCTAssertEqual(helpOut.exitCode, 0)
        XCTAssertTrue(helpOut.stdout.contains("100% read-only"))
        XCTAssertTrue(helpOut.stdout.contains("  ade [--json]"))

        let adeHelpOut = await runner.run(arguments: ["ade", "--help"])
        XCTAssertEqual(adeHelpOut.exitCode, 0)
        XCTAssertTrue(adeHelpOut.stdout.contains("Usage: cleannest ade [--json]"))

        for cmd in [["status"], ["ports"], ["orphans"], ["doctor"], ["containers"], ["advisor"], ["ade"], ["scan", "--dry-run"]] {
            let result = await runner.run(arguments: cmd)
            XCTAssertEqual(result.exitCode, 0, "Command \(cmd) failed")
            XCTAssertTrue(result.stderr.isEmpty, "Command \(cmd) wrote unexpected stderr: \(result.stderr)")
            XCTAssertFalse(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(result.stdout.contains(root.path), "Command \(cmd) leaked home path")
        }

        let adeHuman = await runner.run(arguments: ["ade"])
        XCTAssertEqual(adeHuman.exitCode, 0)
        XCTAssertTrue(adeHuman.stdout.contains("CleanNest ADE Efficiency Audit (Read-Only)"))
        XCTAssertTrue(adeHuman.stdout.contains("Skills:"))
        XCTAssertTrue(adeHuman.stdout.contains("Automations: 1 hourly-or-faster without --precheck (Orca)"))
        XCTAssertTrue(adeHuman.stdout.contains("CI Workflows: 1 findings across 1 repositories (1 on macOS runners)"))
        XCTAssertTrue(adeHuman.stdout.contains("Note: cleannest ade is 100% read-only. Token counts are byte-based estimates, not tokenizer output."))

        let unavailableRunner = CleanNestCLIRunner(
            homeDirectory: root,
            adeProvider: {
                CleanNestCLIADEReport(
                    contextTax: ADEContextTaxReport(
                        capturedAt: Date(),
                        promptFiles: [],
                        skills: [],
                        residentPromptBytes: 0,
                        residentFrontmatterBytes: 0,
                        approximateResidentTokens: 0,
                        isPartial: false,
                        unreadableCount: 0,
                        skillRoots: []
                    ),
                    automationPrecheck: AutomationPrecheckReport(
                        capturedAt: Date(),
                        availability: .orcaNotInstalled,
                        findings: []
                    ),
                    ciWorkflows: CIWorkflowAuditReport(
                        capturedAt: Date(),
                        status: .noAuthorizedWorkspace,
                        repositories: [],
                        scannedRepositoryCount: 0,
                        scannedWorkflowCount: 0
                    )
                )
            }
        )
        let unavailableOut = await unavailableRunner.run(arguments: ["ade"])
        XCTAssertEqual(unavailableOut.exitCode, 0)
        XCTAssertTrue(unavailableOut.stdout.contains("Automations: unavailable (Orca CLI not found)"))
        XCTAssertTrue(unavailableOut.stdout.contains("CI Workflows: no authorized workspaces (authorize workspaces in CleanNest to enable)"))
    }

    func testLaunchAgentDeepAuditJSONTrimsColdWeightLinksIndependentlyOfFindingsLimit() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestCLIColdLinks-\(UUID().uuidString)", isDirectory: true)
        let report = LaunchAgentDeepAuditReport(
            capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
            findings: [
                LaunchAgentDeepFinding(
                    id: "dead-1",
                    kind: .danglingScheduledJob,
                    label: "com.example.dead1",
                    plistPath: root.appendingPathComponent("Library/LaunchAgents/com.example.dead1.plist").path,
                    targetPath: root.appendingPathComponent("scripts/dead1.sh").path,
                    evidence: .verified,
                    reasons: [.scriptMissing]
                ),
                LaunchAgentDeepFinding(
                    id: "dead-2",
                    kind: .danglingScheduledJob,
                    label: "com.example.dead2",
                    plistPath: root.appendingPathComponent("Library/LaunchAgents/com.example.dead2.plist").path,
                    targetPath: root.appendingPathComponent("scripts/dead2.sh").path,
                    evidence: .verified,
                    reasons: [.scriptMissing]
                ),
                LaunchAgentDeepFinding(
                    id: "cold-1",
                    kind: .disabledSupervisorColdWeights,
                    label: "com.example.cold1",
                    plistPath: root.appendingPathComponent("Library/LaunchAgents/com.example.cold1.plist").path,
                    targetPath: nil,
                    coldWeights: DisabledSupervisorColdWeightLink(
                        supervisorLabel: "com.example.cold1",
                        platform: .ollama,
                        isDisabled: true,
                        isLoaded: false,
                        modelEntryIDs: ["ollama:llama3-8b"],
                        exclusiveBytes: 4_500_000_000,
                        weightsLocked: false
                    ),
                    evidence: .verified,
                    reasons: [.argumentPathUnderModelRoot]
                )
            ],
            launchctlAvailable: true,
            isPartial: false
        )

        let encoder = CleanNestADEJSONEncoder(homeDirectory: root)
        let encoded = encoder.launchAgentDeepAuditJSON(report, limit: 2)
        let obj = try XCTUnwrap(encoded.objectValue)
        XCTAssertEqual(obj["findings"]?.arrayValue?.count, 2)
        XCTAssertEqual(obj["total_cold_weight_bytes"], .number(4_500_000_000))
        let coldLinks = try XCTUnwrap(obj["cold_weight_links"]?.arrayValue)
        XCTAssertEqual(coldLinks.count, 1, "cold_weight_links must be limited independently so it is not hidden when findings reach limit")
        XCTAssertEqual(coldLinks.first?.objectValue?["supervisor_label"], .string("com.example.cold1"))
    }

    func testFormatASCIIIntegerHandlesIntMinAndBoundariesWithoutOverflow() {
        XCTAssertEqual(CleanNestCLIRunner.formatASCIIInteger(0), "0")
        XCTAssertEqual(CleanNestCLIRunner.formatASCIIInteger(999), "999")
        XCTAssertEqual(CleanNestCLIRunner.formatASCIIInteger(1_000), "1,000")
        XCTAssertEqual(CleanNestCLIRunner.formatASCIIInteger(-1_234_567), "-1,234,567")
        XCTAssertEqual(CleanNestCLIRunner.formatASCIIInteger(Int.max), "9,223,372,036,854,775,807")
        XCTAssertEqual(CleanNestCLIRunner.formatASCIIInteger(Int.min), "-9,223,372,036,854,775,808")
    }

    func testADEHumanSummarySeparatesDriftedHardCopyFromOtherSyncStates() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestCLISyncCopy-\(UUID().uuidString)", isDirectory: true)
        let runner = CleanNestCLIRunner(
            homeDirectory: root,
            adeProvider: {
                CleanNestCLIADEReport(
                    contextTax: ADEContextTaxReport(
                        capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
                        promptFiles: [],
                        skills: [
                            ADESkillTax(
                                id: "a",
                                rootName: "claude",
                                directoryName: "alpha",
                                displayName: "alpha",
                                path: root.appendingPathComponent(".claude/skills/alpha/SKILL.md").path,
                                installForm: .hardCopy,
                                frontmatterBytes: 400,
                                skillFileBytes: 1_200,
                                sha256Prefix: "111111111111",
                                syncState: .driftedHardCopy,
                                evidence: .verified,
                                reasons: []
                            ),
                            ADESkillTax(
                                id: "b",
                                rootName: "codex",
                                directoryName: "beta",
                                displayName: "beta",
                                path: root.appendingPathComponent(".codex/skills/beta/SKILL.md").path,
                                installForm: .hardCopy,
                                frontmatterBytes: 300,
                                skillFileBytes: 900,
                                sha256Prefix: "222222222222",
                                syncState: .duplicateHardCopyInSync,
                                evidence: .verified,
                                reasons: []
                            ),
                            ADESkillTax(
                                id: "c",
                                rootName: "agents",
                                directoryName: "gamma",
                                displayName: "gamma",
                                path: root.appendingPathComponent(".agents/skills/gamma/SKILL.md").path,
                                installForm: .symlink,
                                frontmatterBytes: nil,
                                skillFileBytes: nil,
                                sha256Prefix: nil,
                                syncState: .brokenOrOutOfScopeLink,
                                evidence: .uncertain,
                                reasons: [.brokenLink]
                            )
                        ],
                        residentPromptBytes: 0,
                        residentFrontmatterBytes: 700,
                        approximateResidentTokens: 0,
                        isPartial: false,
                        unreadableCount: 0,
                        skillRoots: []
                    ),
                    automationPrecheck: AutomationPrecheckReport(
                        capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
                        availability: .orcaNotInstalled,
                        findings: []
                    ),
                    ciWorkflows: CIWorkflowAuditReport(
                        capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
                        status: .noAuthorizedWorkspace,
                        repositories: [],
                        scannedRepositoryCount: 0,
                        scannedWorkflowCount: 0
                    )
                )
            }
        )
        let out = await runner.run(arguments: ["ade"])
        XCTAssertEqual(out.exitCode, 0)
        XCTAssertTrue(out.stdout.contains("1 drifted hard copy"))
        XCTAssertTrue(out.stdout.contains("1 duplicate hard copy in sync"))
        XCTAssertTrue(out.stdout.contains("1 broken/out-of-scope link"))
    }

    func testLiveCLIStatusRecordsThermalBuckets() async throws {
        let result = await CleanNestCLIRunner().run(arguments: ["status", "--json"])
        XCTAssertEqual(result.exitCode, 0)
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
        let series = try XCTUnwrap(json.objectValue?["thermal_series"]?.objectValue)
        XCTAssertFalse(try XCTUnwrap(series["buckets"]?.arrayValue).isEmpty)
    }

    private func makeFixtureRunner(home: URL) -> CleanNestCLIRunner {
        let gib = UnifiedMemorySandboxCalculator.giB
        let sandbox = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 36 * gib,
            wiredBytes: 5 * gib,
            compressedBytes: 1 * gib,
            processes: [
                MemorySandboxProcessInput(pid: 201, name: "omlx", physicalFootprintBytes: 8 * gib),
                MemorySandboxProcessInput(pid: 202, name: "claude", physicalFootprintBytes: 2 * gib)
            ],
            swapUsedBytes: 0,
            pressureLevel: .normal
        )
        let monitor = NativeMonitorSample(
            sampledAt: Date(),
            cpuUsage: 22.4,
            memoryUsedPercent: 44.0,
            memoryUsedBytes: 16 * gib,
            memoryTotalBytes: 36 * gib,
            memoryPressureLevel: .normal,
            diskUsedPercent: 48.0,
            diskFreeBytes: 260_000_000_000,
            networkDownloadBytesPerSecond: 0,
            networkUploadBytesPerSecond: 0,
            networkInterfaceName: "en0",
            gpuUsage: 8.0,
            gpuRendererUsage: nil,
            gpuTilerUsage: nil,
            temperatureCelsius: 48.2,
            temperatureSource: "AppleSMC",
            fanRPM: 1400,
            fanCount: 1,
            batteryLevel: 92,
            thermalState: .nominal
        )
        let volume = DiskVolumeSnapshot(
            selectedRoot: URL(fileURLWithPath: "/"),
            volumeRoot: URL(fileURLWithPath: "/"),
            volumeName: "Macintosh HD",
            totalBytes: 1_000_000_000_000,
            availableBytes: 260_000_000_000,
            availableForImportantUsageBytes: 295_000_000_000,
            selectedRootIsVolumeRoot: true
        )
        let localModels = LocalModelRuntimeSnapshot(
            instances: [
                LocalModelRuntimeInstance(
                    id: "omlx:8080",
                    platform: .omlx,
                    phase: .runningHealthy,
                    modelIDs: ["Qwen3-14B-4bit"],
                    defaultModelID: "Qwen3-14B-4bit",
                    process: LocalModelProcessSnapshot(
                        pid: 201,
                        commandName: "omlx",
                        executablePath: "/opt/homebrew/bin/omlx",
                        residentMemoryBytes: 8 * gib,
                        startedAt: Date()
                    ),
                    listeners: [LocalModelListener(host: "127.0.0.1", port: 8080)],
                    exposure: .localOnly,
                    localNetworkAddresses: [],
                    evidence: [.process, .listener, .platformAPI],
                    diagnostic: "Healthy"
                )
            ],
            diagnostic: "1 running"
        )

        let worktreePath = home.appendingPathComponent("dev/.worktrees/cli-test").path
        let portSnapshot = LocalPortRadarScanner.buildSnapshot(
            from: [
                ListeningPortEntry(
                    port: 5173,
                    bindAddress: "127.0.0.1",
                    addressFamily: .ipv4,
                    pid: 3100,
                    processName: "vite",
                    executablePath: home.appendingPathComponent(".local/bin/node").path,
                    workingDirectory: worktreePath,
                    gitAttribution: GitCheckoutAttribution(
                        repoName: "CleanNest",
                        branchName: "agent/0.13.0",
                        rootPath: worktreePath,
                        isWorktree: true,
                        worktreeName: "cli-test",
                        primaryRepoPath: home.appendingPathComponent("dev/CleanNest").path,
                        agentHint: "Codex"
                    ),
                    homeDirectory: home
                ),
                ListeningPortEntry(
                    port: 8080,
                    bindAddress: "0.0.0.0",
                    addressFamily: .ipv4,
                    pid: 3101,
                    processName: "python3",
                    executablePath: "/opt/homebrew/bin/python3",
                    workingDirectory: home.path,
                    homeDirectory: home
                )
            ],
            inspectedProcessCount: 80
        )

        let orphanNode = AgentProcessNode(
            pid: 4401,
            parentPID: 1,
            ownerUserID: UInt32(getuid()),
            startSeconds: 1_700_000_000,
            name: "node",
            displayName: "mcp-server-git",
            executablePath: home.appendingPathComponent(".local/bin/node").path,
            role: .mcpServer,
            disposition: .orphanedCandidate,
            matchedSignature: "mcp-server",
            packageHint: "mcp-server-git",
            redactedCommandSummary: CommandArgumentRedactor.sanitizedCommandSummary(
                executablePath: home.appendingPathComponent(".local/bin/node").path,
                arguments: ["node", home.appendingPathComponent("mcp.js").path, "--token=\(orphanToken)"],
                homeDirectory: home.path
            ),
            physicalFootprintBytes: 180 * 1_048_576,
            ageSeconds: 1_800,
            reason: "Parent exited",
            terminationImpact: "Safe to reap",
            homeDirectory: home.path
        )
        let topology = AgentProcessTopologySnapshot(
            capturedAt: Date(),
            nodes: [orphanNode],
            hostGroups: [],
            totalScannedProcessCount: 150,
            launchAgentQuerySucceeded: true,
            diagnostic: "Scanned in \(home.path)"
        )

        let doctor = MacDevDoctorReport(
            hardwareLongevity: HardwareLongevitySnapshot(
                battery: BatteryLongevitySnapshot(
                    availability: .present,
                    cycleCount: 42,
                    designCapacityMAh: 6000,
                    maxCapacityMAh: 5880,
                    healthPercent: 98.0,
                    voltageMillivolts: 12_500,
                    amperageMilliamps: -800,
                    powerWatts: 10.0,
                    isExternalConnected: false,
                    isCharging: false,
                    temperatureCelsius: 29.5,
                    sourceDetail: "IOKit"
                ),
                storage: StorageLongevitySnapshot(
                    status: .verified,
                    mediaName: "APPLE SSD AP1024Z",
                    percentageUsed: 1,
                    dataReadBytes: 4_000_000_000_000,
                    dataWrittenBytes: 3_000_000_000_000,
                    sourceDetail: "IOKit"
                )
            ),
            architectureAudit: ArchitectureAuditSummary(
                hostIsAppleSilicon: true,
                scannedApplicationCount: 30,
                scannedCLIBinaryCount: 90,
                appleSiliconNativeCount: 110,
                universal2Count: 10,
                intelOnlyApps: [],
                intelOnlyCLIBinaries: [],
                runningRosettaProcesses: [],
                cliBinaryScanTruncated: false
            ),
            launchAgents: [],
            toolchainHealth: ToolchainHealthCheck(
                hostIsAppleSilicon: true,
                isXcodeCLTInstalled: true,
                xcodeCLTPath: "/Applications/Xcode.app/Contents/Developer",
                pathEntries: ["/opt/homebrew/bin", home.appendingPathComponent(".local/bin").path],
                hasAppleSiliconPathOrderConflict: false,
                pathOrderDetail: nil,
                commandShadows: [],
                brokenSymlinks: []
            ),
            healthScore: 91,
            recommendations: ["All clear in \(home.path)"],
            launchAgentDeepAudit: LaunchAgentDeepAuditReport(
                capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
                findings: [
                    LaunchAgentDeepFinding(
                        id: "cli|dangling",
                        kind: .danglingScheduledJob,
                        label: "com.example.cli-script",
                        plistPath: home.appendingPathComponent("Library/LaunchAgents/com.example.cli-script.plist").path,
                        targetPath: home.appendingPathComponent("scripts/cli-missing.sh").path,
                        evidence: .verified,
                        reasons: [.scriptMissing]
                    )
                ],
                launchctlAvailable: true,
                isPartial: false
            )
        )

        let preview = CleanupPreviewSnapshot.make(
            candidates: [
                CleanupCandidate(
                    name: "DerivedData",
                    url: home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Demo"),
                    kind: .developer,
                    allocatedBytes: 2_400_000_000,
                    modifiedAt: Date(),
                    isRecommended: true,
                    detail: "Regenerable build cache in \(home.path)"
                )
            ],
            homeDirectory: home
        )

        return CleanNestCLIRunner(
            homeDirectory: home,
            statusProvider: {
                CleanNestCLIStatusSnapshot(
                    monitor: monitor,
                    memorySandbox: sandbox,
                    diskVolume: volume,
                    localModels: localModels
                )
            },
            portsProvider: { portSnapshot },
            orphansProvider: { topology },
            doctorProvider: { doctor },
            containersProvider: {
                ContainerSimulatorSnapshot(
                    capturedAt: Date(),
                    virtualDisks: ContainerEngineKind.allCases.map { engine in
                        ContainerVirtualDiskFootprint(
                            engine: engine,
                            path: engine.defaultStorageURL(homeDirectory: home).path,
                            exists: engine == .orbStack,
                            allocatedBytes: engine == .orbStack ? 6_000_000_000 : 0,
                            logicalBytes: engine == .orbStack ? 32_000_000_000 : 0,
                            fileCount: engine == .orbStack ? 3 : 0
                        )
                    },
                    dockerDaemon: DockerDaemonAudit(
                        status: .running,
                        executablePath: home.appendingPathComponent(".local/bin/docker").path,
                        categories: [],
                        danglingImageCount: 1,
                        danglingImageBytes: 300_000_000,
                        buildCacheReclaimableBytes: 700_000_000,
                        runningContainerCount: 1,
                        diagnostic: "Daemon in \(home.path)"
                    ),
                    simulator: SimulatorDeepAudit(
                        simctlExecutablePath: "/usr/bin/xcrun",
                        totalDeviceCount: 2,
                        bootedDeviceCount: 0,
                        unavailableDeviceCount: 1,
                        unavailableShutdownCount: 1,
                        unavailableBytes: 1_200_000_000,
                        availableDevicesBytes: 2_000_000_000,
                        coreSimulatorCachePath: home.appendingPathComponent("Library/Developer/CoreSimulator/Caches").path,
                        coreSimulatorCacheBytes: 400_000_000,
                        topDevices: [],
                        runtimes: [],
                        runtimeTotalBytes: 0,
                        runtimeDeletableBytes: 0,
                        diagnostic: "Simulators in \(home.path)"
                    )
                )
            },
            advisorProvider: { _ in
                let candidate = CleanupCandidate(
                    id: home.appendingPathComponent("Library/Caches/demo").path,
                    name: "demo",
                    url: home.appendingPathComponent("Library/Caches/demo"),
                    kind: .developer,
                    allocatedBytes: 4_000_000_000,
                    modifiedAt: Date(),
                    isRecommended: true,
                    detail: "Cache in \(home.path)"
                )
                return SpaceSavingAdvisor.evaluate(
                    volume: volume,
                    cleanupCandidates: [candidate],
                    containerSnapshot: nil,
                    nativeTools: nil,
                    agentSnapshot: nil,
                    modelLedger: nil,
                    applications: [],
                    systemData: nil,
                    diskReport: nil
                )
            },
            adeProvider: {
                CleanNestCLIADEReport(
                    contextTax: ADEContextTaxReport(
                        capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
                        promptFiles: [
                            ADEPromptFileTax(
                                id: "claudeCode/globalInstructions",
                                harness: .claudeCode,
                                role: .globalInstructions,
                                ownerName: nil,
                                path: home.appendingPathComponent(".claude/CLAUDE.md").path,
                                byteCount: 4_096,
                                lineCount: 100,
                                approximateTokens: 1_024,
                                memoryEntryCount: nil,
                                evidence: .verified,
                                reasons: []
                            )
                        ],
                        skills: [
                            ADESkillTax(
                                id: "claude/demo-skill",
                                rootName: "claude",
                                directoryName: "demo-skill",
                                displayName: "demo-skill",
                                path: home.appendingPathComponent(".claude/skills/demo-skill/SKILL.md").path,
                                installForm: .hardCopy,
                                frontmatterBytes: 1_500,
                                skillFileBytes: 3_000,
                                sha256Prefix: "abcdef123456",
                                syncState: .driftedHardCopy,
                                evidence: .verified,
                                reasons: [.frontmatterOverBudget]
                            )
                        ],
                        residentPromptBytes: 4_096,
                        residentFrontmatterBytes: 1_500,
                        approximateResidentTokens: 1_399,
                        isPartial: false,
                        unreadableCount: 0,
                        skillRoots: [
                            ADESkillRootSummary(rootName: "mirasim", exists: false, skillCount: 0, frontmatterBytes: 0),
                            ADESkillRootSummary(rootName: "agents", exists: false, skillCount: 0, frontmatterBytes: 0),
                            ADESkillRootSummary(rootName: "claude", exists: true, skillCount: 1, frontmatterBytes: 1_500),
                            ADESkillRootSummary(rootName: "codex", exists: false, skillCount: 0, frontmatterBytes: 0)
                        ]
                    ),
                    automationPrecheck: AutomationPrecheckReport(
                        capturedAt: Date(timeIntervalSince1970: 1_760_000_002),
                        availability: .available,
                        findings: [
                            AutomationPrecheckFinding(
                                id: "auto_demo1",
                                displayName: "hourly triage in \(home.path)",
                                minimumIntervalSeconds: 3_600,
                                state: .missingPrecheck
                            )
                        ]
                    ),
                    ciWorkflows: CIWorkflowAuditReport(
                        capturedAt: Date(timeIntervalSince1970: 1_760_000_004),
                        status: .complete,
                        repositories: [
                            CIRepositoryAudit(
                                id: home.appendingPathComponent("dev/example").path,
                                repositoryPath: home.appendingPathComponent("dev/example").path,
                                workflowCount: 1,
                                findings: [
                                    CIWorkflowFinding(
                                        id: "ex|ci",
                                        workflowFileName: "ci.yml",
                                        kind: .missingPathFilter,
                                        costClass: .macOSRunner,
                                        triggers: ["pull_request"],
                                        evidence: .verified
                                    )
                                ]
                            )
                        ],
                        scannedRepositoryCount: 1,
                        scannedWorkflowCount: 1
                    )
                )
            },
            scanProvider: { dryRun in
                CleanNestCLIScanResult(
                    source: dryRun ? "live_bounded_dry_run" : "persisted_preview_snapshot",
                    snapshot: preview
                )
            }
        )
    }

    private func decodeJSONObject(_ text: String) throws -> [String: JSONValue] {
        let data = try XCTUnwrap(text.data(using: .utf8))
        let value = try JSONDecoder().decode(JSONValue.self, from: data)
        return try XCTUnwrap(value.objectValue)
    }
}

private extension JSONValue {
    var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }
}

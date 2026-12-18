import XCTest
@testable import CleanNestCore

private extension JSONValue {
    var arrayValues: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }
}

final class DiagnosticCopyAndCLIContractTests: XCTestCase {
    func testSystemBuiltinRosettaPathsAreClassifiedAndDoNotReduceHealthScore() {
        let systemPath = "/System/Library/Frameworks/AudioToolbox.framework/XPCServices/CarbonComponentScannerXPC.xpc/Contents/MacOS/CarbonComponentScannerXPC"
        let libexecPath = "/usr/libexec/rosetta/oahd"
        XCTAssertTrue(RosettaProcessFinding.isSystemBuiltinTranslationPath(systemPath))
        XCTAssertTrue(RosettaProcessFinding.isSystemBuiltinTranslationPath(libexecPath))
        XCTAssertFalse(RosettaProcessFinding.isSystemBuiltinTranslationPath("/Applications/Legacy.app/Contents/MacOS/Legacy"))
        XCTAssertFalse(RosettaProcessFinding.isSystemBuiltinTranslationPath("/System/LibraryFoo/tool"))
        XCTAssertFalse(RosettaProcessFinding.isSystemBuiltinTranslationPath("System/Library/foo"))
        XCTAssertFalse(RosettaProcessFinding.isSystemBuiltinTranslationPath("usr/libexec/bar"))
        XCTAssertFalse(RosettaProcessFinding.isSystemBuiltinTranslationPath(nil))

        let system = RosettaProcessFinding(pid: 11, name: "CarbonComponentScannerXPC", executablePath: systemPath)
        let libexec = RosettaProcessFinding(pid: 12, name: "oahd", executablePath: libexecPath)
        let thirdParty = RosettaProcessFinding(pid: 13, name: "legacy-helper", executablePath: "/Applications/Legacy.app/Contents/MacOS/Legacy")
        XCTAssertTrue(system.isSystemBuiltinTranslation)
        XCTAssertTrue(libexec.isSystemBuiltinTranslation)
        XCTAssertFalse(thirdParty.isSystemBuiltinTranslation)

        let hardware = sampleHardware()
        let toolchain = cleanToolchain()
        let systemOnly = architecture(processes: [system, libexec])
        let mixed = architecture(processes: [system, thirdParty])
        let clear = architecture(processes: [])

        let clearScore = MacDevDoctorScanner.computeHealthScore(
            hardware: hardware, architecture: clear, launchAgents: [], toolchain: toolchain
        )
        let systemScore = MacDevDoctorScanner.computeHealthScore(
            hardware: hardware, architecture: systemOnly, launchAgents: [], toolchain: toolchain
        )
        let mixedScore = MacDevDoctorScanner.computeHealthScore(
            hardware: hardware, architecture: mixed, launchAgents: [], toolchain: toolchain
        )
        XCTAssertEqual(systemScore, clearScore)
        XCTAssertEqual(mixedScore, clearScore - 2)

        let systemAdvice = MacDevDoctorScanner.buildRecommendations(
            hardware: hardware, architecture: systemOnly, launchAgents: [], toolchain: toolchain
        )
        XCTAssertFalse(systemAdvice.contains { $0.contains("换成苹果芯片") })
        XCTAssertTrue(systemAdvice.contains { $0.contains("系统内置转译服务") })

        let mixedAdvice = MacDevDoctorScanner.buildRecommendations(
            hardware: hardware, architecture: mixed, launchAgents: [], toolchain: toolchain
        )
        XCTAssertTrue(mixedAdvice.contains { $0.contains("换成苹果芯片") && $0.contains("legacy-helper") && !$0.contains("CarbonComponentScannerXPC") })
    }

    func testDoctorTextNamesInvalidAgentsAndThirdPartyRosettaOnly() async throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestDoctorText-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let systemPath = "/System/Library/Frameworks/AudioToolbox.framework/XPCServices/CarbonComponentScannerXPC.xpc/Contents/MacOS/CarbonComponentScannerXPC"
        let userBinary = home.appendingPathComponent("Applications/Legacy.app/Contents/MacOS/legacy-helper").path
        let plist = home.appendingPathComponent("Library/LaunchAgents/com.example.badagent.plist").path
        let report = MacDevDoctorReport(
            hardwareLongevity: sampleHardware(),
            architectureAudit: architecture(processes: [
                RosettaProcessFinding(pid: 42, name: "legacy-helper", executablePath: userBinary),
                RosettaProcessFinding(pid: 7, name: "CarbonComponentScannerXPC", executablePath: systemPath)
            ]),
            launchAgents: [
                LaunchAgentAuditEntry(
                    label: "com.example.badagent",
                    plistPath: plist,
                    scope: .userAgent,
                    status: .invalidPlist,
                    programPath: nil,
                    programExists: false,
                    runAtLoad: false,
                    keepAlive: false,
                    detail: "plist is not a dictionary at \(plist)"
                )
            ],
            toolchainHealth: cleanToolchain(),
            healthScore: 100,
            recommendations: []
        )
        let runner = CleanNestCLIRunner(homeDirectory: home, doctorProvider: { report })
        let result = await runner.run(arguments: ["doctor"])
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.stdout.contains("com.example.badagent"))
        XCTAssertTrue(result.stdout.contains("plist is not a dictionary"))
        XCTAssertTrue(result.stdout.contains("legacy-helper"))
        XCTAssertTrue(result.stdout.contains("Third-party Rosetta processes:"))
        XCTAssertFalse(result.stdout.contains("CarbonComponentScannerXPC:"))
        XCTAssertFalse(result.stdout.contains(home.path))
        XCTAssertTrue(result.stdout.contains("~/"))
    }

    func testProjectBuildCacheTitleFollowsActualKinds() {
        let playwright = ProjectBuildCacheTrapItem(
            id: "pw",
            projectName: "demo",
            projectPath: "/tmp/demo",
            cachePath: "/tmp/demo/output/playwright",
            kind: .playwrightArtifacts,
            allocatedBytes: 80_000_000,
            lastModifiedAt: nil
        )
        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            hiddenTraps: HiddenSpaceTrapSnapshot(projectBuildCaches: [playwright])
        )
        let title = report.recommendations.first { $0.id == "project-build-caches" }?.title
        XCTAssertEqual(title, "清理项目文件夹里膨胀的 Playwright 测试与构建快照缓存")
        XCTAssertFalse(title?.contains(".turbo") == true)
        XCTAssertFalse(title?.contains(".next") == true)

        let mixed = SpaceSavingAdvisor.projectBuildCacheRecommendationTitle(kinds: [.nextjsCache, .turborepoCache, .nextjsCache])
        XCTAssertEqual(mixed, "清理项目文件夹里膨胀的 .next/cache / .turbo/cache 纯编译缓存")
    }

    func testDockerDiagnosticDoesNotMentionAMissingDesktopDiskOrRelativeDirection() {
        let absent = ContainerSimulatorAuditor.dockerDaemonDiagnostic(status: .offline, dockerDesktopDiskExists: false)
        XCTAssertFalse(absent.contains("在上方"))
        XCTAssertFalse(absent.contains("下方"))
        XCTAssertTrue(absent.contains("没有 Docker Desktop 虚拟磁盘"))

        let present = ContainerSimulatorAuditor.dockerDaemonDiagnostic(status: .offline, dockerDesktopDiskExists: true)
        XCTAssertFalse(present.contains("在上方"))
        XCTAssertTrue(present.contains("Docker Desktop 虚拟磁盘仍在清单中"))

        let missingCLI = ContainerSimulatorAuditor.dockerDaemonDiagnostic(status: .cliNotInstalled, dockerDesktopDiskExists: false)
        XCTAssertFalse(missingCLI.contains("上方"))
    }

    func testAdvisorFastFlagSkipsDeepScanMarkerAndStaysCompatibleByDefault() async throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestAdvisorFast-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let runner = CleanNestCLIRunner(
            homeDirectory: home,
            advisorProvider: { fast in
                SpaceSavingAdvisor.evaluate(
                    volume: nil,
                    cleanupCandidates: [],
                    containerSnapshot: nil,
                    nativeTools: nil,
                    agentSnapshot: nil,
                    modelLedger: nil,
                    applications: [],
                    systemData: nil,
                    diskReport: nil,
                    isFastSummary: fast
                )
            }
        )
        let full = await runner.run(arguments: ["advisor", "--json"])
        XCTAssertEqual(full.exitCode, 0)
        XCTAssertFalse(full.stdout.contains("scan_mode"))
        XCTAssertTrue(full.stdout.contains("\"recommendations\""))

        let started = Date()
        let fast = await runner.run(arguments: ["advisor", "--fast", "--json"])
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertEqual(fast.exitCode, 0)
        XCTAssertTrue(fast.stdout.contains("\"scan_mode\" : \"fast\""))

        let help = await runner.run(arguments: ["advisor", "--help"])
        XCTAssertTrue(help.stdout.contains("--fast"))
    }

    func testADEJSONSplitsInSyncHardCopiesFromContentDrift() async throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestADESplit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let duplicatePath = home.appendingPathComponent(".codex/skills/beta/SKILL.md").path
        let driftedPath = home.appendingPathComponent(".claude/skills/alpha/SKILL.md").path
        let runner = CleanNestCLIRunner(
            homeDirectory: home,
            adeProvider: {
                CleanNestCLIADEReport(
                    contextTax: ADEContextTaxReport(
                        capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
                        promptFiles: [],
                        skills: [
                            self.skill(root: "codex", name: "beta", path: duplicatePath, state: .duplicateHardCopyInSync, hash: "aaaaaaaaaaaa"),
                            self.skill(root: "claude", name: "alpha", path: driftedPath, state: .driftedHardCopy, hash: "bbbbbbbbbbbb")
                        ],
                        residentPromptBytes: 0,
                        residentFrontmatterBytes: 0,
                        approximateResidentTokens: 0,
                        isPartial: false,
                        unreadableCount: 0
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
        let result = await runner.run(arguments: ["ade", "--json"])
        XCTAssertEqual(result.exitCode, 0)
        let payload = try JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
        let tax = try XCTUnwrap(payload.objectValue?["context_tax"]?.objectValue)
        let totals = try XCTUnwrap(tax["totals"]?.objectValue)
        XCTAssertEqual(totals["duplicate_hardcopy_count"], .number(1))
        XCTAssertEqual(totals["content_drifted_count"], .number(1))
        let duplicates = try XCTUnwrap(tax["duplicate_hardcopy_skills"]?.arrayValues)
        let drifted = try XCTUnwrap(tax["content_drifted_skills"]?.arrayValues)
        let legacy = try XCTUnwrap(tax["drifted_skills"]?.arrayValues)
        XCTAssertEqual(duplicates.count, 1)
        XCTAssertEqual(drifted.count, 1)
        XCTAssertEqual(duplicates.first?.objectValue?["sync_state"], .string("duplicateHardCopyInSync"))
        XCTAssertEqual(drifted.first?.objectValue?["sync_state"], .string("driftedHardCopy"))
        XCTAssertEqual(
            legacy.compactMap { $0.objectValue?["sync_state"]?.stringValue },
            ["driftedHardCopy", "duplicateHardCopyInSync"]
        )
        XCTAssertFalse(result.stdout.contains(home.path))
    }

    func testFastAdvisorPrefersInjectedVolumeSnapshot() async {
        let injected = DiskVolumeSnapshot(
            selectedRoot: URL(fileURLWithPath: "/", isDirectory: true),
            volumeRoot: URL(fileURLWithPath: "/", isDirectory: true),
            volumeName: "InjectedVolume",
            totalBytes: 42_424_242,
            availableBytes: 24_242,
            availableForImportantUsageBytes: nil,
            selectedRootIsVolumeRoot: true
        )
        let overrides = CleanNestCLIRunner.LiveAdvisorHostScannerOverrides(
            volumeProvider: { injected }
        )
        let report = await CleanNestCLIRunner.captureLiveAdvisor(
            homeDirectory: FileManager.default.temporaryDirectory,
            hostScannerOverrides: overrides,
            fast: true
        )
        XCTAssertTrue(report.isFastSummary)
        XCTAssertEqual(report.volumeTotalBytes, 42_424_242)
        XCTAssertEqual(report.volumeAvailableBytes, 24_242)
    }

    private func skill(
        root: String,
        name: String,
        path: String,
        state: ADESkillSyncState,
        hash: String
    ) -> ADESkillTax {
        ADESkillTax(
            id: "\(root)/\(name)",
            rootName: root,
            directoryName: name,
            displayName: name,
            path: path,
            installForm: .hardCopy,
            frontmatterBytes: 100,
            skillFileBytes: 200,
            sha256Prefix: hash,
            syncState: state,
            evidence: .verified,
            reasons: []
        )
    }

    private func architecture(processes: [RosettaProcessFinding]) -> ArchitectureAuditSummary {
        ArchitectureAuditSummary(
            hostIsAppleSilicon: true,
            scannedApplicationCount: 1,
            scannedCLIBinaryCount: 0,
            appleSiliconNativeCount: 1,
            universal2Count: 0,
            intelOnlyApps: [],
            intelOnlyCLIBinaries: [],
            runningRosettaProcesses: processes,
            cliBinaryScanTruncated: false
        )
    }

    private func sampleHardware() -> HardwareLongevitySnapshot {
        HardwareLongevitySnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_750_000_000),
            battery: BatteryLongevitySnapshot(
                availability: .noInternalBattery,
                cycleCount: nil,
                designCapacityMAh: nil,
                maxCapacityMAh: nil,
                healthPercent: nil,
                voltageMillivolts: nil,
                amperageMilliamps: nil,
                powerWatts: nil,
                isExternalConnected: nil,
                isCharging: nil,
                temperatureCelsius: nil,
                sourceDetail: "Mock"
            ),
            storage: StorageLongevitySnapshot(
                status: .verified,
                mediaName: "APPLE SSD",
                percentageUsed: nil,
                dataReadBytes: nil,
                dataWrittenBytes: nil,
                sourceDetail: "Mock"
            )
        )
    }

    private func cleanToolchain() -> ToolchainHealthCheck {
        ToolchainHealthCheck(
            hostIsAppleSilicon: true,
            isXcodeCLTInstalled: true,
            xcodeCLTPath: "/Library/Developer/CommandLineTools",
            pathEntries: ["/opt/homebrew/bin", "/usr/bin"],
            hasAppleSiliconPathOrderConflict: false,
            pathOrderDetail: nil,
            commandShadows: [],
            brokenSymlinks: []
        )
    }
}

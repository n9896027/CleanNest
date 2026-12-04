import Foundation
import XCTest
import CleanNestCore

final class CleanNestCLITests: XCTestCase {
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
        XCTAssertEqual(try CleanNestCLIParser.parse(["advisor"]), .advisor(json: false))
        XCTAssertEqual(try CleanNestCLIParser.parse(["advisor", "--json"]), .advisor(json: true))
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
        XCTAssertFalse(orphansRes.stdout.contains("sk-live-secret"))
        let orphansJSON = try decodeJSONObject(orphansRes.stdout)
        XCTAssertEqual(orphansJSON["read_only"], .bool(true))
        XCTAssertEqual(orphansJSON["orphan_count"], .number(1))
        XCTAssertEqual(orphansJSON["orphans"]?.arrayValue?.count, 1)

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

        for cmd in [["status"], ["ports"], ["orphans"], ["doctor"], ["containers"], ["advisor"], ["scan", "--dry-run"]] {
            let result = await runner.run(arguments: cmd)
            XCTAssertEqual(result.exitCode, 0, "Command \(cmd) failed")
            XCTAssertTrue(result.stderr.isEmpty, "Command \(cmd) wrote unexpected stderr: \(result.stderr)")
            XCTAssertFalse(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(result.stdout.contains(root.path), "Command \(cmd) leaked home path")
        }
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
                arguments: ["node", home.appendingPathComponent("mcp.js").path, "--token=sk-live-secret-abcdef1234567890"],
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
            recommendations: ["All clear in \(home.path)"]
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
            advisorProvider: {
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

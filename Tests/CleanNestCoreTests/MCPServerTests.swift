import Foundation
import XCTest
import CleanNestCore

final class MCPServerTests: XCTestCase {
    func testModernDiscoveryAndToolListExposeAll13ReadOnlyTools() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let metrics = root.appendingPathComponent("metrics.sqlite3")
        let server = makeServer(root: root, metrics: metrics)

        let discover = try await response(
            server,
            #"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{}}"#
        )
        XCTAssertEqual(discover.objectValue?["jsonrpc"], .string("2.0"))
        XCTAssertEqual(
            discover.objectValue?["result"]?.objectValue?["supportedVersions"],
            .array([.string(ReadOnlyMCPServer.modernProtocolVersion)])
        )

        let listed = try await response(
            server,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let tools = try XCTUnwrap(listed.objectValue?["result"]?.objectValue?["tools"]?.arrayValue)
        let names = Set(tools.compactMap { $0.objectValue?["name"]?.stringValue })
        let expectedNames: Set<String> = [
            "cleannest.server_status",
            "cleannest.latest_snapshot",
            "cleannest.metric_history",
            "cleannest.top_processes",
            "cleannest.disk_evidence",
            "cleannest.cleanup_preview",
            "cleannest.activity_log",
            "cleannest.local_models",
            "cleannest.system_data_summary",
            "cleannest.agent_process_tree",
            "cleannest.listening_ports",
            "cleannest.memory_sandbox",
            "cleannest.dev_doctor",
            "cleannest.container_simulator_audit",
            "cleannest.space_advisor_report"
        ]
        XCTAssertEqual(names.count, 15)
        XCTAssertEqual(names, expectedNames)
        XCTAssertFalse(names.contains {
            $0.contains("delete") || $0.contains("trash") || $0.contains("terminate") || $0.contains("write") || $0.contains("kill") || $0.contains("reap")
        })
        for tool in tools {
            XCTAssertEqual(
                tool.objectValue?["annotations"]?.objectValue?["readOnlyHint"],
                .bool(true)
            )
            XCTAssertEqual(
                tool.objectValue?["annotations"]?.objectValue?["destructiveHint"],
                .bool(false)
            )
            XCTAssertEqual(
                tool.objectValue?["inputSchema"]?.objectValue?["additionalProperties"],
                .bool(false)
            )
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: metrics.path), "MCP discovery must not create the database")
    }

    func testLegacyInitializationStrictArgumentsAndOversizeLimit() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let server = makeServer(root: root, metrics: root.appendingPathComponent("metrics.sqlite3"))

        let initialized = try await response(
            server,
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"test","version":"1"}}}"#
        )
        XCTAssertEqual(
            initialized.objectValue?["result"]?.objectValue?["protocolVersion"],
            .string("2025-11-25")
        )

        let strict = try await response(
            server,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"cleannest.server_status","arguments":{"unexpected":true}}}"#
        )
        XCTAssertEqual(strict.objectValue?["result"]?.objectValue?["isError"], .bool(true))

        let badBool = try await response(
            server,
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"cleannest.agent_process_tree","arguments":{"orphans_only":"yes"}}}"#
        )
        XCTAssertEqual(badBool.objectValue?["result"]?.objectValue?["isError"], .bool(true))

        let badPort = try await response(
            server,
            #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"cleannest.listening_ports","arguments":{"port":70000}}}"#
        )
        XCTAssertEqual(badPort.objectValue?["result"]?.objectValue?["isError"], .bool(true))

        let oversized = Data(repeating: 0x20, count: ReadOnlyMCPServer.maximumMessageBytes + 1)
        let rawOutput = await server.response(to: oversized)
        let output = try XCTUnwrap(rawOutput)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: output)
        XCTAssertEqual(decoded.objectValue?["error"]?.objectValue?["code"], .number(-32600))
    }

    func testVersionMatchesDistributionPropertyLists() throws {
        XCTAssertEqual(CleanNestVersion.current, "0.14.9")
        XCTAssertEqual(CleanNestVersion.build, "74")

        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let plistPaths = [
            "Resources/Info.plist",
            "Resources/CleanNestLoginItem-Info.plist",
            "Resources/CleanNestScanner-Info.plist",
            "Resources/CleanNestWidgets-Info.plist"
        ]
        for relativePath in plistPaths {
            let data = try Data(contentsOf: projectRoot.appendingPathComponent(relativePath))
            let plist = try XCTUnwrap(
                try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            )
            XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, CleanNestVersion.current, relativePath)
            XCTAssertEqual(plist["CFBundleVersion"] as? String, CleanNestVersion.build, relativePath)
        }
    }

    func testAll13ToolsReturnRedactedReadOnlyStructuredPayloads() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        // Seed metrics SQLite, disk evidence, cleanup preview, activity log, Ollama model, uv cache
        let metricsURL = root.appendingPathComponent("metrics.sqlite3")
        let metricsStore = MetricsStore(databaseURL: metricsURL)
        try await metricsStore.prepare()
        try await metricsStore.append(
            MetricSample(
                sampledAt: Date(),
                healthScore: 93,
                cpuUsage: 18.5,
                memoryUsedPercent: 52.0,
                memoryPressureLevel: .normal,
                memoryUsedBytes: 18 * UnifiedMemorySandboxCalculator.giB,
                memoryAvailableBytes: 18 * UnifiedMemorySandboxCalculator.giB,
                memoryCompressedBytes: 2 * UnifiedMemorySandboxCalculator.giB,
                memorySwapUsedBytes: 0,
                diskUsedPercent: 45.0,
                diskFreeBytes: 300_000_000_000,
                batteryLevel: 88.0,
                temperatureCelsius: 46.5,
                processCount: 312
            )
        )

        let evidenceURL = root.appendingPathComponent("evidence.json")
        let cacheDir = root.appendingPathComponent("Library/Caches/npm", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 1024).write(to: cacheDir.appendingPathComponent("cache.bin"))
        let diskReport = DiskReport(
            root: root,
            entries: [DiskEntry(name: "npm", url: cacheDir, bytes: 1024, isDirectory: true)],
            largeFiles: [],
            totalBytes: 1024,
            totalFiles: 1
        )
        let evidence = try await DiskEvidenceIndexer().build(report: diskReport, homeDirectory: root)
        try DiskEvidencePersistence.save(evidence, to: evidenceURL)

        let cleanupURL = root.appendingPathComponent("cleanup.json")
        let cleanupPreview = CleanupPreviewSnapshot.make(
            candidates: [
                CleanupCandidate(
                    name: "cache.bin",
                    url: cacheDir.appendingPathComponent("cache.bin"),
                    kind: .packageManager,
                    allocatedBytes: 1024,
                    modifiedAt: Date(),
                    isRecommended: true,
                    detail: "Cache file"
                )
            ],
            homeDirectory: root
        )
        try CleanupPreviewPersistence.save(cleanupPreview, to: cleanupURL)

        let activityURL = root.appendingPathComponent("activity.json")
        let activityPayload = """
        [{"id":"00000000-0000-0000-0000-000000000001","date":0,"title":"清理缓存","detail":"Moved \(root.path)/Library/Caches/npm","outcome":"success","affectedItems":1,"bytes":1024}]
        """
        try Data(activityPayload.utf8).write(to: activityURL)

        let digest = String(repeating: "7", count: 64)
        let blobs = root.appendingPathComponent(".ollama/models/blobs", isDirectory: true)
        let manifests = root.appendingPathComponent(".ollama/models/manifests/registry.ollama.ai/library/qwen2.5", isDirectory: true)
        try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: manifests, withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 8_192).write(to: blobs.appendingPathComponent("sha256-\(digest)"))
        try Data(#"{"schemaVersion":2,"layers":[{"digest":"sha256:\#(digest)","size":8192}]}"#.utf8)
            .write(to: manifests.appendingPathComponent("7b"))

        let uvCache = root.appendingPathComponent(".cache/uv/wheels/pkg.whl")
        try FileManager.default.createDirectory(at: uvCache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 16_384).write(to: uvCache)

        let server = makeServerWithFixtures(root: root, metrics: metricsURL)

        // 1. server_status
        let statusContent = try await callTool(server, name: "cleannest.server_status")
        XCTAssertEqual(statusContent["read_only"], .bool(true))
        XCTAssertEqual(statusContent["tool_count"], .number(15))
        XCTAssertEqual(statusContent["version"], .string(CleanNestVersion.current))

        // 2. latest_snapshot
        let latestContent = try await callTool(server, name: "cleannest.latest_snapshot")
        XCTAssertEqual(latestContent["health_score"], .number(93))

        // 3. metric_history
        let historyContent = try await callTool(server, name: "cleannest.metric_history", arguments: #"{"range":"day","limit":10}"#)
        XCTAssertEqual(historyContent["sample_count"], .number(1))

        // 4. top_processes
        let topProcContent = try await callTool(server, name: "cleannest.top_processes", arguments: #"{"limit":3}"#)
        XCTAssertNotNil(topProcContent["processes"]?.arrayValue)

        // 5. disk_evidence
        let diskContent = try await callTool(server, name: "cleannest.disk_evidence", arguments: #"{"limit":5}"#)
        XCTAssertEqual(diskContent["root_exists"], .bool(true))

        // 6. cleanup_preview
        let cleanupContent = try await callTool(server, name: "cleannest.cleanup_preview", arguments: #"{"limit":5}"#)
        XCTAssertEqual(cleanupContent["items"]?.arrayValue?.count, 1)

        // 7. activity_log (must redact home path)
        let activityContent = try await callTool(server, name: "cleannest.activity_log", arguments: #"{"limit":5}"#)
        let firstDetail = try XCTUnwrap(activityContent["activities"]?.arrayValue?.first?.objectValue?["detail"]?.stringValue)
        XCTAssertFalse(firstDetail.contains(root.path))
        XCTAssertTrue(firstDetail.contains("~/Library/Caches/npm"))

        // 8. local_models
        let modelsContent = try await callTool(server, name: "cleannest.local_models", arguments: #"{"limit":5}"#)
        let modelList = try XCTUnwrap(modelsContent["models"]?.arrayValue)
        XCTAssertEqual(modelList.count, 1)
        let displayLoc = try XCTUnwrap(modelList.first?.objectValue?["display_location"]?.stringValue)
        XCTAssertTrue(displayLoc.hasPrefix("~/.ollama/models/"))
        XCTAssertFalse(displayLoc.contains(root.path))

        // 9. system_data_summary
        let sysContent = try await callTool(server, name: "cleannest.system_data_summary", arguments: #"{"limit":10}"#)
        let sysItems = try XCTUnwrap(sysContent["items"]?.arrayValue)
        XCTAssertTrue(sysItems.contains { $0.objectValue?["id"] == .string("uv") })

        // 10. cleannest.agent_process_tree (with orphans_only filter & redaction check)
        let treeAll = try await callTool(server, name: "cleannest.agent_process_tree", arguments: #"{"limit":10}"#)
        XCTAssertEqual(treeAll["read_only"], .bool(true))
        XCTAssertEqual(treeAll["orphan_count"], .number(1))
        XCTAssertEqual(treeAll["active_attached_count"], .number(1))
        XCTAssertEqual(treeAll["nodes"]?.arrayValue?.count, 2)

        let treeOrphans = try await callTool(server, name: "cleannest.agent_process_tree", arguments: #"{"orphans_only":true}"#)
        let orphanNodes = try XCTUnwrap(treeOrphans["nodes"]?.arrayValue)
        XCTAssertEqual(orphanNodes.count, 1)
        let orphanNode = try XCTUnwrap(orphanNodes.first?.objectValue)
        XCTAssertEqual(orphanNode["is_reapable_orphan"], .bool(true))
        let orphanCmd = try XCTUnwrap(orphanNode["redacted_command_summary"]?.stringValue)
        XCTAssertFalse(orphanCmd.contains("sk-test-secret"))
        XCTAssertFalse(orphanCmd.contains(root.path))

        // 11. cleannest.listening_ports (filters + home-path redaction)
        let portsAll = try await callTool(server, name: "cleannest.listening_ports", arguments: #"{"limit":20}"#)
        XCTAssertEqual(portsAll["read_only"], .bool(true))
        XCTAssertEqual(portsAll["total_count"], .number(2))
        XCTAssertEqual(portsAll["lan_exposed_count"], .number(1))
        XCTAssertEqual(portsAll["git_worktree_count"], .number(1))

        let portsWorktree = try await callTool(server, name: "cleannest.listening_ports", arguments: #"{"worktrees_only":true,"port":5173}"#)
        let portEntries = try XCTUnwrap(portsWorktree["entries"]?.arrayValue)
        XCTAssertEqual(portEntries.count, 1)
        let wtEntry = try XCTUnwrap(portEntries.first?.objectValue)
        let wtCwd = try XCTUnwrap(wtEntry["working_directory"]?.stringValue)
        XCTAssertFalse(wtCwd.contains(root.path))
        XCTAssertTrue(wtCwd.hasPrefix("~/"))
        XCTAssertEqual(wtEntry["git_attribution"]?.objectValue?["is_worktree"], .bool(true))

        // 12. cleannest.memory_sandbox
        let sandboxContent = try await callTool(server, name: "cleannest.memory_sandbox")
        XCTAssertEqual(sandboxContent["read_only"], .bool(true))
        XCTAssertEqual(sandboxContent["buckets"]?.arrayValue?.count, 6)
        XCTAssertEqual(sandboxContent["model_fit_assessments"]?.arrayValue?.count, ModelFitTier.allCases.count)
        XCTAssertEqual(sandboxContent["highest_comfortable_tier"], .string(ModelFitTier.q4_14B.rawValue))

        // 13. cleannest.dev_doctor (redacts home directory across all nested fields)
        let doctorContent = try await callTool(server, name: "cleannest.dev_doctor", arguments: #"{"limit":20}"#)
        XCTAssertEqual(doctorContent["read_only"], .bool(true))
        XCTAssertEqual(doctorContent["health_score"], .number(86))
        let doctorJSONText = String(data: try JSONEncoder().encode(JSONValue.object(doctorContent)), encoding: .utf8) ?? ""
        XCTAssertFalse(doctorJSONText.contains(root.path), "dev_doctor MCP response must redact home directory paths")
        XCTAssertEqual(doctorContent["launch_agents"]?.objectValue?["orphaned_user_count"], .number(1))
        XCTAssertEqual(doctorContent["architecture_audit"]?.objectValue?["intel_only_app_count"], .number(1))

        // 14. cleannest.container_simulator_audit (redacts home directory across virtual disks & simulator paths)
        let containerContent = try await callTool(server, name: "cleannest.container_simulator_audit", arguments: #"{"limit":5}"#)
        XCTAssertEqual(containerContent["read_only"], .bool(true))
        let containerJSONText = String(data: try JSONEncoder().encode(JSONValue.object(containerContent)), encoding: .utf8) ?? ""
        XCTAssertFalse(containerJSONText.contains(root.path), "container_simulator_audit must redact home directory")
        XCTAssertEqual(containerContent["virtual_disks"]?.arrayValue?.count, ContainerEngineKind.allCases.count)

        // 15. cleannest.space_advisor_report (redacts home directory across trap & heavy decision paths)
        let advisorContent = try await callTool(server, name: "cleannest.space_advisor_report", arguments: #"{"limit":10}"#)
        XCTAssertEqual(advisorContent["read_only"], .bool(true))
        let advisorJSONText = String(data: try JSONEncoder().encode(JSONValue.object(advisorContent)), encoding: .utf8) ?? ""
        XCTAssertFalse(advisorJSONText.contains(root.path), "space_advisor_report must redact home directory")
        XCTAssertEqual(advisorContent["summary"]?.objectValue?["safe_immediate_bytes"], .number(5_000_000_000))

        for target in MCPClientSnippetTarget.allCases {
            let snippet = target.snippet(executablePath: "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP")
            XCTAssertTrue(snippet.contains("CleanNestMCP"))
        }
    }

    private func makeServer(root: URL, metrics: URL) -> ReadOnlyMCPServer {
        ReadOnlyMCPServer(
            metricsDatabaseURL: metrics,
            evidenceURL: root.appendingPathComponent("evidence.json"),
            cleanupURL: root.appendingPathComponent("cleanup.json"),
            activityURL: root.appendingPathComponent("activity.json"),
            localModelLedgerURL: root.appendingPathComponent("local-model-ledger.json"),
            systemDataURL: root.appendingPathComponent("system-data-snapshot.json"),
            incidentSnapshotsURL: root.appendingPathComponent("incident-snapshots.json"),
            widgetSnapshotURL: root.appendingPathComponent("widget-snapshot.json"),
            homeDirectory: root
        )
    }

    private func makeServerWithFixtures(root: URL, metrics: URL) -> ReadOnlyMCPServer {
        let gib = UnifiedMemorySandboxCalculator.giB
        let orphanNode = AgentProcessNode(
            pid: 9401,
            parentPID: 1,
            ownerUserID: UInt32(getuid()),
            startSeconds: 1_700_000_000,
            name: "node",
            displayName: "playwright-mcp",
            executablePath: root.appendingPathComponent(".local/bin/node").path,
            role: .mcpServer,
            disposition: .orphanedCandidate,
            matchedSignature: "@playwright/mcp",
            packageHint: "@playwright/mcp",
            redactedCommandSummary: CommandArgumentRedactor.sanitizedCommandSummary(
                executablePath: root.appendingPathComponent(".local/bin/node").path,
                arguments: ["node", root.appendingPathComponent("tools/mcp.js").path, "--api-key=sk-test-secret-123456789012345"],
                homeDirectory: root.path
            ),
            physicalFootprintBytes: 240 * 1_048_576,
            ageSeconds: 2_400,
            hasControllingTTY: false,
            hasActiveParentPipe: false,
            reason: "Parent exited (ppid=1)",
            terminationImpact: "Stops orphaned MCP server",
            homeDirectory: root.path
        )
        let attachedNode = AgentProcessNode(
            pid: 9402,
            parentPID: 2000,
            ownerUserID: UInt32(getuid()),
            startSeconds: 1_700_000_100,
            name: "claude",
            displayName: "Claude",
            executablePath: "/Applications/Claude.app/Contents/MacOS/Claude",
            role: .agentHost,
            disposition: .activeAttached,
            matchedSignature: "Claude Desktop",
            redactedCommandSummary: "Claude",
            physicalFootprintBytes: 512 * 1_048_576,
            ageSeconds: 600,
            reason: "Active host",
            terminationImpact: "Protected",
            homeDirectory: root.path
        )
        let topologySnapshot = AgentProcessTopologySnapshot(
            capturedAt: Date(),
            nodes: [orphanNode, attachedNode],
            hostGroups: [],
            totalScannedProcessCount: 180,
            launchAgentQuerySucceeded: true,
            diagnostic: "Scanned 180 processes in \(root.path)"
        )

        let worktreePath = root.appendingPathComponent("code/.worktrees/feature-mcp").path
        let portWorktree = ListeningPortEntry(
            port: 5173,
            bindAddress: "127.0.0.1",
            addressFamily: .ipv4,
            pid: 5100,
            processName: "vite",
            executablePath: root.appendingPathComponent(".nvm/versions/node/bin/node").path,
            workingDirectory: worktreePath,
            gitAttribution: GitCheckoutAttribution(
                repoName: "CleanNest",
                branchName: "agent/0.13.0",
                rootPath: worktreePath,
                isWorktree: true,
                worktreeName: "feature-mcp",
                primaryRepoPath: root.appendingPathComponent("code/CleanNest").path,
                agentHint: "Codex"
            ),
            homeDirectory: root
        )
        let portLAN = ListeningPortEntry(
            port: 11434,
            bindAddress: "0.0.0.0",
            addressFamily: .ipv4,
            pid: 5101,
            processName: "ollama",
            executablePath: "/opt/homebrew/bin/ollama",
            workingDirectory: root.path,
            homeDirectory: root
        )
        let portSnapshot = LocalPortRadarScanner.buildSnapshot(
            from: [portWorktree, portLAN],
            inspectedProcessCount: 120
        )

        let sandboxSnapshot = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 36 * gib,
            wiredBytes: 5 * gib,
            compressedBytes: 1 * gib,
            processes: [
                MemorySandboxProcessInput(pid: 100, name: "ollama", physicalFootprintBytes: 6 * gib),
                MemorySandboxProcessInput(pid: 101, name: "claude", physicalFootprintBytes: 2 * gib),
                MemorySandboxProcessInput(pid: 102, name: "Safari", physicalFootprintBytes: 3 * gib)
            ],
            swapUsedBytes: 0,
            pressureLevel: .normal
        )

        let doctorReport = MacDevDoctorReport(
            hardwareLongevity: HardwareLongevitySnapshot(
                battery: BatteryLongevitySnapshot(
                    availability: .present,
                    cycleCount: 84,
                    designCapacityMAh: 6000,
                    maxCapacityMAh: 5760,
                    healthPercent: 96.0,
                    voltageMillivolts: 12_400,
                    amperageMilliamps: -900,
                    powerWatts: 11.16,
                    isExternalConnected: false,
                    isCharging: false,
                    temperatureCelsius: 30.2,
                    sourceDetail: "IOKit AppleSmartBattery"
                ),
                storage: StorageLongevitySnapshot(
                    status: .verified,
                    mediaName: "APPLE SSD AP1024Z",
                    percentageUsed: 2,
                    dataReadBytes: 12_000_000_000_000,
                    dataWrittenBytes: 8_000_000_000_000,
                    sourceDetail: "IOKit NVMe"
                )
            ),
            architectureAudit: ArchitectureAuditSummary(
                hostIsAppleSilicon: true,
                scannedApplicationCount: 40,
                scannedCLIBinaryCount: 120,
                appleSiliconNativeCount: 140,
                universal2Count: 19,
                intelOnlyApps: [
                    BinaryArchitectureFinding(
                        name: "OldTool",
                        path: root.appendingPathComponent("Applications/OldTool.app").path,
                        bundleIdentifier: "com.example.oldtool",
                        source: .applicationBundle,
                        architecture: .intelOnly
                    )
                ],
                intelOnlyCLIBinaries: [],
                runningRosettaProcesses: [],
                cliBinaryScanTruncated: false
            ),
            launchAgents: [
                LaunchAgentAuditEntry(
                    label: "com.example.broken",
                    plistPath: root.appendingPathComponent("Library/LaunchAgents/com.example.broken.plist").path,
                    scope: .userAgent,
                    status: .orphanedBrokenPlist,
                    programPath: root.appendingPathComponent("Applications/Deleted.app/Contents/MacOS/Deleted").path,
                    programExists: false,
                    runAtLoad: true,
                    keepAlive: false,
                    detail: "Missing binary at \(root.path)/Applications/Deleted.app"
                )
            ],
            toolchainHealth: ToolchainHealthCheck(
                hostIsAppleSilicon: true,
                isXcodeCLTInstalled: true,
                xcodeCLTPath: "/Applications/Xcode.app/Contents/Developer",
                pathEntries: ["/opt/homebrew/bin", root.appendingPathComponent(".local/bin").path],
                hasAppleSiliconPathOrderConflict: false,
                pathOrderDetail: nil,
                commandShadows: [],
                brokenSymlinks: [
                    BrokenSymlinkFinding(
                        directory: root.appendingPathComponent(".local/bin").path,
                        symlinkPath: root.appendingPathComponent(".local/bin/dead-tool").path,
                        targetPath: root.appendingPathComponent("deleted/tool").path,
                        reason: "Target does not exist"
                    )
                ]
            ),
            healthScore: 86,
            recommendations: ["Inspect broken LaunchAgent in \(root.path)/Library/LaunchAgents"]
        )

        return ReadOnlyMCPServer(
            metricsDatabaseURL: metrics,
            evidenceURL: root.appendingPathComponent("evidence.json"),
            cleanupURL: root.appendingPathComponent("cleanup.json"),
            activityURL: root.appendingPathComponent("activity.json"),
            localModelLedgerURL: root.appendingPathComponent("local-model-ledger.json"),
            systemDataURL: root.appendingPathComponent("system-data-snapshot.json"),
            incidentSnapshotsURL: root.appendingPathComponent("incident-snapshots.json"),
            widgetSnapshotURL: root.appendingPathComponent("widget-snapshot.json"),
            homeDirectory: root,
            agentProcessTreeProvider: { topologySnapshot },
            listeningPortsProvider: { portSnapshot },
            memorySandboxProvider: { sandboxSnapshot },
            devDoctorProvider: { doctorReport },
            containerSimulatorProvider: {
                ContainerSimulatorSnapshot(
                    capturedAt: Date(),
                    virtualDisks: ContainerEngineKind.allCases.map { engine in
                        ContainerVirtualDiskFootprint(
                            engine: engine,
                            path: engine.defaultStorageURL(homeDirectory: root).path,
                            exists: engine == .orbStack,
                            allocatedBytes: engine == .orbStack ? 4_000_000_000 : 0,
                            logicalBytes: engine == .orbStack ? 16_000_000_000 : 0,
                            fileCount: engine == .orbStack ? 2 : 0
                        )
                    },
                    dockerDaemon: DockerDaemonAudit(
                        status: .running,
                        executablePath: root.appendingPathComponent(".local/bin/docker").path,
                        categories: [],
                        danglingImageCount: 1,
                        danglingImageBytes: 250_000_000,
                        buildCacheReclaimableBytes: 500_000_000,
                        runningContainerCount: 1,
                        diagnostic: "Running in \(root.path)"
                    ),
                    simulator: SimulatorDeepAudit(
                        simctlExecutablePath: "/usr/bin/xcrun",
                        totalDeviceCount: 1,
                        bootedDeviceCount: 0,
                        unavailableDeviceCount: 1,
                        unavailableShutdownCount: 1,
                        unavailableBytes: 900_000_000,
                        availableDevicesBytes: 0,
                        coreSimulatorCachePath: root.appendingPathComponent("Library/Developer/CoreSimulator/Caches").path,
                        coreSimulatorCacheBytes: 300_000_000,
                        topDevices: [],
                        runtimes: [],
                        runtimeTotalBytes: 0,
                        runtimeDeletableBytes: 0,
                        diagnostic: "Checked \(root.path)"
                    )
                )
            },
            spaceAdvisorProvider: {
                let candidate = CleanupCandidate(
                    id: root.appendingPathComponent("Library/Caches/demo").path,
                    name: "demo",
                    url: root.appendingPathComponent("Library/Caches/demo"),
                    kind: .developer,
                    allocatedBytes: 5_000_000_000,
                    modifiedAt: Date(),
                    isRecommended: true,
                    detail: "Cache in \(root.path)"
                )
                let trap = HiddenSpaceTrapSnapshot(
                    capturedAt: Date(),
                    codeSignCloneGroups: [],
                    projectBuildCaches: [],
                    orphanedAppSupportItems: [
                        OrphanedAppSupportTrapItem(
                            id: root.appendingPathComponent("Library/Application Support/com.example.leftover").path,
                            folderName: "com.example.leftover",
                            displayName: "Example Leftover",
                            directoryPath: root.appendingPathComponent("Library/Application Support/com.example.leftover").path,
                            allocatedBytes: 8_000_000_000,
                            lastModifiedAt: Date().addingTimeInterval(-30 * 86_400),
                            isConfirmedUninstalled: true
                        )
                    ],
                    trashEvidence: TrashPendingSpaceEvidence()
                )
                return SpaceSavingAdvisor.evaluate(
                    volume: nil,
                    cleanupCandidates: [candidate],
                    containerSnapshot: nil,
                    nativeTools: nil,
                    agentSnapshot: nil,
                    modelLedger: nil,
                    applications: [],
                    systemData: nil,
                    diskReport: nil,
                    hiddenTraps: trap
                )
            }
        )
    }

    private func callTool(
        _ server: ReadOnlyMCPServer,
        name: String,
        arguments: String = "{}"
    ) async throws -> [String: JSONValue] {
        let req = """
        {"jsonrpc":"2.0","id":42,"method":"tools/call","params":{"name":"\(name)","arguments":\(arguments),"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}
        """
        let decoded = try await response(server, req)
        let result = try XCTUnwrap(decoded.objectValue?["result"]?.objectValue, "Missing result for \(name)")
        XCTAssertEqual(result["isError"], .bool(false), "Unexpected tool error for \(name): \(result)")
        return try XCTUnwrap(result["structuredContent"]?.objectValue, "Missing structuredContent for \(name)")
    }

    private func response(_ server: ReadOnlyMCPServer, _ request: String) async throws -> JSONValue {
        let rawData = await server.response(to: Data(request.utf8))
        let data = try XCTUnwrap(rawData)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestMCPTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private extension JSONValue {
    var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }
}

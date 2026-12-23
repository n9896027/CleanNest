import Foundation
import XCTest
import CleanNestCore

final class MCPServerTests: XCTestCase {
    private let orphanToken = "sk-test-example-0000"

    private static let expectedToolNames: Set<String> = [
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
        "cleannest.space_advisor_report",
        "cleannest.ade_context_tax",
        "cleannest.ci_workflow_audit"
    ]

    private static let expectedInstructions = "CleanNest exposes 17 local read-only tools for Mac health, unified memory sandbox, 7-dimension space-saving advisor, Agent/MCP process topology, listening ports & Git worktrees, dev environment & hardware longevity doctor, container virtual disks & Xcode simulators, disk evidence, system-data summaries, local model storage ledgers, cleanup previews, audit history, ADE prompt-context tax, and local CI workflow waste audit. No tool can delete files, stop processes, change settings, or access file contents."

    func testModernDiscoveryAndToolListExposeAll17ReadOnlyTools() async throws {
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
        XCTAssertEqual(
            discover.objectValue?["result"]?.objectValue?["instructions"],
            .string(Self.expectedInstructions)
        )

        let listed = try await response(
            server,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let tools = try XCTUnwrap(listed.objectValue?["result"]?.objectValue?["tools"]?.arrayValue)
        let names = Set(tools.compactMap { $0.objectValue?["name"]?.stringValue })
        XCTAssertEqual(names.count, 17)
        XCTAssertEqual(names, Self.expectedToolNames)
        XCTAssertFalse(names.contains {
            $0.contains("delete") || $0.contains("trash") || $0.contains("terminate") || $0.contains("write") || $0.contains("kill") || $0.contains("reap") || $0.contains("automation") || $0.contains("orca")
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
                tool.objectValue?["annotations"]?.objectValue?["idempotentHint"],
                .bool(true)
            )
            XCTAssertEqual(
                tool.objectValue?["annotations"]?.objectValue?["openWorldHint"],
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

        for toolName in ["cleannest.ade_context_tax", "cleannest.ci_workflow_audit"] {
            for badArgs in [#"{"limit":0}"#, #"{"limit":51}"#, #"{"limit":1.5}"#, #"{"limit":"10"}"#, #"{"unknown":true}"#] {
                let res = try await response(
                    server,
                    #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"\#(toolName)","arguments":\#(badArgs)}}"#
                )
                XCTAssertEqual(
                    res.objectValue?["result"]?.objectValue?["isError"],
                    .bool(true),
                    "Expected error for \(toolName) with \(badArgs)"
                )
            }
        }

        let oversized = Data(repeating: 0x20, count: ReadOnlyMCPServer.maximumMessageBytes + 1)
        let rawOutput = await server.response(to: oversized)
        let output = try XCTUnwrap(rawOutput)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: output)
        XCTAssertEqual(decoded.objectValue?["error"]?.objectValue?["code"], .number(-32600))
    }

    func testVersionMatchesDistributionPropertyLists() throws {
        XCTAssertEqual(CleanNestVersion.current, "0.18.1")
        XCTAssertEqual(CleanNestVersion.build, "82")

        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let plistPaths = [
            "Resources/Info.plist",
            "Resources/CleanNestLoginItem-Info.plist",
            "Resources/CleanNestScanner-Info.plist",
            "Resources/CleanNestWidgets-Info.plist",
            "Resources/CleanNestThermalHelper-Info.plist"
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

    func testRepositoryCleanNestSkillFrontmatterStaysWithinOneKilobyteBudget() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let skillURL = projectRoot.appendingPathComponent("skills/cleannest/SKILL.md")
        let data = try Data(contentsOf: skillURL)
        let bytes = Array(data)
        XCTAssertGreaterThanOrEqual(bytes.count, 8)
        XCTAssertEqual(Array(bytes.prefix(4)), Array("---\n".utf8))
        var closingEnd: Int?
        var i = 4
        while i < bytes.count {
            var lineEnd = i
            while lineEnd < bytes.count && bytes[lineEnd] != 0x0A {
                lineEnd += 1
            }
            let nextStart = lineEnd < bytes.count ? lineEnd + 1 : bytes.count
            let line = Array(bytes[i..<lineEnd])
            if line == Array("---".utf8) {
                closingEnd = nextStart
                break
            }
            i = nextStart
        }
        let frontmatterBytes = try XCTUnwrap(closingEnd, "skills/cleannest/SKILL.md must have closed YAML frontmatter")
        XCTAssertLessThanOrEqual(
            frontmatterBytes,
            ADEContextTaxLimits.frontmatterByteBudget,
            "skills/cleannest/SKILL.md frontmatter (\(frontmatterBytes) bytes) exceeds 1,024-byte budget"
        )

        let evalsURL = projectRoot.appendingPathComponent("skills/cleannest/evals/evals.json")
        let evalsData = try Data(contentsOf: evalsURL)
        let evalsObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: evalsData) as? [String: Any])
        let evalsList = try XCTUnwrap(evalsObj["evals"] as? [[String: Any]])
        XCTAssertGreaterThanOrEqual(evalsList.count, 7)
    }

    func testAll17ToolsReturnRedactedReadOnlyStructuredPayloads() async throws {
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
        XCTAssertEqual(statusContent["tool_count"], .number(17))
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
        XCTAssertFalse(orphanCmd.contains("sk-test-"))
        XCTAssertTrue(orphanCmd.contains("--api-key=<redacted>"))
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

        // 13. cleannest.dev_doctor (redacts home directory across all nested fields including deep audit)
        let doctorContent = try await callTool(server, name: "cleannest.dev_doctor", arguments: #"{"limit":20}"#)
        XCTAssertEqual(doctorContent["read_only"], .bool(true))
        XCTAssertEqual(doctorContent["health_score"], .number(86))
        let doctorJSONText = String(data: try JSONEncoder().encode(JSONValue.object(doctorContent)), encoding: .utf8) ?? ""
        XCTAssertFalse(doctorJSONText.contains(root.path), "dev_doctor MCP response must redact home directory paths")
        XCTAssertEqual(doctorContent["launch_agents"]?.objectValue?["orphaned_user_count"], .number(1))
        XCTAssertEqual(doctorContent["architecture_audit"]?.objectValue?["intel_only_app_count"], .number(1))
        let deepAuditObj = try XCTUnwrap(doctorContent["launch_agent_deep_audit"]?.objectValue)
        XCTAssertEqual(deepAuditObj["launchctl_available"], .bool(true))
        XCTAssertEqual(deepAuditObj["verified_finding_count"], .number(2))
        XCTAssertEqual(deepAuditObj["uncertain_finding_count"], .number(1))
        XCTAssertEqual(deepAuditObj["total_cold_weight_bytes"], .number(4_000_000_000))
        let deepFindings = try XCTUnwrap(deepAuditObj["findings"]?.arrayValue)
        XCTAssertEqual(deepFindings.count, 3)
        let firstDeepFinding = try XCTUnwrap(deepFindings.first?.objectValue)
        XCTAssertTrue(firstDeepFinding["plist_path"]?.stringValue?.hasPrefix("~/Library/LaunchAgents/") == true)
        XCTAssertTrue(firstDeepFinding["target_path"]?.stringValue?.hasPrefix("~/scripts/") == true)
        let coldLinks = try XCTUnwrap(deepAuditObj["cold_weight_links"]?.arrayValue)
        XCTAssertEqual(coldLinks.count, 2)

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

        // 16. cleannest.ade_context_tax (exact schema keys, limit truncation, totals unaffected, redacted paths)
        let adeContent = try await callTool(server, name: "cleannest.ade_context_tax", arguments: #"{"limit":1}"#)
        let adeJSONText = String(data: try JSONEncoder().encode(JSONValue.object(adeContent)), encoding: .utf8) ?? ""
        XCTAssertFalse(adeJSONText.contains(root.path), "ade_context_tax must redact home directory")
        XCTAssertEqual(
            Set(adeContent.keys),
            Set(["captured_at", "is_partial", "token_method", "totals", "prompt_files", "oversized_skills", "duplicate_hardcopy_skills", "content_drifted_skills", "drifted_skills", "skill_roots"])
        )
        XCTAssertEqual(adeContent["token_method"], .string("ascii_div4_plus_non_ascii_scalars"))
        let adeTotals = try XCTUnwrap(adeContent["totals"]?.objectValue)
        XCTAssertEqual(
            Set(adeTotals.keys),
            Set(["resident_prompt_bytes", "resident_frontmatter_bytes", "approximate_resident_tokens", "unreadable_count", "duplicate_hardcopy_count", "content_drifted_count"])
        )
        XCTAssertEqual(adeTotals["resident_prompt_bytes"], .number(16_460))
        XCTAssertEqual(adeTotals["resident_frontmatter_bytes"], .number(3_400))
        XCTAssertEqual(adeTotals["approximate_resident_tokens"], .number(5_830))
        XCTAssertEqual(adeTotals["unreadable_count"], .number(0))
        XCTAssertEqual(adeTotals["duplicate_hardcopy_count"], .number(0))
        XCTAssertEqual(adeTotals["content_drifted_count"], .number(1))

        let promptFiles = try XCTUnwrap(adeContent["prompt_files"]?.arrayValue)
        XCTAssertEqual(promptFiles.count, 1)
        let firstPrompt = try XCTUnwrap(promptFiles.first?.objectValue)
        XCTAssertEqual(
            Set(firstPrompt.keys),
            Set(["harness", "role", "owner", "path", "bytes", "lines", "approximate_tokens", "memory_entries", "evidence", "reasons"])
        )
        XCTAssertEqual(firstPrompt["path"], .string("~/.claude/CLAUDE.md"))

        let oversizedSkills = try XCTUnwrap(adeContent["oversized_skills"]?.arrayValue)
        XCTAssertEqual(oversizedSkills.count, 1)
        let firstOversized = try XCTUnwrap(oversizedSkills.first?.objectValue)
        XCTAssertEqual(
            Set(firstOversized.keys),
            Set(["root", "skill", "path", "frontmatter_bytes"])
        )
        XCTAssertEqual(firstOversized["frontmatter_bytes"], .number(1_688))
        XCTAssertTrue(firstOversized["path"]?.stringValue?.hasPrefix("~/.claude/skills/") == true)

        let driftedSkills = try XCTUnwrap(adeContent["drifted_skills"]?.arrayValue)
        XCTAssertEqual(driftedSkills.count, 1)
        let firstDrifted = try XCTUnwrap(driftedSkills.first?.objectValue)
        XCTAssertEqual(
            Set(firstDrifted.keys),
            Set(["root", "skill", "path", "install_form", "sync_state", "sha256_prefix", "evidence"])
        )
        XCTAssertEqual(firstDrifted["sync_state"], .string("driftedHardCopy"))
        XCTAssertEqual(firstDrifted["sha256_prefix"], .string("3fa9c1d2e07b"))

        let skillRoots = try XCTUnwrap(adeContent["skill_roots"]?.arrayValue)
        XCTAssertEqual(skillRoots.count, 4, "skill_roots must never be truncated by limit")
        for rootItem in skillRoots {
            let rootObj = try XCTUnwrap(rootItem.objectValue)
            XCTAssertEqual(Set(rootObj.keys), Set(["root", "exists", "skill_count", "frontmatter_bytes"]))
        }

        // 17. cleannest.ci_workflow_audit (exact schema keys, limit truncation, finding_count unaffected, redacted paths)
        let ciContent = try await callTool(server, name: "cleannest.ci_workflow_audit", arguments: #"{"limit":1}"#)
        let ciJSONText = String(data: try JSONEncoder().encode(JSONValue.object(ciContent)), encoding: .utf8) ?? ""
        XCTAssertFalse(ciJSONText.contains(root.path), "ci_workflow_audit must redact home directory")
        XCTAssertEqual(
            Set(ciContent.keys),
            Set(["captured_at", "status", "scanned_repository_count", "scanned_workflow_count", "finding_count", "repositories"])
        )
        XCTAssertEqual(ciContent["status"], .string("complete"))
        XCTAssertEqual(ciContent["scanned_repository_count"], .number(2))
        XCTAssertEqual(ciContent["scanned_workflow_count"], .number(3))
        XCTAssertEqual(ciContent["finding_count"], .number(3), "finding_count must reflect total findings before limit")
        let ciRepos = try XCTUnwrap(ciContent["repositories"]?.arrayValue)
        XCTAssertEqual(ciRepos.count, 1)
        let firstRepo = try XCTUnwrap(ciRepos.first?.objectValue)
        XCTAssertEqual(Set(firstRepo.keys), Set(["path", "workflow_count", "findings"]))
        XCTAssertEqual(firstRepo["path"], .string("~/Developer/example-app"))
        let firstRepoFindings = try XCTUnwrap(firstRepo["findings"]?.arrayValue)
        XCTAssertEqual(firstRepoFindings.count, 2)
        let firstFinding = try XCTUnwrap(firstRepoFindings.first?.objectValue)
        XCTAssertEqual(Set(firstFinding.keys), Set(["workflow", "kind", "cost_class", "triggers", "evidence"]))

        // Verify default CI provider with empty roots returns snake_case `no_authorized_workspace`
        let defaultServer = makeServer(root: root, metrics: metricsURL)
        let defaultCI = try await callTool(defaultServer, name: "cleannest.ci_workflow_audit")
        XCTAssertEqual(defaultCI["status"], .string("no_authorized_workspace"))
        XCTAssertEqual(defaultCI["repositories"]?.arrayValue?.count, 0)

        for target in MCPClientSnippetTarget.allCases {
            let snippet = target.snippet(executablePath: "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP")
            XCTAssertTrue(snippet.contains("CleanNestMCP"))
        }

        // Verify dev_doctor tool description mentions launch_agent_deep_audit and tool count stays 17.
        let toolsListResp = try await response(
            server,
            #"{"jsonrpc":"2.0","id":77,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let toolsArray = try XCTUnwrap(toolsListResp.objectValue?["result"]?.objectValue?["tools"]?.arrayValue)
        XCTAssertEqual(toolsArray.count, 17)
        let devDoctorTool = try XCTUnwrap(toolsArray.first { $0.objectValue?["name"] == .string("cleannest.dev_doctor") }?.objectValue)
        let devDoctorDesc = try XCTUnwrap(devDoctorTool["description"]?.stringValue)
        XCTAssertTrue(devDoctorDesc.contains("launch_agent_deep_audit"))

        // Verify dev_doctor limit=1 still returns cold_weight_links even when finding[0] has no cold weights.
        let limitedDoctor = try await callTool(server, name: "cleannest.dev_doctor", arguments: #"{"limit":1}"#)
        let limitedDeepAudit = try XCTUnwrap(limitedDoctor["launch_agent_deep_audit"]?.objectValue)
        XCTAssertEqual(limitedDeepAudit["findings"]?.arrayValue?.count, 1)
        XCTAssertEqual(limitedDeepAudit["cold_weight_links"]?.arrayValue?.count, 1)
    }

    func testMemorySandboxRecordsThermalBuckets() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let server = makeServer(root: root, metrics: root.appendingPathComponent("metrics.sqlite3"))
        let payload = try await callTool(server, name: "cleannest.memory_sandbox", arguments: "{}")
        let series = try XCTUnwrap(payload["thermal_series"]?.objectValue)
        XCTAssertFalse(try XCTUnwrap(series["buckets"]?.arrayValue).isEmpty)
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
                arguments: ["node", root.appendingPathComponent("tools/mcp.js").path, "--api-key=\(orphanToken)"],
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
            recommendations: ["Inspect broken LaunchAgent in \(root.path)/Library/LaunchAgents"],
            launchAgentDeepAudit: LaunchAgentDeepAuditReport(
                capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
                findings: [
                    LaunchAgentDeepFinding(
                        id: "dangling|1",
                        kind: .danglingScheduledJob,
                        label: "com.example.script",
                        plistPath: root.appendingPathComponent("Library/LaunchAgents/com.example.script.plist").path,
                        targetPath: root.appendingPathComponent("scripts/missing.sh").path,
                        evidence: .verified,
                        reasons: [.scriptMissing]
                    ),
                    LaunchAgentDeepFinding(
                        id: "cold|verified",
                        kind: .disabledSupervisorColdWeights,
                        label: "com.example.mlx",
                        plistPath: root.appendingPathComponent("Library/LaunchAgents/com.example.mlx.plist").path,
                        coldWeights: DisabledSupervisorColdWeightLink(
                            supervisorLabel: "com.example.mlx",
                            platform: .mlxLM,
                            isDisabled: true,
                            isLoaded: false,
                            modelEntryIDs: [root.appendingPathComponent("models/qwen").path],
                            exclusiveBytes: 4_000_000_000,
                            weightsLocked: false
                        ),
                        evidence: .verified,
                        reasons: [.argumentPathUnderModelRoot]
                    ),
                    LaunchAgentDeepFinding(
                        id: "cold|uncertain",
                        kind: .disabledSupervisorColdWeights,
                        label: "com.example.ollama",
                        plistPath: root.appendingPathComponent("Library/LaunchAgents/com.example.ollama.plist").path,
                        coldWeights: DisabledSupervisorColdWeightLink(
                            supervisorLabel: "com.example.ollama",
                            platform: .ollama,
                            isDisabled: true,
                            isLoaded: false,
                            modelEntryIDs: ["ollama:demo"],
                            exclusiveBytes: 7_000_000_000,
                            weightsLocked: true
                        ),
                        evidence: .uncertain,
                        reasons: [.platformOnlyMatch, .weightsLocked]
                    )
                ],
                launchctlAvailable: true,
                isPartial: false
            )
        )

        let adeContextTaxReport = ADEContextTaxReport(
            capturedAt: Date(timeIntervalSince1970: 1_760_000_000),
            promptFiles: [
                ADEPromptFileTax(
                    id: "claudeCode/globalInstructions",
                    harness: .claudeCode,
                    role: .globalInstructions,
                    ownerName: nil,
                    path: root.appendingPathComponent(".claude/CLAUDE.md").path,
                    byteCount: 9_120,
                    lineCount: 214,
                    approximateTokens: 2_710,
                    memoryEntryCount: nil,
                    evidence: .verified,
                    reasons: []
                ),
                ADEPromptFileTax(
                    id: "orcaBot/botMemory/demo-bot",
                    harness: .orcaBot,
                    role: .botMemory,
                    ownerName: "demo-bot",
                    path: root.appendingPathComponent(".orca/bots/demo-bot/MEMORY.md").path,
                    byteCount: 7_340,
                    lineCount: 41,
                    approximateTokens: 3_120,
                    memoryEntryCount: 33,
                    evidence: .verified,
                    reasons: [.memoryOverByteBudget, .memoryOverEntryBudget]
                )
            ],
            skills: [
                ADESkillTax(
                    id: "claude/example-research",
                    rootName: "claude",
                    directoryName: "example-research",
                    displayName: "example-research",
                    path: root.appendingPathComponent(".claude/skills/example-research/SKILL.md").path,
                    installForm: .symlink,
                    frontmatterBytes: 1_688,
                    skillFileBytes: 4_000,
                    sha256Prefix: "112233445566",
                    syncState: .linkedInSync,
                    evidence: .verified,
                    reasons: [.frontmatterOverBudget]
                ),
                ADESkillTax(
                    id: "codex/example-ui",
                    rootName: "codex",
                    directoryName: "example-ui",
                    displayName: "example-ui",
                    path: root.appendingPathComponent(".codex/skills/example-ui/SKILL.md").path,
                    installForm: .hardCopy,
                    frontmatterBytes: 620,
                    skillFileBytes: 2_100,
                    sha256Prefix: "3fa9c1d2e07b",
                    syncState: .driftedHardCopy,
                    evidence: .verified,
                    reasons: []
                )
            ],
            residentPromptBytes: 16_460,
            residentFrontmatterBytes: 3_400,
            approximateResidentTokens: 5_830,
            isPartial: false,
            unreadableCount: 0,
            skillRoots: [
                ADESkillRootSummary(rootName: "mirasim", exists: false, skillCount: 0, frontmatterBytes: 0),
                ADESkillRootSummary(rootName: "agents", exists: true, skillCount: 1, frontmatterBytes: 1_092),
                ADESkillRootSummary(rootName: "claude", exists: true, skillCount: 1, frontmatterBytes: 1_688),
                ADESkillRootSummary(rootName: "codex", exists: true, skillCount: 1, frontmatterBytes: 620)
            ]
        )

        let ciWorkflowReport = CIWorkflowAuditReport(
            capturedAt: Date(timeIntervalSince1970: 1_760_000_004),
            status: .complete,
            repositories: [
                CIRepositoryAudit(
                    id: root.appendingPathComponent("Developer/example-site").path,
                    repositoryPath: root.appendingPathComponent("Developer/example-site").path,
                    workflowCount: 1,
                    findings: [
                        CIWorkflowFinding(
                            id: "site|deploy",
                            workflowFileName: "deploy.yaml",
                            kind: .missingConcurrencyCancel,
                            costClass: .standardRunner,
                            triggers: ["push"],
                            evidence: .verified
                        )
                    ]
                ),
                CIRepositoryAudit(
                    id: root.appendingPathComponent("Developer/example-app").path,
                    repositoryPath: root.appendingPathComponent("Developer/example-app").path,
                    workflowCount: 2,
                    findings: [
                        CIWorkflowFinding(
                            id: "app|ci|path",
                            workflowFileName: "ci.yml",
                            kind: .missingPathFilter,
                            costClass: .macOSRunner,
                            triggers: ["pull_request", "push"],
                            evidence: .verified
                        ),
                        CIWorkflowFinding(
                            id: "app|ci|conc",
                            workflowFileName: "ci.yml",
                            kind: .missingConcurrencyCancel,
                            costClass: .macOSRunner,
                            triggers: ["pull_request", "push"],
                            evidence: .verified
                        )
                    ]
                )
            ],
            scannedRepositoryCount: 2,
            scannedWorkflowCount: 3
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
            },
            adeContextTaxProvider: { adeContextTaxReport },
            ciWorkflowAuditProvider: { ciWorkflowReport }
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

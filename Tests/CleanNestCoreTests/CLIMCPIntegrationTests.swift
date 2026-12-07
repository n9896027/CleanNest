import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNestMutation

final class CLIMCPIntegrationTests: XCTestCase {
    private var tempHome: URL!
    private var fakeAppDir: URL!
    private var bundledCLI: URL!
    private var bundledMCP: URL!

    override func setUpWithError() throws {
        tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestCLIMCPTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempHome, withIntermediateDirectories: true)

        fakeAppDir = tempHome.appendingPathComponent("Applications/CleanNest.app/Contents", isDirectory: true)
        let helpersDir = fakeAppDir.appendingPathComponent("Helpers", isDirectory: true)
        let macosDir = fakeAppDir.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: helpersDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: macosDir, withIntermediateDirectories: true)

        bundledCLI = helpersDir.appendingPathComponent("cleannest", isDirectory: false)
        bundledMCP = macosDir.appendingPathComponent("CleanNestMCP", isDirectory: false)
        try Data("#!/bin/sh\necho ok\n".utf8).write(to: bundledCLI)
        try Data("#!/bin/sh\necho mcp\n".utf8).write(to: bundledMCP)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bundledCLI.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bundledMCP.path)
    }

    override func tearDownWithError() throws {
        if let tempHome {
            try? FileManager.default.removeItem(at: tempHome)
        }
    }

    func testCLISymlinkInstallInspectAndRemoveLifecycle() throws {
        let localBin = tempHome.appendingPathComponent(".local/bin").path
        let inspector = CLIMCPIntegrationInspector(
            homeDirectory: tempHome,
            pathEnvironment: "/usr/bin:\(localBin)"
        )
        let mutator = CLIMCPIntegrationMutator(inspector: inspector)

        let initial = inspector.inspectCLISymlink(bundledCLIPath: bundledCLI.path)
        XCTAssertEqual(
            initial,
            .notLinked(
                recommendedPath: inspector.defaultCLISymlinkURL.path,
                inPATH: true,
                homebrewBinaryPath: inspector.inspectCLISymlink(bundledCLIPath: bundledCLI.path).homebrewDetectedPathForTest
            )
        )

        let outcome = try mutator.installCLISymlink(bundledCLIPath: bundledCLI.path)
        XCTAssertEqual(outcome.targetPath, inspector.defaultCLISymlinkURL.path)

        let linked = inspector.inspectCLISymlink(bundledCLIPath: bundledCLI.path)
        XCTAssertEqual(
            linked,
            .linkedToCurrentApp(
                symlinkPath: inspector.defaultCLISymlinkURL.path,
                targetPath: bundledCLI.standardizedFileURL.path,
                inPATH: true
            )
        )

        _ = try mutator.removeCLISymlink(bundledCLIPath: bundledCLI.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: inspector.defaultCLISymlinkURL.path))
    }

    func testCLISymlinkRefusesToOverwriteRegularFileOrForeignSymlink() throws {
        let inspector = CLIMCPIntegrationInspector(homeDirectory: tempHome, pathEnvironment: "/usr/bin")
        let mutator = CLIMCPIntegrationMutator(inspector: inspector)
        try FileManager.default.createDirectory(at: inspector.defaultUserBinDirectory, withIntermediateDirectories: true)

        // Regular file conflict
        try Data("foreign binary".utf8).write(to: inspector.defaultCLISymlinkURL)
        XCTAssertThrowsError(try mutator.installCLISymlink(bundledCLIPath: bundledCLI.path)) { error in
            guard case CLIMCPIntegrationError.conflictingTargetExists = error else {
                return XCTFail("Expected conflictingTargetExists, got \(error)")
            }
        }
        try FileManager.default.removeItem(at: inspector.defaultCLISymlinkURL)

        // Foreign symlink conflict
        try FileManager.default.createSymbolicLink(
            atPath: inspector.defaultCLISymlinkURL.path,
            withDestinationPath: "/usr/bin/true"
        )
        XCTAssertThrowsError(try mutator.installCLISymlink(bundledCLIPath: bundledCLI.path))
        XCTAssertThrowsError(try mutator.removeCLISymlink(bundledCLIPath: bundledCLI.path))
    }

    func testJSONMCPInstallPreservesSiblingServersRedactsPreviewAndCreatesRestrictedBackup() throws {
        let inspector = CLIMCPIntegrationInspector(homeDirectory: tempHome)
        let mutator = CLIMCPIntegrationMutator(inspector: inspector)
        let cursorURL = ManagedMCPClientKind.cursor.configFileURL(homeDirectory: tempHome)
        try FileManager.default.createDirectory(at: cursorURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let sentinelSecret = "sk-test-never-show-in-preview-99182"
        let existingJSON = """
        {
          "theme": "obsidian",
          "mcpServers": {
            "github": {
              "command": "npx",
              "env": {
                "GITHUB_PERSONAL_ACCESS_TOKEN": "\(sentinelSecret)"
              }
            }
          }
        }
        """
        try Data(existingJSON.utf8).write(to: cursorURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cursorURL.path)

        let preview = try inspector.buildMCPChangePreview(
            client: .cursor,
            action: .installOrUpdate,
            bundledMCPPath: bundledMCP.path
        )
        XCTAssertEqual(preview.siblingServerNames, ["github"])
        XCTAssertFalse(preview.redactedPreviewText.contains(sentinelSecret), "Preview must never expose sibling secret values")

        let applied = try mutator.applyMCPChange(preview)
        let backupPath = try XCTUnwrap(applied.backupPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupPath))
        let backupPerms = (try FileManager.default.attributesOfItem(atPath: backupPath)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual((backupPerms ?? 0) & 0o777, 0o600)

        let status = inspector.inspectMCPClient(.cursor, bundledMCPPath: bundledMCP.path)
        XCTAssertEqual(status.state, .registeredCurrent(commandPath: bundledMCP.path, siblingServerCount: 1))

        let savedObj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: cursorURL)) as? [String: Any])
        XCTAssertEqual(savedObj["theme"] as? String, "obsidian")
        let servers = try XCTUnwrap(savedObj["mcpServers"] as? [String: Any])
        let github = try XCTUnwrap(servers["github"] as? [String: Any])
        let env = try XCTUnwrap(github["env"] as? [String: String])
        XCTAssertEqual(env["GITHUB_PERSONAL_ACCESS_TOKEN"], sentinelSecret)

        // Controlled removal keeps sibling server intact
        let removePreview = try inspector.buildMCPChangePreview(
            client: .cursor,
            action: .remove,
            bundledMCPPath: bundledMCP.path
        )
        _ = try mutator.applyMCPChange(removePreview)
        let afterRemove = inspector.inspectMCPClient(.cursor, bundledMCPPath: bundledMCP.path)
        XCTAssertEqual(afterRemove.state, .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 1))
    }

    func testCodexTOMLInstallUpdateAndRemovePreservesUnrelatedSections() throws {
        let inspector = CLIMCPIntegrationInspector(homeDirectory: tempHome)
        let mutator = CLIMCPIntegrationMutator(inspector: inspector)
        let codexURL = ManagedMCPClientKind.codex.configFileURL(homeDirectory: tempHome)
        try FileManager.default.createDirectory(at: codexURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let initialTOML = """
        model = "gpt-5"

        [mcp_servers.playwright]
        command = "npx"
        """
        try Data(initialTOML.utf8).write(to: codexURL)

        let installPreview = try inspector.buildMCPChangePreview(
            client: .codex,
            action: .installOrUpdate,
            bundledMCPPath: bundledMCP.path
        )
        _ = try mutator.applyMCPChange(installPreview)

        let inspected = inspector.inspectMCPClient(.codex, bundledMCPPath: bundledMCP.path)
        XCTAssertEqual(inspected.state, .registeredCurrent(commandPath: bundledMCP.path, siblingServerCount: 1))

        let written = try String(contentsOf: codexURL, encoding: .utf8)
        XCTAssertTrue(written.contains("model = \"gpt-5\""))
        XCTAssertTrue(written.contains("[mcp_servers.playwright]"))
        XCTAssertTrue(written.contains("[mcp_servers.cleannest]"))

        // Remove cleannest section cleanly
        let removePreview = try inspector.buildMCPChangePreview(
            client: .codex,
            action: .remove,
            bundledMCPPath: bundledMCP.path
        )
        _ = try mutator.applyMCPChange(removePreview)
        let afterRemove = try String(contentsOf: codexURL, encoding: .utf8)
        XCTAssertFalse(afterRemove.contains("cleannest"))
        XCTAssertTrue(afterRemove.contains("[mcp_servers.playwright]"))
    }

    func testMalformedJSONAndTOCTOUMutationAreRejectedFailClosed() throws {
        let inspector = CLIMCPIntegrationInspector(homeDirectory: tempHome)
        let mutator = CLIMCPIntegrationMutator(inspector: inspector)
        let claudeURL = ManagedMCPClientKind.claudeCode.configFileURL(homeDirectory: tempHome)

        try Data("{ invalid json".utf8).write(to: claudeURL)
        let malformedStatus = inspector.inspectMCPClient(.claudeCode, bundledMCPPath: bundledMCP.path)
        if case .malformedConfig = malformedStatus.state {
            // Expected.
        } else {
            XCTFail("Expected malformedConfig, got \(malformedStatus.state)")
        }
        XCTAssertThrowsError(
            try inspector.buildMCPChangePreview(
                client: .claudeCode,
                action: .installOrUpdate,
                bundledMCPPath: bundledMCP.path
            )
        )

        // Valid JSON followed by external edit before apply (TOCTOU check)
        try Data("{\"mcpServers\":{}}".utf8).write(to: claudeURL)
        let preview = try inspector.buildMCPChangePreview(
            client: .claudeCode,
            action: .installOrUpdate,
            bundledMCPPath: bundledMCP.path
        )
        try Data("{\"mcpServers\":{}, \"extra\": true}".utf8).write(to: claudeURL)
        XCTAssertThrowsError(try mutator.applyMCPChange(preview)) { error in
            guard case CLIMCPIntegrationError.configurationChangedSincePreview = error else {
                return XCTFail("Expected configurationChangedSincePreview, got \(error)")
            }
        }
    }

    func testWindsurfGeminiCLIAndZedContextServersIntegrationAndJSONCProtection() throws {
        let inspector = CLIMCPIntegrationInspector(homeDirectory: tempHome)
        let mutator = CLIMCPIntegrationMutator(inspector: inspector)

        // 1. Windsurf & Gemini CLI standard mcpServers JSON
        for client in [ManagedMCPClientKind.windsurf, .geminiCLI] {
            let preview = try inspector.buildMCPChangePreview(
                client: client,
                action: .installOrUpdate,
                bundledMCPPath: bundledMCP.path
            )
            _ = try mutator.applyMCPChange(preview)
            let status = inspector.inspectMCPClient(client, bundledMCPPath: bundledMCP.path)
            XCTAssertEqual(status.state, .registeredCurrent(commandPath: bundledMCP.path, siblingServerCount: 0))
        }

        // 2. Zed JSONC comment file is refused fail-closed so user comments are never stripped
        let zedURL = ManagedMCPClientKind.zed.configFileURL(homeDirectory: tempHome)
        try FileManager.default.createDirectory(at: zedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("// user comment\n{\n  \"theme\": \"One Dark\"\n}\n".utf8).write(to: zedURL)
        let jsoncStatus = inspector.inspectMCPClient(.zed, bundledMCPPath: bundledMCP.path)
        if case .malformedConfig = jsoncStatus.state {
            // Expected fail-closed protection for JSONC comments.
        } else {
            XCTFail("Expected fail-closed malformedConfig on JSONC comments, got \(jsoncStatus.state)")
        }

        // 3. Valid Zed settings.json merges context_servers.cleannest.command.path losslessly
        try Data("{\"theme\":\"One Dark\",\"context_servers\":{\"github\":{\"command\":{\"path\":\"gh-mcp\",\"args\":[]}}}}".utf8)
            .write(to: zedURL)
        let zedPreview = try inspector.buildMCPChangePreview(
            client: .zed,
            action: .installOrUpdate,
            bundledMCPPath: bundledMCP.path
        )
        XCTAssertFalse(zedPreview.redactedPreviewText.contains("gh-mcp") && zedPreview.redactedPreviewText.contains("token"))
        _ = try mutator.applyMCPChange(zedPreview)
        let zedStatus = inspector.inspectMCPClient(.zed, bundledMCPPath: bundledMCP.path)
        XCTAssertEqual(zedStatus.state, .registeredCurrent(commandPath: bundledMCP.path, siblingServerCount: 1))

        let zedRemove = try inspector.buildMCPChangePreview(
            client: .zed,
            action: .remove,
            bundledMCPPath: bundledMCP.path
        )
        _ = try mutator.applyMCPChange(zedRemove)
        let zedAfterRemove = inspector.inspectMCPClient(.zed, bundledMCPPath: bundledMCP.path)
        XCTAssertEqual(zedAfterRemove.state, .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 1))
    }

    func testCLIAndMCPADEContextTaxAndCIWorkflowAuditPayloadsMatchExactly() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_760_123_456)
        let contextTaxReport = ADEContextTaxReport(
            capturedAt: fixedDate,
            promptFiles: [
                ADEPromptFileTax(
                    id: "claudeCode/globalInstructions",
                    harness: .claudeCode,
                    role: .globalInstructions,
                    ownerName: nil,
                    path: tempHome.appendingPathComponent(".claude/CLAUDE.md").path,
                    byteCount: 2_048,
                    lineCount: 64,
                    approximateTokens: 512,
                    memoryEntryCount: nil,
                    evidence: .verified,
                    reasons: []
                )
            ],
            skills: [
                ADESkillTax(
                    id: "claude/parity-skill",
                    rootName: "claude",
                    directoryName: "parity-skill",
                    displayName: "parity-skill",
                    path: tempHome.appendingPathComponent(".claude/skills/parity-skill/SKILL.md").path,
                    installForm: .hardCopy,
                    frontmatterBytes: 1_280,
                    skillFileBytes: 2_048,
                    sha256Prefix: "0123456789ab",
                    syncState: .driftedHardCopy,
                    evidence: .verified,
                    reasons: [.frontmatterOverBudget]
                )
            ],
            residentPromptBytes: 2_048,
            residentFrontmatterBytes: 1_280,
            approximateResidentTokens: 832,
            isPartial: false,
            unreadableCount: 0,
            skillRoots: [
                ADESkillRootSummary(rootName: "mirasim", exists: false, skillCount: 0, frontmatterBytes: 0),
                ADESkillRootSummary(rootName: "agents", exists: false, skillCount: 0, frontmatterBytes: 0),
                ADESkillRootSummary(rootName: "claude", exists: true, skillCount: 1, frontmatterBytes: 1_280),
                ADESkillRootSummary(rootName: "codex", exists: false, skillCount: 0, frontmatterBytes: 0)
            ]
        )
        let ciReport = CIWorkflowAuditReport(
            capturedAt: fixedDate,
            status: .complete,
            repositories: [
                CIRepositoryAudit(
                    id: tempHome.appendingPathComponent("code/repo-a").path,
                    repositoryPath: tempHome.appendingPathComponent("code/repo-a").path,
                    workflowCount: 1,
                    findings: [
                        CIWorkflowFinding(
                            id: "repo-a|ci",
                            workflowFileName: "ci.yml",
                            kind: .missingConcurrencyCancel,
                            costClass: .macOSRunner,
                            triggers: ["pull_request", "push"],
                            evidence: .verified
                        )
                    ]
                )
            ],
            scannedRepositoryCount: 1,
            scannedWorkflowCount: 1
        )
        let autoReport = AutomationPrecheckReport(
            capturedAt: fixedDate,
            availability: .orcaNotInstalled,
            findings: []
        )

        let cliRunner = CleanNestCLIRunner(
            homeDirectory: tempHome,
            adeProvider: {
                CleanNestCLIADEReport(
                    contextTax: contextTaxReport,
                    automationPrecheck: autoReport,
                    ciWorkflows: ciReport
                )
            }
        )
        let cliResult = await cliRunner.run(arguments: ["ade", "--json"])
        XCTAssertEqual(cliResult.exitCode, 0)
        XCTAssertTrue(cliResult.stderr.isEmpty)
        let cliJSON = try JSONDecoder().decode(JSONValue.self, from: Data(cliResult.stdout.utf8))
        let cliObj = try XCTUnwrap(cliJSON.objectValue)

        let mcpServer = ReadOnlyMCPServer(
            metricsDatabaseURL: tempHome.appendingPathComponent("metrics.sqlite3"),
            homeDirectory: tempHome,
            adeContextTaxProvider: { contextTaxReport },
            ciWorkflowAuditProvider: { ciReport }
        )

        func callMCP(name: String) async throws -> JSONValue {
            let req = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(name)","arguments":{"limit":50},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
            let rawData = await mcpServer.response(to: Data(req.utf8))
            let raw = try XCTUnwrap(rawData)
            let resp = try JSONDecoder().decode(JSONValue.self, from: raw)
            return try XCTUnwrap(resp.objectValue?["result"]?.objectValue?["structuredContent"])
        }

        let mcpContextTax = try await callMCP(name: "cleannest.ade_context_tax")
        let mcpCIWorkflows = try await callMCP(name: "cleannest.ci_workflow_audit")

        XCTAssertEqual(cliObj["context_tax"], mcpContextTax)
        XCTAssertEqual(cliObj["ci_workflows"], mcpCIWorkflows)
    }
}

private extension CLISymlinkState {
    var homebrewDetectedPathForTest: String? {
        if case .notLinked(_, _, let hb) = self { return hb }
        return nil
    }
}

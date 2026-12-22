import Darwin
import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNestMutation

final class AgentProcessTopologyTests: XCTestCase {
    private let testUID: UInt32 = 501
    private let testSelfPID: Int32 = 9_999
    private let testHome = "/Users/alice"
    // Match the provider's alphanumeric token shape without storing a credential.
    private let githubToken = "ghp_" + String(repeating: "0", count: 32)
    private let referenceNow = Date(timeIntervalSince1970: 1_750_000_000)

    private func makeScanner() -> AgentProcessTopologyScanner {
        AgentProcessTopologyScanner(
            currentUserID: testUID,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000, 9_500],
            homeDirectory: testHome
        )
    }

    private func startSeconds(ageSeconds: TimeInterval) -> UInt64 {
        UInt64(max(1, referenceNow.timeIntervalSince1970 - ageSeconds))
    }

    // MARK: - 1. Secret & Path Redaction Tests

    func testCommandArgumentRedactorStripsSecretsHeadersURLCredentialsAndHomePaths() {
        let liveKey = "sk-live-example-0000"
        let anthropicKey = "sk-ant-example-0000"
        let projectKey = "sk-proj-example-0000"
        let appSecret = "example-secret-value"
        let dbPassword = "example-password-0000"
        let bearerValue = "example-access-token"
        let headerValue = "example-api-key"
        let rawArgs = [
            "env",
            "OPENAI_API_KEY=\(liveKey)",
            "GITHUB_TOKEN=\(githubToken)",
            "APP_SECRET=\(appSecret)",
            "DB_PASSWORD=\(dbPassword)",
            "CUSTOM_PRIVATE_VAR=should-not-leak",
            "NODE_ENV=production",
            "npx",
            "-y",
            "@modelcontextprotocol/server-github",
            "--api-key",
            anthropicKey,
            "--api-key=\(projectKey)",
            "--bearer",
            "eyJhbGciOiJIUzI1NiJ9.payload.sig",
            "--password",
            "my-plain-password",
            "-H",
            "Authorization: Bearer \(bearerValue)",
            "--header=X-Api-Key: \(headerValue)",
            "https://alice:urlpass123@mcp.example.com/sse?api_key=querysecret&token=qtok&mode=read",
            "postgres://admin:p@ssword@db.internal:5432/prod",
            "--config",
            "{\"apiKey\":\"json-secret-value\",\"host\":\"localhost\"}",
            "/Users/alice/Documents/SecretProject",
            "--root=/Users/alice/Workspace/repo",
            "https://registry.npmjs.org/@modelcontextprotocol/server-everything"
        ]

        let redacted = CommandArgumentRedactor.redact(arguments: rawArgs, homeDirectory: testHome)
        let joined = redacted.joined(separator: " ")

        // Bare tokens must also match without an assignment, flag or header.
        for value in [liveKey, githubToken, anthropicKey, projectKey] {
            XCTAssertEqual(CommandArgumentRedactor.redact(string: value, homeDirectory: testHome), "<redacted>")
        }

        // None of the secret values or raw home directory path may survive.
        let forbiddenSubstrings = [
            liveKey,
            githubToken,
            appSecret,
            dbPassword,
            "should-not-leak",
            anthropicKey,
            projectKey,
            "eyJhbGciOiJIUzI1NiJ9",
            "my-plain-password",
            bearerValue,
            headerValue,
            "alice:urlpass123",
            "urlpass123",
            "querysecret",
            "qtok",
            "admin:p@ssword",
            "p@ssword",
            "json-secret-value",
            "/Users/alice"
        ]
        for secret in forbiddenSubstrings {
            XCTAssertFalse(
                joined.contains(secret),
                "Redacted output leaked forbidden value '\(secret)': \(joined)"
            )
        }

        // Benign structure, harmless env var, scoped package URL, and `~/` paths remain intact.
        XCTAssertTrue(redacted.contains("NODE_ENV=production"))
        XCTAssertTrue(redacted.contains("OPENAI_API_KEY=<redacted>"))
        XCTAssertTrue(redacted.contains("@modelcontextprotocol/server-github"))
        XCTAssertTrue(redacted.contains("Authorization: Bearer <redacted>"))
        XCTAssertTrue(redacted.contains("--header=X-Api-Key: <redacted>"))
        XCTAssertTrue(redacted.contains("https://<redacted>@mcp.example.com/sse?api_key=<redacted>&token=<redacted>&mode=read"))
        XCTAssertTrue(redacted.contains("postgres://<redacted>@db.internal:5432/prod"))
        XCTAssertTrue(redacted.contains("{\"apiKey\":\"<redacted>\",\"host\":\"localhost\"}"))
        XCTAssertTrue(redacted.contains("~/Documents/SecretProject"))
        XCTAssertTrue(redacted.contains("--root=~/Workspace/repo"))
        XCTAssertTrue(redacted.contains("https://registry.npmjs.org/@modelcontextprotocol/server-everything"))
    }

    func testCommandArgumentRedactorDoesNotCorruptSiblingHomePathPrefix() {
        let siblingPath = testHome + "2/work/file.txt"
        let result = CommandArgumentRedactor.redact(
            string: siblingPath,
            homeDirectory: testHome
        )
        XCTAssertEqual(result, siblingPath)
    }

    func testProcArgs2ParserStopsStrictlyAtArgcAndNeverDecodesEnvBlock() throws {
        // Construct exact Darwin KERN_PROCARGS2 binary layout:
        // [int32 argc = 3][exec_path\0][\0\0\0 padding][argv0\0][argv1\0][argv2\0][ENV_SECRET=leak\0]
        var bytes: [UInt8] = []
        var argc: Int32 = 3
        withUnsafeBytes(of: &argc) { bytes.append(contentsOf: $0) }
        bytes.append(contentsOf: "/opt/homebrew/bin/node".utf8)
        bytes.append(contentsOf: [0, 0, 0, 0]) // NUL + alignment padding
        bytes.append(contentsOf: "node".utf8); bytes.append(0)
        bytes.append(contentsOf: "@modelcontextprotocol/server-fetch".utf8); bytes.append(0)
        bytes.append(contentsOf: "--port=3000".utf8); bytes.append(0)
        // Environment block immediately after argv[argc - 1]
        let apiKey = "sk-ant-example-0000"
        let accessKey = "example-access-key"
        bytes.append(contentsOf: "ANTHROPIC_API_KEY=\(apiKey)".utf8); bytes.append(0)
        bytes.append(contentsOf: "AWS_SECRET_ACCESS_KEY=\(accessKey)".utf8); bytes.append(0)

        let parsed = try XCTUnwrap(AgentProcessDarwinProbe.parseProcArgs2Buffer(bytes))
        XCTAssertEqual(parsed.execPath, "/opt/homebrew/bin/node")
        XCTAssertEqual(parsed.arguments, ["node", "@modelcontextprotocol/server-fetch", "--port=3000"])
        XCTAssertFalse(parsed.arguments.joined(separator: " ").contains(apiKey))
        XCTAssertFalse(parsed.arguments.joined(separator: " ").contains(accessKey))
    }

    func testNodeEncodingNeverLeaksRawSecretsOrHomePathInJSON() throws {
        let scanner = makeScanner()
        let orphanMCP = AgentProcessRawRecord(
            pid: 4_200,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 2_400),
            processName: "node",
            executablePath: "/Users/alice/.nvm/versions/node/v22.0.0/bin/node",
            rawArguments: [
                "/Users/alice/.nvm/versions/node/v22.0.0/bin/node",
                "/Users/alice/.npm/_npx/abc/node_modules/@modelcontextprotocol/server-github/dist/index.js",
                "--token",
                githubToken,
                "--repo-dir",
                "/Users/alice/PrivateCode"
            ],
            physicalFootprintBytes: 96 * 1_024 * 1_024
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [orphanMCP],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: referenceNow
        )
        let node = try XCTUnwrap(snapshot.nodes.first)
        XCTAssertEqual(node.disposition, .orphanedCandidate)
        XCTAssertEqual(node.executablePath, "~/.nvm/versions/node/v22.0.0/bin/node")
        XCTAssertEqual(
            node.executablePathFingerprint,
            AgentProcessPathFingerprint.sha256("/Users/alice/.nvm/versions/node/v22.0.0/bin/node")
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let jsonData = try encoder.encode(snapshot)
        let jsonString = String(decoding: jsonData, as: UTF8.self)
        XCTAssertFalse(jsonString.contains(githubToken))
        XCTAssertFalse(jsonString.contains("/Users/alice"))
        XCTAssertTrue(jsonString.contains("<redacted>"))
        XCTAssertTrue(jsonString.contains("~/.nvm/versions/node/v22.0.0/bin/node"))

        let decoded = try JSONDecoder().decode(AgentProcessTopologySnapshot.self, from: jsonData)
        XCTAssertEqual(decoded.nodes.count, snapshot.nodes.count)
        XCTAssertEqual(decoded.nodes.first?.id, node.id)
        XCTAssertEqual(decoded.nodes.first?.executablePath, "~/.nvm/versions/node/v22.0.0/bin/node")
    }

    // MARK: - 2. Active-Host Protection & Parent Chain Resolution Tests

    func testActiveHostAndHelperChainProtectsChildMCPServer() throws {
        let scanner = makeScanner()
        let cursorMain = AgentProcessRawRecord(
            pid: 1_000,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 7_200),
            processName: "Cursor",
            executablePath: "/Applications/Cursor.app/Contents/MacOS/Cursor",
            rawArguments: ["/Applications/Cursor.app/Contents/MacOS/Cursor"],
            physicalFootprintBytes: 420 * 1_024 * 1_024
        )
        let cursorPluginHelper = AgentProcessRawRecord(
            pid: 1_050,
            parentPID: 1_000,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 7_100),
            processName: "Cursor Helper (Plugin)",
            executablePath: "/Applications/Cursor.app/Contents/Frameworks/Cursor Helper (Plugin).app/Contents/MacOS/Cursor Helper (Plugin)",
            rawArguments: ["Cursor Helper (Plugin)"],
            physicalFootprintBytes: 180 * 1_024 * 1_024
        )
        let mcpChild = AgentProcessRawRecord(
            pid: 1_090,
            parentPID: 1_050,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 3_600),
            processName: "node",
            executablePath: "/opt/homebrew/bin/node",
            rawArguments: ["node", "/opt/homebrew/lib/node_modules/@modelcontextprotocol/server-filesystem/dist/index.js", "/Users/alice/Code"],
            physicalFootprintBytes: 85 * 1_024 * 1_024
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [cursorMain, cursorPluginHelper, mcpChild],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: referenceNow
        )

        // Helper should NOT create a duplicate .agentHost node; main Cursor + child MCP appear.
        XCTAssertEqual(snapshot.hostNodes.count, 1)
        XCTAssertEqual(snapshot.hostNodes.first?.displayName, "Cursor")
        XCTAssertEqual(snapshot.orphanCount, 0)

        let mcpNode = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 1_090 }))
        XCTAssertEqual(mcpNode.role, .mcpServer)
        XCTAssertEqual(mcpNode.disposition, .activeAttached)
        XCTAssertFalse(mcpNode.isReapableOrphan)
        XCTAssertEqual(mcpNode.anchorHostPID, 1_000)
        XCTAssertEqual(mcpNode.anchorHostName, "Cursor")
        XCTAssertEqual(mcpNode.ancestorChain.map(\.pid), [1_050, 1_000, 1])
    }

    func testTerminalLoginShellChainBridgesSetuidLoginToProtectMCP() throws {
        let scanner = makeScanner()
        let ttyDevice: UInt32 = 268_435_457
        let ghostty = AgentProcessRawRecord(
            pid: 2_000,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 5_000),
            processName: "Ghostty",
            executablePath: "/Applications/Ghostty.app/Contents/MacOS/ghostty",
            rawArguments: ["ghostty"]
        )
        // macOS `login` runs as UID 0 (root) between Terminal/Ghostty and `-zsh`
        let rootLogin = AgentProcessRawRecord(
            pid: 2_001,
            parentPID: 2_000,
            ownerUserID: 0,
            startSeconds: startSeconds(ageSeconds: 4_990),
            processName: "login",
            executablePath: nil
        )
        let interactiveZsh = AgentProcessRawRecord(
            pid: 2_002,
            parentPID: 2_001,
            processGroupID: 2_002,
            ownerUserID: testUID,
            controllingTTYDevice: ttyDevice,
            controllingTTYProcessGroupID: 2_003,
            startSeconds: startSeconds(ageSeconds: 4_980),
            processName: "-zsh",
            executablePath: "/bin/zsh"
        )
        let mcpInTerminal = AgentProcessRawRecord(
            pid: 2_003,
            parentPID: 2_002,
            processGroupID: 2_003,
            ownerUserID: testUID,
            controllingTTYDevice: ttyDevice,
            controllingTTYProcessGroupID: 2_003,
            startSeconds: startSeconds(ageSeconds: 2_000),
            processName: "uvx",
            executablePath: "/Users/alice/.local/bin/uvx",
            rawArguments: ["uvx", "mcp-server-fetch"],
            physicalFootprintBytes: 64 * 1_024 * 1_024
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [ghostty, rootLogin, interactiveZsh, mcpInTerminal],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: referenceNow
        )

        // Root `login` must NEVER appear in nodes
        XCTAssertFalse(snapshot.nodes.contains(where: { $0.pid == 2_001 }))
        XCTAssertEqual(snapshot.orphanCount, 0)

        let mcp = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 2_003 }))
        XCTAssertEqual(mcp.disposition, .activeAttached)
        XCTAssertEqual(mcp.anchorHostPID, 2_000)
        XCTAssertEqual(mcp.anchorHostName, "Ghostty")
        XCTAssertTrue(mcp.hasControllingTTY)
        XCTAssertEqual(mcp.ancestorChain.map(\.pid), [2_002, 2_001, 2_000, 1])
    }

    func testReparentedMCPWithActiveControllingTTYOrActiveParentPipeStaysProtected() throws {
        let scanner = makeScanner()
        let ttyMCP = AgentProcessRawRecord(
            pid: 3_100,
            parentPID: 1,
            processGroupID: 3_100,
            ownerUserID: testUID,
            controllingTTYDevice: 268_435_460,
            controllingTTYProcessGroupID: 3_100,
            startSeconds: startSeconds(ageSeconds: 3_600),
            processName: "node",
            executablePath: "/opt/homebrew/bin/node",
            rawArguments: ["node", "/opt/homebrew/bin/mcp-server-git"]
        )
        let activePipeMCP = AgentProcessRawRecord(
            pid: 3_101,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 3_600),
            processName: "node",
            executablePath: "/opt/homebrew/bin/node",
            rawArguments: ["node", "/opt/homebrew/bin/mcp-server-sqlite"],
            hasActiveParentPipe: true
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [ttyMCP, activePipeMCP],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: referenceNow
        )

        XCTAssertEqual(snapshot.orphanCount, 0)
        let ttyNode = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 3_100 }))
        XCTAssertEqual(ttyNode.disposition, .activeAttached)
        XCTAssertTrue(ttyNode.hasControllingTTY)

        let pipeNode = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 3_101 }))
        XCTAssertEqual(pipeNode.disposition, .activeAttached)
        XCTAssertTrue(pipeNode.hasActiveParentPipe)
    }

    // MARK: - 3. LaunchAgent Managed-Service Exclusion & Fail-Closed Tests

    func testLaunchctlParserReadsOnlyServicesSectionAndIgnoresUnmanagedProcesses() {
        let sampleOutput = """
        gui/501 = {
        \ttype = user
        \tservices = {
        \t\t       0      0 \tcom.example.stopped
        \t\t   41234      - \tcom.user.mcp-bridge
        \t\t   41235      0 \thomebrew.mxcl.ollama
        \t}
        \tunmanaged processes = {
        \t\t   55555      - \tcom.orphan.mcp.fake
        \t}
        \tdisabled services = {
        \t\t"com.disabled.agent" => disabled
        \t}
        }
        """

        let parsed = AgentProcessTopologyScanner.parseLaunchctlServicesOutput(sampleOutput)
        XCTAssertEqual(parsed.map(\.label), ["com.example.stopped", "com.user.mcp-bridge", "homebrew.mxcl.ollama"])
        XCTAssertEqual(parsed.first(where: { $0.label == "com.user.mcp-bridge" })?.processID, 41_234)
        XCTAssertNil(parsed.first(where: { $0.label == "com.example.stopped" })?.processID)
        XCTAssertFalse(parsed.contains(where: { $0.processID == 55_555 }))
    }

    func testRegisteredLaunchAgentIsClassifiedAsManagedServiceNeverOrphan() throws {
        let scanner = makeScanner()
        let launchAgentMCP = AgentProcessRawRecord(
            pid: 5_100,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 86_400),
            processName: "node",
            executablePath: "/opt/homebrew/bin/node",
            rawArguments: ["node", "/opt/homebrew/bin/mcp-server-memory"],
            physicalFootprintBytes: 110 * 1_024 * 1_024
        )
        let launchAgentByPlistArgs = AgentProcessRawRecord(
            pid: 5_101,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 86_400),
            processName: "python3",
            executablePath: "/opt/homebrew/bin/python3",
            rawArguments: ["/opt/homebrew/bin/python3", "-m", "mcp_server_custom"],
            physicalFootprintBytes: 90 * 1_024 * 1_024
        )
        let unrelatedOrphanNodeMCP = AgentProcessRawRecord(
            pid: 5_102,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 7_200),
            processName: "node",
            executablePath: "/opt/homebrew/bin/node",
            rawArguments: ["node", "/opt/homebrew/bin/mcp-server-github"],
            physicalFootprintBytes: 75 * 1_024 * 1_024
        )

        let inventory = AgentLaunchAgentInventory(
            records: [
                AgentLaunchAgentRecord(
                    label: "com.user.mcp-memory",
                    processID: 5_100
                ),
                AgentLaunchAgentRecord(
                    label: "com.user.mcp-python",
                    processID: nil,
                    programPath: "/opt/homebrew/bin/python3",
                    programArguments: ["/opt/homebrew/bin/python3", "-m", "mcp_server_custom"]
                )
            ],
            querySucceeded: true
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [launchAgentMCP, launchAgentByPlistArgs, unrelatedOrphanNodeMCP],
            launchAgents: inventory,
            now: referenceNow
        )

        let managedByPID = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 5_100 }))
        XCTAssertEqual(managedByPID.disposition, .managedService)
        XCTAssertEqual(managedByPID.launchAgentLabel, "com.user.mcp-memory")
        XCTAssertFalse(managedByPID.isReapableOrphan)

        let managedByPlist = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 5_101 }))
        XCTAssertEqual(managedByPlist.disposition, .managedService)
        XCTAssertEqual(managedByPlist.launchAgentLabel, "com.user.mcp-python")

        // Unrelated node MCP (different script) must NOT be falsely shielded by the python LaunchAgent
        let orphan = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 5_102 }))
        XCTAssertEqual(orphan.disposition, .orphanedCandidate)
        XCTAssertTrue(orphan.isReapableOrphan)
    }

    func testLaunchctlQueryFailureFailsClosedAndPreventsOrphanClassification() throws {
        let scanner = makeScanner()
        let oldDetachedMCP = AgentProcessRawRecord(
            pid: 5_200,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 10_000),
            processName: "npx",
            executablePath: "/opt/homebrew/bin/npx",
            rawArguments: ["npx", "-y", "@modelcontextprotocol/server-filesystem", "/Users/alice/work"]
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [oldDetachedMCP],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: false),
            now: referenceNow
        )

        XCTAssertFalse(snapshot.launchAgentQuerySucceeded)
        XCTAssertEqual(snapshot.orphanCount, 0)
        let node = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 5_200 }))
        XCTAssertEqual(node.disposition, .managedService)
        XCTAssertFalse(node.isReapableOrphan)
    }

    // MARK: - 4. False-Positive Rejection on Ordinary Scripts, Browsers & Other Users

    func testOrdinaryUserScriptsDesktopBrowsersAndLocalModelServersAreRejected() {
        let scanner = makeScanner()
        let ordinaryProcesses: [AgentProcessRawRecord] = [
            // Ordinary background Python ML training script
            AgentProcessRawRecord(
                pid: 6_001,
                parentPID: 1,
                ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 36_000),
                processName: "python3",
                executablePath: "/opt/homebrew/bin/python3",
                rawArguments: ["python3", "/Users/alice/ml/train.py", "--epochs", "50", "--dataset", "mcp-server-eval"]
            ),
            // Ordinary Node.js HTTP server inside a folder whose name happens to contain "mcp"
            AgentProcessRawRecord(
                pid: 6_002,
                parentPID: 1,
                ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 36_000),
                processName: "node",
                executablePath: "/opt/homebrew/bin/node",
                rawArguments: ["node", "/Users/alice/projects/my-mcp-docs/server.js", "--port", "3000"]
            ),
            // Ordinary npx dev server
            AgentProcessRawRecord(
                pid: 6_003,
                parentPID: 1,
                ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 36_000),
                processName: "npx",
                executablePath: "/opt/homebrew/bin/npx",
                rawArguments: ["npx", "vite", "--port", "5173"]
            ),
            // Ordinary desktop Google Chrome (NOT --headless, NOT ms-playwright)
            AgentProcessRawRecord(
                pid: 6_004,
                parentPID: 1,
                ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 36_000),
                processName: "Google Chrome",
                executablePath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                rawArguments: ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "--enable-crashpad"]
            ),
            // Local model servers (Ollama & MLX-LM) belong to Local Models, never orphan MCP
            AgentProcessRawRecord(
                pid: 6_005,
                parentPID: 1,
                ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 36_000),
                processName: "ollama",
                executablePath: "/opt/homebrew/bin/ollama",
                rawArguments: ["ollama", "serve"]
            ),
            AgentProcessRawRecord(
                pid: 6_006,
                parentPID: 1,
                ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 36_000),
                processName: "python3",
                executablePath: "/Users/alice/.mlx-env/bin/python3",
                rawArguments: ["python3", "-m", "mlx_lm.server", "--model", "Qwen3-8B"]
            ),
            // Another user's MCP process (UID != currentUserID) must be completely excluded
            AgentProcessRawRecord(
                pid: 6_007,
                parentPID: 1,
                ownerUserID: 502,
                startSeconds: startSeconds(ageSeconds: 36_000),
                processName: "npx",
                executablePath: "/opt/homebrew/bin/npx",
                rawArguments: ["npx", "-y", "@modelcontextprotocol/server-github"]
            )
        ]

        let snapshot = scanner.buildSnapshot(
            rawProcesses: ordinaryProcesses,
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: referenceNow
        )

        XCTAssertTrue(snapshot.nodes.isEmpty, "Expected zero matches, got: \(snapshot.nodes.map(\.matchedSignature))")
        XCTAssertEqual(snapshot.orphanCount, 0)
    }

    func testVerifiedHeadlessBrowserAndAgentWorkerSignaturesAreClassifiedProperly() throws {
        let scanner = makeScanner()
        let playwrightChromium = AgentProcessRawRecord(
            pid: 6_100,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 1_800),
            processName: "Chromium",
            executablePath: "/Users/alice/Library/Caches/ms-playwright/chromium-1148/chrome-mac/Chromium.app/Contents/MacOS/Chromium",
            rawArguments: ["Chromium", "--headless=new", "--remote-debugging-pipe"],
            physicalFootprintBytes: 240 * 1_024 * 1_024
        )
        let headlessChrome = AgentProcessRawRecord(
            pid: 6_101,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 1_800),
            processName: "Google Chrome",
            executablePath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            rawArguments: ["Google Chrome", "--headless=new", "--disable-gpu"],
            physicalFootprintBytes: 180 * 1_024 * 1_024
        )
        let orphanedClaudeWorker = AgentProcessRawRecord(
            pid: 6_102,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 1_800),
            processName: "claude",
            executablePath: "/opt/homebrew/bin/claude",
            rawArguments: ["claude", "--print", "--output-format=stream-json"],
            physicalFootprintBytes: 150 * 1_024 * 1_024
        )
        let orphanedCodexExec = AgentProcessRawRecord(
            pid: 6_103,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 1_800),
            processName: "codex",
            executablePath: "/opt/homebrew/bin/codex",
            rawArguments: ["codex", "exec", "audit"],
            physicalFootprintBytes: 130 * 1_024 * 1_024
        )
        let interactiveClaudeCLI = AgentProcessRawRecord(
            pid: 6_104,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 3_600),
            processName: "claude",
            executablePath: "/opt/homebrew/bin/claude",
            rawArguments: ["claude"],
            physicalFootprintBytes: 160 * 1_024 * 1_024
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [playwrightChromium, headlessChrome, orphanedClaudeWorker, orphanedCodexExec, interactiveClaudeCLI],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: referenceNow
        )

        XCTAssertEqual(snapshot.orphanCount, 4)
        XCTAssertEqual(snapshot.nodes.first(where: { $0.pid == 6_100 })?.role, .headlessBrowser)
        XCTAssertEqual(snapshot.nodes.first(where: { $0.pid == 6_101 })?.role, .headlessBrowser)
        XCTAssertEqual(snapshot.nodes.first(where: { $0.pid == 6_102 })?.role, .agentWorker)
        XCTAssertEqual(snapshot.nodes.first(where: { $0.pid == 6_103 })?.role, .agentWorker)

        // Interactive Claude CLI is a host, never an orphan candidate!
        let interactiveNode = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 6_104 }))
        XCTAssertEqual(interactiveNode.role, .agentHost)
        XCTAssertEqual(interactiveNode.disposition, .activeAttached)
    }

    // MARK: - 5. 15-Minute Age Gate Tests

    func testFifteenMinuteAgeGateBlocksRecentDetachedMCPAndAllowsAgedOrphan() throws {
        let scanner = makeScanner()
        let fourteenMin59Sec = AgentProcessRawRecord(
            pid: 7_001,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 899),
            processName: "npx",
            executablePath: "/opt/homebrew/bin/npx",
            rawArguments: ["npx", "-y", "@modelcontextprotocol/server-everything"]
        )
        let exactFifteenMin = AgentProcessRawRecord(
            pid: 7_002,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: startSeconds(ageSeconds: 900),
            processName: "npx",
            executablePath: "/opt/homebrew/bin/npx",
            rawArguments: ["npx", "-y", "@modelcontextprotocol/server-everything"]
        )

        let snapshot = scanner.buildSnapshot(
            rawProcesses: [fourteenMin59Sec, exactFifteenMin],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            orphanMinimumAgeSeconds: 900,
            now: referenceNow
        )

        let young = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 7_001 }))
        XCTAssertEqual(young.disposition, .activeAttached)
        XCTAssertTrue(young.isWithinOrphanGracePeriod)
        XCTAssertFalse(young.isReapableOrphan)

        let aged = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 7_002 }))
        XCTAssertEqual(aged.disposition, .orphanedCandidate)
        XCTAssertFalse(aged.isWithinOrphanGracePeriod)
        XCTAssertTrue(aged.isReapableOrphan)
    }

    // MARK: - 6. OrphanProcessReaper Fail-Closed Safety Tests

    private func makeOrphanNode(
        pid: Int32 = 8_200,
        parentPID: Int32 = 1,
        ownerUserID: UInt32? = nil,
        startSeconds: UInt64 = 1_749_990_000,
        executablePath: String? = "/Users/alice/.nvm/bin/node",
        role: AgentProcessRole = .mcpServer,
        disposition: AgentProcessDisposition = .orphanedCandidate,
        launchAgentLabel: String? = nil
    ) -> AgentProcessNode {
        AgentProcessNode(
            pid: pid,
            parentPID: parentPID,
            ownerUserID: ownerUserID ?? testUID,
            startSeconds: startSeconds,
            startMicroseconds: 123_456,
            name: "node",
            displayName: "@modelcontextprotocol/server-github",
            executablePath: executablePath,
            role: role,
            disposition: disposition,
            matchedSignature: "mcp:runner:node:@modelcontextprotocol/server-github",
            packageHint: "@modelcontextprotocol/server-github",
            redactedCommandSummary: "node @modelcontextprotocol/server-github",
            physicalFootprintBytes: 128 * 1_024 * 1_024,
            ageSeconds: 2_400,
            launchAgentLabel: launchAgentLabel,
            reason: "orphan",
            terminationImpact: "impact",
            homeDirectory: testHome
        )
    }

    private final class SignalRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _signals: [(pid: Int32, signal: Int32)] = []

        func record(pid: Int32, signal: Int32) {
            lock.lock()
            _signals.append((pid, signal))
            lock.unlock()
        }

        var signals: [(pid: Int32, signal: Int32)] {
            lock.lock()
            defer { lock.unlock() }
            return _signals
        }
    }

    func testReaperRefusesIdentityChangeOnStartSecondsOrExecutableMismatchWithZeroSignals() {
        let target = makeOrphanNode()
        let recorder = SignalRecorder()
        let uid = testUID

        // Case A: startSeconds changed (PID reused)
        let startChangedReaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in
                OrphanProcessLiveIdentity(
                    pid: target.pid,
                    parentPID: 1,
                    ownerUserID: uid,
                    startSeconds: target.startSeconds + 10,
                    startMicroseconds: target.startMicroseconds,
                    processName: "node",
                    executablePath: "/Users/alice/.nvm/bin/node"
                )
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                return 0
            },
            sleepHandler: { _ in }
        )
        XCTAssertEqual(startChangedReaper.reap(target).outcome, .identityChanged)
        XCTAssertTrue(recorder.signals.isEmpty)

        // Case B: executablePath changed
        let execChangedReaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in
                OrphanProcessLiveIdentity(
                    pid: target.pid,
                    parentPID: 1,
                    ownerUserID: uid,
                    startSeconds: target.startSeconds,
                    startMicroseconds: target.startMicroseconds,
                    processName: "python3",
                    executablePath: "/usr/bin/python3"
                )
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                return 0
            },
            sleepHandler: { _ in }
        )
        XCTAssertEqual(execChangedReaper.reap(target).outcome, .identityChanged)
        XCTAssertTrue(recorder.signals.isEmpty)
    }

    func testReaperRefusesWhenProcessIsNotOrphanedAnymore() {
        let target = makeOrphanNode()
        let recorder = SignalRecorder()
        let uid = testUID

        // Case A: ppid != 1
        let reparentedReaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in
                OrphanProcessLiveIdentity(
                    pid: target.pid,
                    parentPID: 1_234,
                    ownerUserID: uid,
                    startSeconds: target.startSeconds,
                    startMicroseconds: target.startMicroseconds,
                    processName: "node",
                    executablePath: "/Users/alice/.nvm/bin/node"
                )
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                return 0
            },
            sleepHandler: { _ in }
        )
        XCTAssertEqual(reparentedReaper.reap(target).outcome, .notOrphanedAnymore)
        XCTAssertTrue(recorder.signals.isEmpty)

        // Case B: active controlling TTY or active parent pipe
        let activePipeReaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in
                OrphanProcessLiveIdentity(
                    pid: target.pid,
                    parentPID: 1,
                    ownerUserID: uid,
                    startSeconds: target.startSeconds,
                    startMicroseconds: target.startMicroseconds,
                    processName: "node",
                    executablePath: "/Users/alice/.nvm/bin/node",
                    hasControllingTTY: false,
                    hasActiveParentPipe: true
                )
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                return 0
            },
            sleepHandler: { _ in }
        )
        XCTAssertEqual(activePipeReaper.reap(target).outcome, .notOrphanedAnymore)
        XCTAssertTrue(recorder.signals.isEmpty)
    }

    func testReaperRefusesSelfParentSystemNonOrphanAndOtherUserProcesses() {
        let recorder = SignalRecorder()
        let uid = testUID
        let reaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { pid in
                OrphanProcessLiveIdentity(
                    pid: pid,
                    parentPID: 1,
                    ownerUserID: uid,
                    flags: pid == 8_333 ? UInt32(PROC_FLAG_SYSTEM) : 0,
                    startSeconds: 1_749_990_000,
                    startMicroseconds: 123_456,
                    processName: "node",
                    executablePath: "/Users/alice/.nvm/bin/node"
                )
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                return 0
            },
            sleepHandler: { _ in }
        )

        let forbiddenTargets: [AgentProcessNode] = [
            makeOrphanNode(pid: testSelfPID),                           // self
            makeOrphanNode(pid: 9_000),                                 // parent/ancestor
            makeOrphanNode(pid: 1),                                     // launchd
            makeOrphanNode(pid: 8_300, ownerUserID: 502),               // other user
            makeOrphanNode(pid: 8_301, disposition: .activeAttached),   // active attached
            makeOrphanNode(pid: 8_302, disposition: .managedService, launchAgentLabel: "com.test.agent"),
            makeOrphanNode(pid: 8_303, role: .agentHost),               // host app
            makeOrphanNode(pid: 8_304, executablePath: nil),            // missing executable path
            makeOrphanNode(pid: 8_333)                                  // live PROC_FLAG_SYSTEM flag
        ]

        for node in forbiddenTargets {
            let result = reaper.reap(node, allowForceKill: true)
            if case .refused = result.outcome {
                // Expected fail-closed refusal
            } else {
                XCTFail("Expected .refused for PID \(node.pid), got \(result.outcome)")
            }
        }
        XCTAssertTrue(recorder.signals.isEmpty)
    }

    func testReaperSendsSIGTERMAndNeverSendsSIGKILLWithoutExplicitAllowForceKill() {
        let target = makeOrphanNode()
        let recorder = SignalRecorder()
        let liveIdentity = OrphanProcessLiveIdentity(
            pid: target.pid,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: target.startSeconds,
            startMicroseconds: target.startMicroseconds,
            processName: "node",
            executablePath: "/Users/alice/.nvm/bin/node"
        )

        // Process ignores SIGTERM and remains alive
        let stubbornReaper = OrphanProcessReaper(
            currentUserID: testUID,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in liveIdentity },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                return 0
            },
            sleepHandler: { _ in }
        )

        let result = stubbornReaper.reap(target, allowForceKill: false)
        XCTAssertEqual(result.outcome, .stillRunning)
        XCTAssertFalse(result.usedForceKill)
        XCTAssertEqual(recorder.signals.count, 1)
        XCTAssertEqual(recorder.signals.first?.pid, target.pid)
        XCTAssertEqual(recorder.signals.first?.signal, SIGTERM)
    }

    func testReaperEscalatesToSIGKILLOnlyWhenExplicitlyAuthorizedAndProducesSanitizedActivityEntry() {
        let target = makeOrphanNode()
        let recorder = SignalRecorder()
        final class State: @unchecked Sendable {
            let lock = NSLock()
            var alive = true
        }
        let state = State()
        let liveIdentity = OrphanProcessLiveIdentity(
            pid: target.pid,
            parentPID: 1,
            ownerUserID: testUID,
            startSeconds: target.startSeconds,
            startMicroseconds: target.startMicroseconds,
            processName: "node",
            executablePath: "/Users/alice/.nvm/bin/node"
        )

        let reaper = OrphanProcessReaper(
            currentUserID: testUID,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in
                state.lock.lock()
                defer { state.lock.unlock() }
                return state.alive ? liveIdentity : nil
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                if sig == SIGKILL {
                    state.lock.lock()
                    state.alive = false
                    state.lock.unlock()
                }
                return 0
            },
            sleepHandler: { _ in }
        )

        let batch = reaper.reap(nodes: [target], allowForceKill: true, now: { self.referenceNow })
        XCTAssertEqual(batch.terminatedCount, 1)
        XCTAssertEqual(batch.results.first?.outcome, .terminated)
        XCTAssertEqual(batch.results.first?.usedForceKill, true)
        XCTAssertEqual(recorder.signals.map(\.signal), [SIGTERM, SIGKILL])

        XCTAssertEqual(batch.activityEntry.outcome, .success)
        XCTAssertEqual(batch.activityEntry.affectedItems, 1)
        XCTAssertEqual(batch.activityEntry.bytes, target.physicalFootprintBytes)
        XCTAssertEqual(batch.activityEntry.category, .other)
        XCTAssertFalse(batch.activityEntry.detail.contains("/Users/alice"))
    }

    func testReaperAbortsForceKillIfIdentityChangesDuringGracefulWait() {
        let target = makeOrphanNode()
        let recorder = SignalRecorder()
        let uid = testUID
        final class Counter: @unchecked Sendable {
            let lock = NSLock()
            var lookups = 0
        }
        let counter = Counter()

        let reaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in
                counter.lock.lock()
                counter.lookups += 1
                let count = counter.lookups
                counter.lock.unlock()

                // First lookup (before SIGTERM) matches; next lookup simulates PID reuse!
                return OrphanProcessLiveIdentity(
                    pid: target.pid,
                    parentPID: 1,
                    ownerUserID: uid,
                    startSeconds: count == 1 ? target.startSeconds : target.startSeconds + 99,
                    startMicroseconds: target.startMicroseconds,
                    processName: "node",
                    executablePath: "/Users/alice/.nvm/bin/node"
                )
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                return 0
            },
            sleepHandler: { _ in }
        )

        let result = reaper.reap(target, allowForceKill: true)
        XCTAssertEqual(result.outcome, .identityChanged)
        XCTAssertEqual(recorder.signals.map(\.signal), [SIGTERM], "Must NEVER send SIGKILL after PID identity changes")
    }

    func testReaperTerminatesGracefullyOnSIGTERMWithoutSendingSIGKILL() {
        let target = makeOrphanNode()
        let recorder = SignalRecorder()
        final class AliveFlag: @unchecked Sendable {
            let lock = NSLock()
            var alive = true
        }
        let flag = AliveFlag()
        let uid = testUID
        let liveIdentity = OrphanProcessLiveIdentity(
            pid: target.pid,
            parentPID: 1,
            ownerUserID: uid,
            startSeconds: target.startSeconds,
            startMicroseconds: target.startMicroseconds,
            processName: "node",
            executablePath: "/Users/alice/.nvm/bin/node"
        )

        let reaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in
                flag.lock.lock()
                defer { flag.lock.unlock() }
                return flag.alive ? liveIdentity : nil
            },
            signalSender: { pid, sig in
                recorder.record(pid: pid, signal: sig)
                if sig == SIGTERM {
                    flag.lock.lock()
                    flag.alive = false
                    flag.lock.unlock()
                }
                return 0
            },
            sleepHandler: { _ in }
        )

        let result = reaper.reap(target, allowForceKill: true)
        XCTAssertEqual(result.outcome, .terminated)
        XCTAssertFalse(result.usedForceKill)
        XCTAssertFalse(result.wasAlreadyExited)
        XCTAssertEqual(recorder.signals.map(\.signal), [SIGTERM])
    }

    func testReaperHandlesEPERMAndPreviewFiltering() {
        let orphan = makeOrphanNode(pid: 8_401)
        let active = makeOrphanNode(pid: 8_402, disposition: .activeAttached)
        let uid = testUID
        let liveIdentity = OrphanProcessLiveIdentity(
            pid: orphan.pid,
            parentPID: 1,
            ownerUserID: uid,
            startSeconds: orphan.startSeconds,
            startMicroseconds: orphan.startMicroseconds,
            processName: "node",
            executablePath: "/Users/alice/.nvm/bin/node"
        )

        let reaper = OrphanProcessReaper(
            currentUserID: uid,
            currentProcessID: testSelfPID,
            protectedAncestorPIDs: [0, 1, 9_000],
            homeDirectory: testHome,
            liveProcessLookup: { _ in liveIdentity },
            signalSender: { _, _ in EPERM },
            sleepHandler: { _ in }
        )

        let preview = reaper.preview(for: [orphan, active])
        XCTAssertEqual(preview.eligibleCount, 1)
        XCTAssertEqual(preview.refusedCount, 1)
        XCTAssertEqual(preview.estimatedReclaimableBytes, orphan.physicalFootprintBytes)

        let result = reaper.reap(orphan)
        if case .refused(let reason) = result.outcome {
            XCTAssertTrue(reason.contains("权限"))
        } else {
            XCTFail("Expected .refused on EPERM, got \(result.outcome)")
        }
    }

    func testAllKnownAgentHostsAndMCPSubcommandsAreRecognizedAndGrouped() throws {
        let scanner = makeScanner()
        let records: [AgentProcessRawRecord] = [
            AgentProcessRawRecord(
                pid: 9_100, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 4_000),
                processName: "Claude",
                executablePath: "/Applications/Claude.app/Contents/MacOS/Claude",
                physicalFootprintBytes: 300 * 1_024 * 1_024
            ),
            AgentProcessRawRecord(
                pid: 9_101, parentPID: 9_100, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 3_500),
                processName: "bunx",
                executablePath: "/Users/alice/.bun/bin/bunx",
                rawArguments: ["bunx", "@playwright/mcp@latest", "--headless"],
                physicalFootprintBytes: 80 * 1_024 * 1_024
            ),
            AgentProcessRawRecord(
                pid: 9_102, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 4_000),
                processName: "Electron",
                executablePath: "/Applications/Visual Studio Code.app/Contents/MacOS/Electron",
                physicalFootprintBytes: 350 * 1_024 * 1_024
            ),
            AgentProcessRawRecord(
                pid: 9_103, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 4_000),
                processName: "Windsurf",
                executablePath: "/Applications/Windsurf.app/Contents/MacOS/Windsurf"
            ),
            AgentProcessRawRecord(
                pid: 9_104, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 4_000),
                processName: "Antigravity",
                executablePath: "/Applications/Antigravity.app/Contents/MacOS/Antigravity"
            ),
            AgentProcessRawRecord(
                pid: 9_105, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 4_000),
                processName: "T3 Code",
                executablePath: "/Applications/T3 Code.app/Contents/MacOS/T3 Code"
            ),
            AgentProcessRawRecord(
                pid: 9_106, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 4_000),
                processName: "zed",
                executablePath: "/Applications/Zed.app/Contents/MacOS/zed"
            ),
            AgentProcessRawRecord(
                pid: 9_107, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 2_000),
                processName: "codex",
                executablePath: "/opt/homebrew/bin/codex",
                rawArguments: ["codex", "mcp-server"],
                physicalFootprintBytes: 60 * 1_024 * 1_024
            ),
            AgentProcessRawRecord(
                pid: 9_108, parentPID: 1, ownerUserID: testUID,
                startSeconds: startSeconds(ageSeconds: 2_000),
                processName: "claude",
                executablePath: "/opt/homebrew/bin/claude",
                rawArguments: ["claude", "mcp", "serve"],
                physicalFootprintBytes: 70 * 1_024 * 1_024
            )
        ]

        let snapshot = scanner.buildSnapshot(
            rawProcesses: records,
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: referenceNow
        )

        let hostNames = Set(snapshot.hostNodes.map(\.displayName))
        XCTAssertTrue(hostNames.contains("Claude"))
        XCTAssertTrue(hostNames.contains("VS Code"))
        XCTAssertTrue(hostNames.contains("Windsurf"))
        XCTAssertTrue(hostNames.contains("Antigravity"))
        XCTAssertTrue(hostNames.contains("T3 Code"))
        XCTAssertTrue(hostNames.contains("Zed"))

        let playwrightMCP = try XCTUnwrap(snapshot.nodes.first(where: { $0.pid == 9_101 }))
        XCTAssertEqual(playwrightMCP.role, .mcpServer)
        XCTAssertEqual(playwrightMCP.disposition, .activeAttached)
        XCTAssertEqual(playwrightMCP.anchorHostName, "Claude")

        XCTAssertEqual(snapshot.orphanCount, 2)
        XCTAssertEqual(snapshot.reclaimableOrphanBytes, 130 * 1_024 * 1_024)
        XCTAssertEqual(snapshot.hostGroups.first?.disposition, .orphanedCandidate)
        XCTAssertEqual(snapshot.hostGroups.first?.nodes.count, 2)
    }
}

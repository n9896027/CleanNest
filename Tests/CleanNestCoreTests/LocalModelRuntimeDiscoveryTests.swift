import Darwin
import XCTest
@testable import CleanNestCore

final class LocalModelRuntimeDiscoveryTests: XCTestCase {
    func testLsofParserKeepsProcessAndListenerIdentity() throws {
        let output = """
        p46159
        comlx-server
        f4
        n127.0.0.1:8080
        p222
        collama
        f9
        n*:11434
        p333
        cllama-server
        f7
        n[::1]:9000
        """

        let records = LocalModelRuntimeDiscovery.parseLsofFieldOutput(output)
        XCTAssertEqual(records.count, 3)
        XCTAssertEqual(records[0].pid, 46_159)
        XCTAssertEqual(records[0].commandName, "omlx-server")
        XCTAssertEqual(records[0].listener, LocalModelListener(host: "127.0.0.1", port: 8_080))
        XCTAssertEqual(records[1].listener, LocalModelListener(host: "*", port: 11_434))
        XCTAssertTrue(records[1].listener.isWildcard)
        XCTAssertEqual(records[2].listener, LocalModelListener(host: "::1", port: 9_000))
        XCTAssertTrue(records[2].listener.isLoopback)
    }

    func testPlatformClassifierUsesRuntimeEvidenceWithoutGenericPythonGuess() {
        XCTAssertEqual(LocalModelRuntimeDiscovery.classifyPlatform(text: "omlx-server"), .omlx)
        XCTAssertEqual(
            LocalModelRuntimeDiscovery.classifyPlatform(text: "python -m mlx_lm.server --port 8080"),
            .mlxLM
        )
        XCTAssertEqual(
            LocalModelRuntimeDiscovery.classifyPlatform(text: "/Users/example/.mlx-serve/bin/mlx-serve --port 11234"),
            .mlxServe
        )
        XCTAssertEqual(LocalModelRuntimeDiscovery.classifyPlatform(text: "/opt/homebrew/bin/ollama serve"), .ollama)
        XCTAssertEqual(LocalModelRuntimeDiscovery.classifyPlatform(text: "LM Studio"), .lmStudio)
        XCTAssertEqual(LocalModelRuntimeDiscovery.classifyPlatform(text: "llama-server -m model.gguf"), .llamaCPP)
        XCTAssertNil(LocalModelRuntimeDiscovery.classifyPlatform(text: "python app.py"))
    }

    func testProcessParserUsesFullArgvPathWhenPSCommIsTruncated() throws {
        let output = "54748 501 123 Fri Sep 11 13:33:33 2026 /Users/zone/.mlx /Users/zone/.mlx-serve/bin/mlx-serve --serve --port 11234"
        let record = try XCTUnwrap(LocalModelRuntimeDiscovery.parseProcessList(output)[54_748])

        XCTAssertEqual(record.snapshot.commandName, "/Users/zone/.mlx")
        XCTAssertEqual(
            record.snapshot.executablePath,
            "/Users/zone/.mlx-serve/bin/mlx-serve"
        )
        XCTAssertEqual(record.platform, .mlxServe)
    }

    func testRuntimeRequiresAPIEvidenceBeforeHealthyState() {
        let process = LocalModelProcessSnapshot(
            pid: 42,
            commandName: "omlx-server",
            executablePath: nil,
            residentMemoryBytes: 100,
            startedAt: nil
        )
        let unverified = LocalModelRuntimeInstance(
            id: "omlx:42:8080",
            platform: .omlx,
            phase: .runningUnverified,
            modelIDs: [],
            defaultModelID: nil,
            process: process,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 8_080)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .listener],
            diagnostic: "API 未确认"
        )
        let snapshot = LocalModelRuntimeSnapshot(instances: [unverified], diagnostic: "待确认")

        XCTAssertEqual(snapshot.phase, .runningUnverified)
        XCTAssertTrue(snapshot.healthyInstances.isEmpty)
        XCTAssertNil(snapshot.primaryInstance?.primaryModelID)
    }

    func testModelIDsRejectPathsAndOwnershipMatchesExactPID() {
        let process = LocalModelProcessSnapshot(
            pid: 4_615,
            commandName: "omlx-server",
            executablePath: nil,
            residentMemoryBytes: nil,
            startedAt: nil
        )
        let runtime = LocalModelRuntimeInstance(
            id: "omlx:4615:8080",
            platform: .omlx,
            phase: .runningHealthy,
            modelIDs: [
                "/Users/example/Qwen",
                "file:///tmp/model",
                "Qwen3.8-27B-Uncensored-8bit",
                "qwen3.8-27b-uncensored-8bit"
            ],
            defaultModelID: "Qwen3.8-27B-Uncensored-8bit",
            process: process,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 8_080)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .listener, .platformAPI],
            diagnostic: "健康"
        )

        XCTAssertEqual(runtime.modelIDs, ["Qwen3.8-27B-Uncensored-8bit"])
        XCTAssertEqual(runtime.primaryModelID, "Qwen3.8-27B-Uncensored-8bit")
        XCTAssertFalse(runtime.markingOwned(processID: 99).isOwnedByCleanNest)
        XCTAssertTrue(runtime.markingOwned(processID: 4_615).isOwnedByCleanNest)
        XCTAssertTrue(runtime.markingOwned(processID: 4_615).canStopDirectly)
    }

    func testWildcardListenerIsNotMistakenForLoopback() throws {
        let wildcard = try XCTUnwrap(LocalModelRuntimeDiscovery.parseListener("*:8080"))
        XCTAssertTrue(wildcard.isWildcard)
        XCTAssertFalse(wildcard.isLoopback)
        XCTAssertEqual(wildcard.displayAddress, "0.0.0.0:8080")
    }

    func testExternalStopRequiresStrongIdentityAndKnownRuntimeEvidence() {
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let process = LocalModelProcessSnapshot(
            pid: 4_615,
            commandName: "omlx-server",
            executablePath: "/opt/homebrew/bin/omlx-server",
            residentMemoryBytes: nil,
            startedAt: startedAt,
            ownerUserID: UInt32(getuid())
        )
        let external = LocalModelRuntimeInstance(
            id: "omlx:4615:8080",
            platform: .omlx,
            phase: .runningHealthy,
            modelIDs: ["model-short-id"],
            defaultModelID: "model-short-id",
            process: process,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 8_080)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .listener, .platformAPI],
            diagnostic: "健康"
        )

        XCTAssertTrue(external.canRequestExternalStop)
        XCTAssertFalse(external.markingOwned(processID: 4_615).canRequestExternalStop)

        let weakIdentity = LocalModelRuntimeInstance(
            id: "omlx:4615:process",
            platform: .omlx,
            phase: .runningUnverified,
            modelIDs: [],
            defaultModelID: nil,
            process: LocalModelProcessSnapshot(
                pid: 4_615,
                commandName: "omlx-server",
                executablePath: nil,
                residentMemoryBytes: nil,
                startedAt: nil
            ),
            listeners: [],
            exposure: .unknown,
            localNetworkAddresses: [],
            evidence: [.process],
            diagnostic: "只有进程证据"
        )
        XCTAssertFalse(weakIdentity.canRequestExternalStop)

        let unknownWithoutAPI = LocalModelRuntimeInstance(
            id: "openAICompatible:4615:8080",
            platform: .openAICompatible,
            phase: .runningUnverified,
            modelIDs: [],
            defaultModelID: nil,
            process: process,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 8_080)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .listener],
            diagnostic: "API 未确认"
        )
        XCTAssertFalse(unknownWithoutAPI.canRequestExternalStop)
    }

    func testExternalStopIdentityValidationRejectsPIDReuse() {
        let expected = LocalModelProcessSnapshot(
            pid: 42,
            commandName: "ollama",
            executablePath: "/opt/homebrew/bin/ollama",
            residentMemoryBytes: nil,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            ownerUserID: UInt32(getuid())
        )
        let matching = LocalModelProcessSnapshot(
            pid: 42,
            commandName: "ollama",
            executablePath: "/opt/homebrew/bin/ollama",
            residentMemoryBytes: nil,
            startedAt: Date(timeIntervalSince1970: 1_700_000_001),
            ownerUserID: UInt32(getuid())
        )
        let reused = LocalModelProcessSnapshot(
            pid: 42,
            commandName: "other",
            executablePath: "/tmp/other",
            residentMemoryBytes: nil,
            startedAt: Date(timeIntervalSince1970: 1_700_000_100),
            ownerUserID: UInt32(getuid())
        )

        XCTAssertNil(
            LocalModelExternalControlPolicy.identityMismatchReason(
                expected: expected,
                observed: matching
            )
        )
        XCTAssertNotNil(
            LocalModelExternalControlPolicy.identityMismatchReason(
                expected: expected,
                observed: reused
            )
        )
    }

    func testRuntimeDiscoveryNeverFollowsHTTPRedirects() throws {
        let proposed = URLRequest(
            url: try XCTUnwrap(URL(string: "http://192.168.1.10:8080/v1/models"))
        )

        XCTAssertNil(LocalModelRuntimeNetworkPolicy.redirectedRequest(proposed))
    }

    func testOpenAIModelsParserRecoversMalformedMLXServeYarnBracesAndFiltersUnloadedModels() throws {
        // Exact upstream `mlx-serve` malformed JSON pattern: `yarn` overrides serialize
        // an extra `}` (`}}}}`) inside the first element of `data`.
        let payload = #"""
        {"object":"list","data":[{"id":"Veedy-Qwen3.8-Flash-Next-heretic-2-MLX-Serve-iQ-MLX-4.7bpw","object":"model","created":1796454858,"owned_by":"mlx-serve","loaded":true,"state":"ready","bytes_resident":75303252216,"meta":{"yarn":{"overrides":{"text_config":{"rope_parameters":{"rope_type":"yarn","factor":4},"max_position_embeddings":1048576}},"window":1048576}}}},{"id":"vanch007-Qwen4-35B-A3B-Uncensored-oQ6e-mtp","object":"model","created":0,"owned_by":"mlx-serve","loaded":false,"state":"unloaded","bytes_resident":0}]}
        """#
        let parsed = try XCTUnwrap(OpenAIModelsResponseParser.parse(Data(payload.utf8)))
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].id, "Veedy-Qwen3.8-Flash-Next-heretic-2-MLX-Serve-iQ-MLX-4.7bpw")
        XCTAssertEqual(parsed[0].ownedBy, "mlx-serve")
        XCTAssertEqual(parsed[0].bytesResident, 75_303_252_216)
        XCTAssertTrue(parsed[0].isResidentInMemory)
        XCTAssertEqual(parsed[1].id, "vanch007-Qwen4-35B-A3B-Uncensored-oQ6e-mtp")
        XCTAssertFalse(parsed[1].isResidentInMemory)

        let resident = parsed.filter(\.isResidentInMemory)
        XCTAssertEqual(resident.map(\.id), ["Veedy-Qwen3.8-Flash-Next-heretic-2-MLX-Serve-iQ-MLX-4.7bpw"])
    }

    func testOpenAIModelsParserMarksAllUnloadedCatalogModelsNonResident() throws {
        let payload = #"""
        {"object":"list","data":[{"id":"model-a","owned_by":"mlx-serve","loaded":false,"state":"unloaded","bytes_resident":0},{"id":"model-b","owned_by":"mlx-serve","state":"not-loaded"}]}
        """#
        let parsed = try XCTUnwrap(OpenAIModelsResponseParser.parse(Data(payload.utf8)))
        XCTAssertEqual(parsed.count, 2)
        XCTAssertTrue(parsed.filter(\.isResidentInMemory).isEmpty)
    }

    func testProcessParserHandlesFourColumnFormatWithParentPID() throws {
        let output = """
        48000 1 501 8192 Sat Dec 5 15:40:00 2026 /Applications/Ollama.app/Contents/MacOS/Ollama /Applications/Ollama.app/Contents/MacOS/Ollama
        48001 48000 501 123456 Sat Dec 5 15:40:01 2026 /opt/homebrew/bin/ollama /opt/homebrew/bin/ollama serve
        """
        let parsed = LocalModelRuntimeDiscovery.parseProcessList(output)
        let server = try XCTUnwrap(parsed[48_001])

        XCTAssertEqual(server.platform, .ollama)
        XCTAssertEqual(server.snapshot.parentPID, 48_000)
        XCTAssertEqual(server.snapshot.parentExecutablePath, "/Applications/Ollama.app/Contents/MacOS/Ollama")
        XCTAssertEqual(server.snapshot.residentMemoryBytes, 123_456 * 1_024)
    }

    func testProcessParserPrefersProcPidpathForPathsContainingSpaces() throws {
        let output = """
        49123 1 501 65536 Sat Dec 5 15:40:00 2026 /Applications/LM /Applications/LM Studio.app/Contents/MacOS/LM Studio --headless
        """
        let fullPath = "/Applications/LM Studio.app/Contents/MacOS/LM Studio"
        let parsed = LocalModelRuntimeDiscovery.parseProcessList(output) { pid in
            pid == 49_123 ? fullPath : nil
        }
        let record = try XCTUnwrap(parsed[49_123])
        XCTAssertEqual(record.platform, .lmStudio)
        XCTAssertEqual(record.snapshot.executablePath, fullPath)

        // Re-verification against proc_pidpath-sourced MemoryProcessSnapshot succeeds.
        let observed = MemoryProcessSnapshot(
            pid: 49_123,
            parentPID: 1,
            name: "LM Studio",
            applicationName: "LM Studio",
            executablePath: fullPath,
            physicalFootprintBytes: 65_536 * 1_024,
            residentBytes: 65_536 * 1_024,
            cpuPercent: nil,
            ownerUserID: 501,
            startSeconds: UInt64(max(0, Int64(record.snapshot.startedAt?.timeIntervalSince1970 ?? 0))),
            startMicroseconds: 0,
            purpose: "model",
            terminationImpact: "stops model",
            protectionReason: nil
        )
        XCTAssertNil(
            LocalModelExternalControlPolicy.identityMismatchReason(
                expected: record.snapshot,
                observed: observed
            )
        )
    }

    func testDisabledSupervisorPreservesRestartEntryWhenAnotherSamePlatformInstanceRuns() {
        let disabledSupervisor = LocalModelSupervisorSnapshot(
            label: "com.zone.mlx-serve-coder",
            domain: "gui/501",
            kind: .userLaunchAgent,
            sourcePath: "/Users/test/Library/LaunchAgents/com.zone.mlx-serve-coder.plist",
            sourceDeviceID: 1,
            sourceFileID: 99,
            programName: "mlx-serve",
            keepAlive: true,
            runAtLoad: true,
            isLoaded: false,
            isDisabled: true,
            processID: nil,
            isOwnedByCurrentUser: true,
            platform: .mlxServe
        )
        let idleEnabledSupervisor = LocalModelSupervisorSnapshot(
            label: "com.zone.mlx-serve-idle",
            domain: "gui/501",
            kind: .userLaunchAgent,
            sourcePath: "/Users/test/Library/LaunchAgents/com.zone.mlx-serve-idle.plist",
            sourceDeviceID: 1,
            sourceFileID: 100,
            programName: "mlx-serve",
            keepAlive: false,
            runAtLoad: false,
            isLoaded: false,
            isDisabled: false,
            processID: nil,
            isOwnedByCurrentUser: true,
            platform: .mlxServe
        )

        let stopped = LocalModelRuntimeDiscovery.stoppedSupervisorInstances(
            from: [disabledSupervisor, idleEnabledSupervisor],
            representedSupervisorIDs: ["gui/501/com.zone.mlx-serve-flash"],
            activePlatforms: [.mlxServe]
        )

        XCTAssertEqual(stopped.count, 1)
        XCTAssertEqual(stopped.first?.supervisor?.label, "com.zone.mlx-serve-coder")
        XCTAssertEqual(stopped.first?.supervisor?.canEnable, true)
    }

    func testProcessParserExtractsSingleModelPathsWithoutTreatingCollectionRootFlagsAsActive() throws {
        let output = """
        61001 1 501 2048 Fri Sep 11 13:33:33 2026 llama-server /opt/homebrew/bin/llama-server -m /Users/dev/.lmstudio/models/acme/Model-7B-GGUF/Model-7B-Q4.gguf --port 8080
        61002 1 501 2048 Fri Sep 11 13:33:33 2026 python3 /usr/bin/python3 -m mlx_lm.server --model=/Users/dev/Models/MLX/acme-Model-35B-Q6 --port 8081
        61003 1 501 2048 Fri Sep 11 13:33:33 2026 mlx-serve /Users/dev/.mlx-serve/bin/mlx-serve --model-dir /Users/dev/.mlx-serve/models --port 11234
        """
        let records = LocalModelRuntimeDiscovery.parseProcessList(output)
        XCTAssertEqual(
            records[61_001]?.modelPaths,
            ["/Users/dev/.lmstudio/models/acme/Model-7B-GGUF/Model-7B-Q4.gguf"]
        )
        XCTAssertEqual(
            records[61_002]?.modelPaths,
            ["/Users/dev/Models/MLX/acme-Model-35B-Q6"]
        )
        XCTAssertEqual(records[61_003]?.modelPaths, [])
    }

    func testLocalModelRuntimeInstanceDecodesLegacyJSONWithoutModelPathsKey() throws {
        let legacyJSON = """
        {
          "id": "mlxServe:100:11234",
          "platform": "mlxServe",
          "phase": "runningHealthy",
          "modelIDs": ["acme-Model-35B-Q6"],
          "defaultModelID": "acme-Model-35B-Q6",
          "listeners": [{"host": "127.0.0.1", "port": 11234}],
          "exposure": "localOnly",
          "localNetworkAddresses": [],
          "evidence": ["platformAPI"],
          "isOwnedByCleanNest": false,
          "diagnostic": "ok"
        }
        """
        let decoded = try JSONDecoder().decode(
            LocalModelRuntimeInstance.self,
            from: Data(legacyJSON.utf8)
        )
        XCTAssertEqual(decoded.platform, .mlxServe)
        XCTAssertEqual(decoded.modelIDs, ["acme-Model-35B-Q6"])
        XCTAssertEqual(decoded.modelPaths, [])
    }
}

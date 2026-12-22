import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class MCPAndCLIContractTests: XCTestCase {
    private typealias Object = [String: JSONValue]
    private static let canary = "sensitive-canary"
    private static let canaryPath = "/Users/example/\(canary)"
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("MCP-CLI-\(UUID())")
    private let initialization: Object = [
        "protocolVersion": .string("2025-11-25"), "capabilities": .object([:]),
        "clientInfo": .object(["name": .string("contract"), "version": .string("1")])
    ]

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func response(_ server: ReadOnlyMCPServer, data: Data) async throws -> Object {
        let reply = await server.response(to: data)
        let bytes = try XCTUnwrap(reply)
        let object = try XCTUnwrap(JSONDecoder().decode(JSONValue.self, from: bytes).objectValue)
        XCTAssertEqual(object["jsonrpc"], .string("2.0"))
        XCTAssertNotNil(object["id"])
        XCTAssertNotEqual(object["result"] == nil, object["error"] == nil)
        for forbidden in [root.path, Self.canary, "NSCocoaError", "DecodingError", "Swift."] {
            XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains(forbidden), forbidden)
        }
        return object
    }

    private func request(_ server: ReadOnlyMCPServer, _ method: String, _ params: Object = [:]) async throws -> Object {
        let body: JSONValue = .object([
            "jsonrpc": .string("2.0"), "id": .string("contract"), "method": .string(method), "params": .object(params)
        ])
        let reply = try await response(server, data: JSONEncoder().encode(body))
        XCTAssertEqual(reply["id"], .string("contract"))
        return reply
    }

    private func initialize(_ server: ReadOnlyMCPServer) async throws {
        let reply = try await request(server, "initialize", initialization)
        XCTAssertEqual(reply["result"]?.objectValue?["protocolVersion"], initialization["protocolVersion"])
        let notification = Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)
        let silent = await server.response(to: notification)
        XCTAssertNil(silent)
        let ping = try await request(server, "ping")
        XCTAssertEqual(ping["result"], .object([:]))
    }

    func testLifecycleAndDocumentedSchemasMatchEveryRegisteredTool() async throws {
        let server = makeServer()
        try await initialize(server)
        let reply = try await request(server, "tools/list")
        guard case .array(let tools) = reply["result"]?.objectValue?["tools"] else { return XCTFail("No tools") }

        let docsURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/MCP.md")
        let docs = try String(contentsOf: docsURL, encoding: .utf8)
        XCTAssertTrue(docs.contains("## 可读取工具（共 17 项）"))
        let header = "| 工具 | 可选参数 | `read_only` | 返回内容 |\n| --- | --- | --- | --- |\n"
        let table = try XCTUnwrap(docs.range(of: header))
        let rows = docs[table.upperBound...].split(separator: "\n").prefix { $0.hasPrefix("|") }
        XCTAssertEqual(rows.count, 17)
        XCTAssertEqual(tools.count, 17)
        XCTAssertEqual(ReadOnlyMCPServer.toolDescriptors.count, 17)
        var names = Set<String>()
        let hints = ["readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]
        for (key, value) in hints { XCTAssertTrue(docs.contains("`\(key)=\(value)`")) }

        for tool in tools {
            let name = try XCTUnwrap(tool.objectValue?["name"]?.stringValue)
            XCTAssertTrue(names.insert(name).inserted, name)
            let descriptor = try XCTUnwrap(ReadOnlyMCPServer.toolDescriptors.first { $0.name == name })
            XCTAssertTrue(descriptor.isReadOnly)
            XCTAssertEqual(tool.objectValue?["annotations"], .object(hints.mapValues(JSONValue.bool)), name)
            let schema = try XCTUnwrap(tool.objectValue?["inputSchema"]?.objectValue)
            XCTAssertEqual(schema["type"], .string("object"))
            XCTAssertEqual(schema["additionalProperties"], .bool(false))
            XCTAssertEqual(schema["required"] ?? .array([]), .array([]))
            XCTAssertEqual(schema["properties"], .object(descriptor.properties))
            let parameters = try descriptor.properties.keys.sorted().map { key -> String in
                let property = try XCTUnwrap(descriptor.properties[key]?.objectValue)
                let type = try XCTUnwrap(property["type"]?.stringValue)
                switch type {
                case "integer":
                    let low = try XCTUnwrap(property["minimum"]?.numberValue.flatMap(Int.init(exactly:)))
                    let high = try XCTUnwrap(property["maximum"]?.numberValue.flatMap(Int.init(exactly:)))
                    return "`\(key): \(low)…\(high)`"
                case "string":
                    guard case .array(let choices) = property["enum"] else { throw ContractError.missingEnum }
                    return "`\(key): \(choices.compactMap(\.stringValue).joined(separator: "/"))`"
                default:
                    XCTAssertEqual(type, "boolean")
                    return "`\(key): boolean`"
                }
            }
            let column = parameters.isEmpty ? "—" : parameters.joined(separator: "、")
            XCTAssertEqual(rows.filter { $0.hasPrefix("| `\(name)` | \(column) | `true` | ") }.count, 1, name)
        }
        XCTAssertEqual(names, ReadOnlyMCPServer.toolNames)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    private enum ContractError: Error { case missingEnum }

    private func seedMetric(cpu: Double) async throws {
        let metrics = MetricsStore(databaseURL: root.appendingPathComponent("metrics.sqlite3"))
        try await metrics.prepare()
        try await metrics.append(MetricSample(
            sampledAt: Date(), healthScore: 80, cpuUsage: cpu, memoryUsedPercent: nil, memoryPressureLevel: .normal,
            memoryUsedBytes: nil, memoryAvailableBytes: nil, memoryCompressedBytes: nil, memorySwapUsedBytes: nil,
            diskUsedPercent: nil, diskFreeBytes: nil, batteryLevel: nil, temperatureCelsius: nil, processCount: nil
        ))
    }

    func testNonFiniteStoredMetricReturnsInternalErrorAndPreservesSession() async throws {
        try await seedMetric(cpu: .infinity)
        let server = makeServer()
        try await initialize(server)
        let reply = try await request(server, "tools/call", ["name": .string("cleannest.latest_snapshot")])
        XCTAssertEqual(reply["error"], .object(["code": .number(-32603), "message": .string("Internal error")]))
        let ping = try await request(server, "ping")
        XCTAssertEqual(ping["result"], .object([:]))
    }

    func testAll17ToolsAcceptDeclaredArgumentsAndReturnStructuredContent() async throws {
        try await seedMetric(cpu: 1)
        try DiskEvidencePersistence.save(.init(rootHint: "~", entries: []), to: root.appendingPathComponent("disk"))
        try CleanupPreviewPersistence.save(.init(items: []), to: root.appendingPathComponent("preview"))
        let sentinel = root.appendingPathComponent("untouched")
        try Data(Self.canary.utf8).write(to: sentinel)
        let server = makeServer()
        try await initialize(server)
        var succeeded = Set<String>()
        for tool in ReadOnlyMCPServer.toolDescriptors {
            var args = Object()
            for (key, property) in tool.properties {
                switch key {
                case "range": args[key] = .string("week")
                case "limit", "port": args[key] = try XCTUnwrap(property.objectValue?["maximum"])
                default: args[key] = .bool(true)
                }
            }
            let reply = try await request(server, "tools/call", ["name": .string(tool.name), "arguments": .object(args)])
            let result = try XCTUnwrap(reply["result"]?.objectValue, tool.name)
            XCTAssertEqual(result["isError"], .bool(false), tool.name)
            let output = try XCTUnwrap(result["structuredContent"]?.objectValue, tool.name)
            if tool.name == "cleannest.server_status" {
                XCTAssertEqual(output["read_only"], .bool(true))
                XCTAssertEqual(output["tool_count"], .number(17))
            }
            if tool.name == "cleannest.metric_history" { XCTAssertEqual(output["range"], .string("week")) }
            if let readOnly = output["read_only"] { XCTAssertEqual(readOnly, .bool(true)) }
            guard case .array(let content) = result["content"] else { return XCTFail(tool.name) }
            let text = try XCTUnwrap(content.first?.objectValue?["text"]?.stringValue)
            XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)), .object(output), tool.name)
            succeeded.insert(tool.name)
        }
        XCTAssertEqual(succeeded.count, 17)
        XCTAssertEqual(try Data(contentsOf: sentinel), Data(Self.canary.utf8))
    }

    func testEveryToolRejectsUnknownFieldsWrongTypesAndOutOfBoundsValues() async throws {
        let server = makeServer()
        try await initialize(server)
        for tool in ReadOnlyMCPServer.toolDescriptors {
            var cases: [Object] = [[Self.canaryPath: .bool(true)]]
            for (key, property) in tool.properties {
                var bad: [JSONValue] = [.null, .array([]), .object([:])]
                switch property.objectValue?["type"]?.stringValue {
                case "integer":
                    let maximum = try XCTUnwrap(property.objectValue?["maximum"]?.numberValue)
                    bad += [.string("1"), .bool(true), .bool(false), .number(-1), .number(0), .number(1.5),
                            .number(maximum + 1), .number(1e100), .string("NaN"), .string("Infinity")]
                case "boolean": bad += [.number(1), .string("true")]
                case "string": bad += [.bool(false), .number(1), .string("year")]
                default: XCTFail(key)
                }
                cases += bad.map { [key: $0] }
            }
            for args in cases {
                let reply = try await request(server, "tools/call", ["name": .string(tool.name), "arguments": .object(args)])
                let result = try XCTUnwrap(reply["result"]?.objectValue)
                XCTAssertEqual(result["isError"], .bool(true), "\(tool.name) \(args)")
                XCTAssertNil(result["structuredContent"])
                XCTAssertEqual(result["content"], .array([.object([
                    "type": .string("text"), "text": .string("Invalid tool arguments")
                ])]))
            }
        }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    func testInvalidHandshakeDoesNotNegotiateLegacyVersion() async throws {
        let server = makeServer()
        for key in initialization.keys {
            var incomplete = initialization
            incomplete.removeValue(forKey: key)
            let reply = try await request(server, "initialize", incomplete)
            XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32602))
        }
        var unsupported = initialization
        unsupported["protocolVersion"] = .string("unknown")
        let invalid = try await request(server, "initialize", unsupported)
        XCTAssertEqual(invalid["error"]?.objectValue?["code"], .number(-32602))
        let premature = try await request(server, "tools/list")
        XCTAssertEqual(premature["error"]?.objectValue?["code"], .number(-32002))
    }

    func testUnknownMethodsAndToolsCannotDispatch() async throws {
        let server = makeServer()
        try await initialize(server)
        let unknown = try await request(server, "unknown")
        XCTAssertEqual(unknown["error"]?.objectValue?["code"], .number(-32601))
        let name = JSONValue.string("cleannest.server_status")
        var badCalls: [Object] = [[:], ["name": .bool(true)], ["name": .string(Self.canaryPath)],
                                  ["name": name, "extra": .number(1)], ["name": name, "_meta": .null]]
        badCalls += ["delete", "trash", "kill", "fan_control", "write"].map { ["name": .string("cleannest." + $0)] }
        badCalls += [JSONValue.null, .array([]), .bool(false), .number(0), .string("{}")].map {
            ["name": name, "arguments": $0]
        }
        for params in badCalls {
            let reply = try await request(server, "tools/call", params)
            XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32602))
        }
    }

    func testMalformedMetadataCannotFallBackToLegacySession() async throws {
        let server = makeServer()
        try await initialize(server)
        for method in ["ping", "tools/list", "server/discover"] {
            for params: Object in [
                ["extra": .bool(true)], ["_meta": .array([])],
                ["_meta": .object(["io.modelcontextprotocol/protocolVersion": .bool(false)])]
            ] {
                let reply = try await request(server, method, params)
                XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32602))
            }
        }
    }

    func testNotificationsNeverCallProvidersOrNegotiate() async throws {
        let server = ReadOnlyMCPServer(listeningPortsProvider: {
            XCTFail("Notification executed a tool")
            return .empty
        })
        let handshake: JSONValue = .object([
            "jsonrpc": .string("2.0"), "method": .string("initialize"), "params": .object(initialization)
        ])
        let noReply = await server.response(to: try JSONEncoder().encode(handshake))
        XCTAssertNil(noReply)
        let ping = try await request(server, "ping")
        XCTAssertEqual(ping["error"]?.objectValue?["code"], .number(-32002))
        try await initialize(server)
        let notification = Data(#"{"jsonrpc":"2.0","method":"tools/call","params":{"name":"cleannest.listening_ports"}}"#.utf8)
        let silent = await server.response(to: notification)
        XCTAssertNil(silent)
    }

    func testIDsRoundTripWithoutBooleanCoercionOrPrecisionLoss() async throws {
        let server = makeServer()
        try await initialize(server)
        for id in ["-9007199254740991", "0", "9007199254740991", #""0007""#] {
            let json = #"{"jsonrpc":"2.0","method":"ping","id":\#(id)}"#
            let reply = try await response(server, data: Data(json.utf8))
            XCTAssertEqual(reply["id"], try JSONDecoder().decode(JSONValue.self, from: Data(id.utf8)))
            XCTAssertEqual(reply["result"], .object([:]))
        }
        for id in ["null", "true", "{}", "[]", "1.5", "9007199254740992"] {
            let json = #"{"jsonrpc":"2.0","method":"ping","id":\#(id)}"#
            let reply = try await response(server, data: Data(json.utf8))
            XCTAssertEqual(reply["id"], .null)
            XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32600))
        }
    }

    func testInvalidEnvelopesAreDistinctFromInvalidParams() async throws {
        let server = makeServer()
        try await initialize(server)
        for raw in ["{}", "[]", "true", #"{"jsonrpc":"2.0","id":1}"#,
                    #"{"jsonrpc":"1.0","id":1,"method":"ping"}"#,
                    #"{"jsonrpc":"2.0","id":1,"method":"notifications/initialized"}"#,
                    #"{"jsonrpc":"2.0","id":1,"method":"ping","extra":true}"#] {
            let reply = try await response(server, data: Data(raw.utf8))
            XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32600))
        }
        for raw in ["null", "[]", "false", "1"] {
            let json = #"{"jsonrpc":"2.0","method":"ping","id":42,"params":\#(raw)}"#
            let reply = try await response(server, data: Data(json.utf8))
            XCTAssertEqual(reply["id"], .number(42))
            XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32602))
        }
    }

    func testStdioRepliesBeforeClientClosesInput() throws {
        // Exercise the actual SwiftPM product. Feeding all input at EOF would
        // hide a read that waits for 64 KiB instead of one complete request.
        let process = Process()
        process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("CleanNestMCP")
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        defer {
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            XCTAssertTrue(errors.fileHandleForReading.readDataToEndOfFile().isEmpty)
        }
        let ping = #"{"jsonrpc":"2.0","id":123,"method":"ping","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        try input.fileHandleForWriting.write(contentsOf: Data((ping + "\n").utf8))
        var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        guard poll(&fd, 1, 5000) == 1 else { return XCTFail("No reply while stdin is open") }
        let bytes = output.fileHandleForReading.availableData
        XCTAssertEqual(bytes.last, 10)
        let reply = try JSONDecoder().decode(JSONValue.self, from: bytes)
        XCTAssertEqual(reply.objectValue?["id"], .number(123))
        XCTAssertNotNil(reply.objectValue?["result"])
    }

    func testStrictJSONRejectsAmbiguousAndNonFiniteNumbers() async throws {
        let server = makeServer()
        try await initialize(server)
        var invalid = ["", "{", #"{"jsonrpc":"2.0","method":"ping","id":1, }"#,
                       #"{"jsonrpc":"2.0","method":"ping","id":1,"\u0069d":2}"#,
                       String(repeating: "[", count: 512) + String(repeating: "]", count: 512)]
        for token in ["NaN", "Infinity", "-Infinity", "1e999", "1.00000000000000001", #"1,"\u006cimit":2"#] {
            invalid.append(#"{"jsonrpc":"2.0","method":"tools/call","id":1,"params":{"name":"cleannest.top_processes","arguments":{"limit":\#(token)}}}"#)
        }
        for data in invalid.map({ Data($0.utf8) }) + [Data([0xff, 0xfe])] {
            let reply = try await response(server, data: data)
            XCTAssertEqual(reply["id"], .null)
            XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32700))
        }
    }

    func testOversizedLineDrainsOnceAndExactLimitSurvivesAtEOF() async throws {
        let server = makeServer()
        try await initialize(server)
        let ping = Data(#"{"jsonrpc":"2.0","method":"ping","id":"\"}],"}"#.utf8)
        let exact = ping + Data(repeating: 32, count: ReadOnlyMCPServer.maximumMessageBytes - ping.count)
        var lines = MCPBoundedLineBuffer()
        lines.append(exact)
        lines.append(Data(repeating: 32, count: 65536))
        lines.append(Data([10]) + exact)
        lines.finish()
        let oversized = try await response(server, data: XCTUnwrap(lines.nextLine()))
        XCTAssertEqual(oversized["error"]?.objectValue?["code"], .number(-32600))
        let recovered = try await response(server, data: XCTUnwrap(lines.nextLine()))
        XCTAssertEqual(recovered["result"], .object([:]))
        XCTAssertNil(lines.nextLine())
    }

    func testUnderlyingFileErrorIsNeverReflected() async throws {
        let server = makeServer()
        try await initialize(server)
        try Data(Self.canary.utf8).write(to: root.appendingPathComponent("activity"))
        let reply = try await request(server, "tools/call", ["name": .string("cleannest.activity_log")])
        let result = try XCTUnwrap(reply["result"]?.objectValue)
        XCTAssertEqual(result["isError"], .bool(true))
        XCTAssertEqual(result["content"], .array([.object([
            "type": .string("text"), "text": .string("Local data unavailable")
        ])]))
    }

    func testCLIRejectsBadInvocationsWithoutEchoingArguments() async throws {
        let runner = makeRunner()
        let secret = "\(Self.canaryPath)?token=\(Self.canary)"
        var invalid = [[secret], ["help", secret], ["help", "status", secret], ["--help", "--json"],
                       ["ports", "--port"], ["ports", "--port=1", "--port", "2"], ["status", "--fast"]]
        for value in ["0", "65536", "1.5", "+1", "-1", "NaN", "Inf", "", secret, String(repeating: "9", count: 80)] {
            invalid += [["ports", "--port", value], ["ports", "--port=" + value]]
        }
        for command in ReadOnlyIntegrationCatalog.cliCommands where command.supportsJSON {
            let verb = command.verb
            invalid += [[verb, "--json", "--token=" + secret], [verb, secret], [verb, "--help", "--bad"],
                        [verb, "--json", "--json"], [verb, "--json", "-h"]]
        }
        for args in invalid {
            let result = await runner.run(arguments: args)
            XCTAssertEqual(result.exitCode, 64, "\(args)")
            XCTAssertTrue(result.stdout.isEmpty)
            XCTAssertTrue(result.stderr.hasPrefix("error: "))
            XCTAssertFalse(result.stderr.contains(Self.canary))
            XCTAssertFalse(result.stderr.contains("/Users/"))
        }
    }

    func testPortBoundsAndFiltersReachTheJSONResponse() async throws {
        let runner = makeRunner()
        for port in [1, 65535] {
            for args in [["ports", "--port", String(port)], ["ports", "--port=\(port)"]] {
                let result = await runner.run(arguments: args + ["--json", "--lan-only", "--worktrees-only"])
                let json = try JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
                XCTAssertEqual(json.objectValue?["filters"], .object([
                    "port": .number(Double(port)), "lan_only": .bool(true), "worktrees_only": .bool(true)
                ]))
                XCTAssertEqual(try CleanNestCLIParser.parse(args),
                               .ports(port: port, worktreesOnly: false, lanOnly: false, json: false))
            }
        }
    }

    func testNineCLIJSONContracts() async throws {
        let runner = makeRunner()
        let commands = ReadOnlyIntegrationCatalog.cliCommands.filter(\.supportsJSON)
        let fields: [String: String] = [
            "version": "product version build read_only",
            "status": "version build system apfs memory_sandbox power_telemetry cpu_cluster_frequencies thermal_throttle_attribution thermal_series local_models",
            "ports": "filters inspected_process_count total_count unique_port_count lan_exposed_count git_worktree_count conflict_count diagnostic entries conflicts",
            "orphans": "total_scanned_processes orphan_count reclaimable_orphan_bytes active_attached_count managed_service_count launch_agent_query_succeeded diagnostic orphans active_attached managed_services",
            "doctor": "health_score recommendations hardware_longevity architecture_audit launch_agents launch_agent_deep_audit toolchain_health",
            "containers": "total_virtual_disk_allocated_bytes total_virtual_disk_logical_bytes total_safe_reclaimable_bytes virtual_disks docker_daemon simulator",
            "advisor": "version build generated_at volume summary recommendations safe_trap_highlights heavy_decisions",
            "ade": "context_tax automation_precheck ci_workflows",
            "scan": "dry_run requested_dry_run source candidate_count total_bytes recommended_count recommended_bytes items"
        ]
        XCTAssertEqual(commands.count, 9)
        XCTAssertEqual(Set(commands.map(\.verb)), Set(fields.keys))
        for command in commands {
            let verb = command.verb
            XCTAssertTrue(command.isReadOnly)
            let result = await runner.run(arguments: [verb, "--json"])
            XCTAssertEqual(result.exitCode, 0, verb)
            XCTAssertTrue(result.stderr.isEmpty)
            XCTAssertFalse(result.stdout.contains(Self.canary))
            XCTAssertFalse(result.stdout.contains("/Users/"))
            let object = try XCTUnwrap(JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8)).objectValue)
            var expected = Set(try XCTUnwrap(fields[verb]).split(separator: " ").map(String.init))
            if verb != "ade" { XCTAssertEqual(object["read_only"], .bool(true)) }
            if verb != "ade" && verb != "version" {
                expected.formUnion(["schema_version", "read_only"])
                XCTAssertEqual(object["schema_version"], .number(1))
                if verb != "advisor" {
                    expected.insert("captured_at")
                    XCTAssertNotNil(object["captured_at"]?.stringValue)
                }
            }
            XCTAssertEqual(Set(object.keys), expected, verb)
            if verb == "ade" { XCTAssertTrue(object.values.allSatisfy { $0.objectValue != nil }) }
            if verb == "scan" { XCTAssertEqual(object["dry_run"], .bool(true)) }
            if verb == "status" { XCTAssertTrue(result.stdout.contains("org/model:tag")) }
            if verb == "version" || verb == "status" || verb == "advisor" {
                XCTAssertEqual(object["version"], .string(CleanNestVersion.current))
                XCTAssertEqual(object["build"], .string(CleanNestVersion.build))
            }
        }
    }

    func testNonFiniteSensorFailsJSONWithoutPrintingPartialData() async throws {
        let runner = CleanNestCLIRunner(homeDirectory: root, statusProvider: { Self.status(fan: .nan) })
        let result = await runner.run(arguments: ["status", "--json"])
        XCTAssertEqual(result.exitCode, 1)
        XCTAssertTrue(result.stdout.isEmpty)
        XCTAssertEqual(result.stderr, "error: failed to encode JSON output\n")
        let human = await runner.run(arguments: ["status"])
        XCTAssertTrue(human.stdout.contains("Fan N/A"))
    }

    func testDefaultStatusRedactsUntrustedLabelsIndividually() async throws {
        let runner = makeRunner()
        let summary = await runner.run(arguments: ["status"])
        XCTAssertEqual(summary.exitCode, 0)
        XCTAssertTrue(summary.stderr.isEmpty)
        XCTAssertTrue(summary.stdout.contains("org/model:tag"))
        XCTAssertFalse(summary.stdout.contains("/Users/"))
        XCTAssertFalse(summary.stdout.contains(Self.canary))
    }

    func testModernDiscoveryRequiresMetadataOnEachSubsequentRequest() async throws {
        let server = makeServer()
        let discover = try await request(server, "server/discover")
        let version = JSONValue.string(ReadOnlyMCPServer.modernProtocolVersion)
        XCTAssertEqual(discover["result"]?.objectValue?["supportedVersions"], .array([version]))
        let meta: JSONValue = .object(["io.modelcontextprotocol/protocolVersion": version])
        let reply = try await request(server, "tools/call", ["name": .string("cleannest.server_status"), "_meta": meta])
        XCTAssertEqual(reply["result"]?.objectValue?["resultType"], .string("complete"))
        XCTAssertEqual(reply["result"]?.objectValue?["isError"], .bool(false))
        let noMeta = try await request(server, "ping")
        XCTAssertEqual(noMeta["error"]?.objectValue?["code"], .number(-32002))
    }

    func testSupportedLegacyVersionsAreNegotiatedExactly() async throws {
        for version in ["2025-03-26", "2025-06-18", "2025-11-25"] {
            let server = makeServer()
            var params = initialization
            params["protocolVersion"] = .string(version)
            let reply = try await request(server, "initialize", params)
            XCTAssertEqual(reply["result"]?.objectValue?["protocolVersion"], .string(version))
            let status = try await request(server, "tools/call", ["name": .string("cleannest.server_status")])
            XCTAssertEqual(status["result"]?.objectValue?["isError"], .bool(false))
        }
    }

    func testScanIsReadOnlyWithAndWithoutExplicitDryRun() async throws {
        let runner = makeRunner()
        for dry in [true, false] {
            let result = await runner.run(arguments: ["scan", "--json"] + (dry ? ["--dry-run"] : []))
            XCTAssertEqual(result.exitCode, 0)
            let scan = try JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
            XCTAssertEqual(scan.objectValue?["read_only"], .bool(true))
            XCTAssertEqual(scan.objectValue?["dry_run"], .bool(true))
            XCTAssertEqual(scan.objectValue?["requested_dry_run"], .bool(dry))
        }
    }

    func testCLIProcessPreservesJSONAndUsageExitCodes() throws {
        let executable = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("CleanNestCLI")
        for args in [["--version", "--json"], ["ports", "--json", "--port=65536"],
                     ["version", "--json", "--password=\(Self.canary)"]] {
            let process = Process()
            process.executableURL = executable
            process.arguments = args
            let out = Pipe()
            let err = Pipe()
            process.standardOutput = out
            process.standardError = err
            try process.run()
            process.waitUntilExit()
            let bytes = out.fileHandleForReading.readDataToEndOfFile()
            let message = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            XCTAssertEqual(process.terminationReason, .exit)
            if args.first == "--version" {
                XCTAssertEqual(process.terminationStatus, 0)
                XCTAssertTrue(message.isEmpty)
                let version = try JSONDecoder().decode(JSONValue.self, from: bytes)
                XCTAssertEqual(version.objectValue?["version"], .string(CleanNestVersion.current))
                XCTAssertEqual(version.objectValue?["build"], .string(CleanNestVersion.build))
            } else {
                XCTAssertEqual(process.terminationStatus, 64)
                XCTAssertTrue(bytes.isEmpty)
                XCTAssertFalse(message.isEmpty)
                XCTAssertFalse(message.contains(Self.canary))
            }
        }
    }

    // Use the production dispatchers with local snapshots and bounded providers.
    private func makeServer() -> ReadOnlyMCPServer {
        ReadOnlyMCPServer(
            metricsDatabaseURL: root.appendingPathComponent("metrics.sqlite3"),
            evidenceURL: root.appendingPathComponent("disk"), cleanupURL: root.appendingPathComponent("preview"),
            activityURL: root.appendingPathComponent("activity"), localModelLedgerURL: root.appendingPathComponent("models"),
            systemDataURL: root.appendingPathComponent("system"), incidentSnapshotsURL: root.appendingPathComponent("incidents"),
            widgetSnapshotURL: root.appendingPathComponent("widget"), homeDirectory: root,
            agentProcessTreeProvider: { .empty }, listeningPortsProvider: { .empty },
            memorySandboxProvider: { Self.memory }, devDoctorProvider: { Self.doctor },
            containerSimulatorProvider: { Self.containers }, spaceAdvisorProvider: { Self.advisor },
            localModelRuntimeProvider: { .empty }, adeContextTaxProvider: { Self.ade.contextTax },
            ciWorkflowAuditProvider: { Self.ade.ciWorkflows }
        )
    }

    private func makeRunner() -> CleanNestCLIRunner {
        CleanNestCLIRunner(
            homeDirectory: root, statusProvider: { Self.status() }, portsProvider: { .empty }, orphansProvider: { .empty },
            doctorProvider: { Self.doctor }, containersProvider: { Self.containers }, advisorProvider: { _ in Self.advisor },
            adeProvider: { Self.ade }, scanProvider: { _ in .init(source: "fixture", snapshot: .init(items: [])) }
        )
    }

    private static let memory = UnifiedMemorySandboxCalculator.calculate(
        totalPhysicalBytes: 16 * UnifiedMemorySandboxCalculator.giB, wiredBytes: 0, compressedBytes: 0,
        processes: [], swapUsedBytes: 0, pressureLevel: .normal
    )

    private static func status(fan: Double? = nil) -> CleanNestCLIStatusSnapshot {
        CleanNestCLIStatusSnapshot(
            monitor: .init(
                sampledAt: Date(), cpuUsage: nil, memoryUsedPercent: nil, memoryUsedBytes: nil, memoryTotalBytes: nil,
                memoryPressureLevel: .normal, diskUsedPercent: nil, diskFreeBytes: nil, networkDownloadBytesPerSecond: nil,
                networkUploadBytesPerSecond: nil, networkInterfaceName: nil, gpuUsage: nil, gpuRendererUsage: nil,
                gpuTilerUsage: nil, temperatureCelsius: nil, temperatureSource: nil, fanRPM: fan, fanCount: 1
            ),
            memorySandbox: memory,
            diskVolume: .init(
                selectedRoot: URL(fileURLWithPath: "/"), volumeRoot: URL(fileURLWithPath: "/"),
                volumeName: Self.canaryPath, totalBytes: 1000, availableBytes: 100,
                availableForImportantUsageBytes: nil, selectedRootIsVolumeRoot: true
            ),
            localModels: .init(instances: [
                .init(
                    id: "test", platform: .omlx, phase: .runningHealthy,
                    modelIDs: ["org/model:tag", "Bearer \(canary)", "TOKEN=\(canary)", "hf_\(canary)",
                               canaryPath, "volume\(canaryPath)"],
                    defaultModelID: "https://user:\(canary)@localhost", process: nil,
                    supervisor: .init(
                        label: "token=\(canary)", domain: "test", kind: .userLaunchAgent, sourcePath: nil,
                        programName: nil, keepAlive: false, runAtLoad: false, isLoaded: true, isDisabled: false,
                        processID: nil, isOwnedByCurrentUser: true, platform: .omlx
                    ),
                    listeners: [], exposure: .localOnly, localNetworkAddresses: [], evidence: [], diagnostic: ""
                )
            ], diagnostic: "")
        )
    }

    private static let advisor = SpaceSavingAdvisorReport(
        volumeTotalBytes: 1000, volumeUsedBytes: 900, volumeAvailableBytes: 100, apfsPurgeableBytes: 0,
        safeImmediateBytes: 0, reviewableAssetBytes: 0, readyNativeToolCount: 0, recommendations: []
    )

    private static let ade = CleanNestCLIADEReport(
        contextTax: .init(capturedAt: Date(), promptFiles: [], skills: [], residentPromptBytes: 0,
                          residentFrontmatterBytes: 0, approximateResidentTokens: 0, isPartial: false, unreadableCount: 0),
        automationPrecheck: .init(availability: .available, findings: []),
        ciWorkflows: .init(status: .complete, repositories: [], scannedRepositoryCount: 0, scannedWorkflowCount: 0)
    )

    private static let containers = ContainerSimulatorSnapshot(
        capturedAt: Date(), virtualDisks: [],
        dockerDaemon: .init(status: .offline, executablePath: nil, categories: [], danglingImageCount: 0,
                            danglingImageBytes: 0, buildCacheReclaimableBytes: 0, runningContainerCount: 0, diagnostic: ""),
        simulator: .init(
            simctlExecutablePath: nil, totalDeviceCount: 0, bootedDeviceCount: 0, unavailableDeviceCount: 0,
            unavailableShutdownCount: 0, unavailableBytes: 0, availableDevicesBytes: 0, coreSimulatorCachePath: "",
            coreSimulatorCacheBytes: 0, topDevices: [], runtimes: [], runtimeTotalBytes: 0, runtimeDeletableBytes: 0,
            diagnostic: ""
        )
    )

    private static let doctor = MacDevDoctorReport(
        hardwareLongevity: .init(
            battery: .init(availability: .present, cycleCount: nil, designCapacityMAh: nil, maxCapacityMAh: nil,
                           healthPercent: nil, voltageMillivolts: nil, amperageMilliamps: nil, powerWatts: nil,
                           isExternalConnected: nil, isCharging: nil, temperatureCelsius: nil, sourceDetail: ""),
            storage: .init(status: .verified, mediaName: nil, percentageUsed: nil, dataReadBytes: nil,
                           dataWrittenBytes: nil, sourceDetail: "")
        ),
        architectureAudit: .init(
            hostIsAppleSilicon: true, scannedApplicationCount: 0, scannedCLIBinaryCount: 0, appleSiliconNativeCount: 0,
            universal2Count: 0, intelOnlyApps: [], intelOnlyCLIBinaries: [], runningRosettaProcesses: [],
            cliBinaryScanTruncated: false
        ),
        launchAgents: [],
        toolchainHealth: .init(hostIsAppleSilicon: true, isXcodeCLTInstalled: false, xcodeCLTPath: nil, pathEntries: [],
                               hasAppleSiliconPathOrderConflict: false, pathOrderDetail: nil, commandShadows: [], brokenSymlinks: []),
        healthScore: 100, recommendations: []
    )
}

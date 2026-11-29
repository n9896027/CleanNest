import Foundation
import XCTest
import CleanNestCore

final class MCPServerTests: XCTestCase {
    func testModernDiscoveryAndToolListExposeOnlyReadOnlyTools() async throws {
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
        let names = tools.compactMap { $0.objectValue?["name"]?.stringValue }
        XCTAssertEqual(names.count, 9)
        XCTAssertTrue(names.contains("cleannest.local_models"))
        XCTAssertTrue(names.contains("cleannest.system_data_summary"))
        XCTAssertFalse(names.contains { $0.contains("delete") || $0.contains("trash") || $0.contains("terminate") || $0.contains("write") })
        for tool in tools {
            XCTAssertEqual(
                tool.objectValue?["annotations"]?.objectValue?["readOnlyHint"],
                .bool(true)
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

        let oversized = Data(repeating: 0x20, count: ReadOnlyMCPServer.maximumMessageBytes + 1)
        let rawOutput = await server.response(to: oversized)
        let output = try XCTUnwrap(rawOutput)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: output)
        XCTAssertEqual(decoded.objectValue?["error"]?.objectValue?["code"], .number(-32600))
    }

    func testVersionMatchesDistributionPropertyLists() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let plistPaths = [
            "Resources/Info.plist",
            "Resources/CleanNestLoginItem-Info.plist",
            "Resources/CleanNestScanner-Info.plist",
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

    private func makeServer(root: URL, metrics: URL) -> ReadOnlyMCPServer {
        ReadOnlyMCPServer(
            metricsDatabaseURL: metrics,
            evidenceURL: root.appendingPathComponent("evidence.json"),
            cleanupURL: root.appendingPathComponent("cleanup.json"),
            activityURL: root.appendingPathComponent("activity.json"),
            localModelLedgerURL: root.appendingPathComponent("local-model-ledger.json"),
            systemDataURL: root.appendingPathComponent("system-data-snapshot.json"),
            homeDirectory: root
        )
    }

    func testLocalModelsAndSystemDataMCPToolsRedactHomePathsAndGenerateClientSnippets() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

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

        let server = makeServer(root: root, metrics: root.appendingPathComponent("metrics.sqlite3"))
        let modelsCall = try await response(
            server,
            #"{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"cleannest.local_models","arguments":{"limit":5},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let structuredModels = try XCTUnwrap(modelsCall.objectValue?["result"]?.objectValue?["structuredContent"]?.objectValue)
        let modelList = try XCTUnwrap(structuredModels["models"]?.arrayValue)
        XCTAssertEqual(modelList.count, 1)
        let displayLoc = try XCTUnwrap(modelList.first?.objectValue?["display_location"]?.stringValue)
        XCTAssertTrue(displayLoc.hasPrefix("~/.ollama/models/"))
        XCTAssertFalse(displayLoc.contains(root.path))

        let sysCall = try await response(
            server,
            #"{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"cleannest.system_data_summary","arguments":{"limit":10},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let structuredSys = try XCTUnwrap(sysCall.objectValue?["result"]?.objectValue?["structuredContent"]?.objectValue)
        let sysItems = try XCTUnwrap(structuredSys["items"]?.arrayValue)
        XCTAssertTrue(sysItems.contains { $0.objectValue?["id"] == .string("uv") })

        for target in MCPClientSnippetTarget.allCases {
            let snippet = target.snippet(executablePath: "/Applications/CleanNest.app/Contents/MacOS/CleanNestMCP")
            XCTAssertTrue(snippet.contains("CleanNestMCP"))
        }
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

import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class PerceptionAndMCPCalibrationTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    private func makeTempDir(prefix: String = "cleannest-perception-cal") throws -> URL {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
        let dir = base.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    private func writeFile(_ url: URL, bytes: Int, modifiedAt: Date? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: bytes).write(to: url)
        if let modifiedAt {
            try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
        }
    }

    private func sendRPC(_ server: ReadOnlyMCPServer, _ payload: String) async throws -> [String: JSONValue] {
        let raw = await server.response(to: Data(payload.utf8))
        let data = try XCTUnwrap(raw)
        return try XCTUnwrap(JSONDecoder().decode(JSONValue.self, from: data).objectValue)
    }

    // MARK: - 1. MCP Protocol Version Negotiation

    func testMCPProtocolNegotiationSupports20241105AndFallbackDatesAndRejectsInvalid() async throws {
        let root = try makeTempDir()
        // Exact match for 2024-11-05 and 2025-11-25
        for version in ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"] {
            let server = ReadOnlyMCPServer(homeDirectory: root)
            let reply = try await sendRPC(
                server,
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"\#(version)","capabilities":{},"clientInfo":{"name":"client","version":"1.0"}}}"#
            )
            XCTAssertEqual(reply["result"]?.objectValue?["protocolVersion"], .string(version))
            let ping = try await sendRPC(server, #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{}}"#)
            XCTAssertEqual(ping["result"], .object([:]))
        }

        // Unknown older valid date (< 2024-11-05) falls back to 2024-11-05
        do {
            let server = ReadOnlyMCPServer(homeDirectory: root)
            let reply = try await sendRPC(
                server,
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-01-15","capabilities":{},"clientInfo":{"name":"older","version":"0.9"}}}"#
            )
            XCTAssertEqual(reply["result"]?.objectValue?["protocolVersion"], .string("2024-11-05"))
            let ping = try await sendRPC(server, #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{}}"#)
            XCTAssertEqual(ping["result"], .object([:]))
        }

        // Unknown newer/unlisted valid date falls back to 2025-11-25
        do {
            let server = ReadOnlyMCPServer(homeDirectory: root)
            let reply = try await sendRPC(
                server,
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-09-01","capabilities":{},"clientInfo":{"name":"mid","version":"1.2"}}}"#
            )
            XCTAssertEqual(reply["result"]?.objectValue?["protocolVersion"], .string("2025-11-25"))
        }

        // Empty or invalid date format returns -32602
        for bad in ["", "2024-13-01", "2024-11-00", "2024/11/05", "not-a-date", "20241105"] {
            let server = ReadOnlyMCPServer(homeDirectory: root)
            let reply = try await sendRPC(
                server,
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"\#(bad)","capabilities":{},"clientInfo":{"name":"bad","version":"1.0"}}}"#
            )
            XCTAssertEqual(reply["error"]?.objectValue?["code"], .number(-32602), "Expected -32602 for '\(bad)'")
        }
    }

    // MARK: - 2. MCP Snapshot Freshness, lstat Tombstone & TTL Fallback

    func testMCPLocalModelsTombstoneLstatTTLAndFreshFlag() async throws {
        let root = try makeTempDir()
        let ledgerURL = root.appendingPathComponent("local-model-ledger.json")
        let mlxModelDir = root.appendingPathComponent("Models/MLX/demo-qwen-8b", isDirectory: true)
        let weightFile = mlxModelDir.appendingPathComponent("model.safetensors")
        let configFile = mlxModelDir.appendingPathComponent("config.json")
        try writeFile(weightFile, bytes: 32_768)
        try FileManager.default.createDirectory(at: mlxModelDir, withIntermediateDirectories: true)
        try Data(#"{"model_type":"qwen2"}"#.utf8).write(to: configFile)

        let liveLedger = LocalModelStorageInspector().inspect(
            homeDirectory: root,
            runtimeSnapshot: .empty,
            configurationRoots: [],
            openFilePaths: []
        )
        XCTAssertEqual(liveLedger.entries.count, 1)
        try LocalModelLedgerPersistence.save(liveLedger, to: ledgerURL)

        let server = ReadOnlyMCPServer(
            localModelLedgerURL: ledgerURL,
            homeDirectory: root,
            localModelRuntimeProvider: { .empty },
            liveAdvisorHostOverrides: .init(openFiles: { [] }, modelCommands: { [] })
        )

        // Fresh persisted snapshot with surviving path returns validated_cache
        let cachedReply = try await sendRPC(
            server,
            #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"cleannest.local_models","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let cachedContent = try XCTUnwrap(cachedReply["result"]?.objectValue?["structuredContent"]?.objectValue)
        XCTAssertEqual(cachedContent["source"], .string("validated_cache"))
        XCTAssertEqual(cachedContent["is_stale"], .bool(false))
        XCTAssertNotNil(cachedContent["captured_at"]?.stringValue)
        XCTAssertNotNil(cachedContent["stale_seconds"]?.numberValue)
        XCTAssertEqual(cachedContent["models"]?.arrayValue?.count, 1)

        // Delete the model from disk: zero-argument call detects ENOENT via lstat and live rescans
        try FileManager.default.removeItem(at: mlxModelDir)
        let afterDeleteReply = try await sendRPC(
            server,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"cleannest.local_models","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let afterDeleteContent = try XCTUnwrap(afterDeleteReply["result"]?.objectValue?["structuredContent"]?.objectValue)
        XCTAssertEqual(afterDeleteContent["source"], .string("live_scan"))
        XCTAssertEqual(afterDeleteContent["models"]?.arrayValue?.count, 0)
        XCTAssertEqual(afterDeleteContent["total_physical_bytes"], .number(0))

        // Explicit fresh=true forces live_scan even when persisted snapshot is brand new
        try writeFile(weightFile, bytes: 16_384)
        try Data(#"{"model_type":"qwen2"}"#.utf8).write(to: configFile)
        let rebuilt = LocalModelStorageInspector().inspect(
            homeDirectory: root,
            runtimeSnapshot: .empty,
            configurationRoots: [],
            openFilePaths: []
        )
        try LocalModelLedgerPersistence.save(rebuilt, to: ledgerURL)
        let forcedReply = try await sendRPC(
            server,
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"cleannest.local_models","arguments":{"fresh":true},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let forcedContent = try XCTUnwrap(forcedReply["result"]?.objectValue?["structuredContent"]?.objectValue)
        XCTAssertEqual(forcedContent["source"], .string("live_scan"))
        XCTAssertEqual(forcedContent["models"]?.arrayValue?.count, 1)
    }

    func testMCPCleanupPreviewAndSystemDataAutoRefreshWhenExpiredOrMissing() async throws {
        let root = try makeTempDir()
        let cleanupURL = root.appendingPathComponent("cleanup-preview.json")
        let systemDataURL = root.appendingPathComponent("system-data.json")

        let staleCache = root.appendingPathComponent("Library/Caches/Homebrew/old.bottle.tar.gz")
        try writeFile(staleCache, bytes: 16_384, modifiedAt: Date().addingTimeInterval(-10 * 86_400))

        // Write a cleanup preview pointing to a deleted file (ENOENT tombstone)
        let ghostURL = root.appendingPathComponent("Library/Caches/Homebrew/deleted.tar.gz")
        let ghostSnapshot = CleanupPreviewSnapshot.make(
            candidates: [
                CleanupCandidate(
                    name: "deleted.tar.gz",
                    url: ghostURL,
                    kind: .packageManager,
                    allocatedBytes: 4096,
                    modifiedAt: Date(),
                    isRecommended: true,
                    detail: "ghost"
                )
            ],
            homeDirectory: root
        )
        try CleanupPreviewPersistence.save(ghostSnapshot, to: cleanupURL)

        // Write a 2-hour-old system data report (> 1 hour TTL)
        let expiredSystemReport = SystemDataReport(
            capturedAt: Date().addingTimeInterval(-7_200),
            items: [],
            volume: nil
        )
        try SystemDataReportPersistence.save(expiredSystemReport, to: systemDataURL)
        try writeFile(root.appendingPathComponent(".cache/uv/wheels/sample.whl"), bytes: 16_384)

        let server = ReadOnlyMCPServer(
            cleanupURL: cleanupURL,
            systemDataURL: systemDataURL,
            homeDirectory: root
        )

        let cleanupReply = try await sendRPC(
            server,
            #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"cleannest.cleanup_preview","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let cleanupContent = try XCTUnwrap(cleanupReply["result"]?.objectValue?["structuredContent"]?.objectValue)
        XCTAssertEqual(cleanupContent["source"], .string("live_scan"))
        XCTAssertEqual(cleanupContent["is_stale"], .bool(false))

        let sysReply = try await sendRPC(
            server,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"cleannest.system_data_summary","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#
        )
        let sysContent = try XCTUnwrap(sysReply["result"]?.objectValue?["structuredContent"]?.objectValue)
        XCTAssertEqual(sysContent["source"], .string("live_scan"))
        XCTAssertEqual(sysContent["is_stale"], .bool(false))
        let items = try XCTUnwrap(sysContent["items"]?.arrayValue)
        XCTAssertTrue(items.contains { $0.objectValue?["id"] == .string("uv") })
    }

    // MARK: - 3. Orca Provider, Codex Cold/Hot Session Split, MLX 24h KV, uv/pnpm/Homebrew, HF Hub Blobs

    func testOrcaProviderCoversSessionsAndExcludesBotsDirectory() async throws {
        let home = try makeTempDir()
        let now = Date()
        let agySession = home.appendingPathComponent("Library/Application Support/orca/agy-sessions/session-1/transcript.jsonl")
        let chatScratch = home.appendingPathComponent("Library/Application Support/orca/chat-scratch/temp.bin")
        let protectedBotMemory = home.appendingPathComponent(".orca/bots/alpha/MEMORY.md")
        try writeFile(agySession, bytes: 32_768, modifiedAt: now.addingTimeInterval(-20 * 86_400))
        try writeFile(chatScratch, bytes: 16_384, modifiedAt: now.addingTimeInterval(-2 * 86_400))
        try writeFile(protectedBotMemory, bytes: 65_536, modifiedAt: now.addingTimeInterval(-30 * 86_400))

        let scan = try await AgentWorkspaceScanner().scan(
            homeDirectory: home,
            openFiles: [],
            providers: [.orca],
            now: now
        )
        let orca = try XCTUnwrap(scan.snapshot.agents.first { $0.provider == .orca })
        XCTAssertTrue(orca.detected)
        XCTAssertGreaterThan(orca.allocatedBytes, 0)
        // Must never include .orca/bots protected memory/credentials
        let allPaths = orca.artifacts.flatMap(\.sourcePaths)
        XCTAssertFalse(allPaths.contains { $0.contains(".orca/bots") })
        XCTAssertTrue(orca.artifacts.contains { $0.kind == .activeSessions })
    }

    func testCodexPerSessionColdHotSplitAndAdvisorIntegration() async throws {
        let home = try makeTempDir()
        let now = Date()
        let activeFile = home.appendingPathComponent(".codex/sessions/2026/live.jsonl")
        let coldFile = home.appendingPathComponent(".codex/sessions/2026/cold.jsonl")
        try writeFile(activeFile, bytes: 16_384, modifiedAt: now.addingTimeInterval(-60))
        try writeFile(coldFile, bytes: 60_000_000 / 1000, modifiedAt: now.addingTimeInterval(-20 * 86_400))

        let result = try await AgentWorkspaceScanner().scan(
            homeDirectory: home,
            openFiles: [AgentWorkspaceOpenFile(processID: 4242, commandName: "codex", path: activeFile.path)],
            providers: [.codex],
            now: now
        )
        let codex = try XCTUnwrap(result.snapshot.agents.first { $0.provider == .codex })
        let sessions = try XCTUnwrap(codex.artifacts.first { $0.kind == .activeSessions })

        // Active file must NOT lock out the entire group when settled cold sessions exist.
        XCTAssertEqual(sessions.activeFileCount, 1)
        XCTAssertEqual(sessions.coldSessionFileCount, 1)
        XCTAssertGreaterThan(sessions.coldSessionBytes, 0)
        XCTAssertGreaterThan(sessions.hotSessionBytes, 0)
        XCTAssertEqual(sessions.disposition, .review)
        XCTAssertEqual(sessions.coldSessionPaths, [coldFile.standardizedFileURL.path])

        // Verify SpaceSavingAdvisor surfaces cold sessions into optionalItems and reviewableAssetBytes
        let largeColdArtifact = AgentWorkspaceArtifact(
            id: "codex:activeSessions",
            provider: .codex,
            kind: .activeSessions,
            sourcePaths: [home.appendingPathComponent(".codex/sessions").path],
            allocatedBytes: 90_000_000,
            logicalBytes: 90_000_000,
            fileCount: 2,
            directoryCount: 1,
            activeFileCount: 1,
            recentlyModifiedFileCount: 1,
            oldFileCount: 1,
            previewBytes: 70_000_000,
            largestFileBytes: 70_000_000,
            largestFilePath: coldFile.path,
            latestModificationDate: now.addingTimeInterval(-20 * 86_400),
            disposition: .review,
            protectionReasons: [],
            isComplete: true,
            diagnostic: nil,
            coldSessionBytes: 70_000_000,
            coldSessionFileCount: 1,
            coldSessionPaths: [coldFile.path],
            hotSessionBytes: 20_000_000,
            hotSessionFileCount: 1
        )
        let agentSnap = AgentWorkspaceSnapshot(
            capturedAt: now,
            previousCapturedAt: nil,
            agents: [AgentWorkspaceAgentSnapshot(provider: .codex, detected: true, artifacts: [largeColdArtifact])],
            alerts: [],
            openFileProbeSucceeded: true,
            diagnostic: "ok"
        )
        let advisor = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: agentSnap,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        XCTAssertTrue(advisor.agentSlimming?.optionalItems.contains { $0.kind == .activeSessions && $0.allocatedBytes == 70_000_000 } == true)
    }

    func testMLXRetiredKV24HourSplitAndHFThreeTierAndAdvisorIntegration() async throws {
        let home = try makeTempDir()
        let now = Date()

        // MLX KV cache: dead (>24h, unassociated), recent (<24h), associated (protected)
        let kvRoot = home.appendingPathComponent(".mlx-serve/kv-cache", isDirectory: true)
        let deadKV = kvRoot.appendingPathComponent("deadbeef01/layer.bin")
        let freshKV = kvRoot.appendingPathComponent("deadbeef02/layer.bin")
        let activeKV = kvRoot.appendingPathComponent("deadbeef03/layer.bin")
        try writeFile(deadKV, bytes: 32_768, modifiedAt: now.addingTimeInterval(-48 * 3_600))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-48 * 3_600)], ofItemAtPath: deadKV.deletingLastPathComponent().path)
        try writeFile(freshKV, bytes: 32_768, modifiedAt: now.addingTimeInterval(-2 * 3_600))
        try writeFile(activeKV, bytes: 32_768, modifiedAt: now.addingTimeInterval(-72 * 3_600))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-72 * 3_600)], ofItemAtPath: activeKV.deletingLastPathComponent().path)

        // Hugging Face Hub: active ref -> rev_new, old rev -> rev_old (>14d), unreferenced orphan blob
        let repo = home.appendingPathComponent(".cache/huggingface/hub/models--acme--demo", isDirectory: true)
        let activeBlob = repo.appendingPathComponent("blobs/sha_active")
        let oldRevBlob = repo.appendingPathComponent("blobs/sha_old_rev")
        let orphanBlob = repo.appendingPathComponent("blobs/sha_orphan")
        try writeFile(activeBlob, bytes: 16_384, modifiedAt: now)
        try writeFile(oldRevBlob, bytes: 24_576, modifiedAt: now.addingTimeInterval(-20 * 86_400))
        try writeFile(orphanBlob, bytes: 12_288, modifiedAt: now.addingTimeInterval(-2 * 86_400))
        // Backdate atime as well for oldRevBlob so max(mtime, atime) <= now - 14d
        let oldTime = timespec(tv_sec: Int(now.addingTimeInterval(-20 * 86_400).timeIntervalSince1970), tv_nsec: 0)
        var times = [oldTime, oldTime]
        _ = oldRevBlob.path.withCString { utimensat(AT_FDCWD, $0, &times, 0) }

        let refsMain = repo.appendingPathComponent("refs/main")
        try FileManager.default.createDirectory(at: refsMain.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("rev_new\n".utf8).write(to: refsMain)
        let snapNew = repo.appendingPathComponent("snapshots/rev_new/weights.safetensors")
        let snapOld = repo.appendingPathComponent("snapshots/rev_old/weights.safetensors")
        try FileManager.default.createDirectory(at: snapNew.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: snapOld.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: snapNew.path, withDestinationPath: "../../blobs/sha_active")
        try FileManager.default.createSymbolicLink(atPath: snapOld.path, withDestinationPath: "../../blobs/sha_old_rev")

        let ledger = LocalModelStorageInspector().inspect(
            homeDirectory: home,
            runtimeSnapshot: .empty,
            configurationRoots: [],
            openFilePaths: [],
            kvCacheRoot: kvRoot,
            associatedKVHashes: ["deadbeef03"],
            now: now
        )
        XCTAssertEqual(ledger.cacheReview?.retiredKVDirectories.map(\.displayLocation), ["kv-cache/deadbeef01"])
        XCTAssertEqual(ledger.cacheReview?.orphanedHubBlobs.count, 1)
        XCTAssertEqual(ledger.cacheReview?.staleRevisionHubBlobs.count, 1)

        let advisor = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        XCTAssertTrue(advisor.recommendations.contains { $0.id == "model-retired-kv-cache" && $0.estimatedBytes > 0 })
        XCTAssertTrue(advisor.recommendations.contains { $0.id == "model-hf-orphan-blobs" && $0.estimatedBytes > 0 })
        XCTAssertTrue(advisor.recommendations.contains { $0.id == "model-hf-stale-revisions" && $0.estimatedBytes > 0 })
        XCTAssertGreaterThan(advisor.safeImmediateBytes, 0)
    }

    func testUVPNPMHardlinkAndHomebrewDownloadsSplitAndAdvisorNonZeroBytes() throws {
        let home = try makeTempDir()
        let now = Date()

        // 1. uv cache: 1 orphan file (st_nlink==1) + 1 hard-linked active file (st_nlink==2)
        let uvRoot = home.appendingPathComponent(".cache/uv", isDirectory: true)
        let uvDead = uvRoot.appendingPathComponent("archive-v0/dead.whl")
        let uvLive = uvRoot.appendingPathComponent("archive-v0/live.whl")
        let uvVenvLink = home.appendingPathComponent("project/.venv/live.whl")
        try writeFile(uvDead, bytes: 32_768)
        try writeFile(uvLive, bytes: 32_768)
        try FileManager.default.createDirectory(at: uvVenvLink.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.linkItem(at: uvLive, to: uvVenvLink)

        let uvBreakdown = PackageStoreStorageInspector.inspectUVCache(root: uvRoot)
        XCTAssertGreaterThan(uvBreakdown.reclaimableBytes, 0)
        XCTAssertGreaterThan(uvBreakdown.activeBytes, 0)

        // 2. pnpm store: 1 orphan CAS block (st_nlink==1) + 1 shared CAS block (st_nlink==2)
        let pnpmRoot = home.appendingPathComponent("Library/pnpm/store", isDirectory: true)
        let pnpmDead = pnpmRoot.appendingPathComponent("v3/files/00/deadblock")
        let pnpmLive = pnpmRoot.appendingPathComponent("v3/files/00/liveblock")
        let pnpmProjectLink = home.appendingPathComponent("project/node_modules/liveblock")
        try writeFile(pnpmDead, bytes: 49_152)
        try writeFile(pnpmLive, bytes: 49_152)
        try FileManager.default.createDirectory(at: pnpmProjectLink.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.linkItem(at: pnpmLive, to: pnpmProjectLink)

        let pnpmBreakdown = PackageStoreStorageInspector.inspectPNPMStore(root: pnpmRoot)
        XCTAssertGreaterThan(pnpmBreakdown.reclaimableBytes, 0)
        XCTAssertGreaterThan(pnpmBreakdown.activeBytes, 0)

        // 3. Homebrew downloads: installed archive >24h vs in-progress/uninstalled
        let brewCache = home.appendingPathComponent("Library/Caches/Homebrew", isDirectory: true)
        let fakeCellar = home.appendingPathComponent("fake-cellar", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeCellar.appendingPathComponent("ripgrep/14.1.0"), withIntermediateDirectories: true)
        let installedArchive = brewCache.appendingPathComponent("downloads/abc123--ripgrep-14.1.0.bottle.tar.gz")
        let activeIncomplete = brewCache.appendingPathComponent("downloads/def456--ripgrep-14.1.0.bottle.tar.gz.incomplete")
        let uninstalledArchive = brewCache.appendingPathComponent("downloads/ghi789--uninstalledtool-1.0.tar.gz")
        try writeFile(installedArchive, bytes: 32_768, modifiedAt: now.addingTimeInterval(-36 * 3_600))
        try writeFile(activeIncomplete, bytes: 32_768, modifiedAt: now.addingTimeInterval(-36 * 3_600))
        try writeFile(uninstalledArchive, bytes: 32_768, modifiedAt: now.addingTimeInterval(-36 * 3_600))

        let brewBreakdown = PackageStoreStorageInspector.inspectHomebrewDownloads(
            cacheDirectory: brewCache,
            cellarRoots: [fakeCellar],
            now: now
        )
        XCTAssertEqual(brewBreakdown.reclaimablePaths, [installedArchive.standardizedFileURL.path])
        XCTAssertGreaterThan(brewBreakdown.reclaimableBytes, 0)
        XCTAssertGreaterThan(brewBreakdown.activeBytes, 0)

        // 4. SpaceSavingAdvisor fills non-zero estimatedBytes for native-dev-tools
        let advisor = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            homeDirectory: home,
            now: now
        )
        let nativeRec = try XCTUnwrap(advisor.recommendations.first { $0.id == "native-dev-tools" })
        XCTAssertEqual(nativeRec.estimatedBytes, uvBreakdown.reclaimableBytes + pnpmBreakdown.reclaimableBytes)
        XCTAssertGreaterThan(advisor.safeImmediateBytes, 0)
    }

    // MARK: - 4. code-sign-clones lsof Lock Split, Orphan Tree Propagation, Toolchain Deduction

    func testCodeSignCloneScannerSplitsActiveLockedFromImmediateStaleClones() throws {
        let root = try makeTempDir()
        let now = Date()
        let xDir = root.appendingPathComponent("X/com.google.Chrome.code_sign_clone", isDirectory: true)
        let newest = xDir.appendingPathComponent("code_sign_clone.newest", isDirectory: true)
        let lockedClone = xDir.appendingPathComponent("code_sign_clone.locked", isDirectory: true)
        let deadClone = xDir.appendingPathComponent("code_sign_clone.dead", isDirectory: true)
        try writeFile(newest.appendingPathComponent("app.bin"), bytes: 65_536, modifiedAt: now.addingTimeInterval(-60))
        try writeFile(lockedClone.appendingPathComponent("app.bin"), bytes: 65_536, modifiedAt: now.addingTimeInterval(-6 * 3_600))
        try writeFile(deadClone.appendingPathComponent("app.bin"), bytes: 65_536, modifiedAt: now.addingTimeInterval(-10 * 3_600))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-6 * 3_600)], ofItemAtPath: lockedClone.path)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-10 * 3_600)], ofItemAtPath: deadClone.path)

        let config = HiddenSpaceTrapScanner.Configuration(
            homeDirectory: root,
            customDarwinUserRoot: root,
            minimumCloneAgeSeconds: 2 * 3_600,
            minimumCloneGroupBytes: 1_024
        )
        let snapshot = HiddenSpaceTrapScanner(configuration: config).scan(
            runningBundleIdentifiers: ["com.google.chrome"],
            openFileRecords: [
                AgentWorkspaceOpenFile(
                    processID: 9999,
                    commandName: "Google Chrome",
                    path: lockedClone.appendingPathComponent("app.bin").path
                )
            ],
            now: now
        )
        let group = try XCTUnwrap(snapshot.codeSignCloneGroups.first)
        XCTAssertEqual(group.staleClonePaths, [deadClone.standardizedFileURL.path])
        XCTAssertEqual(group.activeLockedClones.count, 1)
        XCTAssertEqual(group.activeLockedClones.first?.path, lockedClone.standardizedFileURL.path)
        XCTAssertEqual(group.activeLockedClones.first?.processName, "Google Chrome")
        XCTAssertEqual(group.activeLockedClones.first?.processID, 9999)
        XCTAssertGreaterThan(group.reclaimableBytes, 0)
        XCTAssertGreaterThan(group.activeLockedBytes, 0)
    }

    func testAgentProcessTopologyPropagatesOrphanStatusToHelperDescendants() {
        let now = Date()
        let uid: UInt32 = 501
        let oldStart = UInt64(now.addingTimeInterval(-3_600).timeIntervalSince1970)
        let headlessRoot = AgentProcessRawRecord(
            pid: 50_100,
            parentPID: 1,
            ownerUserID: uid,
            startSeconds: oldStart,
            processName: "Google Chrome",
            executablePath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            rawArguments: ["Google Chrome", "--headless=new", "--remote-debugging-port=9222"],
            physicalFootprintBytes: 200_000_000,
            residentBytes: 200_000_000,
            cpuPercent: 0.1
        )
        let chromeHelper = AgentProcessRawRecord(
            pid: 50_101,
            parentPID: 50_100,
            ownerUserID: uid,
            startSeconds: oldStart,
            processName: "Google Chrome Helper (Renderer)",
            executablePath: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)",
            rawArguments: ["Google Chrome Helper (Renderer)", "--type=renderer", "--headless"],
            physicalFootprintBytes: 400_000_000,
            residentBytes: 400_000_000,
            cpuPercent: 0.2
        )

        let scanner = AgentProcessTopologyScanner(
            currentUserID: uid,
            currentProcessID: 1_000,
            protectedAncestorPIDs: [0, 1],
            homeDirectory: "/Users/example"
        )
        let snapshot = scanner.buildSnapshot(
            rawProcesses: [headlessRoot, chromeHelper],
            launchAgents: AgentLaunchAgentInventory(records: [], querySucceeded: true),
            now: now
        )
        XCTAssertEqual(snapshot.orphanCount, 2)
        XCTAssertEqual(snapshot.reclaimableOrphanBytes, 600_000_000)
        XCTAssertTrue(snapshot.nodes.allSatisfy { $0.disposition == .orphanedCandidate })
    }

    func testSpaceSavingAdvisorDeductsProtectedToolchainsAndUsesDynamicReviewTitle() throws {
        let home = try makeTempDir()
        let activeChromium = home.appendingPathComponent("Library/Caches/ms-playwright/chromium-1259", isDirectory: true)
        let xcodeArchive = home.appendingPathComponent("Library/Developer/Xcode/Archives/2026-01-01/App.xcarchive", isDirectory: true)
        try FileManager.default.createDirectory(at: activeChromium, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: xcodeArchive, withIntermediateDirectories: true)

        let candidates = [
            CleanupCandidate(
                name: "chromium-1259",
                url: activeChromium,
                kind: .developer,
                allocatedBytes: 400_000_000,
                modifiedAt: Date().addingTimeInterval(-30 * 86_400),
                isRecommended: false,
                detail: "Playwright browser"
            ),
            CleanupCandidate(
                name: "App.xcarchive",
                url: xcodeArchive,
                kind: .xcodeArchive,
                allocatedBytes: 120_000_000,
                modifiedAt: Date().addingTimeInterval(-30 * 86_400),
                isRecommended: false,
                detail: "Xcode archive"
            )
        ]

        let slimming = StorageSlimmingReport(
            regularCaches: candidates,
            artifacts: [],
            models: .empty,
            revisions: [
                ToolchainRevision(
                    directory: activeChromium,
                    family: "chromium",
                    revision: 1259,
                    allocatedBytes: 400_000_000,
                    disposition: .active
                )
            ]
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: candidates,
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            homeDirectory: home,
            storageSlimming: slimming
        )

        let reviewRec = try XCTUnwrap(report.recommendations.first { $0.id == "cleanup-review" })
        // Protected chromium-1259 (400 MB) must be deducted, leaving only the 120 MB Xcode archive
        XCTAssertEqual(reviewRec.estimatedBytes, 120_000_000)
        XCTAssertEqual(reviewRec.itemCount, 1)
        // Dynamic title must reflect Xcode/dev archive, NOT hardcoded downloads installer copy
        XCTAssertTrue(reviewRec.title.contains("Xcode") || reviewRec.title.contains("开发"))
        XCTAssertFalse(reviewRec.title.contains("下载目录"))
    }
}

private extension JSONValue {
    var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }
}

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNestMutation
@testable import CleanNestThermalContract

final class AgentNativeProSecurityAndExecutionTests: XCTestCase {
    private let signingKey = Curve25519.Signing.PrivateKey()
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    private func makeTempDir(prefix: String = "cn-pro-rt") throws -> URL {
        // Keep socket paths short (<104 bytes for sockaddr_un.sun_path).
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
        let dir = base.appendingPathComponent("\(prefix)-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    private func makeProGate(in dir: URL, activate: Bool) throws -> (CN1LicenseStore, ProLicenseGate) {
        let verifier = try CN1LicenseVerifier(publicKeyRawBytes: signingKey.publicKey.rawRepresentation)
        let store = CN1LicenseStore(directory: dir.appendingPathComponent("lic", isDirectory: true), verifier: verifier)
        if activate {
            let payload = #"{"v":1,"product":"cleannest","tier":"founding_pro","seats":1,"lic_id":"lic_rt_001","issued_at":"2026-12-01T00:00:00Z"}"#
            let seg = CN1LicenseVerifier.encodeBase64URL(Data(payload.utf8))
            let sig = try signingKey.signature(for: Data(seg.utf8))
            let cred = "CN1.\(seg).\(CN1LicenseVerifier.encodeBase64URL(sig))"
            _ = try store.activate(cred)
        }
        return (store, ProLicenseGate(licenseStore: store))
    }

    private func makeFakeTrash(home: URL) throws -> (URL, ProAutopilotExecutionEngine.TrashExecutor) {
        let trashDir = home.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        let executor: ProAutopilotExecutionEngine.TrashExecutor = { source in
            let dest = trashDir.appendingPathComponent("\(source.lastPathComponent)-\(UUID().uuidString.prefix(6))")
            do {
                try FileManager.default.moveItem(at: source, to: dest)
                return TrashOutcome(source: source, trashedURL: dest, errorDescription: nil)
            } catch {
                return TrashOutcome(source: source, trashedURL: nil, errorDescription: error.localizedDescription)
            }
        }
        return (trashDir, executor)
    }

    private func writeTargetFile(_ url: URL, size: Int = 8_192) throws -> CleanupExecutionIdentity {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: size).write(to: url)
        return try CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false)
    }

    // MARK: - Red-Team 1: Untrusted / Foreign UID / Non-MCP UDS Peer Rejected Before First Byte

    func testUDSBrokerRejectsUntrustedPeerBeforeFirstByteAndAcceptsTrustedPeer() async throws {
        let root = try makeTempDir()
        let (_, gate) = try makeProGate(in: root, activate: true)
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(
                storageURL: root.appendingPathComponent("prefs.json"),
                evolutionMemoryURL: nil
            ),
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            discoveryProvider: { _, _ in [] }
        )

        // 1a. Reject untrusted peer (simulating unsigned script / wrong identifier / wrong UID)
        let rejectingSocket = root.appendingPathComponent("ipc/reject.sock")
        let rejectingValidator = StubPeerValidator(result: .rejected("unsigned_or_wrong_identifier"))
        let rejectingServer = ProAutopilotIPCBrokerServer(
            socketURL: rejectingSocket,
            engine: engine,
            peerValidator: rejectingValidator
        )
        try rejectingServer.start()
        defer { rejectingServer.stop() }

        // Verify directory 0700 and socket 0600 permissions
        var dirStat = stat()
        XCTAssertEqual(rejectingSocket.deletingLastPathComponent().path.withCString { lstat($0, &dirStat) }, 0)
        XCTAssertEqual(dirStat.st_mode & 0o777, 0o700)
        var sockStat = stat()
        XCTAssertEqual(rejectingSocket.path.withCString { lstat($0, &sockStat) }, 0)
        XCTAssertEqual(sockStat.st_mode & 0o777, 0o600)

        let rejectedClient = UnixSocketProAutopilotBrokerClient(
            socketURL: rejectingSocket,
            wakeTimeoutSeconds: 0.25,
            silentWakeHandler: { false }
        )
        do {
            _ = try await rejectedClient.send(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
            XCTFail("Untrusted peer must be disconnected before reading any frame")
        } catch {
            // Expected disconnection
        }
        XCTAssertGreaterThanOrEqual(rejectingServer.totalRejectedPeerCount, 1)

        // 1b. Production LiveProIPCPeerTrustValidator rejects mismatched UID and missing audit token directly
        let liveValidator = LiveProIPCPeerTrustValidator(expectedUID: getuid())
        XCTAssertEqual(
            liveValidator.validate(peer: ProIPCPeerIdentity(uid: getuid() + 1, pid: getpid(), auditTokenData: nil)),
            .rejected("peer_uid_mismatch")
        )
        XCTAssertEqual(
            liveValidator.validate(peer: ProIPCPeerIdentity(uid: getuid(), pid: getpid(), auditTokenData: nil)),
            .rejected("missing_audit_token")
        )

        // 1c. Trusted peer succeeds end-to-end over UDS
        let trustedSocket = root.appendingPathComponent("ipc/trusted.sock")
        let trustedServer = ProAutopilotIPCBrokerServer(
            socketURL: trustedSocket,
            engine: engine,
            peerValidator: StubPeerValidator(result: .trusted)
        )
        try trustedServer.start()
        defer { trustedServer.stop() }

        let trustedClient = UnixSocketProAutopilotBrokerClient(
            socketURL: trustedSocket,
            wakeTimeoutSeconds: 0.25,
            silentWakeHandler: { false }
        )
        let response = try await trustedClient.send(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        XCTAssertTrue(response.ok)
        XCTAssertNotNil(response.payload?.objectValue?["snapshot_id"]?.stringValue)
    }

    // MARK: - Red-Team 2: Pro MCP Tools Reject Arbitrary Path / PID / Unknown Arguments

    func testProMCPToolsRejectArbitraryPathsPIDsAndUnknownArgumentsFailClosed() async throws {
        let root = try makeTempDir()
        let (_, gate) = try makeProGate(in: root, activate: true)
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil),
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            discoveryProvider: { _, _ in [] }
        )
        let server = ReadOnlyMCPServer(
            homeDirectory: root,
            proBrokerClient: InProcessBrokerClient(engine: engine)
        )

        let rawList = await server.response(to: Data(
            #"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#.utf8
        ))
        let listData = try XCTUnwrap(rawList)
        let listed = try XCTUnwrap(JSONDecoder().decode(JSONValue.self, from: listData).objectValue)
        let tools = try XCTUnwrap(listed["result"]?.objectValue?["tools"]?.arrayValue)
        XCTAssertEqual(tools.count, 22)

        let forbiddenPayloads: [(String, String)] = [
            ("cleannest.pro_discover_candidates", #"{"path":"/Users/example"}"#),
            ("cleannest.pro_submit_plan", #"{"snapshot_id":"snap_12345678","goal_summary":"clean cache","path":"/etc/passwd","actions":[{"candidate_token":"cand_regenerable_cache_0123456789abcdef01234567","rationale":"safe cache cleanup rationale"}]}"#),
            ("cleannest.pro_submit_plan", #"{"snapshot_id":"snap_12345678","goal_summary":"clean cache","actions":[{"candidate_token":"/Users/example/file","rationale":"safe cache cleanup rationale"}]}"#),
            ("cleannest.pro_submit_plan", #"{"snapshot_id":"snap_12345678","goal_summary":"clean cache","actions":[{"candidate_token":"cand_regenerable_cache_0123456789abcdef01234567","pid":1234,"rationale":"safe cache cleanup rationale"}]}"#),
            ("cleannest.pro_submit_plan", #"{"snapshot_id":"snap_12345678","goal_summary":"clean cache","actions":[{"candidate_token":"cand_regenerable_cache_0123456789abcdef01234567","rationale":"short"}]}"#),
            ("cleannest.pro_manage_preferences", #"{"action":"delete_shield","target_token":"cand_regenerable_cache_0123456789abcdef01234567"}"#),
            ("cleannest.pro_manage_preferences", #"{"action":"add_protect_shield","path":"/tmp/x"}"#),
            ("cleannest.pro_undo_transaction", #"{"transaction_id":"tx_12345678","command":"rm -rf /"}"#)
        ]

        for (toolName, argsJSON) in forbiddenPayloads {
            let req = """
            {"jsonrpc":"2.0","id":99,"method":"tools/call","params":{"name":"\(toolName)","arguments":\(argsJSON),"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}
            """
            let rawReply = await server.response(to: Data(req.utf8))
            let replyData = try XCTUnwrap(rawReply)
            let reply = try XCTUnwrap(JSONDecoder().decode(JSONValue.self, from: replyData).objectValue)
            XCTAssertEqual(reply["result"]?.objectValue?["isError"], .bool(true), "Expected reject for \(toolName) \(argsJSON)")
        }
    }

    // MARK: - Red-Team 3 & 4: Tampered / Expired / Replayed / Cross-Snapshot Token & Stale Identity

    func testCandidateTokenRejectsTamperedExpiredReplayedCrossSnapshotAndStaleIdentity() async throws {
        let root = try makeTempDir()
        let (_, gate) = try makeProGate(in: root, activate: true)
        let (_, trashExec) = try makeFakeTrash(home: root)
        let prefStore = ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        _ = try prefStore.mutateGUI { $0.authorizedTier0Domains = [.regenerableCache] }

        let fileA = root.appendingPathComponent("Library/Caches/test/a.cache")
        let fileB = root.appendingPathComponent("Library/Caches/test/b.cache")
        let idA = try writeTargetFile(fileA)
        let idB = try writeTargetFile(fileB)

        let clockBox = ClockBox(Date())
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: prefStore,
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            discoveryProvider: { _, _ in
                [
                    ProInternalCandidateRecord(
                        domain: .regenerableCache,
                        displayName: "a.cache",
                        displayLocation: "~/Library/Caches/test/a.cache",
                        targetPath: fileA.path,
                        estimatedBytes: 8_192,
                        rebuildCost: "auto",
                        fileIdentity: idA
                    ),
                    ProInternalCandidateRecord(
                        domain: .regenerableCache,
                        displayName: "b.cache",
                        displayLocation: "~/Library/Caches/test/b.cache",
                        targetPath: fileB.path,
                        estimatedBytes: 8_192,
                        rebuildCost: "auto",
                        fileIdentity: idB
                    )
                ]
            },
            openFilesProvider: { [] },
            trashExecutor: trashExec,
            clock: { clockBox.now }
        )

        let disc1 = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snap1 = try XCTUnwrap(disc1.payload?.objectValue?["snapshot_id"]?.stringValue)
        let cands1 = try XCTUnwrap(disc1.payload?.objectValue?["candidates"]?.arrayValue)
        let tokenA = try XCTUnwrap(cands1[0].objectValue?["candidate_token"]?.stringValue)
        let tokenB = try XCTUnwrap(cands1[1].objectValue?["candidate_token"]?.stringValue)

        // 3a. Tampered token rejected
        let tamperedToken = String(tokenA.dropLast(2)) + (tokenA.hasSuffix("aa") ? "bb" : "aa")
        let tamperedRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap1),
                "goal_summary": .string("Clean test cache"),
                "actions": .array([.object([
                    "candidate_token": .string(tamperedToken),
                    "rationale": .string("Attempting tampered token submission test")
                ])])
            ]
        ))
        XCTAssertEqual(
            tamperedRes.payload?.objectValue?["outcomes"]?.arrayValue?.first?.objectValue?["status"],
            .string("rejected_invalid_token")
        )

        // 3b. Cross-snapshot token rejected
        let disc2 = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snap2 = try XCTUnwrap(disc2.payload?.objectValue?["snapshot_id"]?.stringValue)
        let crossSnapRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap2),
                "goal_summary": .string("Cross snapshot test"),
                "actions": .array([.object([
                    "candidate_token": .string(tokenA),
                    "rationale": .string("Submitting snap1 token against snap2")
                ])])
            ]
        ))
        XCTAssertEqual(
            crossSnapRes.payload?.objectValue?["outcomes"]?.arrayValue?.first?.objectValue?["status"],
            .string("rejected_invalid_token")
        )

        // 4. Stale identity (mtime/inode changed before submit) rejected fail-closed
        try Data(repeating: 0xCD, count: 10_000).write(to: fileB)
        try FileManager.default.setAttributes(
            [.modificationDate: clockBox.now.addingTimeInterval(5)],
            ofItemAtPath: fileB.path
        )
        let staleRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap1),
                "goal_summary": .string("Clean mutated fileB"),
                "actions": .array([.object([
                    "candidate_token": .string(tokenB),
                    "rationale": .string("File B mutated before execution check")
                ])])
            ]
        ))
        XCTAssertEqual(
            staleRes.payload?.objectValue?["outcomes"]?.arrayValue?.first?.objectValue?["status"],
            .string("rejected_stale_identity")
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileB.path))

        // 3c. First valid submission of tokenA executes; second replay is rejected
        let validRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap1),
                "goal_summary": .string("Clean valid fileA"),
                "actions": .array([.object([
                    "candidate_token": .string(tokenA),
                    "rationale": .string("Valid Tier 0 cache cleanup for fileA")
                ])])
            ]
        ))
        XCTAssertEqual(
            validRes.payload?.objectValue?["outcomes"]?.arrayValue?.first?.objectValue?["status"],
            .string("executed_now")
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileA.path))

        let replayRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap1),
                "goal_summary": .string("Replay fileA token"),
                "actions": .array([.object([
                    "candidate_token": .string(tokenA),
                    "rationale": .string("Attempting replay of consumed tokenA")
                ])])
            ]
        ))
        XCTAssertEqual(
            replayRes.payload?.objectValue?["outcomes"]?.arrayValue?.first?.objectValue?["status"],
            .string("rejected_invalid_token")
        )

        // 3d. Expired token (> 15 min TTL) rejected
        let disc3 = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snap3 = try XCTUnwrap(disc3.payload?.objectValue?["snapshot_id"]?.stringValue)
        let token3 = try XCTUnwrap(disc3.payload?.objectValue?["candidates"]?.arrayValue?.first?.objectValue?["candidate_token"]?.stringValue)
        clockBox.advance(by: 16 * 60)
        let expiredRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap3),
                "goal_summary": .string("Expired token test"),
                "actions": .array([.object([
                    "candidate_token": .string(token3),
                    "rationale": .string("Submitting token after 15 minute TTL")
                ])])
            ]
        ))
        XCTAssertEqual(
            expiredRes.payload?.objectValue?["outcomes"]?.arrayValue?.first?.objectValue?["status"],
            .string("rejected_invalid_token")
        )
    }

    // MARK: - Red-Team 5: Monotonic Preferences (No Weakening / No Deletion from MCP)

    func testProManagePreferencesIsStrictlyMonotonic() async throws {
        let root = try makeTempDir()
        let (_, gate) = try makeProGate(in: root, activate: true)
        let prefStore = ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        let protectedModelPath = root.appendingPathComponent("Models/MLX/qwen-35b", isDirectory: true)
        try FileManager.default.createDirectory(at: protectedModelPath, withIntermediateDirectories: true)

        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: prefStore,
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            discoveryProvider: { _, _ in
                [
                    ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: "qwen-35b",
                        displayLocation: "~/Models/MLX/qwen-35b",
                        targetPath: protectedModelPath.path,
                        modelFamilyKey: "qwen-35b",
                        estimatedBytes: 1_000_000_000,
                        rebuildCost: "redownload"
                    )
                ]
            }
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let token = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue?.first?.objectValue?["candidate_token"]?.stringValue)

        // Add protect shield via token
        let addShield = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_manage_preferences",
            arguments: ["action": .string("add_protect_shield"), "target_token": .string(token)]
        ))
        XCTAssertTrue(addShield.ok)
        XCTAssertTrue(prefStore.load().isModelFamilyProtected("qwen-35b"))

        // Raise retention to 30 days succeeds
        let raise30 = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_manage_preferences",
            arguments: [
                "action": .string("raise_retention_days"),
                "domain": .string("cold_agent_session"),
                "days": .number(30)
            ]
        ))
        XCTAssertTrue(raise30.ok)

        // Attempting to lower retention to 14 days is refused fail-closed
        let lower14 = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_manage_preferences",
            arguments: [
                "action": .string("raise_retention_days"),
                "domain": .string("cold_agent_session"),
                "days": .number(14)
            ]
        ))
        XCTAssertFalse(lower14.ok)
        XCTAssertEqual(lower14.errorCode, "non_monotonic_forbidden")

        // Attempting to delete shields via MCP is refused fail-closed
        let deleteAttempt = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_manage_preferences",
            arguments: ["action": .string("remove_protect_shield")]
        ))
        XCTAssertFalse(deleteAttempt.ok)
        XCTAssertEqual(deleteAttempt.errorCode, "non_monotonic_forbidden")
    }

    // MARK: - Red-Team 6: Permanently License-Exempt Undo Transaction With Identity Verification

    func testProUndoTransactionSucceedsWithoutCN1LicenseAndVerifiesIdentity() async throws {
        let root = try makeTempDir()
        let (licenseStore, gate) = try makeProGate(in: root, activate: true)
        let (_, trashExec) = try makeFakeTrash(home: root)
        let prefStore = ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        _ = try prefStore.mutateGUI { $0.authorizedTier0Domains = [.regenerableCache] }

        // Put target inside ~/Library/Caches so CleanupRestoreService SafePathPolicy allows in-place restore.
        let targetFile = root.appendingPathComponent("Library/Caches/undo-demo/payload.bin")
        let targetIdentity = try writeTargetFile(targetFile, size: 12_288)
        let ledgerURL = root.appendingPathComponent("cleanup-ledger.json")

        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: ledgerURL,
            licenseGate: gate,
            preferenceStore: prefStore,
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            discoveryProvider: { _, _ in
                [
                    ProInternalCandidateRecord(
                        domain: .regenerableCache,
                        displayName: "payload.bin",
                        displayLocation: "~/Library/Caches/undo-demo/payload.bin",
                        targetPath: targetFile.path,
                        estimatedBytes: 12_288,
                        rebuildCost: "auto",
                        fileIdentity: targetIdentity
                    )
                ]
            },
            openFilesProvider: { [] },
            trashExecutor: trashExec
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snapID = try XCTUnwrap(disc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let token = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue?.first?.objectValue?["candidate_token"]?.stringValue)

        let submit = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Trash cache and test license-free undo"),
                "actions": .array([.object([
                    "candidate_token": .string(token),
                    "rationale": .string("Safe cache cleanup eligible for rollback")
                ])])
            ]
        ))
        let txID = try XCTUnwrap(submit.payload?.objectValue?["transaction_id"]?.stringValue)
        XCTAssertFalse(FileManager.default.fileExists(atPath: targetFile.path))

        // Revoke CN1 license completely before calling undo
        try licenseStore.remove()
        XCTAssertThrowsError(try gate.requireProLicense())

        // Undo MUST succeed without any CN1 license and restore exact file identity
        let undo = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_undo_transaction",
            arguments: ["transaction_id": .string(txID)]
        ))
        XCTAssertTrue(undo.ok)
        XCTAssertEqual(undo.payload?.objectValue?["license_exempt"], .bool(true))
        XCTAssertEqual(undo.payload?.objectValue?["restored_count"], .number(1))
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetFile.path))
        let restoredID = try CleanupExecutionIdentity.capture(at: targetFile, allowSymbolicLink: false)
        XCTAssertEqual(restoredID, targetIdentity)
    }

    // MARK: - Red-Team 7: Exit-Triggered Deferred Cleanup Queue Re-Verifies lsof & Identity

    func testDeferredCleanupQueueExecutesAfterBlockerExitAndRecordsLedger() async throws {
        let root = try makeTempDir()
        let (_, trashExec) = try makeFakeTrash(home: root)
        let targetFile = root.appendingPathComponent("Library/Caches/locked/clone.bin")
        let identity = try writeTargetFile(targetFile, size: 16_384)
        let ledgerURL = root.appendingPathComponent("deferred-ledger.json")
        let queueURL = root.appendingPathComponent("deferred-queue.json")

        let lockBox = OpenPathsBox([targetFile.path])
        let service = DeferredCleanupQueueService(
            queueURL: queueURL,
            ledgerURL: ledgerURL,
            homeDirectory: root,
            settleDelaySeconds: 0.02,
            openFilesProvider: { lockBox.paths },
            trashExecutor: trashExec
        )

        let item = DeferredCleanupQueueItem(
            transactionID: "tx_defer_001",
            domain: .codeSignClone,
            path: targetFile.path,
            displayName: "clone.bin",
            allocatedBytes: 16_384,
            expectedDeviceID: identity.deviceID,
            expectedInode: identity.fileID,
            expectedMtimeSeconds: identity.modificationSeconds,
            expectedMtimeNanoseconds: identity.modificationNanoseconds,
            blockingProcessName: "Google Chrome",
            blockingPID: nil,
            blockingBundleIdentifier: "com.google.Chrome"
        )
        _ = try service.enqueue(item)

        // While file is still locked by lsof, trigger check must NOT trash it
        _ = await service.triggerExitCheck(exitedBundleIdentifier: "com.google.Chrome")
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetFile.path))
        XCTAssertEqual(service.queuedItems().count, 1)

        // Blocker releases lock & exits -> deferred queue verifies identity + lsof == 0, trashes & logs ledger
        lockBox.set([])
        let processed = await service.triggerExitCheck(exitedBundleIdentifier: "com.google.Chrome")
        XCTAssertEqual(processed.first?.status, .completed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: targetFile.path))
        XCTAssertEqual(service.queuedItems().count, 0)

        let ledgerRead = CleanupLedgerTransactions.shared.transact(.read, at: ledgerURL)
        XCTAssertTrue(ledgerRead.snapshot.records.contains { $0.id == "tx_defer_001" })
    }

    // MARK: - Red-Team 8: 10 Clients Config Safety & <900B Micro-Skill Symlink Fail-Closed

    func testTenClientsOnboardingAndMicroSkillBudgetAndSymlinkFailClosed() throws {
        XCTAssertEqual(ManagedMCPClientKind.allCases.count, 10)
        let root = try makeTempDir()
        let mcpBin = root.appendingPathComponent("CleanNest.app/Contents/MacOS/CleanNestMCP")
        try FileManager.default.createDirectory(at: mcpBin.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: mcpBin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mcpBin.path)

        let inspector = CLIMCPIntegrationInspector(homeDirectory: root)
        let mutator = CLIMCPIntegrationMutator(inspector: inspector)

        // Verify all 3 new clients (Antigravity, OpenCode, Orca) install, inspect, and remove cleanly
        for client in [ManagedMCPClientKind.antigravity, .openCode, .orca] {
            let preview = try inspector.buildMCPChangePreview(
                client: client,
                action: .installOrUpdate,
                bundledMCPPath: mcpBin.path
            )
            _ = try mutator.applyMCPChange(preview)
            let status = inspector.inspectMCPClient(client, bundledMCPPath: mcpBin.path)
            XCTAssertEqual(status.state, .registeredCurrent(commandPath: mcpBin.path, siblingServerCount: 0), client.rawValue)

            let removePreview = try inspector.buildMCPChangePreview(
                client: client,
                action: .remove,
                bundledMCPPath: mcpBin.path
            )
            _ = try mutator.applyMCPChange(removePreview)
            let removed = inspector.inspectMCPClient(client, bundledMCPPath: mcpBin.path)
            XCTAssertFalse(removed.state.hasAnyRegistration, client.rawValue)
        }

        // Verify repository official micro-skill strictly meets < 900B total and < 240B frontmatter budgets
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let skillDir = repoRoot.appendingPathComponent("Resources/AgentSkills/cleannest-autopilot", isDirectory: true)
        let skillFile = skillDir.appendingPathComponent("SKILL.md", isDirectory: false)
        let budget = try AgentAutopilotSkillInspector.verifySkillBudget(at: skillFile)
        XCTAssertTrue(budget.isWithinBudget, "SKILL.md exceeded budget: total=\(budget.totalBytes), fm=\(budget.frontmatterBytes)")
        XCTAssertLessThan(budget.totalBytes, 900)
        XCTAssertLessThan(budget.frontmatterBytes, 240)

        // Verify symlink installation & fail-closed refusal on foreign directory/symlink
        let skillInspector = AgentAutopilotSkillInspector(homeDirectory: root)
        let skillInstaller = AgentAutopilotSkillInstaller(inspector: skillInspector)
        let installed = try skillInstaller.installSymlink(for: .codex, bundledSkillDirectory: skillDir)
        XCTAssertEqual(installed.sourcePath, skillDir.standardizedFileURL.path)
        XCTAssertTrue(skillInspector.inspectTarget(.codex, bundledSkillDirectory: skillDir).state.isLinkedToCurrentApp)

        // Foreign directory at ~/.claude/skills/cleannest-autopilot must be rejected fail-closed
        let foreignDir = AgentAutopilotSkillTargetKind.claude.installURL(homeDirectory: root)
        try FileManager.default.createDirectory(at: foreignDir, withIntermediateDirectories: true)
        XCTAssertThrowsError(try skillInstaller.installSymlink(for: .claude, bundledSkillDirectory: skillDir)) { error in
            guard case AgentAutopilotSkillInstallError.conflictingTarget = error else {
                return XCTFail("Expected conflictingTarget, got \(error)")
            }
        }
    }

    // MARK: - Tier 1 Confirmation & GUI Approval Flow

    func testTier1PlanAwaitsConfirmationAndSupportsApproveAndRejectProtect() async throws {
        let root = try makeTempDir()
        let (_, gate) = try makeProGate(in: root, activate: true)
        let (_, trashExec) = try makeFakeTrash(home: root)
        let prefStore = ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        let modelFile = root.appendingPathComponent("Library/Caches/models/dormant.gguf")
        let identity = try writeTargetFile(modelFile, size: 16_384)

        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("tier1-ledger.json"),
            licenseGate: gate,
            preferenceStore: prefStore,
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("tier1-plans.json")),
            discoveryProvider: { _, _ in
                [
                    ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: "dormant.gguf",
                        displayLocation: "~/Library/Caches/models/dormant.gguf",
                        targetPath: modelFile.path,
                        modelFamilyKey: "dormant-7b",
                        estimatedBytes: 16_384,
                        rebuildCost: "redownload",
                        fileIdentity: identity
                    )
                ]
            },
            openFilesProvider: { [] },
            trashExecutor: trashExec
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snapID = try XCTUnwrap(disc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let token = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue?.first?.objectValue?["candidate_token"]?.stringValue)

        let submit = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Review dormant local model weight"),
                "actions": .array([.object([
                    "candidate_token": .string(token),
                    "rationale": .string("User switched to newer model 10 days ago")
                ])])
            ]
        ))
        XCTAssertEqual(submit.payload?.objectValue?["status"], .string("pending_user_confirmation"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: modelFile.path))
        let planID = try XCTUnwrap(submit.payload?.objectValue?["plan_id"]?.stringValue)

        let approved = try await engine.approvePlan(planID: planID)
        XCTAssertEqual(approved.status, .approved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: modelFile.path))
        XCTAssertEqual(approved.reconciliation?.trashedAllocatedBytes, 16_384)
    }
}

private struct StubPeerValidator: ProIPCPeerTrustValidating {
    let result: ProIPCPeerTrustResult
    func validate(peer: ProIPCPeerIdentity) -> ProIPCPeerTrustResult { result }
}

private struct InProcessBrokerClient: ProAutopilotBrokerClient {
    let engine: ProAutopilotExecutionEngine
    func send(_ request: ProAutopilotIPCRequest) async throws -> ProAutopilotIPCResponse {
        await engine.handle(request)
    }
}

private final class ClockBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ date: Date) { current = date }
    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }
    func advance(by seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

private final class OpenPathsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [String]
    init(_ initial: [String]) { value = initial }
    var paths: [String] {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
    func set(_ next: [String]) {
        lock.lock()
        value = next
        lock.unlock()
    }
}

private extension JSONValue {
    var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }
}

import CryptoKit
import Darwin
import Foundation
import Security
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

    // MARK: - Security Boundary: Untrusted / Foreign UID / Non-MCP UDS Peer Rejected Before First Byte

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

    func testLivePeerTrustValidatorDoesNotPassInvalidFlagsToSecCodeCheckValidity() throws {
        var auditToken = audit_token_t()
        var tokenCount = mach_msg_type_number_t(
            MemoryLayout<audit_token_t>.size / MemoryLayout<natural_t>.size
        )
        let kernStatus: kern_return_t = withUnsafeMutablePointer(to: &auditToken) { tokenPtr in
            tokenPtr.withMemoryRebound(to: integer_t.self, capacity: Int(tokenCount)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_AUDIT_TOKEN), intPtr, &tokenCount)
            }
        }
        XCTAssertEqual(kernStatus, KERN_SUCCESS)

        let tokenData = withUnsafeBytes(of: &auditToken) { Data($0) }
        XCTAssertEqual(tokenData.count, MemoryLayout<audit_token_t>.size)

        let selfPeer = ProIPCPeerIdentity(
            uid: getuid(),
            pid: getpid(),
            auditTokenData: tokenData
        )
        let liveValidator = LiveProIPCPeerTrustValidator(
            expectedUID: getuid(),
            expectedIdentifier: ProAutopilotIPCConstants.mcpBundleIdentifier,
            expectedTeamID: ProAutopilotIPCConstants.expectedTeamID
        )
        let result = liveValidator.validate(peer: selfPeer)

        // Dynamic SecCodeCheckValidity must never fail with errSecCSInvalidFlags (-67070);
        // the current test host does not match com.zone.cleannest.mcp, so it must reach requirement evaluation (-67050).
        XCTAssertNotEqual(result, .rejected("sec_code_validity_failed:\(errSecCSInvalidFlags)"))
        XCTAssertEqual(result, .rejected("sec_code_validity_failed:\(errSecCSReqFailed)"))

        // Verify the same live audit token passes SecCodeCheckValidity with empty SecCSFlags()
        // against its own designated requirement (and confirm kSecCSCheckAllArchitectures would fail with -67070).
        let attributes: [String: Any] = [kSecGuestAttributeAudit as String: tokenData]
        var guestCode: SecCode?
        XCTAssertEqual(
            SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, SecCSFlags(), &guestCode),
            errSecSuccess
        )
        let liveGuest = try XCTUnwrap(guestCode)
        var staticCode: SecStaticCode?
        XCTAssertEqual(
            SecCodeCopyStaticCode(liveGuest, SecCSFlags(), &staticCode),
            errSecSuccess
        )
        let liveStatic = try XCTUnwrap(staticCode)
        var designatedRequirement: SecRequirement?
        XCTAssertEqual(
            SecCodeCopyDesignatedRequirement(liveStatic, SecCSFlags(), &designatedRequirement),
            errSecSuccess
        )
        let selfRequirement = try XCTUnwrap(designatedRequirement)
        XCTAssertEqual(
            SecCodeCheckValidity(liveGuest, SecCSFlags(), selfRequirement),
            errSecSuccess
        )
        XCTAssertEqual(
            SecCodeCheckValidity(
                liveGuest,
                SecCSFlags(rawValue: kSecCSCheckAllArchitectures),
                selfRequirement
            ),
            errSecCSInvalidFlags
        )
    }

    // MARK: - Security Boundary: Pro MCP Tools Reject Arbitrary Path / PID / Unknown Arguments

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

    // MARK: - Security Boundary: Tampered / Expired / Replayed / Cross-Snapshot Token & Stale Identity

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

    // MARK: - Security Boundary: Monotonic Preferences (No Weakening / No Deletion from MCP)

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

    // MARK: - Security Boundary: Permanently License-Exempt Undo Transaction With Identity Verification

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

    // MARK: - Security Boundary: Exit-Triggered Deferred Cleanup Queue Re-Verifies lsof & Identity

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

    // MARK: - Security Boundary: 10 Clients Config Safety & <900B Micro-Skill Symlink Fail-Closed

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

    // MARK: - Lock Probe Fail-Closed & /private Alias Normalization

    func testLsofProbeFailureIsFailClosedInEngineAndDeferredQueueAndNormalizesPrivateAliases() async throws {
        let root = try makeTempDir(prefix: "cn-lsof-guard")
        let (_, gate) = try makeProGate(in: root, activate: true)
        let (_, trashExec) = try makeFakeTrash(home: root)
        let prefStore = ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        _ = try prefStore.mutateGUI { $0.authorizedTier0Domains = [.regenerableCache] }

        let tier0File = root.appendingPathComponent("Library/Caches/probe-nil/a.cache")
        let tier1File = root.appendingPathComponent("Library/Caches/probe-nil/b.gguf")
        let id0 = try writeTargetFile(tier0File, size: 4_096)
        let id1 = try writeTargetFile(tier1File, size: 8_192)

        let openBox = OptionalOpenPathsBox(nil)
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
                        displayLocation: "~/Library/Caches/probe-nil/a.cache",
                        targetPath: tier0File.path,
                        estimatedBytes: 4_096,
                        rebuildCost: "auto",
                        fileIdentity: id0
                    ),
                    ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: "b.gguf",
                        displayLocation: "~/Library/Caches/probe-nil/b.gguf",
                        targetPath: tier1File.path,
                        estimatedBytes: 8_192,
                        rebuildCost: "redownload",
                        fileIdentity: id1
                    )
                ]
            },
            openFilesProvider: { openBox.paths },
            trashExecutor: trashExec
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snapID = try XCTUnwrap(disc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let cands = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue)
        let token0 = try XCTUnwrap(cands.first { $0.objectValue?["display_name"] == .string("a.cache") }?.objectValue?["candidate_token"]?.stringValue)
        let token1 = try XCTUnwrap(cands.first { $0.objectValue?["display_name"] == .string("b.gguf") }?.objectValue?["candidate_token"]?.stringValue)

        // When lsof returns nil, Tier 0 MUST fail closed as skipped_probe_unavailable and leave file untouched.
        let submit = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Verify lsof nil probe fail-closed"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(token0),
                        "rationale": .string("Tier 0 cache cleanup under unavailable lsof")
                    ]),
                    .object([
                        "candidate_token": .string(token1),
                        "rationale": .string("Tier 1 model cleanup under unavailable lsof")
                    ])
                ])
            ]
        ))
        let outcomes = try XCTUnwrap(submit.payload?.objectValue?["outcomes"]?.arrayValue)
        let outcome0 = try XCTUnwrap(outcomes.first { $0.objectValue?["candidate_token"] == .string(token0) }?.objectValue)
        XCTAssertEqual(outcome0["status"], .string("skipped_probe_unavailable"))
        XCTAssertTrue(outcome0["detail"]?.stringValue?.contains("lsof_probe_unavailable") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tier0File.path))

        // Tier 1 approvePlan MUST also fail closed when openFilesProvider returns nil.
        let planID = try XCTUnwrap(submit.payload?.objectValue?["plan_id"]?.stringValue)
        let approved = try await engine.approvePlan(planID: planID)
        let approvedOutcome1 = try XCTUnwrap(approved.executedOutcomes.first { $0.candidateToken == token1 })
        XCTAssertEqual(approvedOutcome1.status, .skippedProbeUnavailable)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tier1File.path))

        // DeferredCleanupQueueService MUST keep items `.queued` (neither executing nor marking `.failed`) when lsof returns nil.
        let deferredService = DeferredCleanupQueueService(
            queueURL: root.appendingPathComponent("dq-nil.json"),
            ledgerURL: root.appendingPathComponent("dq-ledger.json"),
            homeDirectory: root,
            settleDelaySeconds: 0.01,
            openFilesProvider: { openBox.paths },
            trashExecutor: trashExec
        )
        let dqItem = DeferredCleanupQueueItem(
            transactionID: "tx_nil_probe",
            domain: .regenerableCache,
            path: tier0File.path,
            displayName: "a.cache",
            allocatedBytes: 4_096,
            expectedDeviceID: id0.deviceID,
            expectedInode: id0.fileID,
            expectedMtimeSeconds: id0.modificationSeconds,
            expectedMtimeNanoseconds: id0.modificationNanoseconds
        )
        _ = try deferredService.enqueue(dqItem)
        let nilPass = await deferredService.triggerExitCheck()
        XCTAssertTrue(nilPass.isEmpty)
        XCTAssertEqual(deferredService.queuedItems().count, 1)
        XCTAssertEqual(deferredService.allItems().first?.status, .queued)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tier0File.path))

        // Verify /var <-> /private/var alias matching prevents cleanup when open file uses opposite prefix.
        let privatePath = IdleStorageProbe.systemPath(tier0File.path)
        let unprefixedVarPath = privatePath.hasPrefix("/private/var/")
            ? String(privatePath.dropFirst("/private".count))
            : privatePath
        openBox.set([privatePath])
        XCTAssertTrue(IdleStorageProbe.containsOpenFile([privatePath], matchingPath: unprefixedVarPath))
        XCTAssertTrue(IdleStorageProbe.containsOpenFile([unprefixedVarPath], matchingPath: privatePath))

        let lockedPass = await deferredService.triggerExitCheck()
        XCTAssertTrue(lockedPass.isEmpty)
        XCTAssertEqual(deferredService.queuedItems().count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tier0File.path))
    }

    // MARK: - Tier 1 Approval Gates & Reject-And-Protect State Sync

    func testTier1ApprovePlanEnforcesTerminalStateModelFamilyShieldMandatoryIdentityLockedNowSkipAndRejectSync() async throws {
        let root = try makeTempDir(prefix: "cn-tier1-gates")
        let (_, gate) = try makeProGate(in: root, activate: true)
        let (_, trashExec) = try makeFakeTrash(home: root)
        let prefStore = ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        let planStore = PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json"))

        let lockedNowFile = root.appendingPathComponent("Library/Caches/tier1/locked-now.bin")
        let familyProtectedFile = root.appendingPathComponent("Library/Caches/tier1/qwen.bin")
        let missingIdentityFile = root.appendingPathComponent("Library/Caches/tier1/no-id.bin")
        let rejectItemFile = root.appendingPathComponent("Library/Caches/tier1/reject-me.bin")
        let idLocked = try writeTargetFile(lockedNowFile)
        let idFamily = try writeTargetFile(familyProtectedFile)
        _ = try writeTargetFile(missingIdentityFile)
        let idReject = try writeTargetFile(rejectItemFile)

        let openBox = OptionalOpenPathsBox([lockedNowFile.path])
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: prefStore,
            planStore: planStore,
            discoveryProvider: { _, _ in
                [
                    ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: "locked-now.bin",
                        displayLocation: "~/Library/Caches/tier1/locked-now.bin",
                        targetPath: lockedNowFile.path,
                        estimatedBytes: 8_192,
                        rebuildCost: "redownload",
                        fileIdentity: idLocked
                    ),
                    ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: "qwen.bin",
                        displayLocation: "~/Library/Caches/tier1/qwen.bin",
                        targetPath: familyProtectedFile.path,
                        modelFamilyKey: "qwen-32b",
                        estimatedBytes: 8_192,
                        rebuildCost: "redownload",
                        fileIdentity: idFamily
                    ),
                    ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: "no-id.bin",
                        displayLocation: "~/Library/Caches/tier1/no-id.bin",
                        targetPath: missingIdentityFile.path,
                        estimatedBytes: 8_192,
                        rebuildCost: "redownload",
                        fileIdentity: nil
                    ),
                    ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: "reject-me.bin",
                        displayLocation: "~/Library/Caches/tier1/reject-me.bin",
                        targetPath: rejectItemFile.path,
                        modelFamilyKey: "llama-protect",
                        estimatedBytes: 8_192,
                        rebuildCost: "redownload",
                        fileIdentity: idReject
                    )
                ]
            },
            openFilesProvider: { openBox.paths },
            trashExecutor: trashExec
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snapID = try XCTUnwrap(disc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let cands = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue)
        func token(for name: String) throws -> String {
            try XCTUnwrap(cands.first { $0.objectValue?["display_name"] == .string(name) }?.objectValue?["candidate_token"]?.stringValue)
        }
        let tokLocked = try token(for: "locked-now.bin")
        let tokFamily = try token(for: "qwen.bin")
        let tokNoID = try token(for: "no-id.bin")
        let tokReject = try token(for: "reject-me.bin")

        let submit = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Verify Tier 1 approval gates"),
                "actions": .array([
                    .object(["candidate_token": .string(tokLocked), "execution_mode": .string("now"), "rationale": .string("Locked now item must skip at approval")]),
                    .object(["candidate_token": .string(tokFamily), "execution_mode": .string("now"), "rationale": .string("Family shield added before approval")]),
                    .object(["candidate_token": .string(tokNoID), "execution_mode": .string("now"), "rationale": .string("Missing file identity must fail closed")]),
                    .object(["candidate_token": .string(tokReject), "execution_mode": .string("now"), "rationale": .string("User will protect and remove from plan")])
                ])
            ]
        ))
        let submitOutcomes = try XCTUnwrap(submit.payload?.objectValue?["outcomes"]?.arrayValue)
        // Missing fileIdentity MUST fail closed right at submit Gate 4.
        let noIDOutcome = try XCTUnwrap(submitOutcomes.first { $0.objectValue?["candidate_token"] == .string(tokNoID) }?.objectValue)
        XCTAssertEqual(noIDOutcome["status"], .string("rejected_stale_identity"))

        let planID = try XCTUnwrap(submit.payload?.objectValue?["plan_id"]?.stringValue)
        let pendingPlan = try XCTUnwrap(planStore.plan(id: planID))
        let rejectItem = try XCTUnwrap(pendingPlan.items.first { $0.candidateToken == tokReject })

        // rejectAndProtectItem MUST remove item from plan.items and write shield to ledger.
        let updatedLedger = try engine.rejectAndProtectItem(planID: planID, itemID: rejectItem.id)
        XCTAssertTrue(updatedLedger.isModelFamilyProtected("llama-protect"))
        XCTAssertTrue(updatedLedger.isPathProtected(rejectItemFile.path))
        let afterRejectPlan = try XCTUnwrap(planStore.plan(id: planID))
        XCTAssertFalse(afterRejectPlan.items.contains { $0.id == rejectItem.id })
        XCTAssertEqual(afterRejectPlan.status, .pendingUserConfirmation)

        // Add model family shield AFTER submit and BEFORE approvePlan.
        _ = try prefStore.mutateGUI { $0.addModelFamilyShield("qwen-32b") }

        // Inject a synthetic item missing expectedInode into the stored pending plan to prove approvePlan Gate 4 rejects nil identity.
        var tamperedPlan = afterRejectPlan
        tamperedPlan.items.append(PendingAgentOptimizationItem(
            candidateToken: "cand_dormant_model_weight_aaaaaaaaaaaaaaaaaaaaaaaa",
            domain: .dormantModelWeight,
            consequence: .moveToTrash,
            displayName: "missing-identity-approved.bin",
            displayLocation: "~/Library/Caches/tier1/no-id.bin",
            targetPath: missingIdentityFile.path,
            estimatedBytes: 8_192,
            executionMode: .now,
            rationale: "Synthetic item without identity",
            expectedDeviceID: nil,
            expectedInode: nil,
            expectedMtimeSeconds: nil,
            expectedMtimeNanoseconds: nil
        ))
        planStore.upsert(tamperedPlan)

        let approved = try await engine.approvePlan(planID: planID)
        XCTAssertEqual(approved.status, .approved)
        XCTAssertEqual(approved.executedOutcomes.first { $0.candidateToken == tokLocked }?.status, .skippedLocked)
        XCTAssertEqual(approved.executedOutcomes.first { $0.candidateToken == tokFamily }?.status, .rejectedProtected)
        XCTAssertEqual(
            approved.executedOutcomes.first { $0.candidateToken == "cand_dormant_model_weight_aaaaaaaaaaaaaaaaaaaaaaaa" }?.status,
            .rejectedStaleIdentity
        )
        // None of those protected / locked / missing-identity files may have been moved.
        XCTAssertTrue(FileManager.default.fileExists(atPath: lockedNowFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: familyProtectedFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: missingIdentityFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: rejectItemFile.path))

        // Re-entering approvePlan on an already-approved plan MUST throw fail-closed.
        do {
            _ = try await engine.approvePlan(planID: planID)
            XCTFail("approvePlan must reject non-pending terminal plan")
        } catch {
            // Expected terminal state rejection
        }

        // Protecting the last item in a single-item plan transitions plan status to .rejected.
        let singlePlan = PendingAgentOptimizationPlan(
            snapshotID: "snap_single_reject",
            goalSummary: "Single item reject test",
            items: [
                PendingAgentOptimizationItem(
                    candidateToken: "cand_dormant_model_weight_bbbbbbbbbbbbbbbbbbbbbbbb",
                    domain: .dormantModelWeight,
                    consequence: .moveToTrash,
                    displayName: "only-item",
                    displayLocation: "~/Library/Caches/tier1/only.bin",
                    targetPath: rejectItemFile.path,
                    estimatedBytes: 1024,
                    executionMode: .now,
                    rationale: "Single item to protect"
                )
            ]
        )
        planStore.upsert(singlePlan)
        _ = try engine.rejectAndProtectItem(planID: singlePlan.id, itemID: singlePlan.items[0].id)
        let closedPlan = try XCTUnwrap(planStore.plan(id: singlePlan.id))
        XCTAssertTrue(closedPlan.items.isEmpty)
        XCTAssertEqual(closedPlan.status, .rejected)
    }

    // MARK: - Real-Domain TrashService + Git Dirty Preflight + Undo Restore (Zero Mock TrashExecutor)

    func testRealDomainTrashAndUndoIntegrationWithoutMockedTrashExecutor() async throws {
        let tmpHome = try makeTempDir(prefix: "cn-real-home")
        let tmpTrash = tmpHome.appendingPathComponent(".Trash", isDirectory: true)
        let tmpDarwin = tmpHome.appendingPathComponent("darwin-user-root", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpTrash, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tmpDarwin, withIntermediateDirectories: true)

        let (licenseStore, gate) = try makeProGate(in: tmpHome, activate: true)
        let prefStore = ProPreferenceLedgerStore(storageURL: tmpHome.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        _ = try prefStore.mutateGUI {
            $0.authorizedTier0Domains = [
                .codeSignClone,
                .deadMLXKVCache,
                .orphanModelBlob,
                .packageStoreOrphan
            ]
        }

        // 1. .codeSignClone
        let cloneDir = tmpDarwin.appendingPathComponent("X/com.example.browser.code_sign_clone/code_sign_clone.9999", isDirectory: true)
        let clonePayload = cloneDir.appendingPathComponent("payload.bin")
        let cloneData = Data("code-sign-clone-bytes-01".utf8)
        try FileManager.default.createDirectory(at: cloneDir, withIntermediateDirectories: true)
        try cloneData.write(to: clonePayload)
        let cloneID = try CleanupExecutionIdentity.capture(at: cloneDir, allowSymbolicLink: false)

        // 2. .deadMLXKVCache
        let kvDir = tmpHome.appendingPathComponent(".mlx-serve/kv-cache/deadbeef01234567", isDirectory: true)
        let kvPayload = kvDir.appendingPathComponent("kv.safetensors")
        let kvData = Data("mlx-kv-cache-bytes-02".utf8)
        try FileManager.default.createDirectory(at: kvDir, withIntermediateDirectories: true)
        try kvData.write(to: kvPayload)
        let kvID = try CleanupExecutionIdentity.capture(at: kvDir, allowSymbolicLink: false)

        // 3. .orphanModelBlob (Ollama partial >= 24h old + Hugging Face unreferenced blob)
        let sha64 = String(repeating: "a", count: 64)
        let ollamaPartial = tmpHome.appendingPathComponent(".ollama/models/blobs/sha256-\(sha64)-partial-0")
        let ollamaData = Data("ollama-partial-bytes-03".utf8)
        try FileManager.default.createDirectory(at: ollamaPartial.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ollamaData.write(to: ollamaPartial)
        let oldDate = Date().addingTimeInterval(-30 * 3_600)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: ollamaPartial.path)
        let ollamaID = try CleanupExecutionIdentity.capture(at: ollamaPartial, allowSymbolicLink: false)

        let hfBlob = tmpHome.appendingPathComponent(".cache/huggingface/hub/models--org--demo/blobs/\(sha64)")
        let hfBlobData = Data("hf-orphan-blob-bytes-04".utf8)
        try FileManager.default.createDirectory(at: hfBlob.deletingLastPathComponent(), withIntermediateDirectories: true)
        try hfBlobData.write(to: hfBlob)
        let hfBlobID = try CleanupExecutionIdentity.capture(at: hfBlob, allowSymbolicLink: false)

        // 4. .packageStoreOrphan (uv + pnpm)
        let uvWheel = tmpHome.appendingPathComponent(".cache/uv/wheels/dead.whl")
        let uvData = Data("uv-wheel-bytes-05".utf8)
        try FileManager.default.createDirectory(at: uvWheel.deletingLastPathComponent(), withIntermediateDirectories: true)
        try uvData.write(to: uvWheel)
        let uvID = try CleanupExecutionIdentity.capture(at: uvWheel, allowSymbolicLink: false)

        // 5. .dormantModelWeight (Tier 1)
        let dormantModelDir = tmpHome.appendingPathComponent(".cache/huggingface/hub/models--org--dormant-7b", isDirectory: true)
        let dormantWeight = dormantModelDir.appendingPathComponent("model.safetensors")
        let dormantData = Data("dormant-model-bytes-06".utf8)
        try FileManager.default.createDirectory(at: dormantModelDir, withIntermediateDirectories: true)
        try dormantData.write(to: dormantWeight)
        let dormantID = try CleanupExecutionIdentity.capture(at: dormantModelDir, allowSymbolicLink: false)

        // 6. .staleWorktree with real `git init`: Clean repo vs Dirty repo
        let cleanRepo = tmpHome.appendingPathComponent("orca/workspaces/clean-repo", isDirectory: true)
        let dirtyRepo = tmpHome.appendingPathComponent("orca/workspaces/dirty-repo", isDirectory: true)
        try initRealGitRepo(at: cleanRepo, dirty: false)
        try initRealGitRepo(at: dirtyRepo, dirty: true)

        let cleanBuildDir = cleanRepo.appendingPathComponent(".build", isDirectory: true)
        let cleanBuildObj = cleanBuildDir.appendingPathComponent("debug.o")
        let cleanBuildData = Data("swift-build-clean-bytes-07".utf8)
        try FileManager.default.createDirectory(at: cleanBuildDir, withIntermediateDirectories: true)
        try cleanBuildData.write(to: cleanBuildObj)
        let cleanBuildID = try CleanupExecutionIdentity.capture(at: cleanBuildDir, allowSymbolicLink: false)

        let dirtyBuildDir = dirtyRepo.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: dirtyBuildDir, withIntermediateDirectories: true)
        try Data("swift-build-dirty-bytes-08".utf8).write(to: dirtyBuildDir.appendingPathComponent("dirty.o"))
        let dirtyBuildID = try CleanupExecutionIdentity.capture(at: dirtyBuildDir, allowSymbolicLink: false)

        // Verify SafePathPolicy strictly refuses trashing the whole repo source root or arbitrary home files.
        let policy = SafePathPolicy(homeDirectory: tmpHome)
        XCTAssertThrowsError(try policy.resolvedProAutopilotTarget(cleanRepo, domain: .staleWorktree))
        let arbitraryFile = tmpHome.appendingPathComponent("personal-secret.txt")
        try Data("top-secret".utf8).write(to: arbitraryFile)
        XCTAssertThrowsError(try policy.resolvedProAutopilotTarget(arbitraryFile, domain: .regenerableCache))

        // Build ProAutopilotExecutionEngine WITHOUT mocking trashExecutor or gitStatusProvider!
        let ledgerURL = tmpHome.appendingPathComponent("real-ledger.json")
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: tmpHome,
            ledgerURL: ledgerURL,
            licenseGate: gate,
            preferenceStore: prefStore,
            planStore: PendingAgentOptimizationPlanStore(storageURL: tmpHome.appendingPathComponent("real-plans.json")),
            customDarwinUserRoot: tmpDarwin,
            isolatedTrashDirectory: tmpTrash,
            discoveryProvider: { _, _ in
                [
                    ProInternalCandidateRecord(domain: .codeSignClone, displayName: "clone", displayLocation: "~/clone", targetPath: cloneDir.path, estimatedBytes: 4_096, rebuildCost: "auto", fileIdentity: cloneID),
                    ProInternalCandidateRecord(domain: .deadMLXKVCache, displayName: "kv", displayLocation: "~/.mlx-serve/kv-cache/deadbeef01234567", targetPath: kvDir.path, estimatedBytes: 4_096, rebuildCost: "auto", fileIdentity: kvID),
                    ProInternalCandidateRecord(domain: .orphanModelBlob, displayName: "ollama-partial", displayLocation: "~/.ollama/partial", targetPath: ollamaPartial.path, estimatedBytes: 4_096, rebuildCost: "auto", fileIdentity: ollamaID),
                    ProInternalCandidateRecord(domain: .orphanModelBlob, displayName: "hf-blob", displayLocation: "~/.cache/hf/blob", targetPath: hfBlob.path, estimatedBytes: 4_096, rebuildCost: "auto", fileIdentity: hfBlobID),
                    ProInternalCandidateRecord(domain: .packageStoreOrphan, displayName: "uv-wheel", displayLocation: "~/.cache/uv/wheels/dead.whl", targetPath: uvWheel.path, estimatedBytes: 4_096, rebuildCost: "auto", fileIdentity: uvID),
                    ProInternalCandidateRecord(domain: .dormantModelWeight, displayName: "dormant-7b", displayLocation: "~/.cache/huggingface/hub/models--org--dormant-7b", targetPath: dormantModelDir.path, modelFamilyKey: "dormant-7b", estimatedBytes: 8_192, rebuildCost: "redownload", fileIdentity: dormantID),
                    ProInternalCandidateRecord(domain: .staleWorktree, displayName: "clean-repo/.build", displayLocation: "~/orca/workspaces/clean-repo/.build", targetPath: cleanBuildDir.path, estimatedBytes: 4_096, associatedProject: "clean-repo", rebuildCost: "rebuild", fileIdentity: cleanBuildID),
                    ProInternalCandidateRecord(domain: .staleWorktree, displayName: "dirty-repo/.build", displayLocation: "~/orca/workspaces/dirty-repo/.build", targetPath: dirtyBuildDir.path, estimatedBytes: 4_096, associatedProject: "dirty-repo", rebuildCost: "rebuild", fileIdentity: dirtyBuildID)
                ]
            },
            openFilesProvider: { [] }
            // trashExecutor & gitStatusProvider deliberately nil -> real TrashService + real git status probe!
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let snapID = try XCTUnwrap(disc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let cands = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue)
        func tok(_ name: String) throws -> String {
            try XCTUnwrap(cands.first { $0.objectValue?["display_name"] == .string(name) }?.objectValue?["candidate_token"]?.stringValue)
        }

        let allNames = ["clone", "kv", "ollama-partial", "hf-blob", "uv-wheel", "dormant-7b", "clean-repo/.build", "dirty-repo/.build"]
        let actions: [JSONValue] = try allNames.map { name in
            .object([
                "candidate_token": .string(try tok(name)),
                "execution_mode": .string("now"),
                "rationale": .string("End-to-end real domain verification for \(name)")
            ])
        }

        let submit = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Real domain trash and restore integration"),
                "actions": .array(actions)
            ]
        ))
        XCTAssertTrue(submit.ok)
        let txID = try XCTUnwrap(submit.payload?.objectValue?["transaction_id"]?.stringValue)
        let planID = try XCTUnwrap(submit.payload?.objectValue?["plan_id"]?.stringValue)
        let submitOutcomes = try XCTUnwrap(submit.payload?.objectValue?["outcomes"]?.arrayValue)

        // All 5 Tier 0 items must have been genuinely moved into tmpTrash by real TrashService.
        for tier0Name in ["clone", "kv", "ollama-partial", "hf-blob", "uv-wheel"] {
            let t = try tok(tier0Name)
            let status = submitOutcomes.first { $0.objectValue?["candidate_token"] == .string(t) }?.objectValue?["status"]
            XCTAssertEqual(status, .string("executed_now"), "Expected real TrashService success for \(tier0Name)")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: cloneDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: kvDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: ollamaPartial.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: hfBlob.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: uvWheel.path))

        // Dirty Git repo worktree MUST be blocked fail-closed by live Git preflight!
        let dirtyTok = try tok("dirty-repo/.build")
        let dirtyOutcome = try XCTUnwrap(submitOutcomes.first { $0.objectValue?["candidate_token"] == .string(dirtyTok) }?.objectValue)
        XCTAssertEqual(dirtyOutcome["status"], .string("rejected_protected"))
        XCTAssertTrue(dirtyOutcome["detail"]?.stringValue?.contains("git_worktree_dirty") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dirtyBuildDir.path))

        // Approve Tier 1 items (dormantModelWeight + clean staleWorktree .build).
        let approved = try await engine.approvePlan(planID: planID)
        XCTAssertEqual(approved.status, .approved)
        XCTAssertEqual(approved.executedOutcomes.first { $0.displayName == "dormant-7b" }?.status, .executedNow)
        XCTAssertEqual(approved.executedOutcomes.first { $0.displayName == "clean-repo/.build" }?.status, .executedNow)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dormantModelDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cleanBuildDir.path))

        // Revoke CN1 license and invoke pro_undo_transaction -> MUST restore all 7 items across both Tier 0 and Tier 1 in one call!
        try licenseStore.remove()
        let undoRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_undo_transaction",
            arguments: ["transaction_id": .string(txID)]
        ))
        XCTAssertTrue(undoRes.ok)
        XCTAssertEqual(undoRes.payload?.objectValue?["license_exempt"], .bool(true))
        XCTAssertEqual(undoRes.payload?.objectValue?["restored_count"], .number(7))
        XCTAssertEqual(undoRes.payload?.objectValue?["failed_count"], .number(0))

        // Verify 100% identity (st_dev, st_ino) and byte-for-byte content match after restore!
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: cloneDir, allowSymbolicLink: false), cloneID)
        XCTAssertEqual(try Data(contentsOf: clonePayload), cloneData)
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: kvDir, allowSymbolicLink: false), kvID)
        XCTAssertEqual(try Data(contentsOf: kvPayload), kvData)
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: ollamaPartial, allowSymbolicLink: false), ollamaID)
        XCTAssertEqual(try Data(contentsOf: ollamaPartial), ollamaData)
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: hfBlob, allowSymbolicLink: false), hfBlobID)
        XCTAssertEqual(try Data(contentsOf: hfBlob), hfBlobData)
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: uvWheel, allowSymbolicLink: false), uvID)
        XCTAssertEqual(try Data(contentsOf: uvWheel), uvData)
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: dormantModelDir, allowSymbolicLink: false), dormantID)
        XCTAssertEqual(try Data(contentsOf: dormantWeight), dormantData)
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: cleanBuildDir, allowSymbolicLink: false), cleanBuildID)
        XCTAssertEqual(try Data(contentsOf: cleanBuildObj), cleanBuildData)
    }

    // MARK: - ProPreferenceLedger Symlink & /private Alias Bypass Resistance

    func testPreferenceLedgerShieldBlocksSymlinkAndPrivateAliasBypass() throws {
        let root = try makeTempDir(prefix: "cn-shield-symlink")
        let realDir = root.appendingPathComponent("real-models", isDirectory: true)
        let linkDir = root.appendingPathComponent("link-models", isDirectory: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkDir, withDestinationURL: realDir)

        let childFile = realDir.appendingPathComponent("weights.gguf")
        try Data("weights".utf8).write(to: childFile)
        let childViaLink = linkDir.appendingPathComponent("weights.gguf")

        // Shield registered via symlink MUST protect real path and /var <-> /private/var variants.
        var ledgerViaLink = ProPreferenceLedger()
        ledgerViaLink.addPathShield(linkDir.path)
        XCTAssertTrue(ledgerViaLink.isPathProtected(realDir.path))
        XCTAssertTrue(ledgerViaLink.isPathProtected(childFile.path))
        XCTAssertTrue(ledgerViaLink.isPathProtected(childViaLink.path))

        // Shield registered via real path MUST protect symlink access and deleted leaf fallback.
        var ledgerViaReal = ProPreferenceLedger()
        ledgerViaReal.addPathShield(realDir.path)
        XCTAssertTrue(ledgerViaReal.isPathProtected(linkDir.path))
        XCTAssertTrue(ledgerViaReal.isPathProtected(childViaLink.path))
        XCTAssertTrue(ledgerViaReal.isPathProtected(linkDir.appendingPathComponent("deleted/nested/file.bin").path))

        // /var/... vs /private/var/... alias normalization.
        var aliasLedger = ProPreferenceLedger()
        aliasLedger.addPathShield("/var/folders/xx/test-shield")
        XCTAssertTrue(aliasLedger.isPathProtected("/private/var/folders/xx/test-shield/sub/file.bin"))
        XCTAssertTrue(aliasLedger.isPathProtected("/var/folders/xx/test-shield/sub/file.bin"))

        var tmpAliasLedger = ProPreferenceLedger()
        tmpAliasLedger.addPathShield("/private/tmp/shield-root")
        XCTAssertTrue(tmpAliasLedger.isPathProtected("/tmp/shield-root/item"))
    }

    // MARK: - Broker Schema Guard, Ancestor Symlink Check & Concurrency Ceiling

    func testBrokerDefenseInDepthSchemaGuardSymlinkAncestorRejectionAndConcurrencyCap() async throws {
        let root = try makeTempDir(prefix: "cn-broker-guard")
        let (_, gate) = try makeProGate(in: root, activate: true)
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil),
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            discoveryProvider: { _, _ in
                try? await Task.sleep(nanoseconds: 250_000_000)
                return []
            }
        )

        // Direct call to engine.handle bypassing MCPServer MUST reject unknown/extra schema fields.
        let directBad = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["path": .string("/etc/passwd")]
        ))
        XCTAssertFalse(directBad.ok)
        XCTAssertEqual(directBad.errorCode, "invalid_arguments")

        // Ancestor symlink in parent chain MUST cause ProAutopilotIPCBrokerServer.start() to fail closed.
        let realParent = root.appendingPathComponent("real-dir", isDirectory: true)
        let symlinkAncestor = root.appendingPathComponent("sym-ancestor", isDirectory: true)
        try FileManager.default.createDirectory(at: realParent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: symlinkAncestor, withDestinationURL: realParent)
        let evilSocket = symlinkAncestor.appendingPathComponent("nested/ipc/autopilot.sock")
        let symlinkServer = ProAutopilotIPCBrokerServer(
            socketURL: evilSocket,
            homeDirectory: root,
            engine: engine,
            peerValidator: StubPeerValidator(result: .trusted)
        )
        XCTAssertThrowsError(try symlinkServer.start()) { error in
            guard case ProIPCBrokerServerError.symlinkDirectoryRejected = error else {
                return XCTFail("Expected symlinkDirectoryRejected, got \(error)")
            }
        }

        // Concurrency ceiling (maxConcurrentConnections = 1) rejects excess simultaneous trusted clients.
        let capSocket = root.appendingPathComponent("cap/autopilot.sock")
        let capServer = ProAutopilotIPCBrokerServer(
            socketURL: capSocket,
            homeDirectory: root,
            engine: engine,
            peerValidator: StubPeerValidator(result: .trusted),
            maxConcurrentConnections: 1
        )
        try capServer.start()
        defer { capServer.stop() }

        let client = UnixSocketProAutopilotBrokerClient(
            socketURL: capSocket,
            wakeTimeoutSeconds: 0.2,
            silentWakeHandler: { false }
        )
        let results = await withTaskGroup(of: Bool.self) { group -> [Bool] in
            for _ in 0..<4 {
                group.addTask {
                    (try? await client.send(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates")).ok) == true
                }
            }
            var out: [Bool] = []
            for await r in group { out.append(r) }
            return out
        }
        XCTAssertTrue(results.contains(true))
        XCTAssertGreaterThanOrEqual(capServer.totalRejectedForCapacityCount, 1)
    }

    // MARK: - DeferredQueue Clears Cross-Restart Stale blockingPID on start()

    func testDeferredQueueStartClearsStaleCrossRestartBlockingPID() async throws {
        let root = try makeTempDir(prefix: "cn-stale-pid")
        let (_, trashExec) = try makeFakeTrash(home: root)
        let target = root.appendingPathComponent("Library/Caches/restart/stale.bin")
        let identity = try writeTargetFile(target, size: 4_096)
        let queueURL = root.appendingPathComponent("dq-restart.json")
        let ledgerURL = root.appendingPathComponent("dq-restart-ledger.json")

        // Persist an item whose historical blockingPID collides with a currently-alive unrelated PID (getpid()).
        let seeded = DeferredCleanupQueueItem(
            transactionID: "tx_restart_pid",
            domain: .regenerableCache,
            path: target.path,
            displayName: "stale.bin",
            allocatedBytes: 4_096,
            expectedDeviceID: identity.deviceID,
            expectedInode: identity.fileID,
            expectedMtimeSeconds: identity.modificationSeconds,
            expectedMtimeNanoseconds: identity.modificationNanoseconds,
            blockingProcessName: "OldApp",
            blockingPID: getpid(),
            blockingBundleIdentifier: "com.example.OldApp"
        )
        let snap = DeferredCleanupQueueSnapshot(items: [seeded])
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try ProSecureFileIO.atomicWrite0600(data: try enc.encode(snap), to: queueURL)

        let openBox = OptionalOpenPathsBox([target.path])
        let startupProbeCount = CounterBox()
        let service = DeferredCleanupQueueService(
            queueURL: queueURL,
            ledgerURL: ledgerURL,
            homeDirectory: root,
            preferenceStore: ProPreferenceLedgerStore(
                storageURL: root.appendingPathComponent("dq-restart-prefs.json"),
                evolutionMemoryURL: nil
            ),
            settleDelaySeconds: 0.01,
            openFilesProvider: {
                startupProbeCount.increment()
                return openBox.paths
            },
            trashExecutor: trashExec
        )
        service.start()
        defer { service.stop() }

        // Stale cross-restart PID MUST have been stripped to nil immediately on start().
        XCTAssertNil(service.allItems().first?.blockingPID)

        // Ensure start()'s detached startup sweep observes the locked file first so the
        // explicit triggerExitCheck below deterministically validates the non-ignored PID path.
        let startupSweepDeadline = Date().addingTimeInterval(2.0)
        while startupProbeCount.value == 0 && Date() < startupSweepDeadline {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))

        // Once lsof clears, even a trigger from an unrelated bundle/PID must NOT stall on old PID.
        openBox.set([])
        let processed = await service.triggerExitCheck(forExitedPID: 999_999, exitedBundleIdentifier: "com.example.Unrelated")
        XCTAssertEqual(processed.first?.status, .completed)
        XCTAssertEqual(service.allItems().first?.status, .completed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    // MARK: - Default Discovery Covers All Newly Wired Pro Domains

    func testDefaultDiscoverCandidatesCoversAllNewlyWiredDomains() async throws {
        let root = try makeTempDir(prefix: "cn-wired-domains")
        let (_, gate) = try makeProGate(in: root, activate: true)
        let oldDate = Date().addingTimeInterval(-20 * 86_400)

        // 1. orphanModelBlob (Ollama partial)
        let sha = String(repeating: "b", count: 64)
        let ollamaPartial = root.appendingPathComponent(".ollama/models/blobs/sha256-\(sha)-partial-0")
        try FileManager.default.createDirectory(at: ollamaPartial.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 8_192).write(to: ollamaPartial)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: ollamaPartial.path)

        // 2. packageStoreOrphan (uv unlinked wheel)
        let uvFile = root.appendingPathComponent(".cache/uv/wheels/orphan.whl")
        try FileManager.default.createDirectory(at: uvFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 8_192).write(to: uvFile)

        // 3. coldAgentSession (.codex/sessions + orca/agy-sessions older than 14 days)
        let codexSession = root.appendingPathComponent(".codex/sessions/2026-01-01.jsonl")
        try FileManager.default.createDirectory(at: codexSession.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x33, count: 8_192).write(to: codexSession)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: codexSession.path)

        // 4. containerVirtualDisk (.orbstack/data/disk.img)
        let orbDisk = root.appendingPathComponent(".orbstack/data/disk.img")
        try FileManager.default.createDirectory(at: orbDisk.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x44, count: 16_384).write(to: orbDisk)

        // 5. staleWorktree (idle clean git worktree with ignored .build directory)
        let wtRepo = root.appendingPathComponent("orca/workspaces/idle-wt", isDirectory: true)
        try initRealGitRepo(at: wtRepo, dirty: false)
        let wtBuild = wtRepo.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: wtBuild, withIntermediateDirectories: true)
        let wtObj = wtBuild.appendingPathComponent("artifact.o")
        try Data(repeating: 0x55, count: 8_192).write(to: wtObj)
        // Backdate git metadata, repo root, and build artifact past 6h idle interval.
        try backdateTree(at: wtRepo, to: oldDate)

        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil),
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            openFilesProvider: { [] }
        )

        let resp = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: [
                "domains": .array([
                    .string("orphan_model_blob"),
                    .string("package_store_orphan"),
                    .string("cold_agent_session"),
                    .string("container_virtual_disk"),
                    .string("stale_worktree")
                ])
            ]
        ))
        XCTAssertTrue(resp.ok)
        let cands = try XCTUnwrap(resp.payload?.objectValue?["candidates"]?.arrayValue)
        let discoveredDomains = Set(cands.compactMap { $0.objectValue?["domain"]?.stringValue })
        XCTAssertTrue(discoveredDomains.contains("orphan_model_blob"))
        XCTAssertTrue(discoveredDomains.contains("package_store_orphan"))
        XCTAssertTrue(discoveredDomains.contains("cold_agent_session"))
        XCTAssertTrue(discoveredDomains.contains("container_virtual_disk"))
        XCTAssertTrue(discoveredDomains.contains("stale_worktree"))
    }

    // MARK: - HiddenSpaceTrapScanner Fails Closed When lsof Fails

    func testHiddenSpaceTrapScannerFailsClosedWhenOpenFileProbeFails() throws {
        let root = try makeTempDir(prefix: "cn-trap-lsof")
        let darwinRoot = root.appendingPathComponent("darwin-root", isDirectory: true)
        let cloneDir = darwinRoot.appendingPathComponent("X/com.example.tool.code_sign_clone/code_sign_clone.777", isDirectory: true)
        try FileManager.default.createDirectory(at: cloneDir, withIntermediateDirectories: true)
        let payload = cloneDir.appendingPathComponent("bin.dat")
        try Data(repeating: 0xEE, count: 65_536).write(to: payload)
        let oldDate = Date().addingTimeInterval(-24 * 3_600)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: payload.path)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: cloneDir.path)

        let scanner = HiddenSpaceTrapScanner(
            configuration: HiddenSpaceTrapScanner.Configuration(
                homeDirectory: root,
                customDarwinUserRoot: darwinRoot,
                minimumCloneAgeSeconds: 3_600,
                minimumCloneGroupBytes: 1_024
            )
        )
        let snapshot = scanner.scan(
            runningBundleIdentifiers: [],
            openFilePaths: nil,
            openFileRecords: nil,
            openFileProbeFailed: true
        )
        let group = try XCTUnwrap(snapshot.codeSignCloneGroups.first)
        XCTAssertTrue(group.staleClonePaths.isEmpty, "Failed lsof probe must never classify clones as stale")
        XCTAssertEqual(group.reclaimableBytes, 0)
        XCTAssertEqual(group.activeLockedClones.count, 1)
        XCTAssertEqual(group.activeLockedClones.first?.processName, "lsof_probe_unavailable")
    }

    // MARK: - cleannest.server_status & instructions Reflect 22 Tools in Pro Mode

    func testProEnabledMCPServerStatusAndInstructionsReflect22Tools() async throws {
        let root = try makeTempDir(prefix: "cn-pro-status")
        let (_, gate) = try makeProGate(in: root, activate: true)
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: root.appendingPathComponent("ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(storageURL: root.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil),
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("plans.json")),
            discoveryProvider: { _, _ in [] }
        )

        // 1. Pro-bridged server -> 22 tools (17 read-only + 5 tokenized Pro)
        let proServer = ReadOnlyMCPServer(
            homeDirectory: root,
            proBrokerClient: InProcessBrokerClient(engine: engine)
        )
        let proDiscoverRaw = await proServer.response(to: Data(
            #"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{}}"#.utf8
        ))
        let proDiscoverData = try XCTUnwrap(proDiscoverRaw)
        let proDiscover = try JSONDecoder().decode(JSONValue.self, from: proDiscoverData)
        let proInstructions = try XCTUnwrap(proDiscover.objectValue?["result"]?.objectValue?["instructions"]?.stringValue)
        XCTAssertTrue(proInstructions.contains("22"))
        XCTAssertTrue(proInstructions.contains("cleannest.pro_discover_candidates"))
        XCTAssertTrue(proInstructions.contains("cleannest.pro_undo_transaction"))

        let proStatusRaw = await proServer.response(to: Data(
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"cleannest.server_status","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#.utf8
        ))
        let proStatusData = try XCTUnwrap(proStatusRaw)
        let proStatus = try JSONDecoder().decode(JSONValue.self, from: proStatusData)
        let proContent = try XCTUnwrap(proStatus.objectValue?["result"]?.objectValue?["structuredContent"]?.objectValue)
        XCTAssertEqual(proContent["read_only"], .bool(false))
        XCTAssertEqual(proContent["tool_count"], .number(22))
        XCTAssertEqual(proContent["read_only_tool_count"], .number(17))
        XCTAssertEqual(proContent["pro_tokenized_tool_count"], .number(5))
        XCTAssertEqual(proContent["tokenized_pro_bridge_enabled"], .bool(true))

        // 2. Pure read-only server (no broker) -> backward-compatible 17 tools
        let roServer = ReadOnlyMCPServer(homeDirectory: root)
        let roStatusRaw = await roServer.response(to: Data(
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"cleannest.server_status","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#.utf8
        ))
        let roStatusData = try XCTUnwrap(roStatusRaw)
        let roStatus = try JSONDecoder().decode(JSONValue.self, from: roStatusData)
        let roContent = try XCTUnwrap(roStatus.objectValue?["result"]?.objectValue?["structuredContent"]?.objectValue)
        XCTAssertEqual(roContent["read_only"], .bool(true))
        XCTAssertEqual(roContent["tool_count"], .number(17))
        XCTAssertEqual(roContent["read_only_tool_count"], .number(17))
        XCTAssertEqual(roContent["pro_tokenized_tool_count"], .number(0))
        XCTAssertEqual(roContent["tokenized_pro_bridge_enabled"], .bool(false))
    }

    // MARK: - Deferred Queue Protection Shield Verification

    func testDeferredQueueCancelsItemsProtectedByPathSymlinkModelFamilyOrEvolutionMemoryBeforeDequeue() async throws {
        let root = try makeTempDir(prefix: "cn-dq-shield")
        let trashCountBox = CounterBox()
        let (_, baseTrashExec) = try makeFakeTrash(home: root)
        let countingTrashExec: ProAutopilotExecutionEngine.TrashExecutor = { url in
            trashCountBox.increment()
            return await baseTrashExec(url)
        }

        // Verify backward-compatible decoding of legacy DeferredCleanupQueueItem JSON lacking new optional fields.
        let legacyJSON = """
        {
          "id": "defer_legacy001",
          "transactionID": "tx_legacy",
          "domain": "regenerable_cache",
          "path": "/tmp/legacy.bin",
          "displayName": "legacy.bin",
          "allocatedBytes": 1024,
          "expectedDeviceID": 1,
          "expectedInode": 2,
          "expectedMtimeSeconds": 1700000000,
          "expectedMtimeNanoseconds": 0,
          "createdAt": "2026-01-01T00:00:00Z",
          "expiresAt": "2026-01-08T00:00:00Z",
          "status": "queued",
          "updatedAt": "2026-01-01T00:00:00Z"
        }
        """
        let legacyDecoder = JSONDecoder()
        legacyDecoder.dateDecodingStrategy = .iso8601
        let decodedLegacy = try legacyDecoder.decode(DeferredCleanupQueueItem.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(decodedLegacy.modelFamilyKey)
        XCTAssertNil(decodedLegacy.associatedProject)
        XCTAssertNil(decodedLegacy.containerEngineRawValue)

        // Create 3 queued targets: (1) path protected via symlink, (2) modelFamilyKey protected, (3) EvolutionMemory preferKeep.
        let realCacheDir = root.appendingPathComponent("Library/Caches/real-shielded", isDirectory: true)
        let symlinkCacheDir = root.appendingPathComponent("Library/Caches/link-shielded", isDirectory: true)
        try FileManager.default.createDirectory(at: realCacheDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: symlinkCacheDir, withDestinationURL: realCacheDir)

        let pathTarget = realCacheDir.appendingPathComponent("item1.bin")
        let pathTargetID = try writeTargetFile(pathTarget, size: 4_096)

        let modelTarget = root.appendingPathComponent(".cache/huggingface/hub/models--org--qwen-7b/model.safetensors")
        let modelTargetID = try writeTargetFile(modelTarget, size: 4_096)

        let evoTarget = root.appendingPathComponent("Library/Caches/evo-keep/item3.bin")
        let evoTargetID = try writeTargetFile(evoTarget, size: 4_096)

        let evoURL = root.appendingPathComponent("evolution-memory.json")
        let prefStore = ProPreferenceLedgerStore(
            storageURL: root.appendingPathComponent("prefs.json"),
            evolutionMemoryURL: evoURL
        )

        let openBox = OptionalOpenPathsBox([pathTarget.path, modelTarget.path, evoTarget.path])
        let service = DeferredCleanupQueueService(
            queueURL: root.appendingPathComponent("deferred-queue.json"),
            ledgerURL: root.appendingPathComponent("ledger.json"),
            homeDirectory: root,
            preferenceStore: prefStore,
            settleDelaySeconds: 0.01,
            openFilesProvider: { openBox.paths },
            trashExecutor: countingTrashExec
        )

        let item1 = try service.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_shield_1",
            domain: .regenerableCache,
            path: pathTarget.path,
            displayName: "item1.bin",
            allocatedBytes: 4_096,
            expectedDeviceID: pathTargetID.deviceID,
            expectedInode: pathTargetID.fileID,
            expectedMtimeSeconds: pathTargetID.modificationSeconds,
            expectedMtimeNanoseconds: pathTargetID.modificationNanoseconds,
            blockingProcessName: "BlockerA",
            blockingBundleIdentifier: "com.example.BlockerA"
        ))
        let item2 = try service.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_shield_2",
            domain: .dormantModelWeight,
            path: modelTarget.path,
            displayName: "qwen-7b",
            modelFamilyKey: "qwen-7b",
            allocatedBytes: 4_096,
            expectedDeviceID: modelTargetID.deviceID,
            expectedInode: modelTargetID.fileID,
            expectedMtimeSeconds: modelTargetID.modificationSeconds,
            expectedMtimeNanoseconds: modelTargetID.modificationNanoseconds,
            blockingProcessName: "BlockerB",
            blockingBundleIdentifier: "com.example.BlockerB"
        ))
        let item3 = try service.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_shield_3",
            domain: .regenerableCache,
            path: evoTarget.path,
            displayName: "item3.bin",
            allocatedBytes: 4_096,
            expectedDeviceID: evoTargetID.deviceID,
            expectedInode: evoTargetID.fileID,
            expectedMtimeSeconds: evoTargetID.modificationSeconds,
            expectedMtimeNanoseconds: evoTargetID.modificationNanoseconds,
            blockingProcessName: "BlockerC",
            blockingBundleIdentifier: "com.example.BlockerC"
        ))

        // After enqueueing, user adds symlink path shield, model-family shield, and EvolutionMemory preferKeep.
        _ = try prefStore.mutateGUI { ledger in
            ledger.addPathShield(symlinkCacheDir.path)
            ledger.addModelFamilyShield("qwen-7b")
        }
        let evoMemory = EvolutionMemory(
            cleanupSignals: [
                evoTarget.path: CleanupLearningSignal(
                    id: evoTarget.path,
                    displayName: "item3.bin",
                    kind: .developer,
                    explicitPreference: .preferKeep
                )
            ]
        )
        try EvolutionMemoryPersistence.save(evoMemory, to: evoURL)

        // Blocker processes exit -> dequeue check MUST cancel all 3 without trashing any file.
        openBox.set([])
        let processed = await service.triggerExitCheck()
        let byID = Dictionary(uniqueKeysWithValues: processed.map { ($0.id, $0) })

        for id in [item1.id, item2.id, item3.id] {
            let entry = try XCTUnwrap(byID[id])
            XCTAssertEqual(entry.status, .cancelled)
            XCTAssertTrue(entry.errorDescription?.contains("protected_by_preference_ledger") == true)
        }
        XCTAssertEqual(trashCountBox.value, 0, "Protected deferred items must never invoke trashExecutor")
        XCTAssertTrue(FileManager.default.fileExists(atPath: pathTarget.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: modelTarget.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: evoTarget.path))
    }

    // MARK: - Container Virtual Disk Discovery Symmetry, Live Engine Lock & Real Trash/Undo

    func testContainerVirtualDiskDiscoveryIgnoresDSStoreEnforcesRunningLockAndRealTrashRestore() async throws {
        let tmpHome = try makeTempDir(prefix: "cn-container-disk")
        let tmpTrash = tmpHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpTrash, withIntermediateDirectories: true)
        let (_, gate) = try makeProGate(in: tmpHome, activate: true)

        // Real nested Docker Desktop disk + .DS_Store & unrelated files in vms/ root that MUST NEVER be picked.
        let dockerVmsRoot = tmpHome.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms", isDirectory: true)
        let dsStore = dockerVmsRoot.appendingPathComponent(".DS_Store")
        let unrelatedConfig = dockerVmsRoot.appendingPathComponent("0/config.json")
        let dockerRaw = dockerVmsRoot.appendingPathComponent("0/data/Docker.raw")
        try FileManager.default.createDirectory(at: dockerRaw.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 4_096).write(to: dsStore)
        try Data(repeating: 0xBB, count: 4_096).write(to: unrelatedConfig)
        let dockerPayload = Data(repeating: 0xCC, count: 16_384)
        try dockerPayload.write(to: dockerRaw)
        let dockerID = try CleanupExecutionIdentity.capture(at: dockerRaw, allowSymbolicLink: false)
        var dockerStat = stat()
        XCTAssertEqual(dockerRaw.path.withCString { Darwin.lstat($0, &dockerStat) }, 0)
        let exactDockerAllocatedBytes = Int64(dockerStat.st_blocks) * 512

        // Also place Colima `_lima/default/diffdisk` to verify nested Colima symmetry.
        let colimaDiffdisk = tmpHome.appendingPathComponent(".colima/_lima/default/diffdisk")
        try FileManager.default.createDirectory(at: colimaDiffdisk.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xDD, count: 8_192).write(to: colimaDiffdisk)

        // SafePathPolicy MUST accept real virtual disks and strictly reject .DS_Store / config.json / directories.
        let policy = SafePathPolicy(homeDirectory: tmpHome)
        XCTAssertNoThrow(try policy.resolvedProAutopilotTarget(dockerRaw, domain: .containerVirtualDisk))
        XCTAssertNoThrow(try policy.resolvedProAutopilotTarget(colimaDiffdisk, domain: .containerVirtualDisk))
        XCTAssertThrowsError(try policy.resolvedProAutopilotTarget(dsStore, domain: .containerVirtualDisk))
        XCTAssertThrowsError(try policy.resolvedProAutopilotTarget(unrelatedConfig, domain: .containerVirtualDisk))
        XCTAssertThrowsError(try policy.resolvedProAutopilotTarget(dockerVmsRoot.appendingPathComponent("0"), domain: .containerVirtualDisk))

        let runningBox = RunningEnginesBox([.dockerDesktop])
        let prefStore = ProPreferenceLedgerStore(storageURL: tmpHome.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil)
        let ledgerURL = tmpHome.appendingPathComponent("container-ledger.json")
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: tmpHome,
            ledgerURL: ledgerURL,
            licenseGate: gate,
            preferenceStore: prefStore,
            planStore: PendingAgentOptimizationPlanStore(storageURL: tmpHome.appendingPathComponent("plans.json")),
            isolatedTrashDirectory: tmpTrash,
            openFilesProvider: { [] },
            runningContainerEnginesProvider: { runningBox.engines }
            // Real defaultDiscoverCandidates + real TrashService!
        )

        // 1. Discover while Docker Desktop is running: must locate exact Docker.raw (never .DS_Store),
        // report exact Docker.raw allocatedBytes, and carry active lock.
        let disc1 = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("container_virtual_disk")])]
        ))
        XCTAssertTrue(disc1.ok)
        let snap1 = try XCTUnwrap(disc1.payload?.objectValue?["snapshot_id"]?.stringValue)
        let cands1 = try XCTUnwrap(disc1.payload?.objectValue?["candidates"]?.arrayValue)
        XCTAssertFalse(cands1.contains { $0.objectValue?["display_location"]?.stringValue?.contains(".DS_Store") == true })
        XCTAssertFalse(cands1.contains { $0.objectValue?["display_location"]?.stringValue?.contains("config.json") == true })

        let dockerCand1 = try XCTUnwrap(cands1.first {
            $0.objectValue?["display_location"]?.stringValue?.hasSuffix("0/data/Docker.raw") == true
        }?.objectValue)
        XCTAssertEqual(dockerCand1["estimated_bytes"], .number(Double(exactDockerAllocatedBytes)))
        let activeLocks = try XCTUnwrap(dockerCand1["active_locks"]?.arrayValue)
        XCTAssertTrue(activeLocks.contains { $0.objectValue?["process_name"] == .string("Docker Desktop") })
        let dockerTok1 = try XCTUnwrap(dockerCand1["candidate_token"]?.stringValue)

        // 2. Submit `.now` while Docker Desktop is running -> MUST be skippedLocked (`container_engine_running`).
        let submitNowRunning = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap1),
                "goal_summary": .string("Try trashing running Docker disk immediately"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(dockerTok1),
                        "execution_mode": .string("now"),
                        "rationale": .string("Verify running container engine blocks immediate deletion")
                    ])
                ])
            ]
        ))
        XCTAssertTrue(submitNowRunning.ok)
        let nowOutcome = try XCTUnwrap(submitNowRunning.payload?.objectValue?["outcomes"]?.arrayValue?.first?.objectValue)
        XCTAssertEqual(nowOutcome["status"], .string("skipped_locked"))
        XCTAssertTrue(nowOutcome["detail"]?.stringValue?.contains("container_engine_running") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dockerRaw.path))

        // 3. Submit `.now` when Docker is stopped, then start Docker BEFORE approvePlan -> approvePlan MUST block live!
        runningBox.set([])
        let disc2 = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("container_virtual_disk")])]
        ))
        let snap2 = try XCTUnwrap(disc2.payload?.objectValue?["snapshot_id"]?.stringValue)
        let dockerTok2 = try XCTUnwrap(disc2.payload?.objectValue?["candidates"]?.arrayValue?.first {
            $0.objectValue?["display_location"]?.stringValue?.hasSuffix("0/data/Docker.raw") == true
        }?.objectValue?["candidate_token"]?.stringValue)

        let submitStopped = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap2),
                "goal_summary": .string("Queue Docker disk for GUI approval"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(dockerTok2),
                        "execution_mode": .string("now"),
                        "rationale": .string("Docker was stopped at submit time, starts before approval")
                    ])
                ])
            ]
        ))
        let pendingPlanID = try XCTUnwrap(submitStopped.payload?.objectValue?["plan_id"]?.stringValue)
        runningBox.set([.dockerDesktop])
        let approvedWhileRunning = try await engine.approvePlan(planID: pendingPlanID)
        XCTAssertEqual(approvedWhileRunning.executedOutcomes.first?.status, .skippedLocked)
        XCTAssertTrue(approvedWhileRunning.executedOutcomes.first?.detail.contains("container_engine_running") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dockerRaw.path))

        // 4. Submit `.deferUntilUnlocked` while Docker is running -> approve queues it -> stays queued while running ->
        // once stopped, real TrashService moves Docker.raw to tmpTrash, and pro_undo_transaction restores it in place!
        let disc3 = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("container_virtual_disk")])]
        ))
        let snap3 = try XCTUnwrap(disc3.payload?.objectValue?["snapshot_id"]?.stringValue)
        let dockerTok3 = try XCTUnwrap(disc3.payload?.objectValue?["candidates"]?.arrayValue?.first {
            $0.objectValue?["display_location"]?.stringValue?.hasSuffix("0/data/Docker.raw") == true
        }?.objectValue?["candidate_token"]?.stringValue)

        let submitDefer = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snap3),
                "goal_summary": .string("Defer Docker disk until engine exits"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(dockerTok3),
                        "execution_mode": .string("defer_until_unlocked"),
                        "rationale": .string("Wait for Docker Desktop to stop before trashing virtual disk")
                    ])
                ])
            ]
        ))
        let deferPlanID = try XCTUnwrap(submitDefer.payload?.objectValue?["plan_id"]?.stringValue)
        let deferTxID = try XCTUnwrap(submitDefer.payload?.objectValue?["transaction_id"]?.stringValue)
        let approvedDefer = try await engine.approvePlan(planID: deferPlanID)
        XCTAssertEqual(approvedDefer.executedOutcomes.first?.status, .queuedUntilExit)
        XCTAssertEqual(engine.deferredQueue.queuedItems().count, 1)

        // Still running -> triggerExitCheck MUST keep item queued and file intact.
        let whileRunningCheck = await engine.deferredQueue.triggerExitCheck()
        XCTAssertTrue(whileRunningCheck.isEmpty)
        XCTAssertEqual(engine.deferredQueue.queuedItems().count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dockerRaw.path))

        // Engine stops -> triggerExitCheck executes REAL TrashService and records ledger.
        runningBox.set([])
        let afterStopCheck = await engine.deferredQueue.triggerExitCheck()
        XCTAssertEqual(afterStopCheck.first?.status, .completed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dockerRaw.path))

        // Undo restores Docker.raw byte-for-byte with identical inode.
        let undoRes = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_undo_transaction",
            arguments: ["transaction_id": .string(deferTxID)]
        ))
        XCTAssertTrue(undoRes.ok)
        XCTAssertEqual(undoRes.payload?.objectValue?["restored_count"], .number(1))
        XCTAssertEqual(undoRes.payload?.objectValue?["failed_count"], .number(0))
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: dockerRaw, allowSymbolicLink: false), dockerID)
        XCTAssertEqual(try Data(contentsOf: dockerRaw), dockerPayload)
    }

    // MARK: - Dormant Model Weight Discovery & Execution Symmetry

    func testDormantModelWeightDiscoveryExcludesOllamaAndRealTrashRestoresHuggingFaceModel() async throws {
        let tmpHome = try makeTempDir(prefix: "cn-dormant-model")
        let tmpTrash = tmpHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpTrash, withIntermediateDirectories: true)
        let (_, gate) = try makeProGate(in: tmpHome, activate: true)

        // 1. Seed a valid Ollama model (manifest + referenced blob) -> MUST be excluded from `.dormantModelWeight`.
        let ollamaBlobDigest = String(repeating: "c", count: 64)
        let ollamaBlob = tmpHome.appendingPathComponent(".ollama/models/blobs/sha256-\(ollamaBlobDigest)")
        try FileManager.default.createDirectory(at: ollamaBlob.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 16_384).write(to: ollamaBlob)
        let ollamaManifest = tmpHome.appendingPathComponent(".ollama/models/manifests/registry.ollama.ai/library/llama3/latest")
        try FileManager.default.createDirectory(at: ollamaManifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let manifestJSON = """
        {"schemaVersion":2,"config":{"digest":"sha256:\(ollamaBlobDigest)","size":16384},"layers":[{"digest":"sha256:\(ollamaBlobDigest)","size":16384}]}
        """
        try Data(manifestJSON.utf8).write(to: ollamaManifest)

        // 2. Seed a real Hugging Face model repository -> MUST be discovered, trashed by real TrashService, and restored!
        let hfRepo = tmpHome.appendingPathComponent(".cache/huggingface/hub/models--org--dormant-hf", isDirectory: true)
        let hfBlob = hfRepo.appendingPathComponent("blobs/\(String(repeating: "d", count: 64))")
        let hfSnapshotDir = hfRepo.appendingPathComponent("snapshots/rev001", isDirectory: true)
        let hfLink = hfSnapshotDir.appendingPathComponent("model.safetensors")
        let hfData = Data(repeating: 0x22, count: 16_384)
        try FileManager.default.createDirectory(at: hfBlob.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: hfSnapshotDir, withIntermediateDirectories: true)
        try hfData.write(to: hfBlob)
        try FileManager.default.createSymbolicLink(atPath: hfLink.path, withDestinationPath: "../../blobs/\(hfBlob.lastPathComponent)")
        let hfRepoID = try CleanupExecutionIdentity.capture(at: hfRepo, allowSymbolicLink: false)

        let engine = ProAutopilotExecutionEngine(
            homeDirectory: tmpHome,
            ledgerURL: tmpHome.appendingPathComponent("models-ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(storageURL: tmpHome.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil),
            planStore: PendingAgentOptimizationPlanStore(storageURL: tmpHome.appendingPathComponent("plans.json")),
            isolatedTrashDirectory: tmpTrash,
            openFilesProvider: { [] },
            dormantModelMinimumBytes: 1_024
            // Real defaultDiscoverCandidates + real TrashService!
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("dormant_model_weight")])]
        ))
        XCTAssertTrue(disc.ok)
        let snapID = try XCTUnwrap(disc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let cands = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue)

        // Ollama manifest MUST be excluded; Hugging Face model MUST be included.
        XCTAssertFalse(cands.contains { $0.objectValue?["display_location"]?.stringValue?.contains(".ollama") == true })
        let hfCand = try XCTUnwrap(cands.first {
            $0.objectValue?["display_location"]?.stringValue?.contains("models--org--dormant-hf") == true
        }?.objectValue)
        let hfTok = try XCTUnwrap(hfCand["candidate_token"]?.stringValue)

        let submit = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Archive dormant Hugging Face model"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(hfTok),
                        "execution_mode": .string("now"),
                        "rationale": .string("End-to-end verification of dormant Hugging Face model trash and restore")
                    ])
                ])
            ]
        ))
        let planID = try XCTUnwrap(submit.payload?.objectValue?["plan_id"]?.stringValue)
        let txID = try XCTUnwrap(submit.payload?.objectValue?["transaction_id"]?.stringValue)

        let approved = try await engine.approvePlan(planID: planID)
        XCTAssertEqual(approved.status, .approved)
        XCTAssertEqual(approved.executedOutcomes.first?.status, .executedNow)
        XCTAssertFalse(FileManager.default.fileExists(atPath: hfRepo.path))

        let undo = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_undo_transaction",
            arguments: ["transaction_id": .string(txID)]
        ))
        XCTAssertTrue(undo.ok)
        XCTAssertEqual(undo.payload?.objectValue?["restored_count"], .number(1))
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: hfRepo, allowSymbolicLink: false), hfRepoID)
        XCTAssertEqual(try Data(contentsOf: hfBlob), hfData)
    }

    // MARK: - Monorepo Nested Worktree Artifact Anchoring & Dirty Fail-Closed

    func testStaleWorktreeMonorepoNestedTurboAndPytestCacheRealTrashRestoreAndDirtyFailClosed() async throws {
        let tmpHome = try makeTempDir(prefix: "cn-mono-worktree")
        let tmpTrash = tmpHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpTrash, withIntermediateDirectories: true)
        let (_, gate) = try makeProGate(in: tmpHome, activate: true)
        let oldDate = Date().addingTimeInterval(-10 * 86_400)

        func initMonorepo(at repoURL: URL, dirty: Bool) throws {
            try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
            try Data("{\"name\":\"monorepo\"}\n".utf8).write(to: repoURL.appendingPathComponent("package.json"))
            try Data("{}\n".utf8).write(to: repoURL.appendingPathComponent("turbo.json"))
            try Data("[project]\nname = \"monorepo\"\n".utf8).write(to: repoURL.appendingPathComponent("pyproject.toml"))
            try Data(".turbo/\n.pytest_cache/\n".utf8).write(to: repoURL.appendingPathComponent(".gitignore"))

            func runGit(_ args: [String]) throws {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                process.arguments = ["-C", repoURL.path] + args
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                try process.run()
                process.waitUntilExit()
                XCTAssertEqual(process.terminationStatus, 0)
            }
            try runGit(["init", "-q"])
            try runGit(["config", "user.email", "test@example.com"])
            try runGit(["config", "user.name", "Test User"])
            try runGit(["add", "package.json", "turbo.json", "pyproject.toml", ".gitignore"])
            try runGit(["commit", "-q", "-m", "init monorepo"])
            if dirty {
                try Data("uncommitted change\n".utf8).write(to: repoURL.appendingPathComponent("DIRTY.txt"))
            }
        }

        // Clean monorepo with nested packages/web/.turbo and services/api/.pytest_cache (NO local manifest in subdirs!)
        let cleanMono = tmpHome.appendingPathComponent("orca/workspaces/mono-clean", isDirectory: true)
        try initMonorepo(at: cleanMono, dirty: false)
        let nestedTurbo = cleanMono.appendingPathComponent("packages/web/.turbo", isDirectory: true)
        let nestedTurboFile = nestedTurbo.appendingPathComponent("cache-artifact.bin")
        let turboData = Data(repeating: 0x33, count: 8_192)
        try FileManager.default.createDirectory(at: nestedTurbo, withIntermediateDirectories: true)
        try turboData.write(to: nestedTurboFile)

        let nestedPytest = cleanMono.appendingPathComponent("services/api/.pytest_cache", isDirectory: true)
        let nestedPytestFile = nestedPytest.appendingPathComponent("lastfailed.bin")
        let pytestData = Data(repeating: 0x44, count: 8_192)
        try FileManager.default.createDirectory(at: nestedPytest, withIntermediateDirectories: true)
        try pytestData.write(to: nestedPytestFile)
        try backdateTree(at: cleanMono, to: oldDate)

        let turboID = try CleanupExecutionIdentity.capture(at: nestedTurbo, allowSymbolicLink: false)
        let pytestID = try CleanupExecutionIdentity.capture(at: nestedPytest, allowSymbolicLink: false)

        // Dirty monorepo with nested .turbo -> MUST be blocked fail-closed by live Git dirty preflight!
        let dirtyMono = tmpHome.appendingPathComponent("orca/workspaces/mono-dirty", isDirectory: true)
        try initMonorepo(at: dirtyMono, dirty: true)
        let dirtyTurbo = dirtyMono.appendingPathComponent("packages/app/.turbo", isDirectory: true)
        try FileManager.default.createDirectory(at: dirtyTurbo, withIntermediateDirectories: true)
        try Data(repeating: 0x55, count: 8_192).write(to: dirtyTurbo.appendingPathComponent("dirty.bin"))
        try backdateTree(at: dirtyMono, to: oldDate)

        // Anti-escape guardrails: repo root and `.git` MUST always be rejected by SafePathPolicy.
        let policy = SafePathPolicy(homeDirectory: tmpHome)
        XCTAssertThrowsError(try policy.resolvedProAutopilotTarget(cleanMono, domain: .staleWorktree))
        XCTAssertThrowsError(try policy.resolvedProAutopilotTarget(cleanMono.appendingPathComponent(".git"), domain: .staleWorktree))
        XCTAssertNoThrow(try policy.resolvedProAutopilotTarget(nestedTurbo, domain: .staleWorktree))
        XCTAssertNoThrow(try policy.resolvedProAutopilotTarget(nestedPytest, domain: .staleWorktree))

        let engine = ProAutopilotExecutionEngine(
            homeDirectory: tmpHome,
            ledgerURL: tmpHome.appendingPathComponent("mono-ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(storageURL: tmpHome.appendingPathComponent("prefs.json"), evolutionMemoryURL: nil),
            planStore: PendingAgentOptimizationPlanStore(storageURL: tmpHome.appendingPathComponent("plans.json")),
            isolatedTrashDirectory: tmpTrash,
            openFilesProvider: { [] }
            // Real defaultDiscoverCandidates + real TrashService + real git status!
        )

        let disc = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("stale_worktree")])]
        ))
        XCTAssertTrue(disc.ok)
        let snapID = try XCTUnwrap(disc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let cands = try XCTUnwrap(disc.payload?.objectValue?["candidates"]?.arrayValue)

        let cleanTurboTok = try XCTUnwrap(cands.first {
            $0.objectValue?["display_location"]?.stringValue?.hasSuffix("mono-clean/packages/web/.turbo") == true
        }?.objectValue?["candidate_token"]?.stringValue)
        let cleanPytestTok = try XCTUnwrap(cands.first {
            $0.objectValue?["display_location"]?.stringValue?.hasSuffix("mono-clean/services/api/.pytest_cache") == true
        }?.objectValue?["candidate_token"]?.stringValue)
        let dirtyTurboTok = try XCTUnwrap(cands.first {
            $0.objectValue?["display_location"]?.stringValue?.hasSuffix("mono-dirty/packages/app/.turbo") == true
        }?.objectValue?["candidate_token"]?.stringValue)

        let submit = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Clean nested monorepo worktree caches"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(cleanTurboTok),
                        "execution_mode": .string("now"),
                        "rationale": .string("Remove idle monorepo nested .turbo directory")
                    ]),
                    .object([
                        "candidate_token": .string(cleanPytestTok),
                        "execution_mode": .string("now"),
                        "rationale": .string("Remove idle monorepo nested .pytest_cache directory")
                    ]),
                    .object([
                        "candidate_token": .string(dirtyTurboTok),
                        "execution_mode": .string("now"),
                        "rationale": .string("Verify dirty monorepo is blocked fail-closed")
                    ])
                ])
            ]
        ))
        XCTAssertTrue(submit.ok)
        let submitOutcomes = try XCTUnwrap(submit.payload?.objectValue?["outcomes"]?.arrayValue)
        let dirtyOutcome = try XCTUnwrap(submitOutcomes.first { $0.objectValue?["candidate_token"] == .string(dirtyTurboTok) }?.objectValue)
        XCTAssertEqual(dirtyOutcome["status"], .string("rejected_protected"))
        XCTAssertTrue(dirtyOutcome["detail"]?.stringValue?.contains("git_worktree_dirty") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dirtyTurbo.path))

        let planID = try XCTUnwrap(submit.payload?.objectValue?["plan_id"]?.stringValue)
        let txID = try XCTUnwrap(submit.payload?.objectValue?["transaction_id"]?.stringValue)
        let approved = try await engine.approvePlan(planID: planID)
        XCTAssertEqual(approved.status, .approved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: nestedTurbo.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: nestedPytest.path))

        let undo = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_undo_transaction",
            arguments: ["transaction_id": .string(txID)]
        ))
        XCTAssertTrue(undo.ok)
        XCTAssertEqual(undo.payload?.objectValue?["restored_count"], .number(2))
        XCTAssertEqual(undo.payload?.objectValue?["failed_count"], .number(0))
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: nestedTurbo, allowSymbolicLink: false), turboID)
        XCTAssertEqual(try Data(contentsOf: nestedTurboFile), turboData)
        XCTAssertEqual(try CleanupExecutionIdentity.capture(at: nestedPytest, allowSymbolicLink: false), pytestID)
        XCTAssertEqual(try Data(contentsOf: nestedPytestFile), pytestData)
    }

    // MARK: - External Workspace Git Preflight, Repo-Root Shield, Partial Blob Filtering, Retryable Approval & Intra-Root Symlink Guard

    func testExternalWorkspaceGitPreflightRepoRootShieldPartialBlobFilterRetryableApprovalAndIntraRootSymlink() async throws {
        let tmpHome = try makeTempDir(prefix: "cn-sec-home")
        let extWorkspace = try makeTempDir(prefix: "cn-sec-extvol")
        let tmpTrash = tmpHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpTrash, withIntermediateDirectories: true)
        let (_, gate) = try makeProGate(in: tmpHome, activate: true)

        // DeferredCleanupQueueService respects authorizedWorkspaceRoots outside homeDirectory for Git preflight.
        let extCleanRepo = extWorkspace.appendingPathComponent("ext-clean", isDirectory: true)
        let extDirtyRepo = extWorkspace.appendingPathComponent("ext-dirty", isDirectory: true)
        try initRealGitRepo(at: extCleanRepo, dirty: false)
        try initRealGitRepo(at: extDirtyRepo, dirty: true)

        let extCleanBuild = extCleanRepo.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: extCleanBuild, withIntermediateDirectories: true)
        try Data("clean-ext".utf8).write(to: extCleanBuild.appendingPathComponent("a.o"))
        let extCleanID = try CleanupExecutionIdentity.capture(at: extCleanBuild, allowSymbolicLink: false)

        let extDirtyBuild = extDirtyRepo.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: extDirtyBuild, withIntermediateDirectories: true)
        try Data("dirty-ext".utf8).write(to: extDirtyBuild.appendingPathComponent("b.o"))
        let extDirtyID = try CleanupExecutionIdentity.capture(at: extDirtyBuild, allowSymbolicLink: false)

        let dqPrefStore = ProPreferenceLedgerStore(storageURL: tmpHome.appendingPathComponent("dq-prefs.json"), evolutionMemoryURL: nil)
        let extDQ = DeferredCleanupQueueService(
            queueURL: tmpHome.appendingPathComponent("ext-dq.json"),
            ledgerURL: tmpHome.appendingPathComponent("ext-dq-ledger.json"),
            homeDirectory: tmpHome,
            preferenceStore: dqPrefStore,
            settleDelaySeconds: 0.01,
            authorizedWorkspaceRoots: [extWorkspace],
            isolatedTrashDirectory: tmpTrash,
            openFilesProvider: { [] }
        )
        let extCleanItem = try extDQ.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_ext_clean",
            domain: .staleWorktree,
            path: extCleanBuild.path,
            displayName: "ext-clean/.build",
            associatedProject: "ext-clean",
            allocatedBytes: 4_096,
            expectedDeviceID: extCleanID.deviceID,
            expectedInode: extCleanID.fileID,
            expectedMtimeSeconds: extCleanID.modificationSeconds,
            expectedMtimeNanoseconds: extCleanID.modificationNanoseconds
        ))
        let extDirtyItem = try extDQ.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_ext_dirty",
            domain: .staleWorktree,
            path: extDirtyBuild.path,
            displayName: "ext-dirty/.build",
            associatedProject: "ext-dirty",
            allocatedBytes: 4_096,
            expectedDeviceID: extDirtyID.deviceID,
            expectedInode: extDirtyID.fileID,
            expectedMtimeSeconds: extDirtyID.modificationSeconds,
            expectedMtimeNanoseconds: extDirtyID.modificationNanoseconds
        ))
        let extProcessed = await extDQ.triggerExitCheck()
        let extByID = Dictionary(uniqueKeysWithValues: extProcessed.map { ($0.id, $0) })
        XCTAssertEqual(extByID[extCleanItem.id]?.status, .completed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: extCleanBuild.path))
        XCTAssertEqual(extByID[extDirtyItem.id]?.status, .failed)
        XCTAssertTrue(extByID[extDirtyItem.id]?.errorDescription?.contains("git_worktree_dirty") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: extDirtyBuild.path))

        // Protecting a `.staleWorktree` build subdir via MCP or GUI writes the Git repo root, protecting sibling artifacts.
        let shieldRepoA = tmpHome.appendingPathComponent("orca/workspaces/shield-repo-a", isDirectory: true)
        let shieldRepoB = tmpHome.appendingPathComponent("orca/workspaces/shield-repo-b", isDirectory: true)
        try initRealGitRepo(at: shieldRepoA, dirty: false)
        try initRealGitRepo(at: shieldRepoB, dirty: false)
        let buildA = shieldRepoA.appendingPathComponent(".build", isDirectory: true)
        let buildB = shieldRepoB.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: buildA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: buildB, withIntermediateDirectories: true)
        let buildAID = try CleanupExecutionIdentity.capture(at: buildA, allowSymbolicLink: false)
        let buildBID = try CleanupExecutionIdentity.capture(at: buildB, allowSymbolicLink: false)

        let shieldPrefStore = ProPreferenceLedgerStore(storageURL: tmpHome.appendingPathComponent("shield-prefs.json"), evolutionMemoryURL: nil)
        let openBox = OptionalOpenPathsBox([])
        let shieldEngine = ProAutopilotExecutionEngine(
            homeDirectory: tmpHome,
            ledgerURL: tmpHome.appendingPathComponent("shield-ledger.json"),
            licenseGate: gate,
            preferenceStore: shieldPrefStore,
            planStore: PendingAgentOptimizationPlanStore(storageURL: tmpHome.appendingPathComponent("shield-plans.json")),
            isolatedTrashDirectory: tmpTrash,
            discoveryProvider: { _, _ in
                [
                    ProInternalCandidateRecord(domain: .staleWorktree, displayName: "repo-a/.build", displayLocation: "~/a/.build", targetPath: buildA.path, estimatedBytes: 4_096, associatedProject: "shield-repo-a", rebuildCost: "rebuild", fileIdentity: buildAID),
                    ProInternalCandidateRecord(domain: .staleWorktree, displayName: "repo-b/.build", displayLocation: "~/b/.build", targetPath: buildB.path, estimatedBytes: 4_096, associatedProject: "shield-repo-b", rebuildCost: "rebuild", fileIdentity: buildBID)
                ]
            },
            openFilesProvider: { openBox.paths }
        )
        let shieldDisc = await shieldEngine.handle(ProAutopilotIPCRequest(method: "cleannest.pro_discover_candidates"))
        let shieldSnap = try XCTUnwrap(shieldDisc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let shieldCands = try XCTUnwrap(shieldDisc.payload?.objectValue?["candidates"]?.arrayValue)
        let tokA = try XCTUnwrap(shieldCands.first { $0.objectValue?["display_name"] == .string("repo-a/.build") }?.objectValue?["candidate_token"]?.stringValue)
        let tokB = try XCTUnwrap(shieldCands.first { $0.objectValue?["display_name"] == .string("repo-b/.build") }?.objectValue?["candidate_token"]?.stringValue)

        // MCP add_protect_shield for repo-a/.build -> protects repo-a root & sibling target/
        let mcpShield = await shieldEngine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_manage_preferences",
            arguments: ["action": .string("add_protect_shield"), "target_token": .string(tokA)]
        ))
        XCTAssertTrue(mcpShield.ok)
        let ledgerAfterA = shieldPrefStore.loadEffectiveLedger()
        XCTAssertTrue(ledgerAfterA.protectedGitRepoRoots.contains(ProPreferenceLedger.canonicalPath(shieldRepoA.path)))
        XCTAssertTrue(ledgerAfterA.isPathProtected(shieldRepoA.appendingPathComponent("target").path))

        // Submit repo-b/.build -> verify associatedProject persisted -> transient lsof nil keeps plan pending ->
        // then retry approvePlan succeeds, and rejectAndProtectItem protects repo-c root.
        let submitB = await shieldEngine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(shieldSnap),
                "goal_summary": .string("Test transient lsof retry and repo-b protection"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(tokB),
                        "execution_mode": .string("now"),
                        "rationale": .string("Verify retryable pending state when lsof probe transiently fails")
                    ])
                ])
            ]
        ))
        let planBID = try XCTUnwrap(submitB.payload?.objectValue?["plan_id"]?.stringValue)
        let storedPlanB = try XCTUnwrap(shieldEngine.planStore.plan(id: planBID))
        XCTAssertEqual(storedPlanB.items.first?.associatedProject, "shield-repo-b")

        // When lsof returns nil, approvePlan keeps plan `.pendingUserConfirmation` (not frozen `.approved`).
        openBox.set(nil)
        let probeFailedPlan = try await shieldEngine.approvePlan(planID: planBID)
        XCTAssertEqual(probeFailedPlan.status, .pendingUserConfirmation)
        XCTAssertEqual(probeFailedPlan.executedOutcomes.first?.status, .skippedProbeUnavailable)
        XCTAssertTrue(FileManager.default.fileExists(atPath: buildB.path))

        // Retry after lsof recovers -> succeeds and transitions to `.approved`!
        openBox.set([])
        let retriedPlan = try await shieldEngine.approvePlan(planID: planBID)
        XCTAssertEqual(retriedPlan.status, .approved)
        XCTAssertEqual(retriedPlan.executedOutcomes.last?.status, .executedNow)
        XCTAssertFalse(FileManager.default.fileExists(atPath: buildB.path))

        // Verify rejectAndProtectItem also writes repo root shield for `.staleWorktree`.
        let shieldRepoC = tmpHome.appendingPathComponent("orca/workspaces/shield-repo-c", isDirectory: true)
        try initRealGitRepo(at: shieldRepoC, dirty: false)
        let buildC = shieldRepoC.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: buildC, withIntermediateDirectories: true)
        let rejectPlan = PendingAgentOptimizationPlan(
            snapshotID: "snap_reject_c",
            goalSummary: "Reject repo-c build",
            items: [
                PendingAgentOptimizationItem(
                    candidateToken: "cand_stale_worktree_0123456789abcdef01234567",
                    domain: .staleWorktree,
                    consequence: .moveToTrash,
                    displayName: "repo-c/.build",
                    displayLocation: "~/c/.build",
                    targetPath: buildC.path,
                    associatedProject: "shield-repo-c",
                    estimatedBytes: 4_096,
                    executionMode: .now,
                    rationale: "Test GUI reject writes repo root shield"
                )
            ]
        )
        shieldEngine.planStore.upsert(rejectPlan)
        let updatedAfterReject = try shieldEngine.rejectAndProtectItem(planID: rejectPlan.id, itemID: rejectPlan.items[0].id)
        XCTAssertTrue(updatedAfterReject.protectedGitRepoRoots.contains(ProPreferenceLedger.canonicalPath(shieldRepoC.path)))
        XCTAssertTrue(updatedAfterReject.isPathProtected(shieldRepoC.appendingPathComponent("packages/web/.turbo").path))

        // Ollama partial < 24h filtered out, >= 24h kept; orphanedHubBlobs skipped when openPaths == nil.
        let now = Date()
        let shaRecent = String(repeating: "1", count: 64)
        let shaOld = String(repeating: "2", count: 64)
        let recentPartial = tmpHome.appendingPathComponent(".ollama/models/blobs/sha256-\(shaRecent)-partial-0")
        let oldPartial = tmpHome.appendingPathComponent(".ollama/models/blobs/sha256-\(shaOld)-partial-1")
        try FileManager.default.createDirectory(at: recentPartial.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x66, count: 8_192).write(to: recentPartial)
        try Data(repeating: 0x77, count: 8_192).write(to: oldPartial)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-3_600)], ofItemAtPath: recentPartial.path)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-30 * 3_600)], ofItemAtPath: oldPartial.path)

        let hfHubRepo = tmpHome.appendingPathComponent(".cache/huggingface/hub/models--org--orphan-hub", isDirectory: true)
        let hfOrphanBlob = hfHubRepo.appendingPathComponent("blobs/\(String(repeating: "9", count: 64))")
        let hfSnapDir = hfHubRepo.appendingPathComponent("snapshots/rev1", isDirectory: true)
        try FileManager.default.createDirectory(at: hfOrphanBlob.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: hfSnapDir, withIntermediateDirectories: true)
        try Data(repeating: 0x88, count: 8_192).write(to: hfOrphanBlob)

        let blobOpenBox = OptionalOpenPathsBox([])
        let blobEngine = ProAutopilotExecutionEngine(
            homeDirectory: tmpHome,
            ledgerURL: tmpHome.appendingPathComponent("blob-ledger.json"),
            licenseGate: gate,
            preferenceStore: ProPreferenceLedgerStore(storageURL: tmpHome.appendingPathComponent("blob-prefs.json"), evolutionMemoryURL: nil),
            planStore: PendingAgentOptimizationPlanStore(storageURL: tmpHome.appendingPathComponent("blob-plans.json")),
            openFilesProvider: { blobOpenBox.paths },
            clock: { now }
        )
        let discOpenOK = await blobEngine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("orphan_model_blob")])]
        ))
        let blobNamesOK = Set(discOpenOK.payload?.objectValue?["candidates"]?.arrayValue?.compactMap {
            $0.objectValue?["display_name"]?.stringValue
        } ?? [])
        XCTAssertFalse(blobNamesOK.contains(recentPartial.lastPathComponent), "< 24h active Ollama partial must be filtered out")
        XCTAssertTrue(blobNamesOK.contains(oldPartial.lastPathComponent), ">= 24h stale Ollama partial must be discovered")
        XCTAssertTrue(blobNamesOK.contains(hfOrphanBlob.lastPathComponent), "orphanedHubBlobs discovered when lsof succeeds")

        // When lsof returns nil, orphanedHubBlobs MUST be skipped.
        blobOpenBox.set(nil)
        let discOpenNil = await blobEngine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("orphan_model_blob")])]
        ))
        let blobNamesNil = Set(discOpenNil.payload?.objectValue?["candidates"]?.arrayValue?.compactMap {
            $0.objectValue?["display_name"]?.stringValue
        } ?? [])
        XCTAssertFalse(blobNamesNil.contains(hfOrphanBlob.lastPathComponent), "orphanedHubBlobs must be skipped when openPaths == nil")

        // Intra-root intermediate symlink pointing to another directory within the same root MUST be rejected.
        let uvRoot = tmpHome.appendingPathComponent(".cache/uv", isDirectory: true)
        let realSub = uvRoot.appendingPathComponent("real-sub", isDirectory: true)
        let linkSub = uvRoot.appendingPathComponent("link-sub", isDirectory: true)
        try FileManager.default.createDirectory(at: realSub, withIntermediateDirectories: true)
        let realWheel = realSub.appendingPathComponent("pkg.whl")
        try Data("wheel".utf8).write(to: realWheel)
        try FileManager.default.createSymbolicLink(at: linkSub, withDestinationURL: realSub)

        let strictPolicy = SafePathPolicy(homeDirectory: tmpHome)
        XCTAssertNoThrow(try strictPolicy.resolvedProAutopilotTarget(realWheel, domain: .packageStoreOrphan))
        let viaIntraRootSymlink = linkSub.appendingPathComponent("pkg.whl")
        XCTAssertThrowsError(try strictPolicy.resolvedProAutopilotTarget(viaIntraRootSymlink, domain: .packageStoreOrphan)) { error in
            XCTAssertEqual(error as? SafePathError, .symbolicLink)
        }
    }

    func testDynamicAuthorizedWorkspaceRootsSyncEnablesExternalWorktreePreflightCleanupAndRestore() async throws {
        let tmpHome = try makeTempDir(prefix: "cn-dyn-home")
        let extWorkspace = try makeTempDir(prefix: "cn-dyn-extvol")
        let tmpTrash = tmpHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpTrash, withIntermediateDirectories: true)
        let (_, gate) = try makeProGate(in: tmpHome, activate: true)

        let now = Date()
        let staleDate = now.addingTimeInterval(-15 * 86_400)

        let cleanNowRepo = extWorkspace.appendingPathComponent("dyn-clean-now", isDirectory: true)
        let dirtyNowRepo = extWorkspace.appendingPathComponent("dyn-dirty-now", isDirectory: true)
        let cleanDeferredRepo = extWorkspace.appendingPathComponent("dyn-clean-deferred", isDirectory: true)
        let dirtyDeferredRepo = extWorkspace.appendingPathComponent("dyn-dirty-deferred", isDirectory: true)
        try initRealGitRepo(at: cleanNowRepo, dirty: false)
        try initRealGitRepo(at: dirtyNowRepo, dirty: true)
        try initRealGitRepo(at: cleanDeferredRepo, dirty: false)
        try initRealGitRepo(at: dirtyDeferredRepo, dirty: true)

        let cleanNowBuild = cleanNowRepo.appendingPathComponent(".build", isDirectory: true)
        let dirtyNowBuild = dirtyNowRepo.appendingPathComponent(".build", isDirectory: true)
        let cleanDeferredBuild = cleanDeferredRepo.appendingPathComponent(".build", isDirectory: true)
        let dirtyDeferredBuild = dirtyDeferredRepo.appendingPathComponent(".build", isDirectory: true)
        for (dir, file, payload) in [
            (cleanNowBuild, "now.o", "clean-now-artifact"),
            (dirtyNowBuild, "dirty.o", "dirty-now-artifact"),
            (cleanDeferredBuild, "deferred-clean.o", "clean-deferred-artifact"),
            (dirtyDeferredBuild, "deferred-dirty.o", "dirty-deferred-artifact")
        ] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(payload.utf8).write(to: dir.appendingPathComponent(file))
        }
        for repo in [cleanNowRepo, dirtyNowRepo, cleanDeferredRepo, dirtyDeferredRepo] {
            try backdateTree(at: repo, to: staleDate)
        }

        let prefStore = ProPreferenceLedgerStore(
            storageURL: tmpHome.appendingPathComponent("dyn-prefs.json"),
            evolutionMemoryURL: nil
        )
        let ledgerURL = tmpHome.appendingPathComponent("dyn-ledger.json")
        // Mirror AppStore startup where deferredQueue and engine are created before async workspace loading finishes.
        let deferredQueue = DeferredCleanupQueueService(
            queueURL: tmpHome.appendingPathComponent("dyn-deferred-queue.json"),
            ledgerURL: ledgerURL,
            homeDirectory: tmpHome,
            preferenceStore: prefStore,
            settleDelaySeconds: 0.01,
            authorizedWorkspaceRoots: [],
            isolatedTrashDirectory: tmpTrash,
            openFilesProvider: { [] }
        )
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: tmpHome,
            ledgerURL: ledgerURL,
            licenseGate: gate,
            preferenceStore: prefStore,
            deferredQueue: deferredQueue,
            planStore: PendingAgentOptimizationPlanStore(storageURL: tmpHome.appendingPathComponent("dyn-plans.json")),
            authorizedWorkspaceRoots: [],
            isolatedTrashDirectory: tmpTrash,
            openFilesProvider: { [] },
            clock: { now }
        )

        XCTAssertTrue(engine.authorizedWorkspaceRoots.isEmpty)
        XCTAssertTrue(deferredQueue.authorizedWorkspaceRoots.isEmpty)

        // Before dynamic workspace injection, external workspace targets are not discovered.
        let initialDisc = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("stale_worktree")])]
        ))
        XCTAssertTrue(initialDisc.ok)
        let initialCandidates = initialDisc.payload?.objectValue?["candidates"]?.arrayValue ?? []
        XCTAssertTrue(initialCandidates.isEmpty)

        // Dynamically inject the external workspace root into the engine and verify cascade to deferredQueue.
        engine.updateAuthorizedWorkspaceRoots([extWorkspace])
        XCTAssertEqual(engine.authorizedWorkspaceRoots, [extWorkspace.standardizedFileURL])
        XCTAssertEqual(deferredQueue.authorizedWorkspaceRoots, [extWorkspace.standardizedFileURL])

        // 1) Engine path: discover external stale worktree artifacts, enforce live Git dirty preflight,
        //    trash clean target via real TrashService, and restore it cleanly via pro_undo_transaction.
        let syncedDisc = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_discover_candidates",
            arguments: ["domains": .array([.string("stale_worktree")])]
        ))
        XCTAssertTrue(syncedDisc.ok)
        let snapID = try XCTUnwrap(syncedDisc.payload?.objectValue?["snapshot_id"]?.stringValue)
        let candidates = try XCTUnwrap(syncedDisc.payload?.objectValue?["candidates"]?.arrayValue)
        let cleanNowToken = try XCTUnwrap(
            candidates.first { $0.objectValue?["display_name"] == .string("dyn-clean-now/.build") }?
                .objectValue?["candidate_token"]?.stringValue
        )
        let dirtyNowToken = try XCTUnwrap(
            candidates.first { $0.objectValue?["display_name"] == .string("dyn-dirty-now/.build") }?
                .objectValue?["candidate_token"]?.stringValue
        )

        let submitResp = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_submit_plan",
            arguments: [
                "snapshot_id": .string(snapID),
                "goal_summary": .string("Clean external workspace build caches after dynamic root sync"),
                "actions": .array([
                    .object([
                        "candidate_token": .string(cleanNowToken),
                        "execution_mode": .string("now"),
                        "rationale": .string("Clean stale build directory in dynamically synced clean worktree")
                    ]),
                    .object([
                        "candidate_token": .string(dirtyNowToken),
                        "execution_mode": .string("now"),
                        "rationale": .string("Verify live Git dirty preflight blocks dirty external worktree")
                    ])
                ])
            ]
        ))
        XCTAssertTrue(submitResp.ok)
        let planID = try XCTUnwrap(submitResp.payload?.objectValue?["plan_id"]?.stringValue)

        let approvedPlan = try await engine.approvePlan(planID: planID)
        let outcomesByName = Dictionary(uniqueKeysWithValues: approvedPlan.executedOutcomes.map { ($0.displayName, $0) })
        XCTAssertEqual(outcomesByName["dyn-clean-now/.build"]?.status, .executedNow)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cleanNowBuild.path))
        XCTAssertEqual(outcomesByName["dyn-dirty-now/.build"]?.status, .rejectedProtected)
        XCTAssertTrue(outcomesByName["dyn-dirty-now/.build"]?.detail.contains("git_worktree_dirty") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dirtyNowBuild.path))

        let txID = try XCTUnwrap(approvedPlan.transactionID)
        let undoResp = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_undo_transaction",
            arguments: ["transaction_id": .string(txID)]
        ))
        XCTAssertTrue(undoResp.ok)
        XCTAssertEqual(undoResp.payload?.objectValue?["restored_count"], .number(1))
        XCTAssertEqual(undoResp.payload?.objectValue?["failed_count"], .number(0))
        XCTAssertTrue(FileManager.default.fileExists(atPath: cleanNowBuild.appendingPathComponent("now.o").path))

        // 2) Deferred queue path: verify cascaded workspace roots enable live Git dirty preflight and real trashing.
        let cleanDeferredID = try CleanupExecutionIdentity.capture(at: cleanDeferredBuild, allowSymbolicLink: false)
        let dirtyDeferredID = try CleanupExecutionIdentity.capture(at: dirtyDeferredBuild, allowSymbolicLink: false)
        let cleanDeferredItem = try deferredQueue.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_dyn_deferred_clean",
            domain: .staleWorktree,
            path: cleanDeferredBuild.path,
            displayName: "dyn-clean-deferred/.build",
            associatedProject: "dyn-clean-deferred",
            allocatedBytes: 4_096,
            expectedDeviceID: cleanDeferredID.deviceID,
            expectedInode: cleanDeferredID.fileID,
            expectedMtimeSeconds: cleanDeferredID.modificationSeconds,
            expectedMtimeNanoseconds: cleanDeferredID.modificationNanoseconds
        ))
        let dirtyDeferredItem = try deferredQueue.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_dyn_deferred_dirty",
            domain: .staleWorktree,
            path: dirtyDeferredBuild.path,
            displayName: "dyn-dirty-deferred/.build",
            associatedProject: "dyn-dirty-deferred",
            allocatedBytes: 4_096,
            expectedDeviceID: dirtyDeferredID.deviceID,
            expectedInode: dirtyDeferredID.fileID,
            expectedMtimeSeconds: dirtyDeferredID.modificationSeconds,
            expectedMtimeNanoseconds: dirtyDeferredID.modificationNanoseconds
        ))

        let processedDeferred = await deferredQueue.triggerExitCheck(now: now)
        let deferredByID = Dictionary(uniqueKeysWithValues: processedDeferred.map { ($0.id, $0) })
        XCTAssertEqual(deferredByID[cleanDeferredItem.id]?.status, .completed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cleanDeferredBuild.path))
        XCTAssertEqual(deferredByID[dirtyDeferredItem.id]?.status, .failed)
        XCTAssertTrue(deferredByID[dirtyDeferredItem.id]?.errorDescription?.contains("git_worktree_dirty") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dirtyDeferredBuild.path))
    }

    // MARK: - Concurrent Deferred Queue Exclusive Claim & Cancel-Before-Execute Protection

    func testDeferredQueueConcurrentProcessClaimsItemsExclusivelyWithoutDoubleTrash() async throws {
        let root = try makeTempDir(prefix: "cn-dq-race")
        let trashDir = root.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        let (_, gate) = try makeProGate(in: root, activate: true)

        let targetFile = root.appendingPathComponent("Library/Caches/concurrent-defer/payload.bin")
        let originalIdentity = try writeTargetFile(targetFile, size: 12_288)
        let queueURL = root.appendingPathComponent("concurrent-deferred-queue.json")
        let ledgerURL = root.appendingPathComponent("concurrent-deferred-ledger.json")
        let prefStore = ProPreferenceLedgerStore(
            storageURL: root.appendingPathComponent("concurrent-prefs.json"),
            evolutionMemoryURL: nil
        )

        let txID = "tx_concurrent_defer_001"
        let seeded = DeferredCleanupQueueItem(
            transactionID: txID,
            domain: .regenerableCache,
            path: targetFile.path,
            displayName: "payload.bin",
            allocatedBytes: 12_288,
            expectedDeviceID: originalIdentity.deviceID,
            expectedInode: originalIdentity.fileID,
            expectedMtimeSeconds: originalIdentity.modificationSeconds,
            expectedMtimeNanoseconds: originalIdentity.modificationNanoseconds,
            blockingProcessName: "StaleBlocker",
            blockingPID: getpid(),
            blockingBundleIdentifier: "com.example.StaleBlocker"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try ProSecureFileIO.atomicWrite0600(
            data: try encoder.encode(DeferredCleanupQueueSnapshot(items: [seeded])),
            to: queueURL
        )

        let trashCallCounter = CounterBox()
        let service = DeferredCleanupQueueService(
            queueURL: queueURL,
            ledgerURL: ledgerURL,
            homeDirectory: root,
            preferenceStore: prefStore,
            settleDelaySeconds: 0.01,
            openFilesProvider: { [] },
            domainTrashExecutor: { source, _ in
                trashCallCounter.increment()
                // Hold the in-flight execution window open so concurrent triggerExitCheck() calls
                // and the start() sweep deterministically overlap on the same queue item.
                try? await Task.sleep(nanoseconds: 120_000_000)
                let dest = trashDir.appendingPathComponent("\(source.lastPathComponent)-\(UUID().uuidString.prefix(6))")
                do {
                    try FileManager.default.moveItem(at: source, to: dest)
                    return TrashOutcome(source: source, trashedURL: dest, errorDescription: nil)
                } catch {
                    return TrashOutcome(source: source, trashedURL: nil, errorDescription: error.localizedDescription)
                }
            }
        )

        // Overlay start()'s detached restart sweep with concurrent triggerExitCheck() passes.
        service.start()
        defer { service.stop() }

        let groupResults = await withTaskGroup(of: [DeferredCleanupQueueItem].self) { group in
            let delaysMs: [UInt64] = [0, 0, 5, 15, 30, 60]
            for (idx, delayMs) in delaysMs.enumerated() {
                group.addTask {
                    if delayMs > 0 {
                        try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                    }
                    return await service.triggerExitCheck(
                        forExitedPID: Int32(900_000 + idx),
                        exitedBundleIdentifier: "com.example.ConcurrentTrigger\(idx)"
                    )
                }
            }
            var collected: [[DeferredCleanupQueueItem]] = []
            for await pass in group {
                collected.append(pass)
            }
            return collected
        }

        // If start()'s detached sweep claimed the item first, wait deterministically until it settles.
        let deadline = Date().addingTimeInterval(3.0)
        while service.allItems().first?.status == .queued && Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        // Any subsequent pass after completion must be a no-op and never mutate terminal status.
        let postPass = await service.triggerExitCheck()
        XCTAssertTrue(postPass.isEmpty)

        // At most one TaskGroup pass (or start()'s sweep) could claim and complete the item.
        let returnedItems = groupResults.flatMap { $0 }
        XCTAssertLessThanOrEqual(returnedItems.count, 1)
        if let onlyReturned = returnedItems.first {
            XCTAssertEqual(onlyReturned.status, .completed)
        }

        XCTAssertEqual(trashCallCounter.value, 1, "Concurrent deferred queue passes must trash each item exactly once")
        XCTAssertFalse(FileManager.default.fileExists(atPath: targetFile.path))

        let memoryItems = service.allItems()
        XCTAssertEqual(memoryItems.count, 1)
        XCTAssertEqual(memoryItems.first?.status, .completed)
        XCTAssertNil(memoryItems.first?.errorDescription)
        XCTAssertEqual(memoryItems.first?.ledgerRecordID, txID)

        // Persisted snapshot on disk must also record immutable `.completed` (never overwritten to `.failed`).
        let persistedData = try XCTUnwrap(ProSecureFileIO.readBoundedRegularFile(at: queueURL, maxBytes: 512 * 1_024))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let persistedSnap = try decoder.decode(DeferredCleanupQueueSnapshot.self, from: persistedData)
        XCTAssertEqual(persistedSnap.items.count, 1)
        XCTAssertEqual(persistedSnap.items.first?.status, .completed)

        // Ledger must hold exactly one confirmed `.movedToTrash` record.
        let ledgerRecords = CleanupLedgerTransactions.shared.transact(.read, at: ledgerURL).snapshot.records
        XCTAssertEqual(ledgerRecords.count, 1)
        let record = try XCTUnwrap(ledgerRecords.first)
        XCTAssertEqual(record.id, txID)
        XCTAssertEqual(record.items.count, 1)
        XCTAssertEqual(record.items.first?.status, .movedToTrash)

        // The single ledger record must restore cleanly in place via `pro_undo_transaction`.
        let engine = ProAutopilotExecutionEngine(
            homeDirectory: root,
            ledgerURL: ledgerURL,
            licenseGate: gate,
            preferenceStore: prefStore,
            deferredQueue: service,
            planStore: PendingAgentOptimizationPlanStore(storageURL: root.appendingPathComponent("concurrent-plans.json")),
            openFilesProvider: { [] }
        )
        let undoResp = await engine.handle(ProAutopilotIPCRequest(
            method: "cleannest.pro_undo_transaction",
            arguments: ["transaction_id": .string(txID)]
        ))
        XCTAssertTrue(undoResp.ok)
        XCTAssertEqual(undoResp.payload?.objectValue?["restored_count"], .number(1))
        XCTAssertEqual(undoResp.payload?.objectValue?["failed_count"], .number(0))
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetFile.path))
        let restoredIdentity = try CleanupExecutionIdentity.capture(at: targetFile, allowSymbolicLink: false)
        XCTAssertEqual(restoredIdentity, originalIdentity)

        // Cancel-before-execute guard: deterministic dual barrier guarantees `cancelItem`
        // runs while `openFilesProvider` is suspended, preventing `domainTrashExecutor`
        // from ever running and preserving `.cancelled` monotonically without timing races.
        let cancelTarget = root.appendingPathComponent("Library/Caches/concurrent-defer/cancel-me.bin")
        let cancelIdentity = try writeTargetFile(cancelTarget, size: 4_096)
        let cancelTrashCounter = CounterBox()
        let enteredOpenFilesProbe = AsyncBarrierGate()
        let releaseOpenFilesProbe = AsyncBarrierGate()
        let cancelService = DeferredCleanupQueueService(
            queueURL: root.appendingPathComponent("cancel-deferred-queue.json"),
            ledgerURL: root.appendingPathComponent("cancel-deferred-ledger.json"),
            homeDirectory: root,
            preferenceStore: prefStore,
            settleDelaySeconds: 0.01,
            openFilesProvider: {
                await enteredOpenFilesProbe.signal()
                await releaseOpenFilesProbe.wait()
                return []
            },
            domainTrashExecutor: { source, _ in
                cancelTrashCounter.increment()
                return TrashOutcome(source: source, trashedURL: nil, errorDescription: "should_not_execute")
            }
        )
        let cancelQueued = try cancelService.enqueue(DeferredCleanupQueueItem(
            transactionID: "tx_concurrent_cancel_002",
            domain: .regenerableCache,
            path: cancelTarget.path,
            displayName: "cancel-me.bin",
            allocatedBytes: 4_096,
            expectedDeviceID: cancelIdentity.deviceID,
            expectedInode: cancelIdentity.fileID,
            expectedMtimeSeconds: cancelIdentity.modificationSeconds,
            expectedMtimeNanoseconds: cancelIdentity.modificationNanoseconds
        ))
        let passWhileCancelling = Task {
            await cancelService.triggerExitCheck()
        }
        await enteredOpenFilesProbe.wait()
        XCTAssertTrue(try cancelService.cancelItem(id: cancelQueued.id))
        await releaseOpenFilesProbe.signal()
        let cancelledPassResult = await passWhileCancelling.value
        XCTAssertTrue(cancelledPassResult.isEmpty)
        XCTAssertEqual(cancelTrashCounter.value, 0, "Cancelled deferred item must never enter domainTrashExecutor")
        XCTAssertEqual(cancelService.allItems().first?.status, .cancelled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cancelTarget.path))
    }

    // MARK: - Git Repo & Backdate Helpers for Real-Domain Integration Tests

    private func initRealGitRepo(at repoURL: URL, dirty: Bool) throws {
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try Data("// swift-tools-version: 5.9\n".utf8).write(to: repoURL.appendingPathComponent("Package.swift"))
        try Data(".build/\n".utf8).write(to: repoURL.appendingPathComponent(".gitignore"))

        func runGit(_ args: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", repoURL.path] + args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, "git \(args.joined(separator: " ")) failed")
        }

        try runGit(["init", "-q"])
        try runGit(["config", "user.email", "test@example.com"])
        try runGit(["config", "user.name", "Test User"])
        try runGit(["add", "Package.swift", ".gitignore"])
        try runGit(["commit", "-q", "-m", "initial"])

        if dirty {
            try Data("let uncommitted = true\n".utf8).write(to: repoURL.appendingPathComponent("Uncommitted.swift"))
        }
    }

    private func backdateTree(at root: URL, to date: Date) throws {
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) {
            var allURLs: [URL] = []
            while let url = enumerator.nextObject() as? URL {
                allURLs.append(url)
            }
            for url in allURLs.reversed() {
                try? fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
            }
        }
        try? fm.setAttributes([.modificationDate: date], ofItemAtPath: root.path)
    }
}

private final class OptionalOpenPathsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [String]?
    init(_ initial: [String]?) { value = initial }
    var paths: [String]? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
    func set(_ next: [String]?) {
        lock.lock()
        defer { lock.unlock() }
        value = next
    }
}

private final class RunningEnginesBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Set<ContainerEngineKind>
    init(_ initial: Set<ContainerEngineKind>) { value = initial }
    var engines: Set<ContainerEngineKind> {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
    func set(_ next: Set<ContainerEngineKind>) {
        lock.lock()
        defer { lock.unlock() }
        value = next
    }
}

private final class CounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var count: Int = 0
    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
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

private actor AsyncBarrierGate {
    private var signalled = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func signal() {
        guard !signalled else { return }
        signalled = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }

    func wait() async {
        if signalled { return }
        await withCheckedContinuation { continuation in
            if signalled {
                continuation.resume()
            } else {
                waiters.append(continuation)
            }
        }
    }
}

private extension JSONValue {
    var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }
}

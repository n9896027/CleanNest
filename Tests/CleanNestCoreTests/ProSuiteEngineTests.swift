import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNestMutation
@testable import CleanNestThermalContract

final class ProSuiteEngineTests: XCTestCase {
    private let testPrivateKey = Curve25519.Signing.PrivateKey()
    private var tempDirectories: [URL] = []

    override func tearDown() {
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
        super.tearDown()
    }

    // MARK: - Test Fixtures & Helpers

    private func makeTempDir(prefix: String = "cleannest-pro-test") throws -> URL {
        // Resolve symlinks (e.g. /var -> /private/var) so parent chains are real directories.
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
        let dir = base.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir
    }

    private func makeVerifier() -> CN1LicenseVerifier {
        try! CN1LicenseVerifier(publicKeyRawBytes: testPrivateKey.publicKey.rawRepresentation)
    }

    private func makeCN1(
        tier: String,
        seats: Int = 1,
        licenseID: String = "lic_pro_suite_9001"
    ) -> String {
        let payload = """
        {"v":1,"product":"cleannest","tier":"\(tier)","seats":\(seats),"lic_id":"\(licenseID)","issued_at":"2026-06-01T00:00:00Z"}
        """
        let segment = CN1LicenseVerifier.encodeBase64URL(Data(payload.utf8))
        let signature = try! testPrivateKey.signature(for: Data(segment.utf8))
        return "CN1.\(segment).\(CN1LicenseVerifier.encodeBase64URL(signature))"
    }

    private func makeGate(in directory: URL) -> (store: CN1LicenseStore, gate: ProLicenseGate) {
        let store = CN1LicenseStore(directory: directory, verifier: makeVerifier())
        return (store, ProLicenseGate(licenseStore: store))
    }

    private func writeDeterministicFile(
        at url: URL,
        sizeBytes: Int,
        seedByte: UInt8,
        backdateSeconds: TimeInterval = 300
    ) throws {
        var bytes = [UInt8](repeating: seedByte, count: sizeBytes)
        // Sprinkle deterministic pattern across head, middle, and tail.
        for offset in stride(from: 0, to: sizeBytes, by: 4096) {
            bytes[offset] = seedByte &+ UInt8((offset / 4096) % 251)
        }
        try Data(bytes).write(to: url, options: .atomic)
        let past = Date().addingTimeInterval(-backdateSeconds)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: url.path)
    }

    private func sha256Hex(of url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func posixPermissions(of url: URL) throws -> UInt16 {
        var st = stat()
        guard url.path.withCString({ Darwin.lstat($0, &st) }) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return st.st_mode & 0o777
    }

    private func makeOrphanNode(pid: Int32, footprintBytes: Int64, startSeconds: UInt64 = 1_700_000_000) -> AgentProcessNode {
        AgentProcessNode(
            pid: pid,
            parentPID: 1,
            ownerUserID: UInt32(getuid()),
            startSeconds: startSeconds,
            name: "mcp-orphan-worker",
            executablePath: "/usr/local/bin/node",
            role: .mcpServer,
            disposition: .orphanedCandidate,
            matchedSignature: "mcp-worker",
            redactedCommandSummary: "node mcp-worker.js",
            physicalFootprintBytes: footprintBytes,
            ageSeconds: 900,
            reason: "PPID=1 without controlling TTY",
            terminationImpact: "Safe to terminate idle orphan"
        )
    }

    // MARK: - 1. CN1 Three-State Gating Tests

    func testUnlicensedGateOverviewAndRejectsAllProMutations() async throws {
        let root = try makeTempDir()
        let (_, gate) = makeGate(in: root)
        let ledgerStore = ProValueLedgerStore(fileURL: root.appendingPathComponent("ledger.json"))

        let overview = gate.currentOverview()
        XCTAssertEqual(overview.tier, .unlicensed)
        XCTAssertFalse(overview.isProUnlocked)
        XCTAssertFalse(overview.isTeamPolicyApplyUnlocked)
        XCTAssertNil(overview.maskedLicenseID)

        // 1) Turbo rejected
        let turbo = LLMTurboCoordinator(
            licenseGate: gate,
            valueLedgerStore: ledgerStore,
            journalURL: root.appendingPathComponent("turbo.json"),
            terminationDriver: MockTerminationDriver(),
            launchDriver: MockLaunchDriver()
        )
        XCTAssertThrowsError(try turbo.activateTurbo()) { error in
            XCTAssertEqual(error as? ProLicenseGateError, .proLicenseRequired)
        }

        // 2) CoW Deduplicator & Time Machine xattr rejected
        let modelDir = root.appendingPathComponent("models", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        let f1 = modelDir.appendingPathComponent("a.gguf")
        let f2 = modelDir.appendingPathComponent("b.gguf")
        try writeDeterministicFile(at: f1, sizeBytes: 1_100_000, seedByte: 0x11)
        try writeDeterministicFile(at: f2, sizeBytes: 1_100_000, seedByte: 0x11)

        let dedup = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelDir],
            valueLedgerStore: ledgerStore,
            dedupLedgerURL: root.appendingPathComponent("cow-ledger.json")
        )
        XCTAssertThrowsError(try dedup.deduplicateGroup(canonicalFile: f1, duplicateFiles: [f2])) { error in
            XCTAssertEqual(error as? ProLicenseGateError, .proLicenseRequired)
        }
        XCTAssertThrowsError(try dedup.setTimeMachineExcluded(true, forDirectory: modelDir)) { error in
            XCTAssertEqual(error as? ProLicenseGateError, .proLicenseRequired)
        }

        // 3) Autopilot, Weekly Report Export, Policy Export & Policy Apply rejected
        let service = ProAutopilotAndPolicyService(
            licenseGate: gate,
            valueLedgerStore: ledgerStore,
            cleanupLedgerURL: root.appendingPathComponent("cleanup-ledger.json"),
            trashDirectory: root.appendingPathComponent(".Trash", isDirectory: true),
            teamPolicyConfigURL: root.appendingPathComponent("team-policy.json")
        )
        let policy = ProTeamPolicyPack(policyName: "Default Studio Policy")
        do {
            _ = try await service.runAutopilotPass(
                ProAutopilotPassInput(
                    mode: .dryRunAlert,
                    diskFreePercent: 10,
                    diskFreeBytesBefore: 20_000_000_000,
                    policy: policy
                )
            )
            XCTFail("Expected proLicenseRequired")
        } catch let error as ProLicenseGateError {
            XCTAssertEqual(error, .proLicenseRequired)
        }

        let reportInput = makeSampleReportInput(overview: overview)
        XCTAssertThrowsError(
            try service.exportWeeklyReport(input: reportInput, destinationDirectory: root)
        ) { error in
            XCTAssertEqual(error as? ProLicenseGateError, .proLicenseRequired)
        }

        XCTAssertThrowsError(
            try service.exportTeamPolicyPack(policy, to: root.appendingPathComponent("export.json"))
        ) { error in
            XCTAssertEqual(error as? ProLicenseGateError, .proLicenseRequired)
        }

        let policyJSON = try policy.encodeCanonicalJSON()
        XCTAssertThrowsError(try service.applyTeamPolicyPack(from: policyJSON)) { error in
            XCTAssertEqual(error as? ProLicenseGateError, .proLicenseRequired)
        }
    }

    func testFoundingProAllowsProFeaturesButRejectsTeamPolicyApply() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro", seats: 1, licenseID: "lic_founding_4321"))

        let overview = gate.currentOverview()
        XCTAssertEqual(overview.tier, .foundingPro)
        XCTAssertEqual(overview.seats, 1)
        XCTAssertEqual(overview.maskedLicenseID, "••••4321")
        XCTAssertTrue(overview.isProUnlocked)
        XCTAssertFalse(overview.isTeamPolicyApplyUnlocked)

        let service = ProAutopilotAndPolicyService(
            licenseGate: gate,
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("ledger.json")),
            teamPolicyConfigURL: root.appendingPathComponent("team-policy.json")
        )

        let policy = ProTeamPolicyPack(policyName: "Founding Exportable Policy")
        let exportedURL = root.appendingPathComponent("exported-policy.json")
        XCTAssertNoThrow(try service.exportTeamPolicyPack(policy, to: exportedURL))
        XCTAssertEqual(try posixPermissions(of: exportedURL), 0o600)

        let policyData = try policy.encodeCanonicalJSON()
        XCTAssertThrowsError(try service.applyTeamPolicyPack(from: policyData)) { error in
            XCTAssertEqual(error as? ProLicenseGateError, .teamPackRequired(currentTier: .foundingPro))
            XCTAssertTrue(error.localizedDescription.contains("team_pack"))
        }
        XCTAssertNil(service.loadAppliedTeamPolicyPack())
    }

    func testTeamPackAllowsApplyingTeamPolicyPackAtomically() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "team_pack", seats: 25, licenseID: "lic_team_8899"))

        let overview = gate.currentOverview()
        XCTAssertEqual(overview.tier, .teamPack)
        XCTAssertEqual(overview.seats, 25)
        XCTAssertTrue(overview.isProUnlocked)
        XCTAssertTrue(overview.isTeamPolicyApplyUnlocked)

        let configURL = root.appendingPathComponent("applied-policy.json")
        let service = ProAutopilotAndPolicyService(
            licenseGate: gate,
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("ledger.json")),
            teamPolicyConfigURL: configURL
        )

        let policy = ProTeamPolicyPack(
            policyName: "ML Engineering Standard",
            diskFreeThresholdPercent: 20,
            coldBuildCacheRetentionDays: 21,
            orphanAgentAutoReapEnabled: true,
            defaultThermalPreset: .maxInference,
            adeRuleDriftTolerance: 3
        )
        let applied = try service.applyTeamPolicyPack(from: try policy.encodeCanonicalJSON())
        XCTAssertEqual(applied, policy)
        XCTAssertEqual(service.loadAppliedTeamPolicyPack(), policy)
        XCTAssertEqual(try posixPermissions(of: configURL), 0o600)
    }

    // MARK: - 2. LLM Turbo Activation, Protection & Unconditional License-Free Restore

    func testLLMTurboRestoreWorksUnconditionallyEvenAfterLicenseRemoval() async throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let journalURL = root.appendingPathComponent("turbo-journal.json")
        let ledgerStore = ProValueLedgerStore(fileURL: root.appendingPathComponent("value-ledger.json"))
        let terminator = MockTerminationDriver()
        let launcher = MockLaunchDriver()

        let orphanPID: Int32 = 42_001
        let orphanNode = makeOrphanNode(pid: orphanPID, footprintBytes: 512 * 1_048_576)
        let reaperBox = MockReaperState(pid: orphanPID, startSeconds: orphanNode.startSeconds)
        let reaper = OrphanProcessReaper(
            gracefulWaitNanoseconds: 50_000_000,
            pollIntervalNanoseconds: 10_000_000,
            liveProcessLookup: { pid in reaperBox.lookup(pid) },
            signalSender: { pid, sig in reaperBox.signal(pid: pid, sig: sig) },
            sleepHandler: { _ in }
        )

        let coordinator = LLMTurboCoordinator(
            licenseGate: gate,
            orphanReaper: reaper,
            valueLedgerStore: ledgerStore,
            journalURL: journalURL,
            terminationDriver: terminator,
            launchDriver: launcher
        )

        let apps: [LLMTurboBackgroundAppCandidate] = [
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.example.chat",
                displayName: "Team Chat",
                bundleURL: URL(fileURLWithPath: "/Applications/TeamChat.app"),
                pid: 5101,
                physicalFootprintBytes: 2 * UnifiedMemorySandboxCalculator.giB
            ),
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.example.browser",
                displayName: "Front Browser",
                bundleURL: URL(fileURLWithPath: "/Applications/Browser.app"),
                pid: 5102,
                physicalFootprintBytes: 3 * UnifiedMemorySandboxCalculator.giB,
                isFrontmost: true
            ),
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.apple.Finder",
                displayName: "Finder",
                bundleURL: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
                pid: 5103,
                physicalFootprintBytes: 500_000_000,
                isSystemProcess: true
            ),
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "com.zone.cleannest",
                displayName: "CleanNest",
                bundleURL: URL(fileURLWithPath: "/Applications/CleanNest.app"),
                pid: 5104,
                physicalFootprintBytes: 200_000_000,
                isCleanNestSelf: true
            ),
            LLMTurboBackgroundAppCandidate(
                bundleIdentifier: "ai.ollama.desktop",
                displayName: "Ollama",
                bundleURL: URL(fileURLWithPath: "/Applications/Ollama.app"),
                pid: 5105,
                physicalFootprintBytes: 8 * UnifiedMemorySandboxCalculator.giB,
                isActiveInferenceRuntime: true
            )
        ]

        let result = try coordinator.activateTurbo(
            orphanNodes: [orphanNode],
            backgroundApps: apps,
            activeModels: [ActiveLocalModelDescriptor(platform: .ollama, modelID: "qwen2.5:32b")]
        )

        XCTAssertEqual(result.terminatedApps.map(\.bundleIdentifier), ["com.example.chat"])
        XCTAssertEqual(result.skippedProtectedAppNames.count, 4)
        XCTAssertEqual(result.orphanBatchResult?.terminatedCount, 1)
        XCTAssertEqual(reaperBox.recordedSignals, [SIGTERM]) // Never SIGKILL or SIGSTOP
        XCTAssertTrue(result.journalWritten)
        XCTAssertEqual(try posixPermissions(of: journalURL), 0o600)

        let ledger = ledgerStore.load()
        XCTAssertEqual(ledger.cumulativeTurboSessionsCount, 1)
        XCTAssertEqual(ledger.cumulativeOrphansReapedCount, 1)
        XCTAssertEqual(ledger.cumulativeTurboReclaimedBytes, result.estimatedReclaimedBytes)

        // CRITICAL SAFETY INVARIANT: Remove the CN1 license completely.
        try store.remove()
        XCTAssertEqual(gate.currentOverview().tier, .unlicensed)

        // Restoring the last Turbo session MUST succeed unconditionally without a license!
        let restored = try await coordinator.restoreLastTurboSession()
        XCTAssertTrue(restored.hadJournal)
        XCTAssertEqual(restored.restoredBundleIDs, ["com.example.chat"])
        XCTAssertTrue(restored.failedBundleIDs.isEmpty)
        XCTAssertTrue(restored.journalCleared)
        XCTAssertNil(coordinator.currentRestoreJournal())
        XCTAssertEqual(launcher.launchedBundleIDs, ["com.example.chat"])
    }

    func testLLMTurboPlannerComputesModelFitTierUpgrade() {
        let giB = UnifiedMemorySandboxCalculator.giB
        // 36 GiB machine with 6 GiB safety reserve -> 30 GiB max headroom.
        // Currently 4 GiB wired/compressed + 18 GiB general apps = 22 GiB used -> 8 GiB headroom (7B comfortable, 14B insufficient).
        // Reclaiming 18 GiB lifts safe headroom to 26 GiB (>= 24.6 GiB for 32B Q4 comfortable).
        let baseSnapshot = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 36 * giB,
            wiredBytes: 3 * giB,
            compressedBytes: 1 * giB,
            processes: [
                MemorySandboxProcessInput(pid: 1001, name: "HeavyIDE", physicalFootprintBytes: 10 * giB),
                MemorySandboxProcessInput(pid: 1002, name: "ChatApp", physicalFootprintBytes: 8 * giB)
            ]
        )

        let plan = LLMTurboPlanner.buildPlan(
            memorySnapshot: baseSnapshot,
            orphanCandidates: [makeOrphanNode(pid: 8801, footprintBytes: 2 * giB)],
            backgroundAppCandidates: [
                LLMTurboBackgroundAppCandidate(
                    bundleIdentifier: "com.example.heavyide",
                    displayName: "HeavyIDE",
                    bundleURL: URL(fileURLWithPath: "/Applications/HeavyIDE.app"),
                    pid: 1001,
                    physicalFootprintBytes: 10 * giB
                ),
                LLMTurboBackgroundAppCandidate(
                    bundleIdentifier: "com.example.chatapp",
                    displayName: "ChatApp",
                    bundleURL: URL(fileURLWithPath: "/Applications/ChatApp.app"),
                    pid: 1002,
                    physicalFootprintBytes: 8 * giB
                )
            ]
        )

        XCTAssertEqual(plan.estimatedTotalReclaimableBytes, 20 * giB)
        XCTAssertGreaterThan(plan.projectedSafeHeadroomBytes, plan.currentSafeHeadroomBytes)
        XCTAssertEqual(plan.currentHighestComfortableTier, .q4_7B)
        XCTAssertEqual(plan.projectedHighestComfortableTier, .q4_32B)
        XCTAssertGreaterThanOrEqual(plan.tierUpgradeSteps, 2)
    }

    // MARK: - 3. APFS clonefile(2) Real File CoW Deduplication & Safety Tests

    func testAPFSClonefileDeduplicatesIdenticalModelFilesAndSetsSharedBlockFlag() throws {
        let root = try makeTempDir()
        guard AIModelVaultScanner.isAPFSVolume(atPath: root.path) else {
            throw XCTSkip("Temporary directory is not on an APFS volume.")
        }

        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let modelRoot = root.appendingPathComponent("vault", isDirectory: true)
        try FileManager.default.createDirectory(at: modelRoot, withIntermediateDirectories: true)

        let canonical = modelRoot.appendingPathComponent("qwen-canonical.safetensors")
        let duplicate = modelRoot.appendingPathComponent("qwen-copy.safetensors")
        try writeDeterministicFile(at: canonical, sizeBytes: 1_572_864, seedByte: 0x5A, backdateSeconds: 300)
        try writeDeterministicFile(at: duplicate, sizeBytes: 1_572_864, seedByte: 0x5A, backdateSeconds: 300)

        let originalDigest = try sha256Hex(of: canonical)
        XCTAssertEqual(originalDigest, try sha256Hex(of: duplicate))

        let ledgerStore = ProValueLedgerStore(fileURL: root.appendingPathComponent("pro-value.json"))
        let dedupLedgerURL = root.appendingPathComponent("cow-ledger.json")
        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelRoot],
            valueLedgerStore: ledgerStore,
            dedupLedgerURL: dedupLedgerURL,
            minimumQuiescentSeconds: 60
        )

        let outcome = try deduplicator.deduplicateGroup(
            canonicalFile: canonical,
            duplicateFiles: [duplicate]
        )

        XCTAssertEqual(outcome.deduplicatedPaths, [duplicate.path])
        XCTAssertEqual(outcome.sha256, originalDigest)
        XCTAssertGreaterThanOrEqual(outcome.estimatedSavedBytes, 1_572_864)
        XCTAssertEqual(outcome.entriesRecorded, 1)

        // Verify byte-for-byte integrity and EF_MAY_SHARE_BLOCKS bit set by APFS clonefile(2).
        XCTAssertEqual(try sha256Hex(of: canonical), originalDigest)
        XCTAssertEqual(try sha256Hex(of: duplicate), originalDigest)
        let dupAccounting = try XCTUnwrap(APFSFilePhysicalAccounting.inspect(at: duplicate))
        XCTAssertTrue(dupAccounting.mayShareBlocks, "Expected EF_MAY_SHARE_BLOCKS after APFS clonefile(2)")
        XCTAssertEqual(dupAccounting.exclusivePhysicalBytes, 0)
        XCTAssertEqual(dupAccounting.sharedBlockBytes, dupAccounting.allocatedBytes)

        // Verify 0600 ledger persistence & cumulative value ledger accounting.
        XCTAssertEqual(try posixPermissions(of: dedupLedgerURL), 0o600)
        XCTAssertEqual(deduplicator.loadDedupLedger().entries.count, 1)
        XCTAssertGreaterThanOrEqual(ledgerStore.load().cumulativeCoWDeduplicatedBytes, 1_572_864)
    }

    func testAPFSClonefileRejectsDifferentContentSameSize() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let modelRoot = root.appendingPathComponent("vault", isDirectory: true)
        try FileManager.default.createDirectory(at: modelRoot, withIntermediateDirectories: true)

        let canonical = modelRoot.appendingPathComponent("model-a.gguf")
        let different = modelRoot.appendingPathComponent("model-b.gguf")
        try writeDeterministicFile(at: canonical, sizeBytes: 1_200_000, seedByte: 0x33, backdateSeconds: 300)
        try writeDeterministicFile(at: different, sizeBytes: 1_200_000, seedByte: 0x33, backdateSeconds: 300)

        // Flip a single byte in the middle of the file (outside head/tail quick fingerprint).
        let handle = try FileHandle(forUpdating: different)
        try handle.seek(toOffset: 600_000)
        try handle.write(contentsOf: Data([0xFF]))
        try handle.close()
        let past = Date().addingTimeInterval(-300)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: different.path)
        let digestBefore = try sha256Hex(of: different)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelRoot],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json")
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: canonical, duplicateFiles: [different])
        ) { error in
            XCTAssertEqual(error as? APFSModelCoWError, .contentMismatch)
        }
        XCTAssertEqual(try sha256Hex(of: different), digestBefore)
    }

    func testAPFSClonefileRejectsSymlinksRecentFilesAndActiveModels() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let modelRoot = root.appendingPathComponent("vault", isDirectory: true)
        try FileManager.default.createDirectory(at: modelRoot, withIntermediateDirectories: true)

        let canonical = modelRoot.appendingPathComponent("weights.safetensors")
        let symlinkDup = modelRoot.appendingPathComponent("weights-link.safetensors")
        let recentDup = modelRoot.appendingPathComponent("weights-recent.safetensors")
        try writeDeterministicFile(at: canonical, sizeBytes: 1_100_000, seedByte: 0x22, backdateSeconds: 300)
        try FileManager.default.createSymbolicLink(at: symlinkDup, withDestinationURL: canonical)
        try writeDeterministicFile(at: recentDup, sizeBytes: 1_100_000, seedByte: 0x22, backdateSeconds: 5)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelRoot],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json"),
            minimumQuiescentSeconds: 60
        )

        // 1) Symlink rejected
        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: canonical, duplicateFiles: [symlinkDup])
        ) { error in
            if case .symlinkDetected = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected symlinkDetected, got \(error)")
            }
        }

        // 2) Recently modified file rejected
        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: canonical, duplicateFiles: [recentDup])
        ) { error in
            if case .fileTooRecent = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected fileTooRecent, got \(error)")
            }
        }

        // 3) Active local model path rejected
        let activeDup = modelRoot.appendingPathComponent("weights-active.safetensors")
        try writeDeterministicFile(at: activeDup, sizeBytes: 1_100_000, seedByte: 0x22, backdateSeconds: 300)
        let activeDescriptor = ActiveLocalModelDescriptor(
            platform: .mlxServe,
            runtimeID: "mlx-1",
            modelPath: activeDup.path
        )
        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(
                canonicalFile: canonical,
                duplicateFiles: [activeDup],
                activeModelDescriptors: [activeDescriptor]
            )
        ) { error in
            if case .activeModelPathProtected = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected activeModelPathProtected, got \(error)")
            }
        }
    }

    func testAPFSClonefileDetectsTOCTOUAbortsAndPreservesModifiedContent() throws {
        let root = try makeTempDir()
        guard AIModelVaultScanner.isAPFSVolume(atPath: root.path) else {
            throw XCTSkip("Temporary directory is not on an APFS volume.")
        }

        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let modelRoot = root.appendingPathComponent("vault", isDirectory: true)
        try FileManager.default.createDirectory(at: modelRoot, withIntermediateDirectories: true)

        let canonical = modelRoot.appendingPathComponent("base.gguf")
        let target = modelRoot.appendingPathComponent("concurrent.gguf")
        try writeDeterministicFile(at: canonical, sizeBytes: 1_200_000, seedByte: 0x44, backdateSeconds: 300)
        try writeDeterministicFile(at: target, sizeBytes: 1_200_000, seedByte: 0x44, backdateSeconds: 300)

        let mutatedMarker = Data("CONCURRENT_NEW_WRITE_CONTENT".utf8)
        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelRoot],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json"),
            minimumQuiescentSeconds: 60,
            beforeRenameHook: { dupURL in
                // Simulate another process updating `dupURL` right after SHA-256 verification.
                if let fh = try? FileHandle(forUpdating: dupURL) {
                    try? fh.seek(toOffset: 0)
                    try? fh.write(contentsOf: mutatedMarker)
                    try? fh.close()
                }
            }
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: canonical, duplicateFiles: [target])
        ) { error in
            XCTAssertEqual(error as? APFSModelCoWError, .toctouTargetModified)
        }

        // Verify concurrent write is 100% intact and zero stray `.cleannest-cow-*.tmp` files remain.
        let handle = try FileHandle(forReadingFrom: target)
        let prefix = try handle.read(upToCount: mutatedMarker.count)
        try handle.close()
        XCTAssertEqual(prefix, mutatedMarker)

        let dirEntries = try FileManager.default.contentsOfDirectory(atPath: modelRoot.path)
        XCTAssertFalse(dirEntries.contains { $0.hasPrefix(".cleannest-cow-") })
    }

    func testTimeMachineExclusionXattrToggleAndReadBack() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let modelRoot = root.appendingPathComponent("hf-models", isDirectory: true)
        try FileManager.default.createDirectory(at: modelRoot, withIntermediateDirectories: true)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelRoot],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json")
        )

        XCTAssertFalse(APFSFilePhysicalAccounting.readTimeMachineExcluded(atPath: modelRoot.path))

        try deduplicator.setTimeMachineExcluded(true, forDirectory: modelRoot)
        let excludedInfo = try XCTUnwrap(APFSFilePhysicalAccounting.inspect(at: modelRoot))
        XCTAssertTrue(excludedInfo.isTimeMachineExcluded)

        try deduplicator.setTimeMachineExcluded(false, forDirectory: modelRoot)
        let includedInfo = try XCTUnwrap(APFSFilePhysicalAccounting.inspect(at: modelRoot))
        XCTAssertFalse(includedInfo.isTimeMachineExcluded)

        // Removing a second time is idempotent (handles ENOATTR cleanly).
        XCTAssertNoThrow(try deduplicator.setTimeMachineExcluded(false, forDirectory: modelRoot))
    }

    // MARK: - 4. AI Model Vault Scanner & Bounded Space Lens Tree

    func testAIModelVaultScannerFindsDuplicatesStalePartialsAndHonorsTreeBounds() throws {
        let root = try makeTempDir()
        let modelRoot = root.appendingPathComponent("vault", isDirectory: true)
        let subA = modelRoot.appendingPathComponent("repo-a", isDirectory: true)
        let subB = modelRoot.appendingPathComponent("repo-b", isDirectory: true)
        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)

        let dup1 = subA.appendingPathComponent("model.gguf")
        let dup2 = subB.appendingPathComponent("model-copy.gguf")
        let small = subA.appendingPathComponent("config.json")
        let partial = subB.appendingPathComponent("sha256-abc123-partial")
        let partFile = subB.appendingPathComponent("weights.bin.part")

        try writeDeterministicFile(at: dup1, sizeBytes: 1_200_000, seedByte: 0x77)
        try writeDeterministicFile(at: dup2, sizeBytes: 1_200_000, seedByte: 0x77)
        try Data("{\"arch\":\"llama\"}".utf8).write(to: small)
        try writeDeterministicFile(at: partial, sizeBytes: 256_000, seedByte: 0x10)
        try writeDeterministicFile(at: partFile, sizeBytes: 128_000, seedByte: 0x20)

        let scanner = AIModelVaultScanner(
            homeDirectory: root,
            customRoots: [modelRoot],
            minimumDuplicateBytes: 1_048_576,
            maxDepth: 2,
            maxChildrenPerNode: 1
        )
        let report = scanner.scan()

        XCTAssertEqual(report.scannedRoots, [modelRoot.path])
        XCTAssertEqual(report.totalFileCount, 5)
        XCTAssertEqual(report.duplicateGroups.count, 1)
        XCTAssertEqual(report.duplicateGroups.first?.files.count, 2)
        XCTAssertGreaterThanOrEqual(report.totalEstimatedCoWReclaimableBytes, 1_200_000)
        XCTAssertEqual(report.stalePartialArtifacts.count, 2)

        // Verify maxChildrenPerNode bound on the root SpaceLensNode.
        let lensRoot = try XCTUnwrap(report.rootNodes.first)
        XCTAssertEqual(lensRoot.children.count, 1)
        XCTAssertEqual(lensRoot.fileCount, 5) // Aggregate count remains truthful despite child pruning.
    }

    // MARK: - 5. Privacy Redactor & Bilingual Weekly Report Builder

    func testPrivacyRedactorStripsAllSensitiveIdentifiersWithZeroLeaks() {
        let context = ProRedactionContext(
            username: "alice",
            hostNames: ["Alices-MacBook-Pro.local", "Alices-MacBook-Pro"]
        )
        let username = "example.test"
        let projectKey = "sk-proj-example-0000"
        let raw = """
        Host: Alices-MacBook-Pro.local (Alices-MacBook-Pro)
        Model: /Users/alice/.cache/huggingface/hub/models--demo/weights.gguf
        OtherUser: /Users/\(username)/Downloads/test.bin
        LAN IPv4: 192.168.1.50 and 10.0.4.22
        LAN IPv6: fe80::1a2b:3c4d:5e6f:7890
        Bearer: Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.abc123def456.sig789xyz000
        Key: \(projectKey)
        License: CN1.eyJ2IjoxLCJ0aWVyIjoiZm91bmRpbmdfcHJvIn0.AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        """

        let redacted = ProPrivacyRedactor.redact(raw, context: context)

        XCTAssertFalse(redacted.contains("/Users/alice"))
        XCTAssertFalse(redacted.contains(username))
        XCTAssertTrue(redacted.contains("OtherUser: ~/Downloads/test.bin"))
        XCTAssertFalse(redacted.contains("Alices-MacBook-Pro"))
        XCTAssertFalse(redacted.contains("192.168.1.50"))
        XCTAssertFalse(redacted.contains("10.0.4.22"))
        XCTAssertFalse(redacted.contains("fe80::1a2b"))
        XCTAssertFalse(redacted.contains(projectKey))
        XCTAssertTrue(redacted.contains("Key: <redacted>"))
        XCTAssertFalse(redacted.contains("eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"))
        XCTAssertFalse(redacted.contains("CN1.eyJ2"))
        XCTAssertTrue(redacted.contains("~/.cache/huggingface/hub"))
        XCTAssertTrue(redacted.contains(ProPrivacyRedactor.hostPlaceholder))
        XCTAssertTrue(redacted.contains(ProPrivacyRedactor.ipPlaceholder))
        XCTAssertTrue(redacted.contains(ProPrivacyRedactor.secretPlaceholder))
    }

    func testWeeklyReportBuilderProducesBilingualZeroLeakMarkdownJSONAndRigCard() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let context = ProRedactionContext(
            username: "alice",
            hostNames: ["Studio-Rig.local", "Studio-Rig"]
        )
        let input = makeSampleReportInput(
            overview: gate.currentOverview(),
            notes: [
                "Cleaned /Users/alice/Projects/app/.build on Studio-Rig.local (192.168.1.50)"
            ]
        )

        let zhOutput = ProWeeklyReportBuilder.build(input: input, language: .zhHans, redactionContext: context)
        let enOutput = ProWeeklyReportBuilder.build(input: input, language: .en, redactionContext: context)

        for output in [zhOutput, enOutput] {
            let jsonText = String(decoding: output.jsonData, as: UTF8.self)
            for payload in [output.markdown, jsonText] {
                XCTAssertFalse(payload.contains("/Users/alice"))
                XCTAssertFalse(payload.contains("Studio-Rig"))
                XCTAssertFalse(payload.contains("192.168.1.50"))
            }
            XCTAssertEqual(output.rigCard.totalMemoryGiB, 64)
            XCTAssertEqual(output.rigCard.peakBandwidthGBps, 546.0)
        }
        XCTAssertTrue(zhOutput.markdown.contains("CleanNest Pro 本地 AI 工作站周报"))
        XCTAssertTrue(enOutput.markdown.contains("CleanNest Pro Local AI Rig Weekly Report"))

        // Export via service and assert 0600 permissions.
        let service = ProAutopilotAndPolicyService(
            licenseGate: gate,
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json"))
        )
        let exported = try service.exportWeeklyReport(
            input: input,
            language: .en,
            destinationDirectory: root,
            baseFileName: "weekly-2026-w25",
            redactionContext: context
        )
        XCTAssertEqual(try posixPermissions(of: exported.markdownURL), 0o600)
        XCTAssertEqual(try posixPermissions(of: exported.jsonURL), 0o600)
    }

    // MARK: - 6. DRAM Bandwidth Probe & Wired VRAM Guardrail Boundary Tests

    func testWiredVRAMGuardrailReservesAtLeastMax6GiBOr15PercentAcrossTiers() {
        let giB = WiredVRAMGuardProbe.giB

        // 16 GiB: 15% = 2.4 GiB < 6 GiB => reserve 6 GiB => max safe = 10,240 MB
        let g16 = WiredVRAMGuardProbe.evaluate(totalPhysicalBytes: 16 * giB, currentWiredLimitMB: nil)
        XCTAssertEqual(g16.minimumKernelReserveBytes, 6 * giB)
        XCTAssertEqual(g16.maximumSafeWiredLimitMB, 10_240)
        XCTAssertTrue(g16.isSystemDefaultDynamicPool)
        XCTAssertEqual(g16.riskLevel, .systemDefault)

        // 24 GiB: 15% = 3.6 GiB < 6 GiB => reserve 6 GiB => max safe = 18,432 MB
        let g24Safe = WiredVRAMGuardProbe.evaluate(totalPhysicalBytes: 24 * giB, currentWiredLimitMB: 14_000)
        XCTAssertEqual(g24Safe.minimumKernelReserveBytes, 6 * giB)
        XCTAssertEqual(g24Safe.maximumSafeWiredLimitMB, 18_432)
        XCTAssertEqual(g24Safe.riskLevel, .safe)

        // 64 GiB: 15% = 9.6 GiB > 6 GiB => reserve floor(64 * 0.15 GiB)
        let g64Elevated = WiredVRAMGuardProbe.evaluate(totalPhysicalBytes: 64 * giB, currentWiredLimitMB: 54_000)
        let expected64Reserve = Int64((Double(64 * giB) * 0.15).rounded(.down))
        XCTAssertEqual(g64Elevated.minimumKernelReserveBytes, expected64Reserve)
        XCTAssertEqual(g64Elevated.riskLevel, .elevated)

        // 128 GiB: 15% = 19.2 GiB > 6 GiB; setting 120,000 MB breaches guardrail => criticalBrickRisk
        let g128Brick = WiredVRAMGuardProbe.evaluate(totalPhysicalBytes: 128 * giB, currentWiredLimitMB: 120_000)
        let expected128Reserve = Int64((Double(128 * giB) * 0.15).rounded(.down))
        XCTAssertEqual(g128Brick.minimumKernelReserveBytes, expected128Reserve)
        XCTAssertEqual(g128Brick.riskLevel, .criticalBrickRisk)
        XCTAssertEqual(g128Brick.resetToDefaultCommand, "sudo sysctl iogpu.wired_limit_mb=0")
        XCTAssertTrue(g128Brick.applyRecommendedCommand.hasPrefix("sudo sysctl iogpu.wired_limit_mb="))
    }

    func testSiliconBandwidthCalculatorComputesUtilizationCeilingAndFailsClosed() {
        let delta = MemoryBandwidthCounterDelta(
            readBytes: 200_000_000_000,   // 200 GB
            writeBytes: 73_000_000_000,   // 73 GB
            intervalSeconds: 1.0
        )
        let activeModel = ActiveLocalModelDescriptor(
            platform: .mlxServe,
            runtimeID: "mlx-main",
            modelID: "qwen2.5-32b-q4"
        )
        let snapshot = SiliconBandwidthCalculator.snapshot(
            delta: delta,
            chipBrand: "Apple M4 Max",
            activeModels: [activeModel]
        )

        XCTAssertNotNil(snapshot)
        XCTAssertEqual(snapshot?.readGBps ?? 0, 200.0, accuracy: 0.01)
        XCTAssertEqual(snapshot?.writeGBps ?? 0, 73.0, accuracy: 0.01)
        XCTAssertEqual(snapshot?.totalGBps ?? 0, 273.0, accuracy: 0.01)
        XCTAssertEqual(snapshot?.theoreticalPeakGBps, 546.0)
        XCTAssertEqual(snapshot?.utilizationPercent ?? 0, 50.0, accuracy: 0.1)
        XCTAssertEqual(snapshot?.activeModelEstimates.count, 1)
        XCTAssertGreaterThan(snapshot?.activeModelEstimates.first?.theoreticalPeakTokensPerSecond ?? 0, 15.0)

        // Fail-closed invalid intervals or implausible counter spikes -> nil
        let zeroInterval = MemoryBandwidthCounterDelta(readBytes: 1000, writeBytes: 1000, intervalSeconds: 0)
        XCTAssertNil(SiliconBandwidthCalculator.snapshot(delta: zeroInterval))

        let hugeSpike = MemoryBandwidthCounterDelta(
            readBytes: 5_000_000_000_000, // 5 TB in 0.5s = 10 TB/s (> 2 TB/s cap)
            writeBytes: 0,
            intervalSeconds: 0.5
        )
        XCTAssertNil(SiliconBandwidthCalculator.snapshot(delta: hugeSpike))
    }

    func testSiliconBandwidthProbeDegradesGracefullyWithoutCrashing() {
        let probe = SiliconBandwidthProbe()
        // First sample establishes baseline and must safely return nil (never fabricate numbers).
        XCTAssertNil(probe.sampleSnapshot())
        // Second immediate sample either returns a valid finite snapshot or nil when unsupported.
        if let second = probe.sampleSnapshot() {
            XCTAssertTrue(second.totalGBps.isFinite && second.totalGBps >= 0)
        }
    }

    // MARK: - 7. Team Policy Pack Validation & Compliance Reconciliation

    func testTeamPolicyPackValidationBoundariesAndComplianceDrift() throws {
        // Invalid schema version
        XCTAssertThrowsError(
            try ProTeamPolicyPack(schemaVersion: 2, policyName: "Bad").validate()
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .unsupportedSchemaVersion(2))
        }

        // Empty policy name
        XCTAssertThrowsError(
            try ProTeamPolicyPack(policyName: "   ").validate()
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .invalidPolicyName)
        }

        // Out-of-range disk threshold (< 5 or > 40)
        XCTAssertThrowsError(
            try ProTeamPolicyPack(policyName: "Low", diskFreeThresholdPercent: 4).validate()
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .diskThresholdOutOfRange(4))
        }
        XCTAssertThrowsError(
            try ProTeamPolicyPack(policyName: "High", diskFreeThresholdPercent: 45).validate()
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .diskThresholdOutOfRange(45))
        }

        // Out-of-range retention days
        XCTAssertThrowsError(
            try ProTeamPolicyPack(policyName: "BadDays", coldBuildCacheRetentionDays: 0).validate()
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .retentionDaysOutOfRange(0))
        }

        // Compliance drift detection
        let teamPolicy = ProTeamPolicyPack(
            policyName: "Corp AI Fleet",
            diskFreeThresholdPercent: 18,
            coldBuildCacheRetentionDays: 14,
            orphanAgentAutoReapEnabled: true,
            defaultThermalPreset: .strong,
            adeRuleDriftTolerance: 5
        )
        let localPolicy = ProTeamPolicyPack(
            policyName: "Local Machine",
            diskFreeThresholdPercent: 10,
            coldBuildCacheRetentionDays: 14,
            orphanAgentAutoReapEnabled: false,
            defaultThermalPreset: .balanced,
            adeRuleDriftTolerance: 5
        )
        let compliance = teamPolicy.evaluateCompliance(against: localPolicy)
        XCTAssertFalse(compliance.isCompliant)
        XCTAssertEqual(compliance.driftCount, 3)

        let aligned = teamPolicy.evaluateCompliance(against: teamPolicy)
        XCTAssertTrue(aligned.isCompliant)
        XCTAssertEqual(aligned.driftCount, 0)

        // Verify raw machine contract stays intact while localized display formatting translates cleanly.
        let byKey = Dictionary(uniqueKeysWithValues: compliance.items.map { ($0.fieldKey, $0) })
        let retentionItem = try XCTUnwrap(byKey["coldBuildCacheRetentionDays"])
        XCTAssertEqual(retentionItem.expectedValue, "14d")
        XCTAssertEqual(retentionItem.formattedExpectedValue(language: .zhHans), "14 天")
        XCTAssertEqual(retentionItem.formattedExpectedValue(language: .en), "14d")

        let reapItem = try XCTUnwrap(byKey["orphanAgentAutoReapEnabled"])
        XCTAssertEqual(reapItem.expectedValue, "true")
        XCTAssertEqual(reapItem.observedValue, "false")
        XCTAssertEqual(reapItem.formattedExpectedValue(language: .zhHans), "开启")
        XCTAssertEqual(reapItem.formattedObservedValue(language: .zhHans), "关闭")
        XCTAssertEqual(reapItem.formattedExpectedValue(language: .en), "Enabled")
        XCTAssertEqual(reapItem.formattedObservedValue(language: .en), "Disabled")

        let thermalItem = try XCTUnwrap(byKey["defaultThermalPreset"])
        XCTAssertEqual(thermalItem.expectedValue, "strong")
        XCTAssertEqual(thermalItem.observedValue, "balanced")
        XCTAssertEqual(thermalItem.formattedExpectedValue(language: .zhHans), "强冷")
        XCTAssertEqual(thermalItem.formattedObservedValue(language: .zhHans), "均衡")
        XCTAssertEqual(thermalItem.formattedExpectedValue(language: .en), "Strong")
        XCTAssertEqual(thermalItem.formattedObservedValue(language: .en), "Balanced")
        XCTAssertEqual(
            ProTeamPolicyComplianceItem.formattedValue("quiet", fieldKey: "defaultThermalPreset", language: .zhHans),
            "安静"
        )
        XCTAssertEqual(
            ProTeamPolicyComplianceItem.formattedValue("silent", fieldKey: "defaultThermalPreset", language: .en),
            "Quiet"
        )
        XCTAssertEqual(
            ProTeamPolicyComplianceItem.formattedValue("max_inference", fieldKey: "defaultThermalPreset", language: .zhHans),
            "极限推理"
        )
    }

    func testWeeklyReportFormatsHumanizedThermalDurationAndThousandsSeparatedTokens() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let giB = UnifiedMemorySandboxCalculator.giB
        let memory = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 64 * giB,
            wiredBytes: 6 * giB,
            compressedBytes: 2 * giB,
            processes: []
        )
        let guardRec = WiredVRAMGuardProbe.evaluate(totalPhysicalBytes: 64 * giB, currentWiredLimitMB: nil)
        let adeReport = ADEContextTaxReport(
            capturedAt: Date(),
            promptFiles: [],
            skills: [],
            residentPromptBytes: 31_200,
            residentFrontmatterBytes: 10_400,
            approximateResidentTokens: 10_400,
            isPartial: false,
            unreadableCount: 0
        )
        let input = ProWeeklyReportInput(
            chipLabel: "Apple M4 Max",
            licenseOverview: gate.currentOverview(),
            memorySandbox: memory,
            bandwidthSnapshot: nil,
            wiredVRAMGuard: guardRec,
            adeContextTax: adeReport,
            valueLedger: ProValueLedgerSnapshot(
                cumulativeCoWDeduplicatedBytes: 10 * giB,
                cumulativeAutopilotTrashedBytes: 2 * giB,
                cumulativeOrphansReapedCount: 47,
                cumulativeThermalSteadySeconds: 51_840
            )
        )

        let zh = ProWeeklyReportBuilder.build(input: input, language: .zhHans)
        let en = ProWeeklyReportBuilder.build(input: input, language: .en)

        XCTAssertTrue(zh.markdown.contains("14.4 小时"))
        XCTAssertFalse(zh.markdown.contains("51840 秒"))
        XCTAssertTrue(zh.markdown.contains("10,400 tokens"))
        XCTAssertFalse(zh.markdown.contains("10400 tokens"))

        XCTAssertTrue(en.markdown.contains("14.4 h"))
        XCTAssertFalse(en.markdown.contains("51840s"))
        XCTAssertTrue(en.markdown.contains("~10,400 tokens"))

        // Underlying JSON contract preserves exact integer fields.
        XCTAssertEqual(zh.rigCard.cumulativeThermalSteadySeconds, 51_840)
        XCTAssertEqual(zh.rigCard.adeResidentTokens, 10_400)
    }

    // MARK: - 8. Pro Autopilot Allowlisted Cold Build Cache Trash & Restore

    func testProAutopilotDryRunAndReversibleColdBuildCacheTrash() async throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        // Build isolated fake Home + .Trash + opted-in workspace containing a cold and a fresh Swift `.build` artifact.
        let trashDir = root.appendingPathComponent(".Trash", isDirectory: true)
        let workspaceRoot = root.appendingPathComponent("Projects", isDirectory: true)
        let coldProject = workspaceRoot.appendingPathComponent("ColdApp", isDirectory: true)
        let freshProject = workspaceRoot.appendingPathComponent("FreshApp", isDirectory: true)
        let coldCache = coldProject.appendingPathComponent(".build", isDirectory: true)
        let freshCache = freshProject.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: coldCache, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: freshCache, withIntermediateDirectories: true)

        try Data("// swift-tools-version: 5.9\n".utf8).write(to: coldProject.appendingPathComponent("Package.swift"))
        try Data("// swift-tools-version: 5.9\n".utf8).write(to: freshProject.appendingPathComponent("Package.swift"))
        let coldPayload = coldCache.appendingPathComponent("artifact.o")
        let freshPayload = freshCache.appendingPathComponent("artifact.o")
        try Data("REVERSIBLE_COLD_BUILD_CACHE".utf8).write(to: coldPayload)
        try Data("FRESH_BUILD_CACHE".utf8).write(to: freshPayload)

        let now = Date()
        let thirtyDaysAgo = now.addingTimeInterval(-30 * 86_400)
        let oneDayAgo = now.addingTimeInterval(-86_400)
        try FileManager.default.setAttributes([.modificationDate: thirtyDaysAgo], ofItemAtPath: coldCache.path)
        try FileManager.default.setAttributes([.modificationDate: oneDayAgo], ofItemAtPath: freshCache.path)

        let coldCandidate = CleanupCandidate(
            name: "ColdApp/.build",
            url: coldCache,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: thirtyDaysAgo,
            isRecommended: true,
            detail: "Cold Swift build artifact",
            fileIdentity: try CleanupFileIdentity.captureDirectory(at: coldCache),
            projectArtifactEvidence: ProjectArtifactEvidence(
                workspaceRoot: workspaceRoot,
                projectRoot: coldProject,
                projectName: "ColdApp",
                ecosystem: .swift,
                manifestFilename: "Package.swift",
                artifactDirectoryName: ".build",
                newestSourceModifiedAt: thirtyDaysAgo,
                inactiveDays: 30,
                gitStatus: .clean,
                isGitWorktree: false
            )
        )
        let freshCandidate = CleanupCandidate(
            name: "FreshApp/.build",
            url: freshCache,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: oneDayAgo,
            isRecommended: false,
            detail: "Fresh Swift build artifact",
            fileIdentity: try CleanupFileIdentity.captureDirectory(at: freshCache),
            projectArtifactEvidence: ProjectArtifactEvidence(
                workspaceRoot: workspaceRoot,
                projectRoot: freshProject,
                projectName: "FreshApp",
                ecosystem: .swift,
                manifestFilename: "Package.swift",
                artifactDirectoryName: ".build",
                newestSourceModifiedAt: oneDayAgo,
                inactiveDays: 1,
                gitStatus: .clean,
                isGitWorktree: false
            )
        )

        let policy = SafePathPolicy(homeDirectory: root, optedInWorkspaceRoots: [workspaceRoot])
        let cleanupLedgerURL = root.appendingPathComponent("cleanup-execution-ledger.json")
        let testTrashService = TrashService(
            policy: policy,
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "")
            },
            cleanupRecycler: { source in
                // Check the durable preflight from inside the recycler, before any move.
                let onDisk = try CleanupExecutionLedgerPersistence.load(from: cleanupLedgerURL)
                XCTAssertNil(onDisk.diagnostic)
                let pending = try XCTUnwrap(onDisk.snapshot.records.first)
                XCTAssertNil(pending.completedAt)
                let item = try XCTUnwrap(pending.items.first)
                XCTAssertEqual(item.status, .pending)
                XCTAssertEqual(item.sourceURL.standardizedFileURL.path, source.standardizedFileURL.path)
                let dest = trashDir.appendingPathComponent("\(source.lastPathComponent)-\(UUID().uuidString)")
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )

        let valueLedgerStore = ProValueLedgerStore(fileURL: root.appendingPathComponent("pro-value-ledger.json"))
        let service = ProAutopilotAndPolicyService(
            licenseGate: gate,
            trashService: testTrashService,
            valueLedgerStore: valueLedgerStore,
            cleanupLedgerURL: cleanupLedgerURL,
            trashDirectory: trashDir,
            teamPolicyConfigURL: root.appendingPathComponent("policy.json"),
            now: { now }
        )

        let teamPolicy = ProTeamPolicyPack(
            policyName: "Autopilot Test Policy",
            diskFreeThresholdPercent: 20,
            coldBuildCacheRetentionDays: 14,
            orphanAgentAutoReapEnabled: false
        )

        // 1) Dry-run alert leaves files untouched.
        let dryRun = try await service.runAutopilotPass(
            ProAutopilotPassInput(
                mode: .dryRunAlert,
                diskFreePercent: 12.0,
                diskFreeBytesBefore: 50_000_000_000,
                policy: teamPolicy,
                coldBuildCacheCandidates: [coldCandidate, freshCandidate]
            )
        )
        XCTAssertTrue(dryRun.triggeredByDiskThreshold)
        XCTAssertEqual(dryRun.evaluatedColdCacheCount, 1) // Only coldCandidate past 14 days
        XCTAssertEqual(dryRun.trashedColdCacheCount, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: coldCache.path))

        // 2) Execution mode moves only eligible cold cache to Trash and writes reversible ledger.
        let executed = try await service.runAutopilotPass(
            ProAutopilotPassInput(
                mode: .trashColdBuildCaches,
                diskFreePercent: 12.0,
                diskFreeBytesBefore: 50_000_000_000,
                policy: teamPolicy,
                coldBuildCacheCandidates: [coldCandidate, freshCandidate]
            )
        )
        XCTAssertEqual(executed.trashedColdCacheCount, 1)
        XCTAssertEqual(executed.trashedBytes, 4_096)
        XCTAssertTrue(executed.ledgerRecordPersisted)
        XCTAssertFalse(FileManager.default.fileExists(atPath: coldCache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshCache.path)) // Fresh cache untouched!

        // Verify ledger persistence & full restore via CleanupRestoreService!
        let loadedLedger = try CleanupExecutionLedgerPersistence.load(from: cleanupLedgerURL)
        let record = try XCTUnwrap(loadedLedger.snapshot.records.first)
        let trashedItem = try XCTUnwrap(record.items.first)
        XCTAssertEqual(trashedItem.status, .movedToTrash)

        let restoreService = CleanupRestoreService(
            homeDirectory: root,
            trashDirectory: trashDir,
            optedInWorkspaceRoots: [workspaceRoot]
        )
        let restoredItem = restoreService.restore(trashedItem)
        XCTAssertEqual(restoredItem.status, .restored)
        XCTAssertTrue(FileManager.default.fileExists(atPath: coldPayload.path))
        XCTAssertEqual(try Data(contentsOf: coldPayload), Data("REVERSIBLE_COLD_BUILD_CACHE".utf8))

        // Verify ProValueLedgerStore recorded the reclaimed bytes and run summary.
        let valueLedger = valueLedgerStore.load()
        XCTAssertEqual(valueLedger.cumulativeAutopilotTrashedBytes, 4_096)
        XCTAssertEqual(valueLedger.recentAutopilotRuns.count, 2)
    }

    // MARK: - 9. Additional Boundary & Negative Security Tests

    func testAPFSClonefileRejectsPathOutsideAllowedRoots() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let allowedDir = root.appendingPathComponent("allowed-models", isDirectory: true)
        let outsideDir = root.appendingPathComponent("outside-documents", isDirectory: true)
        try FileManager.default.createDirectory(at: allowedDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)

        let canonical = allowedDir.appendingPathComponent("model.gguf")
        let outside = outsideDir.appendingPathComponent("model-copy.gguf")
        try writeDeterministicFile(at: canonical, sizeBytes: 1_100_000, seedByte: 0x19, backdateSeconds: 300)
        try writeDeterministicFile(at: outside, sizeBytes: 1_100_000, seedByte: 0x19, backdateSeconds: 300)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [allowedDir],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json")
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: canonical, duplicateFiles: [outside])
        ) { error in
            if case .pathOutOfBounds = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected pathOutOfBounds, got \(error)")
            }
        }
    }

    func testAPFSClonefileRejectsSymlinkParentDirectoryEscape() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let allowedDir = root.appendingPathComponent("models", isDirectory: true)
        let outsideDir = root.appendingPathComponent("secret-outside", isDirectory: true)
        try FileManager.default.createDirectory(at: allowedDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)

        let canonical = allowedDir.appendingPathComponent("base.gguf")
        let outsideFile = outsideDir.appendingPathComponent("target.gguf")
        try writeDeterministicFile(at: canonical, sizeBytes: 1_100_000, seedByte: 0x2A, backdateSeconds: 300)
        try writeDeterministicFile(at: outsideFile, sizeBytes: 1_100_000, seedByte: 0x2A, backdateSeconds: 300)

        let escapedSubdir = allowedDir.appendingPathComponent("symlink-subdir", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: escapedSubdir, withDestinationURL: outsideDir)
        let escapedTarget = escapedSubdir.appendingPathComponent("target.gguf")

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [allowedDir],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json")
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: canonical, duplicateFiles: [escapedTarget])
        ) { error in
            if case .symlinkDetected = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected symlinkDetected, got \(error)")
            }
        }
    }

    func testAPFSClonefileRejectsSubOneMiBAndHardLinkedFiles() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let modelDir = root.appendingPathComponent("models", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)

        let smallA = modelDir.appendingPathComponent("small-a.bin")
        let smallB = modelDir.appendingPathComponent("small-b.bin")
        try writeDeterministicFile(at: smallA, sizeBytes: 512_000, seedByte: 0x10, backdateSeconds: 300)
        try writeDeterministicFile(at: smallB, sizeBytes: 512_000, seedByte: 0x10, backdateSeconds: 300)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelDir],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json")
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: smallA, duplicateFiles: [smallB])
        ) { error in
            if case .ineligibleFile = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected ineligibleFile for < 1 MiB, got \(error)")
            }
        }

        // Hard-linked file (st_nlink == 2) must be rejected.
        let largeA = modelDir.appendingPathComponent("large-a.gguf")
        let hardLink = modelDir.appendingPathComponent("large-hardlink.gguf")
        try writeDeterministicFile(at: largeA, sizeBytes: 1_100_000, seedByte: 0x4F, backdateSeconds: 300)
        try FileManager.default.linkItem(at: largeA, to: hardLink)

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: largeA, duplicateFiles: [hardLink])
        ) { error in
            if case .ineligibleFile = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected ineligibleFile for hardlink, got \(error)")
            }
        }
    }

    func testAPFSClonefileRejectsSameInodeSelfReplacement() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let modelDir = root.appendingPathComponent("models", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)

        let file = modelDir.appendingPathComponent("only.gguf")
        try writeDeterministicFile(at: file, sizeBytes: 1_100_000, seedByte: 0x5C, backdateSeconds: 300)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [modelDir],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json")
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: file, duplicateFiles: [file])
        ) { error in
            if case .ineligibleFile = error as? APFSModelCoWError {
                // Expected
            } else {
                XCTFail("Expected ineligibleFile for same inode, got \(error)")
            }
        }
    }

    func testAIModelVaultScannerDistinguishesExclusiveAndSharedAPFSBlocksAfterClone() throws {
        let root = try makeTempDir()
        guard AIModelVaultScanner.isAPFSVolume(atPath: root.path) else {
            throw XCTSkip("Temporary directory is not on an APFS volume.")
        }

        let modelDir = root.appendingPathComponent("vault", isDirectory: true)
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)

        let exclusiveFile = modelDir.appendingPathComponent("exclusive.gguf")
        let clonedFile = modelDir.appendingPathComponent("cloned.gguf")
        let untouchedFile = modelDir.appendingPathComponent("standalone.gguf")
        try writeDeterministicFile(at: exclusiveFile, sizeBytes: 1_200_000, seedByte: 0x61)
        try writeDeterministicFile(at: untouchedFile, sizeBytes: 1_200_000, seedByte: 0x62)

        let rc = exclusiveFile.path.withCString { src in
            clonedFile.path.withCString { dst in
                Darwin.clonefile(src, dst, UInt32(CLONE_NOFOLLOW))
            }
        }
        XCTAssertEqual(rc, 0)

        let scanner = AIModelVaultScanner(homeDirectory: root, customRoots: [modelDir])
        let report = scanner.scan()

        XCTAssertEqual(report.totalFileCount, 3)
        XCTAssertGreaterThan(report.totalSharedBlockBytes, 0)
        XCTAssertGreaterThan(report.totalExclusivePhysicalBytes, 0)
        XCTAssertEqual(report.totalExclusivePhysicalBytes + report.totalSharedBlockBytes, report.totalPhysicalBytes)
    }

    func testLLMTurboRestorePreservesFailedEntriesForRetryAndNeverDropsJournal() async throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let journalURL = root.appendingPathComponent("turbo-retry.json")
        let failingLauncher = MockLaunchDriver()
        failingLauncher.failingBundleIDs = ["com.example.flaky"]

        let coordinator = LLMTurboCoordinator(
            licenseGate: gate,
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            journalURL: journalURL,
            terminationDriver: MockTerminationDriver(),
            launchDriver: failingLauncher
        )

        _ = try coordinator.activateTurbo(
            backgroundApps: [
                LLMTurboBackgroundAppCandidate(
                    bundleIdentifier: "com.example.good",
                    displayName: "GoodApp",
                    bundleURL: URL(fileURLWithPath: "/Applications/GoodApp.app"),
                    pid: 6001,
                    physicalFootprintBytes: 1_000_000_000
                ),
                LLMTurboBackgroundAppCandidate(
                    bundleIdentifier: "com.example.flaky",
                    displayName: "FlakyApp",
                    bundleURL: URL(fileURLWithPath: "/Applications/FlakyApp.app"),
                    pid: 6002,
                    physicalFootprintBytes: 1_000_000_000
                )
            ]
        )

        // Remove license before restore; partial failure must keep only the failed app in journal.
        try store.remove()
        let firstRestore = try await coordinator.restoreLastTurboSession()
        XCTAssertEqual(firstRestore.restoredBundleIDs, ["com.example.good"])
        XCTAssertEqual(firstRestore.failedBundleIDs, ["com.example.flaky"])
        XCTAssertFalse(firstRestore.journalCleared)
        XCTAssertEqual(coordinator.currentRestoreJournal()?.terminatedApps.map(\.bundleIdentifier), ["com.example.flaky"])

        // Retry after launcher recovers clears journal cleanly.
        failingLauncher.failingBundleIDs = []
        let retryRestore = try await coordinator.restoreLastTurboSession()
        XCTAssertEqual(retryRestore.restoredBundleIDs, ["com.example.flaky"])
        XCTAssertTrue(retryRestore.journalCleared)
        XCTAssertNil(coordinator.currentRestoreJournal())
    }

    func testProValueLedgerStorePersists0600AndCapsRecentRunsAtMaximum30() throws {
        let root = try makeTempDir()
        let ledgerURL = root.appendingPathComponent("pro-value-ledger.json")
        let store = ProValueLedgerStore(fileURL: ledgerURL)

        _ = try store.recordCoWDeduplication(savedBytes: 5_000_000_000)
        _ = try store.recordThermalSteady(seconds: 7_200)

        for idx in 1...35 {
            let summary = ProAutopilotRunSummary(
                mode: ProAutopilotMode.dryRunAlert.rawValue,
                diskFreePercent: 18.0,
                trashedItemCount: 0,
                trashedBytes: 0,
                reapedOrphanCount: 0,
                summary: "Run #\(idx)"
            )
            _ = try store.recordAutopilotPass(summary: summary, trashedBytes: 100, reapedOrphans: 1)
        }

        XCTAssertEqual(try posixPermissions(of: ledgerURL), 0o600)
        let reloaded = ProValueLedgerStore(fileURL: ledgerURL).load()
        XCTAssertEqual(reloaded.cumulativeCoWDeduplicatedBytes, 5_000_000_000)
        XCTAssertEqual(reloaded.cumulativeAutopilotTrashedBytes, 3_500)
        XCTAssertEqual(reloaded.cumulativeOrphansReapedCount, 35)
        XCTAssertEqual(reloaded.cumulativeThermalSteadySeconds, 7_200)
        XCTAssertEqual(reloaded.recentAutopilotRuns.count, ProValueLedgerSnapshot.maximumRecentRuns)
        XCTAssertEqual(reloaded.recentAutopilotRuns.first?.summary, "Run #35")
    }

    func testSiliconBandwidthWeightHeuristicsAndChipPeakLookup() {
        XCTAssertEqual(SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: "Apple M4 Max"), 546.0)
        XCTAssertEqual(SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: "Apple M4 Pro"), 273.0)
        XCTAssertEqual(SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: "Apple M1"), 68.25)
        XCTAssertNil(SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: "Intel(R) Core(TM) i9"))

        let q4_32b = SiliconBandwidthCalculator.estimatedWeightBytes(fromModelIdentifier: "qwen2.5-32b-q4")
        let fp16_32b = SiliconBandwidthCalculator.estimatedWeightBytes(fromModelIdentifier: "qwen2.5-32b-fp16")
        let q8_7b = SiliconBandwidthCalculator.estimatedWeightBytes(fromModelIdentifier: "llama-3.1-7b-q8")

        XCTAssertGreaterThan(q4_32b, 15_000_000_000)
        XCTAssertGreaterThan(fp16_32b, q4_32b * 3)
        XCTAssertGreaterThan(q8_7b, 6_000_000_000)
        XCTAssertEqual(SiliconBandwidthCalculator.estimatedWeightBytes(fromModelIdentifier: "no-size-hint"), 0)
    }

    func testTeamPolicyPackRejectsMalformedJSONAndOutOfRangeADETolerance() {
        XCTAssertThrowsError(
            try ProTeamPolicyPack.decodeAndValidate(from: Data("{broken json".utf8))
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .invalidJSON)
        }

        XCTAssertThrowsError(
            try ProTeamPolicyPack(policyName: "TooLoose", adeRuleDriftTolerance: 101).validate()
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .adeDriftToleranceOutOfRange(101))
        }

        XCTAssertThrowsError(
            try ProTeamPolicyPack(policyName: "TooLong", coldBuildCacheRetentionDays: 400).validate()
        ) { error in
            XCTAssertEqual(error as? ProTeamPolicyValidationError, .retentionDaysOutOfRange(400))
        }
    }

    // MARK: - 7. Defense-in-Depth Hardening Regression Tests

    func testAPFSClonefileAbortsWhenCanonicalMutatedBeforeRename() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let vaultRoot = root.appendingPathComponent(".cache/huggingface/hub", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultRoot, withIntermediateDirectories: true)
        let payload = Data(repeating: 0x5A, count: 1_048_576 + 8_192)
        let canonical = vaultRoot.appendingPathComponent("canonical.gguf")
        let duplicate = vaultRoot.appendingPathComponent("duplicate.gguf")
        try payload.write(to: canonical)
        try payload.write(to: duplicate)

        let staleDate = Date().addingTimeInterval(-300)
        try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: canonical.path)
        try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: duplicate.path)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [vaultRoot],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json"),
            minimumQuiescentSeconds: 60,
            beforeRenameHook: { _ in
                // Concurrently mutate canonical before rename while leaving duplicate untouched.
                let mutated = Data(repeating: 0xA5, count: 1_048_576 + 8_192)
                try? mutated.write(to: canonical, options: [])
            }
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(canonicalFile: canonical, duplicateFiles: [duplicate])
        ) { error in
            XCTAssertEqual(error as? APFSModelCoWError, .toctouTargetModified)
        }
        // Original duplicate must remain intact.
        XCTAssertEqual(try Data(contentsOf: duplicate), payload)
    }

    func testAPFSClonefileBlocksActiveModelMatchedByModelIDWithoutModelPath() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        let hfModelDir = root.appendingPathComponent(
            ".cache/huggingface/hub/models--Qwen--Qwen2.5-32B/snapshots/main",
            isDirectory: true
        )
        let lmDir = root.appendingPathComponent(".lmstudio/models/Qwen/Qwen2.5-32B", isDirectory: true)
        try FileManager.default.createDirectory(at: hfModelDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lmDir, withIntermediateDirectories: true)

        let payload = Data(repeating: 0x3C, count: 1_048_576 + 4_096)
        let canonical = hfModelDir.appendingPathComponent("model.safetensors")
        let duplicate = lmDir.appendingPathComponent("model.safetensors")
        try payload.write(to: canonical)
        try payload.write(to: duplicate)

        let staleDate = Date().addingTimeInterval(-300)
        try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: canonical.path)
        try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: duplicate.path)

        let deduplicator = APFSModelCoWDeduplicator(
            licenseGate: gate,
            homeDirectory: root,
            allowedRoots: [
                root.appendingPathComponent(".cache/huggingface/hub", isDirectory: true),
                root.appendingPathComponent(".lmstudio/models", isDirectory: true)
            ],
            valueLedgerStore: ProValueLedgerStore(fileURL: root.appendingPathComponent("value.json")),
            dedupLedgerURL: root.appendingPathComponent("cow.json"),
            minimumQuiescentSeconds: 60
        )

        let activeByModelIDOnly = ActiveLocalModelDescriptor(
            platform: .omlx,
            runtimeID: "omlx:local",
            modelID: "Qwen/Qwen2.5-32B",
            modelPath: nil
        )

        XCTAssertThrowsError(
            try deduplicator.deduplicateGroup(
                canonicalFile: canonical,
                duplicateFiles: [duplicate],
                activeModelDescriptors: [activeByModelIDOnly]
            )
        ) { error in
            guard case APFSModelCoWError.activeModelPathProtected = error else {
                XCTFail("Expected activeModelPathProtected, got \(error)")
                return
            }
        }
    }

    func testWeeklyReportJSONSchemaSurvivesShortHostnamesLikeProRigNotes() throws {
        let root = try makeTempDir()
        let (store, gate) = makeGate(in: root)
        _ = try store.activate(makeCN1(tier: "founding_pro"))

        // Short hostnames that collide with JSON schema keys (`pro`, `rig`, `notes`, `language`).
        let context = ProRedactionContext(
            username: "dev",
            hostNames: ["pro", "rig", "notes", "pro.local"]
        )
        let input = makeSampleReportInput(
            overview: gate.currentOverview(),
            notes: ["Checked host pro.local and /Users/dev/work"]
        )

        let output = ProWeeklyReportBuilder.build(input: input, language: .en, redactionContext: context)
        let decoded = try JSONSerialization.jsonObject(with: output.jsonData) as? [String: Any]
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?["schemaVersion"] as? Int, 1)
        XCTAssertEqual(decoded?["licenseTier"] as? String, "founding_pro")
        XCTAssertNotNil(decoded?["rigCard"] as? [String: Any])
        let notes = decoded?["notes"] as? [String] ?? []
        XCTAssertEqual(notes.count, 1)
        XCTAssertFalse(notes[0].contains("/Users/dev"))
        XCTAssertFalse(notes[0].contains("pro.local"))
        XCTAssertTrue(notes[0].contains(ProPrivacyRedactor.hostPlaceholder))
    }

    func testPrivacyRedactorStripsMultiTrailingSegmentCompressedIPv6() {
        let sample = "Internal hosts fd00::1:2 and 2001:db8::8a2e:370:7334 and ::1 reached."
        let redacted = ProPrivacyRedactor.redact(
            sample,
            context: ProRedactionContext(username: nil, hostNames: [])
        )
        XCTAssertFalse(redacted.contains("fd00::1:2"))
        XCTAssertFalse(redacted.contains("2001:db8::8a2e:370:7334"))
        XCTAssertFalse(redacted.contains("::1"))
        XCTAssertEqual(
            redacted.components(separatedBy: ProPrivacyRedactor.ipPlaceholder).count - 1,
            3
        )
    }

    func testWorkspaceAppLaunchDriverRejectsSymlinkAndMismatchedBundleID() throws {
        let root = try makeTempDir()
        let appURL = root.appendingPathComponent("Sample.app", isDirectory: true)
        let contentsDir = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsDir, withIntermediateDirectories: true)

        let infoPlist: [String: Any] = [
            "CFBundleIdentifier": "com.example.actual-app",
            "CFBundleName": "Sample",
            "CFBundlePackageType": "APPL"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: infoPlist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))

        // Exact match succeeds validation.
        XCTAssertNoThrow(
            try WorkspaceAppLaunchDriver.validateBundleForLaunch(
                at: appURL,
                expectedBundleIdentifier: "com.example.actual-app"
            )
        )

        // Mismatched bundle identifier is rejected.
        XCTAssertThrowsError(
            try WorkspaceAppLaunchDriver.validateBundleForLaunch(
                at: appURL,
                expectedBundleIdentifier: "com.example.other-app"
            )
        ) { error in
            XCTAssertEqual(
                error as? WorkspaceAppLaunchError,
                .bundleIdentifierMismatch(expected: "com.example.other-app", actual: "com.example.actual-app")
            )
        }

        // Symlinked bundle path is rejected.
        let symlinkURL = root.appendingPathComponent("Symlink.app")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: appURL)
        XCTAssertThrowsError(
            try WorkspaceAppLaunchDriver.validateBundleForLaunch(
                at: symlinkURL,
                expectedBundleIdentifier: "com.example.actual-app"
            )
        ) { error in
            XCTAssertEqual(error as? WorkspaceAppLaunchError, .symlinkRejected("Symlink.app"))
        }
    }

    // MARK: - Helpers

    private func makeSampleReportInput(
        overview: ProLicenseOverview,
        notes: [String] = []
    ) -> ProWeeklyReportInput {
        let giB = UnifiedMemorySandboxCalculator.giB
        let memory = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 64 * giB,
            wiredBytes: 6 * giB,
            compressedBytes: 2 * giB,
            processes: [
                MemorySandboxProcessInput(pid: 2001, name: "ollama", physicalFootprintBytes: 20 * giB)
            ]
        )
        let guardRec = WiredVRAMGuardProbe.evaluate(totalPhysicalBytes: 64 * giB, currentWiredLimitMB: nil)
        let bw = SiliconBandwidthCalculator.snapshot(
            delta: MemoryBandwidthCounterDelta(
                readBytes: 180_000_000_000,
                writeBytes: 40_000_000_000,
                intervalSeconds: 1.0
            ),
            chipBrand: "Apple M4 Max"
        )
        return ProWeeklyReportInput(
            chipLabel: "Apple M4 Max",
            licenseOverview: overview,
            memorySandbox: memory,
            bandwidthSnapshot: bw,
            wiredVRAMGuard: guardRec,
            valueLedger: ProValueLedgerSnapshot(
                cumulativeCoWDeduplicatedBytes: 10 * giB,
                cumulativeAutopilotTrashedBytes: 2 * giB,
                cumulativeOrphansReapedCount: 4,
                cumulativeThermalSteadySeconds: 3_600
            ),
            notes: notes
        )
    }
}

// MARK: - Deterministic Test Doubles

private final class MockTerminationDriver: AppTerminationDriver, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var terminatedBundleIDs: [String] = []
    var shouldSucceed: Bool = true

    func terminateGracefully(pid: Int32, bundleIdentifier: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard shouldSucceed else { return false }
        terminatedBundleIDs.append(bundleIdentifier)
        return true
    }
}

private final class MockLaunchDriver: AppLaunchDriver, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var launchedBundleIDs: [String] = []
    var failingBundleIDs: Set<String> = []

    func launchApplication(at bundleURL: URL, bundleIdentifier: String) async throws {
        let shouldFail = lock.withLock { () -> Bool in
            let fail = failingBundleIDs.contains(bundleIdentifier)
            if !fail {
                launchedBundleIDs.append(bundleIdentifier)
            }
            return fail
        }
        if shouldFail {
            throw NSError(domain: "com.example.mock-launch", code: 1)
        }
    }
}

private final class MockReaperState: @unchecked Sendable {
    private let lock = NSLock()
    private let pid: Int32
    private let startSeconds: UInt64
    private var alive = true
    private(set) var recordedSignals: [Int32] = []

    init(pid: Int32, startSeconds: UInt64) {
        self.pid = pid
        self.startSeconds = startSeconds
    }

    func lookup(_ queriedPID: Int32) -> OrphanProcessLiveIdentity? {
        lock.lock()
        defer { lock.unlock() }
        guard alive, queriedPID == pid else { return nil }
        return OrphanProcessLiveIdentity(
            pid: pid,
            parentPID: 1,
            ownerUserID: UInt32(getuid()),
            startSeconds: startSeconds,
            processName: "mcp-orphan-worker",
            executablePath: "/usr/local/bin/node"
        )
    }

    func signal(pid targetPID: Int32, sig: Int32) -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        guard targetPID == pid else { return ESRCH }
        recordedSignals.append(sig)
        if sig == SIGTERM {
            alive = false
        }
        return 0
    }
}

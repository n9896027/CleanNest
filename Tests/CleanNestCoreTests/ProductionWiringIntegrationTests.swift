@testable import CleanNest
@testable import CleanNestCore
@testable import CleanNestMutation
@testable import CleanNestThermalContract
import CryptoKit
import XCTest

final class ProductionWiringIntegrationTests: XCTestCase {
    private var isolatedSuites: [String] = []
    private var tempDirectories: [URL] = []

    override func tearDown() {
        for suite in isolatedSuites {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        isolatedSuites.removeAll()
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
        super.tearDown()
    }

    private func makeIsolatedDefaults() -> UserDefaults {
        let suite = "com.cleannest.tests.wiring.\(UUID().uuidString)"
        isolatedSuites.append(suite)
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makeTempDirectory() throws -> URL {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
        let dir = base.appendingPathComponent("cleannest-wiring-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir
    }

    private func makeProLicenseGate(in directory: URL, tier: ProLicenseTier = .foundingPro) throws -> ProLicenseGate {
        let signingKey = Curve25519.Signing.PrivateKey()
        let verifier = try CN1LicenseVerifier(publicKeyRawBytes: signingKey.publicKey.rawRepresentation)
        let store = CN1LicenseStore(directory: directory, verifier: verifier)
        let seats = tier == .teamPack ? 5 : 1
        let payload = """
        {"v":1,"product":"cleannest","tier":"\(tier.rawValue)","seats":\(seats),"lic_id":"lic_wiring_test","issued_at":"2026-06-01T00:00:00Z"}
        """
        let segment = CN1LicenseVerifier.encodeBase64URL(Data(payload.utf8))
        let signature = try signingKey.signature(for: Data(segment.utf8))
        let token = "CN1.\(segment).\(CN1LicenseVerifier.encodeBase64URL(signature))"
        _ = try store.activate(token)
        return ProLicenseGate(licenseStore: store)
    }

    private func makeSampleOrphanNode(pid: Int32 = 42_100) -> AgentProcessNode {
        AgentProcessNode(
            pid: pid,
            parentPID: 1,
            processGroupID: pid,
            ownerUserID: getuid(),
            startSeconds: 1_700_000_100,
            startMicroseconds: 123,
            name: "playwright",
            displayName: "Playwright Worker",
            executablePath: "/tmp/playwright",
            executablePathFingerprint: AgentProcessPathFingerprint.sha256("/tmp/playwright"),
            role: .headlessBrowser,
            disposition: .orphanedCandidate,
            matchedSignature: "playwright",
            redactedCommandSummary: "playwright --headless",
            physicalFootprintBytes: 300 * 1_048_576,
            ageSeconds: 120,
            reason: "Parent exited",
            terminationImpact: "Safe to terminate idle orphan"
        )
    }

    // MARK: - 1. Autopilot Read-Only Preview & Independent Process Exit Confirmation

    @MainActor
    func testAppStoreAutopilotCheckNowIsStrictlyZeroMutationPreview() async {
        let defaults = makeIsolatedDefaults()
        let store = AppStore(settings: defaults, demoModeOverride: true)
        store.thermalLicenseTierKey = "创始专业版"
        store.syncProLicenseOverviewFromThermalState()

        // Configure aggressive execution mode in effective policy to verify manual check STILL stays preview-only.
        store.setProAutopilotMode(.trashColdBuildCaches)
        store.setProAutopilotDiskThresholdPercent(25)
        store.setProAutopilotOrphanReapEnabled(true)
        store.setProAutopilotOrphanExitConfirmed(true)
        XCTAssertTrue(store.confirmApplyProAutopilotDraft())

        await store.runProAutopilotCheckNow()

        let result = store.proLastAutopilotResult
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.mode, .dryRunAlert)
        XCTAssertEqual(result?.trashedColdCacheCount, 0)
        XCTAssertEqual(result?.trashedBytes, 0)
        XCTAssertEqual(result?.reapedOrphanCount, 0)
        XCTAssertFalse(result?.ledgerRecordPersisted ?? true)
        XCTAssertGreaterThan(store.proAutopilotDraftController.pendingPreviewActionCount, 0)
    }

    func testAutopilotServiceFailClosedOnMissingOrphanConfirmationAndLedgerFailure() async throws {
        let tempDir = try makeTempDirectory().resolvingSymlinksInPath().standardizedFileURL
        let gate = try makeProLicenseGate(in: tempDir)
        let workspaceRoot = tempDir.appendingPathComponent("Projects", isDirectory: true)
        let projectDir = workspaceRoot.appendingPathComponent("DemoApp", isDirectory: true)
        let cacheDir = projectDir.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try Data("// swift-tools-version: 5.9\n".utf8).write(to: projectDir.appendingPathComponent("Package.swift"))
        try Data("cache-payload".utf8).write(to: cacheDir.appendingPathComponent("artifact.o"))

        let now = Date()
        let staleDate = now.addingTimeInterval(-86_400 * 30)
        try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: cacheDir.path)

        let staleCandidate = CleanupCandidate(
            name: "DemoApp/.build",
            url: cacheDir,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: staleDate,
            isRecommended: true,
            detail: "Stale Swift build artifact",
            fileIdentity: try CleanupFileIdentity.captureDirectory(at: cacheDir),
            projectArtifactEvidence: ProjectArtifactEvidence(
                workspaceRoot: workspaceRoot,
                projectRoot: projectDir,
                projectName: "DemoApp",
                ecosystem: .swift,
                manifestFilename: "Package.swift",
                artifactDirectoryName: ".build",
                newestSourceModifiedAt: staleDate,
                inactiveDays: 30,
                gitStatus: .clean,
                isGitWorktree: false
            )
        )

        final class SignalCounter: @unchecked Sendable {
            private let lock = NSLock()
            private(set) var count = 0
            func increment() {
                lock.lock()
                count += 1
                lock.unlock()
            }
        }
        let signals = SignalCounter()
        let orphan = makeSampleOrphanNode()
        let liveIdentity = OrphanProcessLiveIdentity(
            pid: orphan.pid,
            parentPID: 1,
            ownerUserID: orphan.ownerUserID,
            startSeconds: orphan.startSeconds,
            startMicroseconds: orphan.startMicroseconds,
            processName: orphan.name,
            executablePath: "/tmp/playwright",
            hasControllingTTY: false,
            hasActiveParentPipe: false
        )
        let mockReaper = OrphanProcessReaper(
            currentUserID: orphan.ownerUserID,
            currentProcessID: 99_999,
            protectedAncestorPIDs: [0, 1],
            homeDirectory: tempDir.path,
            liveProcessLookup: { _ in liveIdentity },
            signalSender: { _, _ in
                signals.increment()
                return 0
            },
            sleepHandler: { _ in }
        )

        let trashDir = tempDir.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        let testPolicy = SafePathPolicy(homeDirectory: tempDir, optedInWorkspaceRoots: [workspaceRoot])
        let trashService = TrashService(
            policy: testPolicy,
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "")
            },
            cleanupRecycler: { source in
                let dst = trashDir.appendingPathComponent("\(source.lastPathComponent)-\(UUID().uuidString)")
                try FileManager.default.moveItem(at: source, to: dst)
                return dst
            }
        )

        // Point cleanup ledger to a directory path so atomic write fails deterministically.
        let unwritableLedgerDir = tempDir.appendingPathComponent("ledger-is-a-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: unwritableLedgerDir, withIntermediateDirectories: true)
        let valueLedger = ProValueLedgerStore(fileURL: tempDir.appendingPathComponent("pro-value.json"))

        let service = ProAutopilotAndPolicyService(
            licenseGate: gate,
            trashService: trashService,
            orphanReaper: mockReaper,
            valueLedgerStore: valueLedger,
            cleanupLedgerURL: unwritableLedgerDir,
            trashDirectory: trashDir,
            now: { now }
        )

        let policy = ProTeamPolicyPack(
            policyName: "Test Policy",
            diskFreeThresholdPercent: 20,
            coldBuildCacheRetentionDays: 14,
            orphanAgentAutoReapEnabled: true,
            defaultThermalPreset: .strong,
            adeRuleDriftTolerance: 5
        )

        // 1. previewOnly == true must mutate ZERO files and send ZERO process signals.
        let previewResult = try await service.runAutopilotPass(
            ProAutopilotPassInput(
                mode: .trashColdBuildCaches,
                diskFreePercent: 5.0,
                diskFreeBytesBefore: 100_000,
                policy: policy,
                coldBuildCacheCandidates: [staleCandidate],
                orphanCandidates: [orphan],
                previewOnly: true,
                orphanExitExplicitlyConfirmed: true
            )
        )
        XCTAssertEqual(previewResult.trashedColdCacheCount, 0)
        XCTAssertEqual(previewResult.reapedOrphanCount, 0)
        XCTAssertEqual(signals.count, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cacheDir.path))

        // 2. Execution mode with orphanExitExplicitlyConfirmed == nil MUST fail-closed for processes,
        //    and ledger persistence failure must NOT produce a false restore link or promise.
        let execResult = try await service.runAutopilotPass(
            ProAutopilotPassInput(
                mode: .trashColdBuildCaches,
                diskFreePercent: 5.0,
                diskFreeBytesBefore: 100_000,
                policy: policy,
                coldBuildCacheCandidates: [staleCandidate],
                orphanCandidates: [orphan],
                previewOnly: false,
                orphanExitExplicitlyConfirmed: nil
            )
        )
        XCTAssertEqual(signals.count, 0, "Disk threshold or single toggle must NEVER authorize orphan exit without independent confirmation")
        XCTAssertEqual(execResult.reapedOrphanCount, 0)
        XCTAssertEqual(execResult.trashedColdCacheCount, 1)
        XCTAssertFalse(execResult.ledgerRecordPersisted)
        XCTAssertTrue(execResult.summary.contains("恢复账本写入失败"))

        let persistedLedger = valueLedger.load()
        let latestRun = try XCTUnwrap(persistedLedger.recentAutopilotRuns.first)
        XCTAssertNil(latestRun.executionRecordID)
        if let rec = execResult.executionRecord {
            let link = UnifiedHistoryAggregator.resolveAutopilotLedgerLink(
                run: latestRun,
                cleanupRecords: [rec]
            )
            if case .notRecordedInLedger = link {
                // Expected: exact executionRecordID is absent because persistence failed.
            } else {
                XCTFail("Expected unpersisted autopilot run to stay unlinked, got \(link)")
            }
        }
    }

    // MARK: - 2. Draft Isolation, Two-Step Team Policy Staging & License Transition

    @MainActor
    func testAppStoreDraftIsolationTeamStagingAndLicenseRevocation() {
        let defaults = makeIsolatedDefaults()
        let store = AppStore(settings: defaults, demoModeOverride: false)
        store.proLicenseOverview = ProLicenseOverview(tier: .unlicensed, seats: 0, maskedLicenseID: nil, issuedAt: nil)
        store.proAutopilotDraftController.handleLicenseTransition(isProUnlocked: false, tier: .unlicensed)

        // Unlicensed preview edits MUST remain draft-only and never overwrite effective or UserDefaults.
        let initialEffective = store.proAutopilotDraftController.effective
        store.setProAutopilotMode(.trashColdBuildCaches)
        store.setProAutopilotDiskThresholdPercent(24)
        store.setProAutopilotRetentionDays(30)
        store.setProAutopilotOrphanReapEnabled(true)
        store.setProAutopilotOrphanExitConfirmed(true)
        XCTAssertEqual(store.proAutopilotDraftController.effective, initialEffective)
        XCTAssertNil(defaults.object(forKey: "proAutopilotDiskThresholdPercent"))
        XCTAssertFalse(store.confirmApplyProAutopilotDraft())

        // Discarding draft restores bound UI fields to effective baseline.
        store.discardProAutopilotDraft()
        XCTAssertEqual(store.proAutopilotDiskThresholdPercent, initialEffective.diskPolicy.diskFreeThresholdPercent)
        XCTAssertEqual(store.proAutopilotMode, initialEffective.diskPolicy.mode)

        // Personal Pro cannot stage Team Policy Pack; Team Pack stages diff without mutating effective until confirmed.
        let demoStore = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: true)
        demoStore.thermalLicenseTierKey = "创始专业版"
        demoStore.syncProLicenseOverviewFromThermalState()
        let teamPack = ProTeamPolicyPack(
            policyName: "Studio Fleet Policy",
            diskFreeThresholdPercent: 22,
            coldBuildCacheRetentionDays: 21,
            orphanAgentAutoReapEnabled: false,
            defaultThermalPreset: .balanced,
            adeRuleDriftTolerance: 3
        )
        XCTAssertFalse(demoStore.stageTeamPolicyPackForReview(teamPack))

        demoStore.thermalLicenseTierKey = "团队席位"
        demoStore.syncProLicenseOverviewFromThermalState()
        XCTAssertTrue(demoStore.stageTeamPolicyPackForReview(teamPack))
        XCTAssertNotNil(demoStore.proAutopilotDraftController.stagedTeamImport)
        XCTAssertNotEqual(demoStore.currentLocalTeamPolicyPack.diskFreeThresholdPercent, 22)

        // Cancel import leaves effective untouched.
        demoStore.cancelStagedTeamPolicyImport()
        XCTAssertNil(demoStore.proAutopilotDraftController.stagedTeamImport)
        XCTAssertNotEqual(demoStore.currentLocalTeamPolicyPack.diskFreeThresholdPercent, 22)

        // Confirm import aligns effective policy.
        XCTAssertTrue(demoStore.stageTeamPolicyPackForReview(teamPack))
        XCTAssertTrue(demoStore.confirmStagedTeamPolicyImport())
        XCTAssertEqual(demoStore.currentLocalTeamPolicyPack.diskFreeThresholdPercent, 22)

        // License revocation clears staged team pack, pending preview actions, and disables autopilot.
        demoStore.proAutopilotDraftController.recordPreviewActions(count: 5)
        demoStore.thermalLicenseTierKey = "未激活"
        demoStore.syncProLicenseOverviewFromThermalState()
        XCTAssertEqual(demoStore.proAutopilotDraftController.pendingPreviewActionCount, 0)
        XCTAssertNil(demoStore.proAutopilotDraftController.stagedTeamImport)
        XCTAssertFalse(demoStore.proAutopilotEnabled)
        XCTAssertFalse(demoStore.proAutopilotOrphanExitConfirmed)
    }

    // MARK: - 3. ConfirmedExecutionPlan Fail-Closed, Manual Selection Preservation & Single Recovery Promise

    @MainActor
    func testConfirmedPlanGuardsManualSelectionPreservationAndSingleRecoveryPromise() async throws {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        let now = Date()
        let manualCandidate = CleanupCandidate(
            id: "manual-only",
            name: "Manual.dmg",
            url: URL(fileURLWithPath: "/tmp/nonexistent-manual.dmg"),
            kind: .installer,
            allocatedBytes: 10_000,
            modifiedAt: now,
            isRecommended: false,
            detail: "Manual pick"
        )
        let recommendedCandidate = CleanupCandidate(
            id: "rec-only",
            name: "Cache",
            url: URL(fileURLWithPath: "/tmp/nonexistent-cache"),
            kind: .developer,
            allocatedBytes: 20_000,
            modifiedAt: now,
            isRecommended: true,
            detail: "Recommended"
        )
        store.cleanupCandidates = [manualCandidate, recommendedCandidate]
        store.selectedCleanupIDs = [manualCandidate.id]

        // Out-of-plan target ID fails closed with zero execution.
        let plan = store.makeConfirmedCleanupPlan(for: [recommendedCandidate], now: now)
        let rejected = await store.executeConfirmedCleanup(
            candidates: [recommendedCandidate],
            plan: plan,
            requestedTargetIDs: ["rogue-outside-plan"],
            confirmed: true,
            preserveManualSelection: true,
            now: now
        )
        XCTAssertNil(rejected)
        XCTAssertEqual(store.selectedCleanupIDs, [manualCandidate.id])

        // Cancelled confirmation executes zero items.
        let cancelled = await store.executeConfirmedCleanup(
            candidates: [recommendedCandidate],
            plan: plan,
            requestedTargetIDs: [recommendedCandidate.id],
            confirmed: false,
            preserveManualSelection: true,
            now: now
        )
        XCTAssertEqual(cancelled?.totalPlannedCount, 0)
        XCTAssertEqual(store.selectedCleanupIDs, [manualCandidate.id])

        // Orphan reap rejects out-of-plan ID fail-closed.
        let orphan = makeSampleOrphanNode()
        let orphanPlan = store.makeConfirmedOrphanProcessPlan(for: [orphan], now: now)
        let rejectedOrphan = await store.executeConfirmedOrphanProcessReap(
            targets: [orphan],
            plan: orphanPlan,
            requestedTargetIDs: ["rogue-pid"],
            confirmed: true,
            allowForceKill: false,
            now: now
        )
        XCTAssertNil(rejectedOrphan)

        // Single recovery promise rejects mixing Trash moves with irreversible CLI commands.
        let mixedToolsAllowed = await store.executeConfirmedIrreversibleDeveloperTools(
            containerActions: [.trashCoreSimulatorCaches, .pruneDockerBuildCache],
            nativeTools: [],
            confirmed: true
        )
        XCTAssertFalse(mixedToolsAllowed)
        XCTAssertTrue(store.spaceAdvisorFeedbackIsWarning)

        // Safe all-in-one plan preserves manual selection when no recommended items are present
        // and records split UnifiedSpaceMetricsSummary.
        store.cleanupCandidates = [manualCandidate]
        store.selectedCleanupIDs = [manualCandidate.id]
        await store.executeSafeAllInOnePlan(SpaceSavingSafeCleanupPlan(readyNativeTools: [.homebrew]))
        XCTAssertEqual(store.selectedCleanupIDs, [manualCandidate.id])
        XCTAssertNotNil(store.lastSpaceMetricsSummary)
        XCTAssertTrue(store.spaceAdvisorFeedbackMessage?.contains("不可逆外部命令") == true)
    }

    // MARK: - 4. Pro Turbo SelectionDraftController Single Source of Truth

    @MainActor
    func testProTurboSelectionClearReselectAndRefreshPreservation() {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: true)
        let orphanA = makeSampleOrphanNode(pid: 50_001)
        let orphanB = makeSampleOrphanNode(pid: 50_002)
        let sandbox = UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: 32 * 1_073_741_824,
            wiredBytes: 4 * 1_073_741_824,
            compressedBytes: 2 * 1_073_741_824,
            processSnapshots: [],
            systemUsedBytes: 12 * 1_073_741_824
        )
        let plan = LLMTurboPlanner.buildPlan(
            memorySnapshot: sandbox,
            activeModels: [],
            orphanCandidates: [orphanA, orphanB],
            backgroundAppCandidates: []
        )
        store.proTurboPlan = plan
        store.reconcileProTurboSelectionDrafts(for: plan)

        // Initial refresh does not force-select anything, while populating suggestions.
        XCTAssertTrue(store.proSelectedOrphanIDs.isEmpty)
        XCTAssertEqual(store.proSuggestedOrphanIDs, [orphanA.id, orphanB.id])

        // Clear -> manually select one item -> refresh MUST keep that manual item selected.
        store.clearProTurboSelection()
        store.toggleProTurboOrphan(id: orphanA.id)
        XCTAssertEqual(store.proSelectedOrphanIDs, [orphanA.id])
        store.reconcileProTurboSelectionDrafts(for: plan)
        XCTAssertEqual(store.proSelectedOrphanIDs, [orphanA.id])

        // Manually uncheck the last item -> refresh MUST stay empty (never auto-reselect).
        store.toggleProTurboOrphan(id: orphanA.id)
        XCTAssertTrue(store.proSelectedOrphanIDs.isEmpty)
        store.reconcileProTurboSelectionDrafts(for: plan)
        XCTAssertTrue(store.proSelectedOrphanIDs.isEmpty)

        // Explicit "Select Suggested" applies suggestions cleanly.
        store.selectSuggestedProTurboTargets()
        XCTAssertEqual(store.proSelectedOrphanIDs, [orphanA.id, orphanB.id])
    }

    // MARK: - 5. Orphan Reaper Pending Verification Status Alignment

    func testOrphanReaperStillRunningMapsToPartialOutcomeWithUnifiedDenominator() throws {
        let tempDir = try makeTempDirectory()
        let orphan = makeSampleOrphanNode(pid: 51_000)
        let liveIdentity = OrphanProcessLiveIdentity(
            pid: orphan.pid,
            parentPID: 1,
            ownerUserID: orphan.ownerUserID,
            startSeconds: orphan.startSeconds,
            startMicroseconds: orphan.startMicroseconds,
            processName: orphan.name,
            executablePath: "/tmp/playwright",
            hasControllingTTY: false,
            hasActiveParentPipe: false
        )
        let reaper = OrphanProcessReaper(
            currentUserID: orphan.ownerUserID,
            currentProcessID: 99_999,
            protectedAncestorPIDs: [0, 1],
            homeDirectory: tempDir.path,
            liveProcessLookup: { _ in liveIdentity },
            signalSender: { _, _ in 0 },
            sleepHandler: { _ in }
        )

        let batch = reaper.reap(nodes: [orphan], allowForceKill: false)
        XCTAssertEqual(batch.results.count, 1)
        XCTAssertEqual(batch.results[0].outcome, .stillRunning)
        XCTAssertEqual(batch.activityEntry.outcome, .partial)
        XCTAssertEqual(batch.activityEntry.affectedItems, 1)
    }

    // MARK: - 6. History Suppression, Capsule Occlusion Sampling Gate & Factory Reset

    @MainActor
    func testHistoryScanSuppressionCapsuleOcclusionAndResetDisablesAutopilot() async {
        let defaults = makeIsolatedDefaults()
        let store = AppStore(settings: defaults, demoModeOverride: false)

        // History suppression skips automatic page scan once and resets itself.
        store.suppressNextAutomaticScanForHistory = true
        await store.activatePage(.portRadar)
        XCTAssertFalse(store.suppressNextAutomaticScanForHistory)
        XCTAssertEqual(store.activeLifecyclePage, .portRadar)

        // Capsule occlusion stops high-frequency bandwidth sampling when main window is hidden.
        store.isMainWindowVisible = false
        store.proFloatingHUDEnabled = true
        store.updateTelemetrySurfaceVisibility(.hidden, for: .mainWindowProWorkbench)
        store.updateTelemetrySurfaceVisibility(.visibleUnoccluded, for: .proFloatingCapsule)
        XCTAssertTrue(store.telemetryVisibilityCoordinator.requiresHighFrequencyBandwidthSampling)

        store.updateTelemetrySurfaceVisibility(.occluded, for: .proFloatingCapsule)
        XCTAssertFalse(store.telemetryVisibilityCoordinator.requiresHighFrequencyBandwidthSampling)
        XCTAssertNil(store.proBandwidthSamplingTask)

        // Factory reset stops and clears Autopilot state and persisted defaults.
        store.proAutopilotEnabled = true
        store.proAutopilotOrphanExitConfirmed = true
        defaults.set(true, forKey: "proAutopilotEnabled")
        defaults.set(true, forKey: "proAutopilotOrphanExitConfirmed")
        await store.resetPreferencesToSafeDefaults()
        XCTAssertFalse(store.proAutopilotEnabled)
        XCTAssertFalse(store.proAutopilotOrphanExitConfirmed)
        XCTAssertNil(store.proAutopilotBackgroundTask)
        XCTAssertFalse(store.proAutopilotDraftController.effective.diskPolicy.enabled)
        XCTAssertNil(defaults.object(forKey: "proAutopilotEnabled"))
        XCTAssertNil(defaults.object(forKey: "proAutopilotOrphanExitConfirmed"))
    }

    // MARK: - 7. Trilingual Localization Coverage for All Contract Display Keys

    func testAllContractDisplayTitleKeysExistInTrilingualCatalog() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repoRoot.appendingPathComponent("Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])

        var requiredKeys: [String] = []
        requiredKeys.append(contentsOf: CleanNestTargetWorkspace.allCases.map(\.displayTitleKey))
        requiredKeys.append(contentsOf: CleanNestRouteDestination.allCases.map(\.displayTitleKey))
        requiredKeys.append(contentsOf: CleanNestTargetSettingsSection.allCases.map(\.displayTitleKey))
        requiredKeys.append(contentsOf: ProWorkbenchSegment.allCases.map(\.displayTitleKey))
        requiredKeys.append(contentsOf: DataClearScopeDomain.allCases.map(\.displayTitleKey))

        for key in Set(requiredKeys) {
            let entry = try XCTUnwrap(strings[key], "Missing catalog key: \(key)")
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]])
            for lang in ["en", "zh-Hant"] {
                let unit = try XCTUnwrap(localizations[lang]?["stringUnit"] as? [String: Any], "Missing \(lang) for \(key)")
                let value = try XCTUnwrap(unit["value"] as? String)
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty \(lang) for \(key)")
            }
        }
    }
}

import CleanNestCore
import CleanNestMutation
import XCTest

final class ExecutionPlanAndSafetyContractTests: XCTestCase {
    func testSelectionDraftControllerPreservesExplicitClearAcrossRefreshes() {
        var controller = SelectionDraftController<String>()
        controller.reconcileRefresh(validIDs: ["a", "b", "c"], suggestedIDs: ["a", "b"])
        XCTAssertTrue(controller.selectedIDs.isEmpty)
        XCTAssertEqual(controller.suggestedIDs, ["a", "b"])

        controller.applySuggestions()
        XCTAssertEqual(controller.selectedIDs, ["a", "b"])

        controller.clearSelection()
        XCTAssertTrue(controller.selectedIDs.isEmpty)
        XCTAssertTrue(controller.userExplicitlyCleared)

        // Subsequent refreshes must NEVER re-populate an explicitly cleared selection.
        controller.reconcileRefresh(validIDs: ["a", "b", "d"], suggestedIDs: ["a", "b", "d"])
        XCTAssertTrue(controller.selectedIDs.isEmpty)
        XCTAssertEqual(controller.suggestedIDs, ["a", "b", "d"])
    }

    func testSessionReplayBoundaryBlocksRestorePromiseWhenJournalWriteFails() {
        let persistedBoundary = SessionReplayBoundary(
            journalPersisted: true,
            recordedApplicationBundleIDs: ["com.example.App"]
        )
        XCTAssertTrue(persistedBoundary.reopensEligibleApplicationsOnly)
        XCTAssertFalse(persistedBoundary.restoresOpenDocuments)
        XCTAssertFalse(persistedBoundary.restoresTerminatedProcesses)
        XCTAssertTrue(persistedBoundary.canPromiseOneClickRestore)

        let failedJournalBoundary = SessionReplayBoundary(
            journalPersisted: false,
            recordedApplicationBundleIDs: ["com.example.App"]
        )
        XCTAssertFalse(failedJournalBoundary.canPromiseOneClickRestore)
    }

    func testAutopilotDecisionMatrixCoversAllThresholdModeAndProcessSwitchCombinations() {
        let levels: [(Double, DiskThresholdRelation)] = [
            (25.0, .aboveThreshold),
            (15.0, .atThreshold),
            (8.0, .belowThreshold)
        ]
        let modes: [ProAutopilotMode] = [.dryRunAlert, .trashColdBuildCaches]
        let processFlags: [Bool] = [false, true]

        for (freePercent, expectedRelation) in levels {
            for mode in modes {
                for processAuthorized in processFlags {
                    let diskPolicy = DiskCleanupAutomationPolicy(
                        enabled: true,
                        mode: mode,
                        diskFreeThresholdPercent: 15,
                        coldBuildCacheRetentionDays: 14
                    )
                    let processPolicy = BackgroundProcessAutomationPolicy(
                        gentleOrphanExitAuthorized: processAuthorized,
                        userExplicitlyConfirmedAutoExit: processAuthorized
                    )

                    // Forced preview ALWAYS mutates zero files and zero processes.
                    let preview = AutopilotDecisionMatrix.evaluate(
                        diskFreePercent: freePercent,
                        diskPolicy: diskPolicy,
                        processPolicy: processPolicy,
                        eligibleColdCacheCount: 3,
                        eligibleOrphanCount: 2,
                        previewOnly: true
                    )
                    XCTAssertEqual(preview.diskThresholdRelation, expectedRelation)
                    XCTAssertFalse(preview.willMutateAnything)
                    XCTAssertEqual(preview.plannedColdCacheCount, 0)
                    XCTAssertEqual(preview.plannedOrphanExitCount, 0)
                    XCTAssertFalse(preview.allowForceKill)

                    // Standard evaluation separates disk trigger from independent process exit authorization.
                    let decision = AutopilotDecisionMatrix.evaluate(
                        diskFreePercent: freePercent,
                        diskPolicy: diskPolicy,
                        processPolicy: processPolicy,
                        eligibleColdCacheCount: 3,
                        eligibleOrphanCount: 2,
                        previewOnly: false
                    )
                    XCTAssertEqual(decision.diskThresholdRelation, expectedRelation)
                    XCTAssertFalse(decision.allowForceKill)

                    if mode == .dryRunAlert {
                        XCTAssertFalse(decision.willMutateAnything)
                    } else {
                        let expectedDisk = expectedRelation != .aboveThreshold
                        XCTAssertEqual(decision.willTrashColdCaches, expectedDisk)
                        // Disk low water mark NEVER implies process exit authorization.
                        XCTAssertEqual(decision.willExitOrphanProcesses, processAuthorized)
                    }
                }
            }
        }
    }

    func testAutomationDraftControllerIsolatesPreviewTeamImportAndLicenseChanges() throws {
        var controller = AutomationPolicyDraftController(
            effective: AutomationPolicySnapshot(),
            isProUnlocked: false,
            licenseTier: .unlicensed
        )

        controller.updateDraft {
            $0.diskPolicy.enabled = true
            $0.diskPolicy.diskFreeThresholdPercent = 20
        }
        controller.recordPreviewActions(count: 4)
        XCTAssertTrue(controller.hasUnappliedDraftChanges)
        XCTAssertEqual(controller.effective.diskPolicy.diskFreeThresholdPercent, 15)
        XCTAssertThrowsError(try controller.confirmApplyDraft())

        // Exiting preview keeps effective config untouched.
        controller.discardDraft()
        XCTAssertFalse(controller.hasUnappliedDraftChanges)
        XCTAssertEqual(controller.pendingPreviewActionCount, 0)
        XCTAssertEqual(controller.effective.diskPolicy.diskFreeThresholdPercent, 15)

        // Personal Pro cannot apply Team Policy Pack.
        controller.handleLicenseTransition(isProUnlocked: true, tier: .foundingPro)
        let teamPack = ProTeamPolicyPack(
            policyName: "Engineering Baseline",
            diskFreeThresholdPercent: 22,
            coldBuildCacheRetentionDays: 21,
            orphanAgentAutoReapEnabled: true,
            defaultThermalPreset: .balanced,
            adeRuleDriftTolerance: 3
        )
        XCTAssertThrowsError(try controller.stageTeamPolicyImport(teamPack))

        // Team Pack license stages diff first; canceling leaves config unchanged.
        controller.handleLicenseTransition(isProUnlocked: true, tier: .teamPack)
        let staged = try controller.stageTeamPolicyImport(teamPack)
        XCTAssertFalse(staged.changes.isEmpty)
        XCTAssertEqual(controller.effective.diskPolicy.diskFreeThresholdPercent, 15)

        controller.cancelTeamPolicyImport()
        XCTAssertNil(controller.stagedTeamImport)
        XCTAssertEqual(controller.effective.diskPolicy.diskFreeThresholdPercent, 15)

        // License revocation clears pending preview actions and disables unattended execution.
        controller.updateDraft { $0.diskPolicy.enabled = true }
        _ = try controller.confirmApplyDraft()
        controller.recordPreviewActions(count: 3)
        controller.handleLicenseTransition(isProUnlocked: false, tier: .unlicensed)
        XCTAssertEqual(controller.pendingPreviewActionCount, 0)
        XCTAssertFalse(controller.effective.diskPolicy.enabled)
    }

    func testConfirmedExecutionPlanFailClosedAndUninstallOrdering() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let restartTarget = ExecutionTargetDescriptor(
            id: "restart-finder",
            displayName: "重启 Finder",
            sourceDomain: "maintenance",
            consequence: .sessionInterruption,
            estimatedBytes: 999_999,
            recoveryPromise: "仅重启会话组件"
        )
        // Session restarts never count toward reclaimed disk space.
        XCTAssertEqual(restartTarget.estimatedBytes, 0)

        let trashTarget = ExecutionTargetDescriptor(
            id: "cache-1",
            displayName: "Build Cache",
            sourceDomain: "cleanup",
            consequence: .moveToTrash,
            estimatedBytes: 1_024_000,
            recoveryPromise: "移入废纸篓可放回"
        )
        let plan = ConfirmedExecutionPlan(
            confirmedSnapshotID: "snap-1",
            createdAt: now,
            expiresAt: now.addingTimeInterval(60),
            targets: [trashTarget, restartTarget],
            protectedExclusions: [
                ProtectedExecutionExclusion(
                    id: "protected-1",
                    displayName: "Shared Framework",
                    reason: .sharedDependency,
                    detail: "Shared across apps"
                )
            ]
        )

        XCTAssertFalse(plan.canClaimAllItemsRestorable)
        XCTAssertEqual(plan.totalEstimatedReclaimBytes, 1_024_000)

        // Cancel executes zero items.
        let cancelled = try plan.authorizeExecution(requestedTargetIDs: ["cache-1"], confirmed: false, now: now)
        XCTAssertTrue(cancelled.isEmpty)

        // Out-of-snapshot and protected targets fail closed immediately.
        XCTAssertThrowsError(
            try plan.authorizeExecution(requestedTargetIDs: ["cache-1", "rogue-id"], confirmed: true, now: now)
        ) { error in
            XCTAssertEqual(error as? ExecutionPlanGuardError, .targetOutsideConfirmedSnapshot("rogue-id"))
        }
        XCTAssertThrowsError(
            try plan.authorizeExecution(requestedTargetIDs: ["protected-1"], confirmed: true, now: now)
        ) { error in
            XCTAssertEqual(
                error as? ExecutionPlanGuardError,
                .protectedTargetRejected(id: "protected-1", reason: .sharedDependency)
            )
        }
        XCTAssertThrowsError(
            try plan.authorizeExecution(
                requestedTargetIDs: ["cache-1"],
                confirmed: true,
                now: now.addingTimeInterval(120)
            )
        ) { error in
            XCTAssertEqual(error as? ExecutionPlanGuardError, .planExpired)
        }

        // Application uninstall keeps bundle before private related files and excludes shared/system items.
        let uninstallPlan = try AppUninstallOrderingGuard.buildOrderedPlan(
            confirmedSnapshotID: "uninstall-1",
            candidates: [
                .init(id: "rel-1", displayName: "Prefs", path: "~/Library/Preferences/a.plist", role: .privateRelatedFile, allocatedBytes: 4096),
                .init(id: "shared-1", displayName: "Shared", path: "~/Library/Group Containers/g", role: .sharedDependency, allocatedBytes: 8192),
                .init(id: "app-1", displayName: "Demo.app", path: "/Applications/Demo.app", role: .applicationBundle, allocatedBytes: 50_000_000)
            ],
            now: now
        )
        XCTAssertEqual(uninstallPlan.targets.map(\.id), ["app-1", "rel-1"])
        XCTAssertTrue(AppUninstallOrderingGuard.validateBundleFirstOrder(uninstallPlan.targets))
        XCTAssertEqual(uninstallPlan.protectedExclusions.map(\.id), ["shared-1"])
    }

    func testExecutionBatchReceiptUnifiedDenominatorAndSafeRetry() {
        let mixedReceipt = ExecutionBatchReceipt(
            operationID: "op-42",
            items: [
                ExecutionItemReceipt(targetID: "t1", displayName: "Cache A", consequence: .moveToTrash, state: .succeeded, processedBytes: 1000),
                ExecutionItemReceipt(targetID: "t2", displayName: "Tool B", consequence: .irreversibleNativeCommand, state: .failed, reason: "CLI exit 1", externalToolFailure: true),
                ExecutionItemReceipt(targetID: "t3", displayName: "Item C", consequence: .moveToTrash, state: .indeterminate, reason: "Timeout")
            ]
        )

        XCTAssertEqual(mixedReceipt.totalPlannedCount, 3)
        XCTAssertEqual(mixedReceipt.succeededCount, 1)
        XCTAssertEqual(mixedReceipt.failedCount, 1)
        XCTAssertEqual(mixedReceipt.indeterminateCount, 1)
        XCTAssertEqual(mixedReceipt.status, .partial)
        XCTAssertEqual(mixedReceipt.activityOutcome, .partial)
        XCTAssertEqual(mixedReceipt.externalToolFailures.map(\.targetID), ["t2"])

        // Presence of indeterminate items blocks blind retry until verified.
        let blockedRetry = mixedReceipt.retryPlan(revalidatedEligibleIDs: ["t1", "t2", "t3"])
        XCTAssertTrue(blockedRetry.requiresVerificationBeforeRetry)
        XCTAssertFalse(blockedRetry.canRetryImmediately)
        XCTAssertEqual(blockedRetry.retryableTargetIDs, ["t2"])
        XCTAssertEqual(blockedRetry.indeterminateTargetIDs, ["t3"])

        // When only failed + succeeded items exist, retry includes ONLY still-eligible failed items.
        let verifiableReceipt = ExecutionBatchReceipt(
            items: [
                ExecutionItemReceipt(targetID: "t1", displayName: "Cache A", consequence: .moveToTrash, state: .succeeded, processedBytes: 1000),
                ExecutionItemReceipt(targetID: "t2", displayName: "Cache B", consequence: .moveToTrash, state: .failed),
                ExecutionItemReceipt(targetID: "t3", displayName: "Cache C", consequence: .moveToTrash, state: .failed)
            ]
        )
        let retry = verifiableReceipt.retryPlan(revalidatedEligibleIDs: ["t1", "t2"])
        XCTAssertTrue(retry.canRetryImmediately)
        XCTAssertEqual(retry.retryableTargetIDs, ["t2"])
    }

    func testDataClearScopeIsolationAndServiceStopDisclosure() {
        let initial = DataDomainStateSnapshot(
            activitySummaryCount: 12,
            lifetimeTotalsCount: 99,
            evolutionLearningCount: 7,
            metricHistoryCount: 500,
            incidentSnapshotsCount: 4,
            cleanupRecoveryLedgerCount: 3,
            assistantRecoveryPointCount: 2,
            trashFileCount: 5,
            managedLocalModelRunning: true,
            backgroundAutopilotRunning: true
        )

        // Clearing activity summary touches ONLY activitySummaryCount and preserves all recovery ledgers.
        let activityPlan = DataClearScopePlanner.makePlan(for: .activitySummary, snapshot: initial)
        XCTAssertTrue(activityPlan.preservedDomains.contains(.cleanupRecoveryLedger))
        XCTAssertTrue(activityPlan.preservedDomains.contains(.assistantRecoveryPoints))
        XCTAssertEqual(DataClearScopePlanner.apply(activityPlan, confirmed: false, to: initial), initial)

        let afterActivityClear = DataClearScopePlanner.apply(activityPlan, confirmed: true, to: initial)
        XCTAssertEqual(afterActivityClear.activitySummaryCount, 0)
        XCTAssertEqual(afterActivityClear.lifetimeTotalsCount, initial.lifetimeTotalsCount)
        XCTAssertEqual(afterActivityClear.cleanupRecoveryLedgerCount, initial.cleanupRecoveryLedgerCount)
        XCTAssertEqual(afterActivityClear.assistantRecoveryPointCount, initial.assistantRecoveryPointCount)

        // Factory reset discloses all managed services that will stop.
        let resetPlan = DataClearScopePlanner.makePlan(for: .factorySettingsReset, snapshot: initial)
        XCTAssertTrue(resetPlan.requiresServiceStopDisclosure)
        XCTAssertEqual(resetPlan.servicesToStop.count, 2)
        let afterReset = DataClearScopePlanner.apply(resetPlan, confirmed: true, to: initial)
        XCTAssertFalse(afterReset.managedLocalModelRunning)
        XCTAssertFalse(afterReset.backgroundAutopilotRunning)
        XCTAssertEqual(afterReset.cleanupRecoveryLedgerCount, initial.cleanupRecoveryLedgerCount)
    }
}

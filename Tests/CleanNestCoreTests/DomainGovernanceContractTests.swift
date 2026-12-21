import CleanNestCore
import XCTest

final class DomainGovernanceContractTests: XCTestCase {
    func testSpaceCandidateDeduplicationManualIsolationAndBatchExpiry() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let sharedIdentity = SpaceCandidateIdentity(
            standardizedPath: "/tmp/demo/project/.next",
            deviceID: 1,
            fileID: 1001
        )
        let manualOnlyIdentity = SpaceCandidateIdentity(
            standardizedPath: "/tmp/demo/downloads/old.dmg",
            deviceID: 1,
            fileID: 1002
        )

        let batch = SpaceScanBatch(
            id: "batch-1",
            volumeIdentifier: "vol-apfs-root",
            capturedAt: now,
            ttlSeconds: 300,
            records: [
                SpaceCandidateRecord(
                    id: "manual-next",
                    identity: sharedIdentity,
                    displayName: ".next",
                    source: .manualCleanup,
                    consequence: .moveToTrash,
                    allocatedBytes: 500_000_000,
                    capturedAt: now
                ),
                SpaceCandidateRecord(
                    id: "advisor-next",
                    identity: sharedIdentity,
                    displayName: ".next (推荐)",
                    source: .spaceAdvisorRecommendation,
                    consequence: .moveToTrash,
                    allocatedBytes: 500_000_000,
                    capturedAt: now
                ),
                SpaceCandidateRecord(
                    id: "manual-dmg",
                    identity: manualOnlyIdentity,
                    displayName: "old.dmg",
                    source: .manualCleanup,
                    consequence: .moveToTrash,
                    allocatedBytes: 200_000_000,
                    capturedAt: now
                )
            ]
        )

        var coordinator = SpaceSelectionCoordinator()
        coordinator.setManualSelection(["manual-next", "manual-dmg"])
        coordinator.stageRecommendationDraft(["advisor-next"])

        let merged = try coordinator.mergePlan(in: batch, now: now)
        XCTAssertEqual(merged.deduplicatedOverlapCount, 1)
        XCTAssertEqual(merged.deduplicatedRecords.count, 2)
        XCTAssertEqual(merged.totalPlannedBytes, 700_000_000)
        XCTAssertTrue(merged.conflicts.isEmpty)

        // Canceling recommendation draft preserves manual selection completely.
        coordinator.cancelRecommendationDraft()
        XCTAssertEqual(coordinator.manualSelectedIDs, ["manual-next", "manual-dmg"])
        XCTAssertTrue(coordinator.recommendationDraftIDs.isEmpty)

        // Expired batch must force re-verification.
        XCTAssertThrowsError(
            try coordinator.mergePlan(in: batch, now: now.addingTimeInterval(600))
        ) { error in
            XCTAssertEqual(error as? SpaceDraftMergeError, .batchExpired(batchID: "batch-1"))
        }
    }

    func testUnifiedSpaceMetricsFourFigureAccounting() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let recA = SpaceCandidateRecord(
            id: "a",
            identity: SpaceCandidateIdentity(standardizedPath: "/tmp/a"),
            displayName: "Cache A",
            source: .manualCleanup,
            consequence: .moveToTrash,
            allocatedBytes: 1_000_000_000,
            capturedAt: now
        )
        let batch = SpaceScanBatch(id: "b1", volumeIdentifier: "vol-1", capturedAt: now, records: [recA])

        let summary = UnifiedSpaceMetricsSummary.fromBatch(
            batch,
            plannedRecords: [recA],
            movedToTrashBytes: 1_000_000_000,
            freeBytesBefore: 50_000_000_000,
            freeBytesAfter: 50_000_000_000
        )

        XCTAssertEqual(summary.pendingInspectionBytes, 1_000_000_000)
        XCTAssertEqual(summary.plannedProcessingBytes, 1_000_000_000)
        XCTAssertEqual(summary.movedToTrashBytes, 1_000_000_000)
        // Moving to Trash did not immediately change volume free space; measured delta stays 0, never faked.
        XCTAssertEqual(summary.measuredAvailableSpaceDeltaBytes, 0)
        XCTAssertEqual(summary.plannedItemIDs, ["a"])

        let differentVolume = UnifiedSpaceMetricsSummary(
            volumeIdentifier: "vol-2",
            batchID: "b1",
            pendingInspectionBytes: nil,
            plannedProcessingBytes: nil
        )
        XCTAssertFalse(summary.isComparable(with: differentVolume))
    }

    func testAgentCacheEligibilityAndDeveloperToolBoundaries() throws {
        // Active lock excludes across BOTH recommendation and assistant detail surfaces.
        let recLocked = AgentCacheEligibilityEvaluator.evaluate(
            provider: .codex,
            artifactKind: .caches,
            hasActiveSessionLock: true,
            isProcessLocked: false,
            entrySurface: .spaceRecommendation
        )
        let detailLocked = AgentCacheEligibilityEvaluator.evaluate(
            provider: .codex,
            artifactKind: .caches,
            hasActiveSessionLock: true,
            isProcessLocked: false,
            entrySurface: .agentWorkspaceDetail
        )
        XCTAssertFalse(recLocked.isEligible)
        XCTAssertFalse(detailLocked.isEligible)

        // Safe caches are trashable; sessions/archives stay on Assistant detail recovery point path.
        XCTAssertEqual(
            AgentCacheEligibilityEvaluator.evaluate(
                provider: .claude,
                artifactKind: .caches,
                hasActiveSessionLock: false,
                isProcessLocked: false,
                entrySurface: .spaceRecommendation
            ),
            .eligibleForTrash
        )
        XCTAssertFalse(
            AgentCacheEligibilityEvaluator.evaluate(
                provider: .claude,
                artifactKind: .archivedSessions,
                hasActiveSessionLock: false,
                isProcessLocked: false,
                entrySurface: .spaceRecommendation
            ).isEligible
        )
        XCTAssertEqual(
            AgentCacheEligibilityEvaluator.evaluate(
                provider: .claude,
                artifactKind: .archivedSessions,
                hasActiveSessionLock: false,
                isProcessLocked: false,
                entrySurface: .agentWorkspaceDetail
            ),
            .eligibleForRecoveryPointArchive
        )

        // Developer tools split mixed recovery promises and never pre-select Docker virtual disks.
        let actions = [
            DeveloperToolPlannedAction(id: "1", toolName: "Docker", actionKind: .moveStoppedVirtualDiskToTrash, estimatedBytes: 5_000_000_000),
            DeveloperToolPlannedAction(id: "2", toolName: "Xcode", actionKind: .removeSimulatorRuntimeImage, estimatedBytes: 7_000_000_000),
            DeveloperToolPlannedAction(id: "3", toolName: "Homebrew", actionKind: .pruneNativePackageManagerCache, estimatedBytes: 800_000_000)
        ]
        XCTAssertThrowsError(try DeveloperToolConfirmationPolicy.validateSingleRecoveryPromise(actions))
        let groups = DeveloperToolConfirmationPolicy.splitByRecoveryPromise(actions)
        XCTAssertEqual(groups.count, 3)
        XCTAssertTrue(
            DeveloperToolConfirmationPolicy.initialSelectionWhenInspectingContainerStorage(
                availableVirtualDiskIDs: ["docker-raw", "orbstack-disk"]
            ).isEmpty
        )
    }

    func testProcessIdentityReverificationGuards() {
        let selected = ProcessIdentityQuadruple(
            pid: 4200,
            startSeconds: 1_700_000_100,
            startMicroseconds: 55,
            ownerUserID: 501,
            executablePathFingerprint: "sha256:aaa"
        )
        let reusedPID = ProcessIdentityQuadruple(
            pid: 4200,
            startSeconds: 1_700_000_999,
            startMicroseconds: 12,
            ownerUserID: 501,
            executablePathFingerprint: "sha256:bbb"
        )

        XCTAssertEqual(
            ProcessIdentityReverifier.revalidate(
                selectedIdentity: selected,
                liveIdentity: reusedPID,
                hostCurrentlyAlive: false,
                isManagedSystemOrDaemonService: false,
                isLocalModelRuntime: false,
                entrySurface: .runtimeOrphanTree
            ),
            .invalidated(reason: .pidReusedOrIdentityChanged)
        )

        XCTAssertEqual(
            ProcessIdentityReverifier.revalidate(
                selectedIdentity: selected,
                liveIdentity: selected,
                hostCurrentlyAlive: true,
                isManagedSystemOrDaemonService: false,
                isLocalModelRuntime: false,
                entrySurface: .runtimeOrphanTree
            ),
            .invalidated(reason: .hostRecovered)
        )

        XCTAssertEqual(
            ProcessIdentityReverifier.revalidate(
                selectedIdentity: selected,
                liveIdentity: selected,
                hostCurrentlyAlive: false,
                isManagedSystemOrDaemonService: true,
                isLocalModelRuntime: false,
                entrySurface: .runtimeOrphanTree
            ),
            .invalidated(reason: .managedServiceProtected)
        )

        XCTAssertEqual(
            ProcessIdentityReverifier.revalidate(
                selectedIdentity: selected,
                liveIdentity: selected,
                hostCurrentlyAlive: false,
                isManagedSystemOrDaemonService: false,
                isLocalModelRuntime: false,
                entrySurface: .portRadar
            ),
            .locateOnly(reason: .portRadarLocateOnly)
        )

        XCTAssertEqual(
            ProcessIdentityReverifier.revalidate(
                selectedIdentity: selected,
                liveIdentity: selected,
                hostCurrentlyAlive: false,
                isManagedSystemOrDaemonService: false,
                isLocalModelRuntime: false,
                entrySurface: .proAutopilot,
                requestForceKill: true
            ),
            .invalidated(reason: .forceKillProhibitedInAutomation)
        )
    }

    func testUnifiedHistoryAggregatorAndPreservationAfterActivityClear() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let candidate = CleanupCandidate(
            id: "c1",
            name: "DerivedData",
            url: URL(fileURLWithPath: "/tmp/DerivedData"),
            kind: .developer,
            allocatedBytes: 2_000_000,
            modifiedAt: now,
            isRecommended: true,
            detail: "Cache"
        )
        let pendingCleanup = CleanupExecutionRecord(id: "exec-1", candidates: [candidate], freeBytesBefore: 100, now: now)
        let autopilotRun = ProAutopilotRunSummary(
            id: "ap-1",
            ranAt: now.addingTimeInterval(5),
            mode: ProAutopilotMode.trashColdBuildCaches.rawValue,
            diskFreePercent: 12.0,
            trashedItemCount: 2,
            trashedBytes: 4_000_000,
            reapedOrphanCount: 0,
            summary: "Unlinked autopilot run"
        )
        let activity = ActivityEntry(
            title: "常规检查",
            detail: "检查完成",
            outcome: .success,
            affectedItems: 1,
            bytes: 0,
            category: .cleanup
        )

        let combined = UnifiedHistoryAggregator.aggregate(
            activities: [activity],
            cleanupRecords: [pendingCleanup],
            maintenanceRecords: [],
            autopilotRuns: [autopilotRun],
            assistantRecoveryPoints: [(id: "rp-1", title: "Codex 恢复点", createdAt: now, bytes: 10_000)]
        )
        XCTAssertEqual(combined.count, 4)

        let autopilotRecord = combined.first { $0.source == .proAutopilot }
        if case .notRecordedInLedger = autopilotRecord?.recoveryCapability {
            // Expected when no matching cleanup ledger record exists.
        } else {
            XCTFail("Expected unlinked autopilot run to disclose notRecordedInLedger")
        }

        // Clearing activity summaries preserves cleanup ledger and assistant recovery points.
        let afterActivityClear = UnifiedHistoryAggregator.aggregate(
            activities: [],
            cleanupRecords: [pendingCleanup],
            maintenanceRecords: [],
            autopilotRuns: [autopilotRun],
            assistantRecoveryPoints: [(id: "rp-1", title: "Codex 恢复点", createdAt: now, bytes: 10_000)]
        )
        XCTAssertTrue(afterActivityClear.contains { $0.source == .cleanupLedger && $0.operationID == "exec-1" })
        XCTAssertTrue(afterActivityClear.contains { $0.source == .assistantRecoveryPoint && $0.operationID == "rp-1" })
    }

    func testSharedModelStorageIndexCrossVolumeAndDeterministicExclusionReasons() {
        let canonical = SharedModelFileRecord(
            id: "ollama-qwen",
            source: .ollama,
            displayName: "qwen2.5-14b",
            displayPath: "~/.ollama/models/blobs/sha256-abc",
            volumeID: 100,
            isAPFSVolume: true,
            inode: 10,
            logicalBytes: 8_000_000_000,
            exclusiveBytes: 8_000_000_000,
            contentDigest: "sha256:identical",
            lifecycleState: .ready
        )
        let sameVolumeDup = SharedModelFileRecord(
            id: "lmstudio-qwen",
            source: .lmStudio,
            displayName: "qwen2.5-14b",
            displayPath: "~/.lmstudio/models/qwen.gguf",
            volumeID: 100,
            isAPFSVolume: true,
            inode: 20,
            logicalBytes: 8_000_000_000,
            exclusiveBytes: 8_000_000_000,
            contentDigest: "sha256:identical",
            lifecycleState: .ready
        )
        let crossVolumeDup = SharedModelFileRecord(
            id: "external-qwen",
            source: .huggingFace,
            displayName: "qwen2.5-14b",
            displayPath: "/Volumes/External/qwen.gguf",
            volumeID: 200,
            isAPFSVolume: true,
            inode: 30,
            logicalBytes: 8_000_000_000,
            exclusiveBytes: 8_000_000_000,
            contentDigest: "sha256:identical",
            lifecycleState: .ready
        )
        let inUseDup = SharedModelFileRecord(
            id: "active-qwen",
            source: .mlxDirectory,
            displayName: "qwen2.5-14b",
            displayPath: "~/.cache/mlx/qwen.gguf",
            volumeID: 100,
            isAPFSVolume: true,
            inode: 40,
            logicalBytes: 8_000_000_000,
            exclusiveBytes: 8_000_000_000,
            contentDigest: "sha256:identical",
            lifecycleState: .inUseByRuntime(runtimeName: "oMLX")
        )
        let downloadingDup = SharedModelFileRecord(
            id: "partial-qwen",
            source: .ollama,
            displayName: "qwen2.5-14b.part",
            displayPath: "~/.ollama/models/blobs/sha256-abc-partial",
            volumeID: 100,
            isAPFSVolume: true,
            inode: 50,
            logicalBytes: 8_000_000_000,
            exclusiveBytes: 8_000_000_000,
            contentDigest: "sha256:identical",
            lifecycleState: .downloadingInProgress
        )
        let locateOnlyDup = SharedModelFileRecord(
            id: "locate-qwen",
            source: .huggingFace,
            displayName: "qwen2.5-14b-ref",
            displayPath: "~/.cache/huggingface/hub/ref",
            volumeID: 100,
            isAPFSVolume: true,
            inode: 60,
            logicalBytes: 8_000_000_000,
            exclusiveBytes: 8_000_000_000,
            contentDigest: "sha256:identical",
            lifecycleState: .locateOnly(reason: "未完成下载碎片仅支持定位")
        )

        XCTAssertEqual(
            SharedModelStorageIndex.evaluateCoWEligibility(canonical: canonical, candidate: sameVolumeDup),
            .eligibleSameAPFSVolume
        )
        XCTAssertEqual(
            SharedModelStorageIndex.evaluateCoWEligibility(canonical: canonical, candidate: crossVolumeDup),
            .ineligibleCrossVolume
        )
        XCTAssertEqual(
            SharedModelStorageIndex.evaluateCoWEligibility(canonical: canonical, candidate: inUseDup),
            .ineligibleInUse(runtimeName: "oMLX")
        )
        XCTAssertEqual(
            SharedModelStorageIndex.evaluateCoWEligibility(canonical: canonical, candidate: downloadingDup),
            .ineligibleDownloading
        )
        XCTAssertEqual(
            SharedModelStorageIndex.evaluateCoWEligibility(canonical: canonical, candidate: locateOnlyDup),
            .ineligibleLocateOnly(reason: "未完成下载碎片仅支持定位")
        )

        let groups = SharedModelStorageIndex.buildDuplicateGroups(
            from: [canonical, sameVolumeDup, crossVolumeDup, inUseDup, downloadingDup, locateOnlyDup]
        )
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].canonical.volumeID, 100)
        XCTAssertEqual(groups[0].duplicates.count, 1)
        XCTAssertEqual(groups[0].duplicates[0].volumeID, 100)
        XCTAssertEqual(groups[0].skippedReasons["external-qwen"], .ineligibleCrossVolume)
        XCTAssertEqual(groups[0].skippedReasons["active-qwen"], .ineligibleInUse(runtimeName: "oMLX"))
        XCTAssertEqual(groups[0].skippedReasons["partial-qwen"], .ineligibleDownloading)
    }
}

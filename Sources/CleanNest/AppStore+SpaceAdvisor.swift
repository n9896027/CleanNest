import AppKit
import Foundation
import CleanNestCore
import CleanNestMutation

enum SpaceAdvisorPendingConfirmation: Identifiable, Equatable {
    case safeAllInOne(SpaceSavingSafeCleanupPlan)
    case safeTrapHighlight(SpaceSavingSafeTrapHighlight)
    case agentSafeCaches(estimatedBytes: Int64, providerNames: [String])
    case agentOptionalItem(AgentOptionalTrashItem)
    case trashVirtualDisk(engine: ContainerEngineKind, estimatedBytes: Int64, clue: String)
    case removeSimulatorRuntime(id: String, displayName: String, estimatedBytes: Int64, bootedDeviceNames: [String])
    case shutdownBootedSimulators(bootedDeviceNames: [String])
    case trashOrphanedAppSupport(OrphanedAppSupportTrapItem)
    case trashIndividualLocalModel(id: String, displayName: String, path: String, estimatedBytes: Int64)

    var id: String {
        switch self {
        case .safeAllInOne:
            return "safe-all-in-one"
        case .safeTrapHighlight(let item):
            return "safe-trap-\(item.id)"
        case .agentSafeCaches:
            return "agent-safe-caches"
        case .agentOptionalItem(let item):
            return "agent-optional-\(item.id)"
        case .trashVirtualDisk(let engine, _, _):
            return "trash-vm-\(engine.rawValue)"
        case .removeSimulatorRuntime(let id, _, _, _):
            return "remove-sim-runtime-\(id)"
        case .shutdownBootedSimulators:
            return "shutdown-booted-simulators"
        case .trashOrphanedAppSupport(let item):
            return "trash-appsupport-\(item.id)"
        case .trashIndividualLocalModel(let id, _, _, _):
            return "trash-local-model-\(id)"
        }
    }
}

@MainActor
extension AppStore {
    func recentCleanNestTrashedBytesEstimate(now: Date = Date()) -> Int64 {
        let cutoff = now.addingTimeInterval(-14 * 86_400)
        return activities
            .filter { entry in
                guard entry.outcome == .success, entry.date >= cutoff else {
                    return false
                }
                if let res = entry.cleanupResult, res.trashedBytes > 0 {
                    return true
                }
                return entry.bytes > 0 && (entry.title.contains("废纸篓") || entry.detail.contains("废纸篓"))
            }
            .reduce(Int64(0)) { $0 + max(0, $1.cleanupResult?.trashedBytes ?? $1.bytes) }
    }

    func refreshHiddenSpaceTraps() async {
        if demoMode { return }
        let hasFDA = (fullDiskAccessProbeResult == .accessible)
        let recentMoved = recentCleanNestTrashedBytesEstimate()
        let snapshot = await Task.detached(priority: .userInitiated) {
            let config = HiddenSpaceTrapScanner.Configuration(
                hasFullDiskAccess: hasFDA,
                recentCleanNestMovedBytes: recentMoved
            )
            return HiddenSpaceTrapScanner(configuration: config).scan()
        }.value
        hiddenSpaceTrapSnapshot = snapshot
    }

    func openSystemTrashInFinder() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".Trash", isDirectory: true)
        NSWorkspace.shared.open(trashURL)
    }

    func revealArbitraryPathInFinder(_ rawPath: String) {
        let url = URL(fileURLWithPath: rawPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            spaceAdvisorFeedbackMessage = CNL10n.string("该目录已不存在或已移入废纸篓。")
            spaceAdvisorFeedbackIsWarning = true
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openWorktreeReview() {
        agentWorkspaceState.showingNativeTools = false
        worktreeReviewExpanded = true
        selection = .agentWorkspace
    }

    private func scanIdleStorage() async {
        let roots = optedInWorkspaceRoots
        let paths = await IdleStorageProbe.openPaths()
        guard !Task.isCancelled else { return }
        async let builds = AgentWorktreeSlimmer(repositoryRoots: roots, openFileProbe: { paths }).scan()
        async let versions = ToolchainCacheSlimmer(openFileProbe: { paths }).scan()
        let result = await (builds, versions)
        guard !Task.isCancelled, !hasShutdownForTermination else { return }
        (worktreeArtifacts, toolchainRevisions) = result
        storageScanCompleted = true
    }

    func recomputeSpaceSavingAdvisorReport() {
        let request = UUID()
        advisorRevision = request
        let root = Self.startupDiskRoot
        let systemData = systemDataState.report
        let evaluate: @Sendable () -> SpaceSavingAdvisorReport = {
            [worktreeArtifacts, toolchainRevisions, storageScanCompleted, diskVolumeSnapshot, demoMode,
             localModelStorageLedger, cleanupCandidates, containerSimulatorSnapshot,
             nativeDeveloperStorageSnapshot, agentWorkspaceSnapshot, applications, diskReport,
             hiddenSpaceTrapSnapshot, cleanupProtectedHotArtifacts, localModelRuntimeSnapshot] in
            let home = FileManager.default.homeDirectoryForCurrentUser
            let saved = systemData ?? (demoMode ? nil : try? SystemDataReportPersistence.load(
                from: CleanNestDataPaths.systemDataSnapshot(), homeDirectory: home))
            let volume = diskVolumeSnapshot
                ?? (demoMode ? nil : DiskVolumeSnapshot.capture(for: root))
            let modelSnapshot: LocalModelStorageLedgerSnapshot? =
                (localModelStorageLedger.entries.isEmpty && localModelStorageLedger.orphanBlobs.isEmpty)
                ? nil
                : localModelStorageLedger
            return SpaceSavingAdvisor.evaluate(
                volume: volume,
                cleanupCandidates: cleanupCandidates,
                containerSnapshot: containerSimulatorSnapshot,
                nativeTools: nativeDeveloperStorageSnapshot,
                agentSnapshot: agentWorkspaceSnapshot,
                modelLedger: modelSnapshot,
                applications: applications,
                systemData: saved,
                diskReport: diskReport,
                hiddenTraps: hiddenSpaceTrapSnapshot,
                protectedHotArtifacts: cleanupProtectedHotArtifacts,
                activeLocalModelRuntimeSnapshot: demoMode ? nil : localModelRuntimeSnapshot,
                homeDirectory: home,
                storageSlimming: storageScanCompleted ? StorageSlimmingReport(
                    regularCaches: cleanupCandidates, artifacts: worktreeArtifacts,
                    models: localModelStorageLedger, revisions: toolchainRevisions
                ) : nil
            )
        }
        if demoMode {
            spaceAdvisorReport = evaluate()
        } else {
            Task {
                let result = await Task.detached(priority: .utility, operation: evaluate).value
                guard request == advisorRevision, !hasShutdownForTermination else { return }
                spaceAdvisorReport = result
                scheduleWidgetSnapshotSync()
            }
            return
        }
        scheduleWidgetSnapshotSync()
    }

    func runSpaceSavingAdvisorScan() async {
        if demoMode {
            recomputeSpaceSavingAdvisorReport()
            return
        }
        guard !spaceAdvisorIsRunning, !spaceAdvisorIsExecutingAction else { return }

        spaceAdvisorFeedbackMessage = nil
        spaceAdvisorFeedbackIsWarning = false
        spaceAdvisorIsRunning = true
        spaceAdvisorCompletedSteps = 0
        spaceAdvisorStageText = CNL10n.string("正在扫描系统与开发缓存…")

        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }

            if self.fullDiskAccessProbeCompletedAt == nil {
                await self.refreshFullDiskAccessProbe()
            }
            guard !Task.isCancelled else { return }

            // Step 1/7: Cleanup caches, logs, downloads & duplicates
            if !self.isWorking {
                await self.scanCleanup()
            }
            self.spaceAdvisorCompletedSteps = 1
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 2/7: Hidden Space Traps (code_sign_clone, .turbo/.next caches, orphaned Application Support, Trash)
            self.spaceAdvisorStageText = CNL10n.string("正在深挖临时克隆副本、项目编译缓存与卸载残留数据包…")
            await self.refreshHiddenSpaceTraps()
            self.spaceAdvisorCompletedSteps = 2
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 3/7: Containers & Xcode Simulators
            self.spaceAdvisorStageText = CNL10n.string("正在检查容器虚拟硬盘与 Xcode 虚拟手机系统…")
            await self.refreshContainerSimulatorGovernance()
            self.spaceAdvisorCompletedSteps = 3
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 4/7: Native Developer CLI Tools (Homebrew / uv / pnpm)
            self.spaceAdvisorStageText = CNL10n.string("正在检查 Homebrew 与开发包管理器旧缓存…")
            await self.refreshNativeDeveloperStorage()
            self.spaceAdvisorCompletedSteps = 4
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 5/7: Local LLM weights (including .mlx-serve) & orphan blobs
            self.spaceAdvisorStageText = CNL10n.string("正在盘点本地开源大模型（含隐藏 MLX 目录）与残留分片…")
            await self.refreshLocalModelRuntimes(force: true)
            await self.refreshLocalModelStorageLedger()
            self.spaceAdvisorCompletedSteps = 5
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 6/7: AI Agent Workspaces
            self.spaceAdvisorStageText = CNL10n.string("正在分析各款 AI 助手缓存、旧日志与沙盒占用…")
            await self.refreshAgentWorkspace()
            await self.scanIdleStorage()
            self.spaceAdvisorCompletedSteps = 6
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 7/7: Installed Applications (>= 1 GB)
            self.spaceAdvisorStageText = CNL10n.string("正在统计 1 GB 以上大型软件体积…")
            if !self.isWorking {
                await self.scanApplications()
            }
            self.spaceAdvisorCompletedSteps = 7
            self.recomputeSpaceSavingAdvisorReport()
        }

        activeSpaceAdvisorTask = task
        await task.value
        activeSpaceAdvisorTask = nil
        spaceAdvisorIsRunning = false
        spaceAdvisorStageText = ""
        refreshDiskCapacity()
        recomputeSpaceSavingAdvisorReport()
    }

    func cancelSpaceSavingAdvisorScan() {
        activeSpaceAdvisorTask?.cancel()
        if cleanupScanIsActive {
            cancelCleanupScan()
        }
        spaceAdvisorIsRunning = false
        spaceAdvisorStageText = ""
        lastTechnicalDetail = CNL10n.string("已取消清理建议扫描；已完成分项的建议仍保留。")
        recomputeSpaceSavingAdvisorReport()
    }

    func requestSafeAllInOneCleanup() {
        guard let plan = spaceAdvisorReport?.safeCleanupPlan, plan.hasReversibleTrashWork else { return }
        guard !spaceAdvisorIsExecutingAction else { return }
        spaceAdvisorPendingConfirmation = .safeAllInOne(plan)
    }

    func requestSafeTrapHighlightTrash(_ highlight: SpaceSavingSafeTrapHighlight) {
        guard !spaceAdvisorIsExecutingAction else { return }
        spaceAdvisorPendingConfirmation = .safeTrapHighlight(highlight)
    }

    func requestAgentSafeCacheCleanup() {
        guard let slimming = spaceAdvisorReport?.agentSlimming, slimming.safeCacheBytes > 0 else { return }
        guard !spaceAdvisorIsExecutingAction else { return }
        let names = slimming.providers.filter { $0.safeCacheBytes > 0 }.map(\.displayName)
        spaceAdvisorPendingConfirmation = .agentSafeCaches(
            estimatedBytes: slimming.safeCacheBytes,
            providerNames: names
        )
    }

    func requestAgentOptionalItemTrash(_ item: AgentOptionalTrashItem) {
        guard !item.isLockedByActivity, !spaceAdvisorIsExecutingAction else { return }
        spaceAdvisorPendingConfirmation = .agentOptionalItem(item)
    }

    func triggerHeavyDecisionPrimaryAction(_ item: SpaceSavingHeavyDecisionItem) {
        guard !spaceAdvisorIsExecutingAction else { return }
        switch item.kind {
        case let .containerVirtualDisk(engine, _, isRunning):
            if isRunning {
                navigateToSpaceSavingDestination(.containersAndSimulators)
            } else {
                spaceAdvisorPendingConfirmation = .trashVirtualDisk(
                    engine: engine,
                    estimatedBytes: item.allocatedBytes,
                    clue: item.memoryClue
                )
            }
        case let .xcodeSimulatorRuntime(id, _, displayName, bootedDeviceNames):
            spaceAdvisorPendingConfirmation = .removeSimulatorRuntime(
                id: id,
                displayName: displayName,
                estimatedBytes: item.allocatedBytes,
                bootedDeviceNames: bootedDeviceNames
            )
        case let .orphanedAppSupport(trapItem):
            spaceAdvisorPendingConfirmation = .trashOrphanedAppSupport(trapItem)
        case let .individualLocalModel(id, displayName, path, _):
            spaceAdvisorPendingConfirmation = .trashIndividualLocalModel(
                id: id,
                displayName: displayName,
                path: path,
                estimatedBytes: item.allocatedBytes
            )
        case .dormantLocalModels:
            navigateToSpaceSavingDestination(.localModels)
        case .largeApplications:
            navigateToSpaceSavingDestination(.largeApplications)
        case .reviewDownloadsAndArchives:
            navigateToSpaceSavingDestination(.cleanupAllReview)
        case .extraSystemData:
            navigateToSpaceSavingDestination(.systemDataSheet)
        }
    }

    func triggerHeavyDecisionSecondaryAction(_ item: SpaceSavingHeavyDecisionItem) {
        guard !spaceAdvisorIsExecutingAction else { return }
        switch item.kind {
        case let .xcodeSimulatorRuntime(_, _, _, bootedDeviceNames):
            if !bootedDeviceNames.isEmpty {
                spaceAdvisorPendingConfirmation = .shutdownBootedSimulators(bootedDeviceNames: bootedDeviceNames)
            }
        case .individualLocalModel:
            navigateToSpaceSavingDestination(.localModels)
        default:
            break
        }
    }

    func dismissSpaceAdvisorConfirmation() {
        spaceAdvisorPendingConfirmation = nil
    }

    func confirmSpaceAdvisorAction(_ confirmation: SpaceAdvisorPendingConfirmation) async {
        spaceAdvisorPendingConfirmation = nil
        guard !spaceAdvisorIsExecutingAction else { return }

        if demoMode {
            spaceAdvisorFeedbackMessage = CNL10n.string("演示模式：已模拟执行所选清理动作，本机文件与环境未做任何修改。")
            spaceAdvisorFeedbackIsWarning = false
            return
        }

        spaceAdvisorIsExecutingAction = true
        spaceAdvisorFeedbackMessage = nil
        spaceAdvisorFeedbackIsWarning = false
        defer {
            spaceAdvisorIsExecutingAction = false
            spaceAdvisorExecutionStageText = ""
            refreshDiskCapacity()
            recomputeSpaceSavingAdvisorReport()
        }

        switch confirmation {
        case .safeAllInOne(let plan):
            await executeSafeAllInOnePlan(plan)

        case .safeTrapHighlight(let highlight):
            spaceAdvisorExecutionStageText = CNL10n.format("正在核对活跃进程并将「%@」移入废纸篓…", highlight.title)
            do {
                let mutator = HiddenSpaceTrapMutator()
                let outcome: HiddenSpaceTrapExecutionOutcome
                switch highlight.kind {
                case .codeSignClones(let group):
                    outcome = try await mutator.trashStaleCodeSignClones(groups: [group])
                case .projectBuildCache(let cacheItem):
                    outcome = try await mutator.trashProjectBuildCaches(items: [cacheItem])
                }
                if outcome.movedItemCount > 0 {
                    recordSingleSpaceAdvisorTrashActivity(
                        title: CNL10n.format("移入废纸篓：%@", highlight.title),
                        detail: outcome.summary,
                        affectedItems: outcome.movedItemCount,
                        estimatedMovedBytes: outcome.estimatedMovedBytes,
                        measuredFreedBytes: outcome.measuredFreedBytes,
                        itemID: highlight.id
                    )
                }
                await refreshHiddenSpaceTraps()
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            } catch {
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case .agentSafeCaches:
            guard let snap = agentWorkspaceSnapshot else {
                spaceAdvisorFeedbackMessage = CNL10n.string("尚未加载 AI 助手扫描结果，请先点击重新扫描。")
                spaceAdvisorFeedbackIsWarning = true
                return
            }
            spaceAdvisorExecutionStageText = CNL10n.string("正在核对活跃进程并将静置 AI 助手缓存移入废纸篓…")
            do {
                let outcome = try await AgentSafeCacheMutator().trashSafeAgentCaches(snapshot: snap)
                recordSingleSpaceAdvisorTrashActivity(
                    title: CNL10n.string("无损清理 AI 助手缓存"),
                    detail: outcome.summary,
                    affectedItems: max(1, outcome.movedItemCount),
                    estimatedMovedBytes: outcome.estimatedMovedBytes,
                    measuredFreedBytes: outcome.measuredFreedBytes,
                    itemID: "agent-safe-caches"
                )
                await refreshAgentWorkspace()
                await refreshHiddenSpaceTraps()
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            } catch {
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case .agentOptionalItem(let item):
            spaceAdvisorExecutionStageText = CNL10n.format("正在核对占用并将「%@」移入废纸篓…", item.title)
            do {
                let outcome = try await AgentSafeCacheMutator().trashOptionalAgentItem(item)
                recordSingleSpaceAdvisorTrashActivity(
                    title: CNL10n.format("移入废纸篓：%@", item.title),
                    detail: outcome.summary,
                    affectedItems: max(1, outcome.movedItemCount),
                    estimatedMovedBytes: outcome.estimatedMovedBytes,
                    measuredFreedBytes: outcome.measuredFreedBytes,
                    itemID: item.id
                )
                await refreshAgentWorkspace()
                await refreshHiddenSpaceTraps()
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            } catch {
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case let .trashVirtualDisk(engine, _, _):
            spaceAdvisorExecutionStageText = CNL10n.format("正在复核进程占用并将 %@ 虚拟硬盘移入废纸篓…", engine.displayName)
            let result = await performTrashStoppedVirtualDisk(engine: engine)
            await refreshHiddenSpaceTraps()
            switch result {
            case .success(let outcome):
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            case .failure(let error):
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case let .removeSimulatorRuntime(id, displayName, _, bootedNames):
            spaceAdvisorExecutionStageText = CNL10n.format("正在调用 Xcode 官方工具移除 %@ 虚拟手机系统…", displayName)
            let result = await performDeleteSimulatorRuntime(
                id: id,
                displayName: displayName,
                allowShutdownBooted: !bootedNames.isEmpty
            )
            switch result {
            case .success(let outcome):
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            case .failure(let error):
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case .shutdownBootedSimulators:
            spaceAdvisorExecutionStageText = CNL10n.string("正在正常关闭后台运行的虚拟手机模拟器…")
            let result = await performShutdownBootedSimulators()
            switch result {
            case .success(let outcome):
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            case .failure(let error):
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case .trashOrphanedAppSupport(let item):
            spaceAdvisorExecutionStageText = CNL10n.format("正在核对占用并将「%@」移入废纸篓…", item.displayName)
            do {
                let outcome = try await HiddenSpaceTrapMutator().trashOrphanedAppSupport(item)
                recordSingleSpaceAdvisorTrashActivity(
                    title: CNL10n.format("移入废纸篓：%@", item.displayName),
                    detail: outcome.summary,
                    affectedItems: 1,
                    estimatedMovedBytes: outcome.estimatedMovedBytes,
                    measuredFreedBytes: outcome.measuredFreedBytes,
                    itemID: item.id
                )
                await refreshHiddenSpaceTraps()
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            } catch {
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case let .trashIndividualLocalModel(_, displayName, path, estimatedBytes):
            spaceAdvisorExecutionStageText = CNL10n.format("正在核对服务占用并将大模型「%@」移入废纸篓…", displayName)
            do {
                let outcome = try await HiddenSpaceTrapMutator().trashLocalModelDirectory(
                    path: path,
                    displayName: displayName,
                    estimatedBytes: estimatedBytes
                )
                recordSingleSpaceAdvisorTrashActivity(
                    title: CNL10n.format("移入废纸篓：本地模型 %@", displayName),
                    detail: outcome.summary,
                    affectedItems: 1,
                    estimatedMovedBytes: outcome.estimatedMovedBytes,
                    measuredFreedBytes: outcome.measuredFreedBytes,
                    itemID: path
                )
                await refreshLocalModelStorageLedger()
                await refreshLocalModelCatalog()
                await refreshHiddenSpaceTraps()
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            } catch {
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }
        }
    }

    func recordSingleSpaceAdvisorTrashActivity(
        title: String,
        detail: String,
        affectedItems: Int,
        estimatedMovedBytes: Int64,
        measuredFreedBytes: Int64,
        itemID: String
    ) {
        let clampedEstimated = max(0, estimatedMovedBytes)
        let summary = UnifiedSpaceMetricsSummary(
            volumeIdentifier: "root-volume",
            batchID: UUID().uuidString,
            pendingInspectionBytes: spaceAdvisorReport?.safeImmediateBytes,
            plannedProcessingBytes: clampedEstimated,
            movedToTrashBytes: clampedEstimated,
            measuredAvailableSpaceDeltaBytes: measuredFreedBytes,
            pendingItemIDs: cleanupCandidates.map(\.id),
            plannedItemIDs: [itemID]
        )
        lastSpaceMetricsSummary = summary
        recordActivityEntry(
            ActivityEntry(
                title: title,
                detail: detail,
                outcome: .success,
                affectedItems: max(1, affectedItems),
                bytes: summary.movedToTrashBytes,
                category: .cleanup,
                cleanupResult: CleanupActivityResult(
                    candidateBytes: summary.plannedProcessingBytes ?? clampedEstimated,
                    trashedBytes: summary.movedToTrashBytes,
                    apfsFreeBytesDelta: summary.measuredAvailableSpaceDeltaBytes ?? measuredFreedBytes
                )
            )
        )
    }

    /// Single-recovery-promise safe cleanup plan: executes ONLY reversible Trash moves
    /// without mutating manual `selectedCleanupIDs` and without mixing irreversible CLI/simulator commands.
    func executeSafeAllInOnePlan(_ plan: SpaceSavingSafeCleanupPlan) async {
        let freeBefore = await currentDiskCapacity()?.free ?? diskFreeBytes
        var movedToTrashBytes: Int64 = 0
        var plannedTrashBytes: Int64 = 0
        var plannedItemIDs: [String] = []
        var warnings: [String] = []

        // 1. Recommended system & developer caches -> Trash + Ledger via frozen ConfirmedExecutionPlan,
        // without touching manual `selectedCleanupIDs`.
        let recommended = cleanupCandidates.filter { $0.isRecommended && $0.isSelectableInCleanupUI }
        spaceSelectionCoordinator.setManualSelection(selectedCleanupIDs)
        spaceSelectionCoordinator.stageRecommendationDraft(Set(recommended.map(\.id)))

        if !recommended.isEmpty {
            spaceAdvisorExecutionStageText = CNL10n.string("正在将系统与开发推荐缓存移入废纸篓…")
            let frozenPlan = makeConfirmedCleanupPlan(for: recommended)
            plannedTrashBytes += frozenPlan.totalEstimatedReclaimBytes
            plannedItemIDs.append(contentsOf: recommended.map(\.id))
            let recommendedBeforeBytes = recommended.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            _ = await executeConfirmedCleanup(
                candidates: recommended,
                plan: frozenPlan,
                requestedTargetIDs: recommended.map(\.id),
                confirmed: true,
                preserveManualSelection: true
            )
            let recommendedAfterBytes = cleanupCandidates
                .filter(\.isRecommended)
                .reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            movedToTrashBytes += max(0, recommendedBeforeBytes - recommendedAfterBytes)
        }
        spaceSelectionCoordinator.cancelRecommendationDraft()

        // 2. Hidden Space Traps: Stale macOS Code-Sign Clones & Project Build Caches -> Trash
        if let trapSnap = hiddenSpaceTrapSnapshot {
            let trapMutator = HiddenSpaceTrapMutator()
            var didMutateTraps = false

            if !trapSnap.codeSignCloneGroups.isEmpty {
                spaceAdvisorExecutionStageText = CNL10n.string("正在清理系统临时目录卡死的应用克隆死副本…")
                do {
                    let cloneOut = try await trapMutator.trashStaleCodeSignClones(groups: trapSnap.codeSignCloneGroups)
                    if cloneOut.movedItemCount > 0 {
                        didMutateTraps = true
                        movedToTrashBytes += cloneOut.estimatedMovedBytes
                        plannedTrashBytes += cloneOut.estimatedMovedBytes
                        let trapResult = CleanupActivityResult(
                            candidateBytes: cloneOut.estimatedMovedBytes,
                            trashedBytes: cloneOut.estimatedMovedBytes,
                            apfsFreeBytesDelta: cloneOut.measuredFreedBytes
                        )
                        recordActivityEntry(
                            ActivityEntry(
                                title: CNL10n.string("清理系统临时签名克隆副本（移入废纸篓）"),
                                detail: cloneOut.summary,
                                outcome: .success,
                                affectedItems: cloneOut.movedItemCount,
                                bytes: cloneOut.estimatedMovedBytes,
                                category: .cleanup,
                                cleanupResult: trapResult
                            )
                        )
                    }
                } catch {
                    warnings.append(error.localizedDescription)
                }
            }

            if !trapSnap.projectBuildCaches.isEmpty {
                spaceAdvisorExecutionStageText = CNL10n.string("正在无损清理项目目录内的 .turbo / .next 编译缓存…")
                do {
                    let cacheOut = try await trapMutator.trashProjectBuildCaches(items: trapSnap.projectBuildCaches)
                    if cacheOut.movedItemCount > 0 {
                        didMutateTraps = true
                        movedToTrashBytes += cacheOut.estimatedMovedBytes
                        plannedTrashBytes += cacheOut.estimatedMovedBytes
                        let cacheResult = CleanupActivityResult(
                            candidateBytes: cacheOut.estimatedMovedBytes,
                            trashedBytes: cacheOut.estimatedMovedBytes,
                            apfsFreeBytesDelta: cacheOut.measuredFreedBytes
                        )
                        recordActivityEntry(
                            ActivityEntry(
                                title: CNL10n.string("清理项目构建缓存（移入废纸篓）"),
                                detail: cacheOut.summary,
                                outcome: .success,
                                affectedItems: cacheOut.movedItemCount,
                                bytes: cacheOut.estimatedMovedBytes,
                                category: .cleanup,
                                cleanupResult: cacheResult
                            )
                        )
                    }
                } catch {
                    warnings.append(error.localizedDescription)
                }
            }

            if didMutateTraps {
                await refreshHiddenSpaceTraps()
            }
        }

        // 3. AI Agent settled caches/logs/temp across all detected providers -> Trash
        if plan.agentSafeCacheBytes > 0, let agentSnap = agentWorkspaceSnapshot {
            spaceAdvisorExecutionStageText = CNL10n.string("正在无损清理各款 AI 助手缓存与旧日志（保留登录与聊天记录）…")
            do {
                let agentOut = try await AgentSafeCacheMutator().trashSafeAgentCaches(snapshot: agentSnap)
                movedToTrashBytes += agentOut.estimatedMovedBytes
                plannedTrashBytes += agentOut.estimatedMovedBytes
                if agentOut.movedItemCount > 0 {
                    let agentResult = CleanupActivityResult(
                        candidateBytes: agentOut.estimatedMovedBytes,
                        trashedBytes: agentOut.estimatedMovedBytes,
                        apfsFreeBytesDelta: agentOut.measuredFreedBytes
                    )
                    recordActivityEntry(
                        ActivityEntry(
                            title: CNL10n.string("无损清理 AI 助手缓存"),
                            detail: agentOut.summary,
                            outcome: .success,
                            affectedItems: agentOut.movedItemCount,
                            bytes: agentOut.estimatedMovedBytes,
                            category: .cleanup,
                            cleanupResult: agentResult
                        )
                    )
                    await refreshAgentWorkspace()
                }
            } catch {
                warnings.append(error.localizedDescription)
            }
        }

        // 4. Reversible-only CoreSimulator caches -> Trash (strictly single recovery promise).
        // Irreversible Docker prune / Simulator deletion / Native CLI commands are NEVER mixed here;
        // they require separate explicit confirmation via `executeConfirmedIrreversibleDeveloperTools`.
        var deferredIrreversibleToolCount = 0
        if let cSnap = containerSimulatorSnapshot {
            let irreversibleCandidates: [ContainerSimulatorActionKind] = [
                .pruneDockerBuildCache,
                .pruneDockerDanglingImages,
                .deleteUnavailableSimulators
            ]
            deferredIrreversibleToolCount += irreversibleCandidates.filter { cSnap.isActionEligible($0) }.count

            if cSnap.isActionEligible(.trashCoreSimulatorCaches) {
                let trashAction = DeveloperToolPlannedAction(
                    id: ContainerSimulatorActionKind.trashCoreSimulatorCaches.rawValue,
                    toolName: "Xcode CoreSimulator",
                    actionKind: .moveRebuildableCacheToTrash,
                    estimatedBytes: cSnap.simulator.coreSimulatorCacheBytes
                )
                if (try? DeveloperToolConfirmationPolicy.validateSingleRecoveryPromise([trashAction])) != nil {
                    spaceAdvisorExecutionStageText = CNL10n.format("正在执行：%@…", CNL10n.string(ContainerSimulatorActionKind.trashCoreSimulatorCaches.title))
                    do {
                        let out = try await ContainerSimulatorMutator().execute(.trashCoreSimulatorCaches)
                        let estimatedBytes = cSnap.simulator.coreSimulatorCacheBytes
                        movedToTrashBytes += estimatedBytes
                        plannedTrashBytes += estimatedBytes
                        let simResult = CleanupActivityResult(
                            candidateBytes: estimatedBytes,
                            trashedBytes: estimatedBytes,
                            apfsFreeBytesDelta: out.measuredFreedBytes
                        )
                        recordActivityEntry(
                            ActivityEntry(
                                title: CNL10n.string(ContainerSimulatorActionKind.trashCoreSimulatorCaches.title),
                                detail: out.summary,
                                outcome: .success,
                                affectedItems: max(1, out.trashedItemCount),
                                bytes: estimatedBytes,
                                category: .cleanup,
                                cleanupResult: simResult
                            )
                        )
                        await refreshContainerSimulatorGovernance()
                    } catch {
                        warnings.append(error.localizedDescription)
                    }
                }
            }
        }
        deferredIrreversibleToolCount += plan.readyNativeTools.filter {
            $0 != .gitWorktree || nativeGitRepository != nil
        }.count

        // 5. Orphan Local LLM Blobs -> Trash
        if !localModelStorageLedger.orphanBlobs.isEmpty {
            spaceAdvisorExecutionStageText = CNL10n.string("正在清理无引用的大模型残留分片…")
            let blobs = localModelStorageLedger.orphanBlobs.filter { blob in
                LocalModelStorageInspector.evaluatePartialBlobEligibility(
                    blob,
                    ollamaGraphIsComplete: localModelStorageLedger.ollamaGraphIsComplete
                ) == .eligibleForTrash
            }
            for blob in blobs {
                let beforeBlobIDs = Set(localModelStorageLedger.orphanBlobs.map(\.id))
                await trashOllamaPartialBlob(blob)
                let afterBlobIDs = Set(localModelStorageLedger.orphanBlobs.map(\.id))
                if beforeBlobIDs.contains(blob.id) && !afterBlobIDs.contains(blob.id) {
                    movedToTrashBytes += max(0, blob.allocatedBytes)
                    plannedTrashBytes += max(0, blob.allocatedBytes)
                }
            }
        }

        await refreshHiddenSpaceTraps()
        refreshDiskCapacity()
        let freeAfter = await currentDiskCapacity()?.free ?? diskFreeBytes
        let measuredDelta = freeAfter - freeBefore

        lastSpaceMetricsSummary = UnifiedSpaceMetricsSummary(
            volumeIdentifier: "root-volume",
            batchID: UUID().uuidString,
            pendingInspectionBytes: spaceAdvisorReport?.safeImmediateBytes,
            plannedProcessingBytes: plannedTrashBytes,
            movedToTrashBytes: movedToTrashBytes,
            measuredAvailableSpaceDeltaBytes: measuredDelta,
            pendingItemIDs: cleanupCandidates.map(\.id),
            plannedItemIDs: plannedItemIDs
        )

        var parts: [String] = []
        if movedToTrashBytes > 0 {
            parts.append(CNL10n.format("已将约 %@ 废料与缓存移入废纸篓（在清倒废纸篓后磁盘空间将彻底释放）", CleanNestFormatting.bytes(movedToTrashBytes)))
        }
        if measuredDelta > 0 {
            parts.append(CNL10n.format("当前可用空间已直接腾出 %@", CleanNestFormatting.bytes(measuredDelta)))
        }
        if deferredIrreversibleToolCount > 0 {
            parts.append(CNL10n.format("另有 %d 项不可逆外部命令或模拟器镜像未混入本次废纸篓批次，请在开发工具页单独确认执行", deferredIrreversibleToolCount))
        }
        if parts.isEmpty && warnings.isEmpty {
            parts.append(CNL10n.string("安全清理已完成"))
        }

        if warnings.isEmpty {
            spaceAdvisorFeedbackMessage = parts.joined(separator: "；") + CNL10n.string("。全部账号、聊天记录与项目代码均未改动。")
            spaceAdvisorFeedbackIsWarning = false
        } else {
            spaceAdvisorFeedbackMessage = (parts + warnings).joined(separator: "；")
            spaceAdvisorFeedbackIsWarning = true
        }
    }

    /// Separate explicitly confirmed execution path for irreversible developer-tool CLI / simulator commands.
    func executeConfirmedIrreversibleDeveloperTools(
        containerActions: [ContainerSimulatorActionKind] = [],
        nativeTools: [NativeDeveloperStorageTool] = [],
        confirmed: Bool
    ) async -> Bool {
        guard !demoMode, confirmed else { return false }
        var plannedActions: [DeveloperToolPlannedAction] = []
        for action in containerActions {
            let kind: DeveloperToolSurfaceActionKind
            switch action {
            case .pruneDockerBuildCache, .pruneDockerDanglingImages:
                kind = .pruneDockerBuildCache
            case .deleteUnavailableSimulators:
                kind = .removeSimulatorRuntimeImage
            case .trashCoreSimulatorCaches:
                kind = .moveRebuildableCacheToTrash
            }
            plannedActions.append(
                DeveloperToolPlannedAction(
                    id: action.rawValue,
                    toolName: action.title,
                    actionKind: kind,
                    estimatedBytes: containerSimulatorSnapshot?.estimatedBytes(for: action) ?? 0
                )
            )
        }
        for tool in nativeTools {
            plannedActions.append(
                DeveloperToolPlannedAction(
                    id: "native-\(tool.rawValue)",
                    toolName: tool.displayName,
                    actionKind: .pruneNativePackageManagerCache,
                    estimatedBytes: 0
                )
            )
        }
        do {
            try DeveloperToolConfirmationPolicy.validateSingleRecoveryPromise(plannedActions)
        } catch {
            spaceAdvisorFeedbackMessage = error.localizedDescription
            spaceAdvisorFeedbackIsWarning = true
            return false
        }

        if let cSnap = containerSimulatorSnapshot, !containerActions.isEmpty {
            let mutator = ContainerSimulatorMutator()
            for act in containerActions where cSnap.isActionEligible(act) {
                if let out = try? await mutator.execute(act) {
                    let result = CleanupActivityResult(
                        candidateBytes: cSnap.estimatedBytes(for: act),
                        trashedBytes: 0,
                        apfsFreeBytesDelta: out.measuredFreedBytes
                    )
                    recordActivityEntry(
                        ActivityEntry(
                            title: CNL10n.string(act.title),
                            detail: out.summary,
                            outcome: .success,
                            affectedItems: max(1, out.trashedItemCount),
                            bytes: out.measuredFreedBytes,
                            category: .cleanup,
                            cleanupResult: result
                        )
                    )
                }
            }
            await refreshContainerSimulatorGovernance()
        }

        for tool in nativeTools {
            if tool == .gitWorktree && nativeGitRepository == nil { continue }
            await runNativeDeveloperStorageCleanup(tool)
        }
        return true
    }

    func navigateToSpaceSavingDestination(_ destination: SpaceSavingDestination) {
        switch destination {
        case .cleanupRecommended:
            let recommended = Set(cleanupCandidates.filter(\.isRecommended).map(\.id))
            if !recommended.isEmpty {
                selectedCleanupIDs = recommended
            }
            selection = .cleanup
            if !cleanupHasScanned, !isWorking {
                Task { await scanCleanup() }
            }
        case .cleanupAllReview:
            selection = .cleanup
            if !cleanupHasScanned, !isWorking {
                Task { await scanCleanup() }
            }
        case .containersAndSimulators:
            selection = .containersAndSimulators
            if containerSimulatorSnapshot == nil {
                Task { await refreshContainerSimulatorGovernance() }
            }
        case .developerNativeTools:
            openAgentNativeTools()
            selection = .agentWorkspace
            if nativeDeveloperStorageSnapshot == nil {
                Task { await refreshNativeDeveloperStorage() }
            }
        case .agentWorkspace:
            agentWorkspaceState.showingNativeTools = false
            selection = .agentWorkspace
            if agentWorkspaceSnapshot == nil {
                Task { await refreshAgentWorkspace() }
            }
        case .localModels:
            selection = .models
            if localModelStorageLedger.entries.isEmpty {
                Task { await refreshLocalModelStorageLedger() }
            }
        case .largeApplications:
            applicationSortOrder = .size
            selection = .applications
            if !applicationsHaveScanned, !isWorking {
                Task { await scanApplications() }
            }
        case .diskAnalyzerHome:
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
            selection = .analyze
            if !isWorking, (!diskHasScanned || diskRoot.standardizedFileURL != home) {
                Task { await analyze(home) }
            }
        case .diskAnalyzerVolume:
            let root = Self.startupDiskRoot.standardizedFileURL
            selection = .analyze
            if !isWorking, (!diskHasScanned || diskRoot.standardizedFileURL != root) {
                Task { await analyze(root) }
            }
        case .systemDataSheet:
            requestedShowSystemDataSheet = true
            selection = .analyze
        }
    }
}

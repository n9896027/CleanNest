import AppKit
import Foundation
import CleanNestCore
import CleanNestMutation

enum SpaceAdvisorPendingConfirmation: Identifiable, Equatable {
    case safeAllInOne(SpaceSavingSafeCleanupPlan)
    case agentSafeCaches(estimatedBytes: Int64, providerNames: [String])
    case agentOptionalItem(AgentOptionalTrashItem)
    case trashVirtualDisk(engine: ContainerEngineKind, estimatedBytes: Int64, clue: String)
    case removeSimulatorRuntime(id: String, displayName: String, estimatedBytes: Int64, bootedDeviceNames: [String])
    case shutdownBootedSimulators(bootedDeviceNames: [String])

    var id: String {
        switch self {
        case .safeAllInOne:
            return "safe-all-in-one"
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
        }
    }
}

@MainActor
extension AppStore {
    func recomputeSpaceSavingAdvisorReport() {
        let volume = diskVolumeSnapshot
            ?? DiskVolumeSnapshot.capture(for: Self.startupDiskRoot)
        systemDataState.loadPersistedIfNeeded(demoMode: demoMode)
        let modelSnapshot: LocalModelStorageLedgerSnapshot? =
            (localModelStorageLedger.entries.isEmpty && localModelStorageLedger.orphanBlobs.isEmpty)
            ? nil
            : localModelStorageLedger
        spaceAdvisorReport = SpaceSavingAdvisor.evaluate(
            volume: volume,
            cleanupCandidates: cleanupCandidates,
            containerSnapshot: containerSimulatorSnapshot,
            nativeTools: nativeDeveloperStorageSnapshot,
            agentSnapshot: agentWorkspaceSnapshot,
            modelLedger: modelSnapshot,
            applications: applications,
            systemData: systemDataState.report,
            diskReport: diskReport
        )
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

            // Step 1/6: Cleanup caches, logs, downloads & duplicates
            if !self.isWorking {
                await self.scanCleanup()
            }
            self.spaceAdvisorCompletedSteps = 1
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 2/6: Containers & Xcode Simulators
            self.spaceAdvisorStageText = CNL10n.string("正在检查容器虚拟硬盘与 Xcode 虚拟手机系统…")
            await self.refreshContainerSimulatorGovernance()
            self.spaceAdvisorCompletedSteps = 2
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 3/6: Native Developer CLI Tools (Homebrew / uv / pnpm)
            self.spaceAdvisorStageText = CNL10n.string("正在检查 Homebrew 与开发包管理器旧缓存…")
            await self.refreshNativeDeveloperStorage()
            self.spaceAdvisorCompletedSteps = 3
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 4/6: Local LLM weights & orphan blobs
            self.spaceAdvisorStageText = CNL10n.string("正在盘点本地开源大模型与残留分片…")
            await self.refreshLocalModelCatalog()
            self.spaceAdvisorCompletedSteps = 4
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 5/6: AI Agent Workspaces
            self.spaceAdvisorStageText = CNL10n.string("正在分析各款 AI 助手缓存、旧日志与沙盒占用…")
            await self.refreshAgentWorkspace()
            self.spaceAdvisorCompletedSteps = 5
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 6/6: Installed Applications (>= 1 GB)
            self.spaceAdvisorStageText = CNL10n.string("正在统计 1 GB 以上大型软件体积…")
            if !self.isWorking {
                await self.scanApplications()
            }
            self.spaceAdvisorCompletedSteps = 6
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
        lastTechnicalDetail = CNL10n.string("已取消一键省空间扫描；已完成分项的建议仍保留。")
        recomputeSpaceSavingAdvisorReport()
    }

    func requestSafeAllInOneCleanup() {
        guard let plan = spaceAdvisorReport?.safeCleanupPlan, plan.hasExecutableWork else { return }
        guard !spaceAdvisorIsExecutingAction else { return }
        spaceAdvisorPendingConfirmation = .safeAllInOne(plan)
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

        case .agentSafeCaches:
            guard let snap = agentWorkspaceSnapshot else {
                spaceAdvisorFeedbackMessage = CNL10n.string("尚未加载 AI 助手扫描结果，请先点击重新扫描。")
                spaceAdvisorFeedbackIsWarning = true
                return
            }
            spaceAdvisorExecutionStageText = CNL10n.string("正在核对活跃进程并将静置 AI 助手缓存移入废纸篓…")
            do {
                let outcome = try await AgentSafeCacheMutator().trashSafeAgentCaches(snapshot: snap)
                recordActivityEntry(
                    ActivityEntry(
                        title: CNL10n.string("无损清理 AI 助手缓存"),
                        detail: outcome.summary,
                        outcome: .success,
                        affectedItems: max(1, outcome.movedItemCount),
                        bytes: max(outcome.measuredFreedBytes, outcome.estimatedMovedBytes),
                        category: .cleanup
                    )
                )
                await refreshAgentWorkspace()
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
                recordActivityEntry(
                    ActivityEntry(
                        title: CNL10n.format("移入废纸篓：%@", item.title),
                        detail: outcome.summary,
                        outcome: .success,
                        affectedItems: max(1, outcome.movedItemCount),
                        bytes: max(outcome.measuredFreedBytes, outcome.estimatedMovedBytes),
                        category: .cleanup
                    )
                )
                await refreshAgentWorkspace()
                spaceAdvisorFeedbackMessage = outcome.summary
                spaceAdvisorFeedbackIsWarning = false
            } catch {
                spaceAdvisorFeedbackMessage = error.localizedDescription
                spaceAdvisorFeedbackIsWarning = true
            }

        case let .trashVirtualDisk(engine, _, _):
            spaceAdvisorExecutionStageText = CNL10n.format("正在复核进程占用并将 %@ 虚拟硬盘移入废纸篓…", engine.displayName)
            let result = await performTrashStoppedVirtualDisk(engine: engine)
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
        }
    }

    private func executeSafeAllInOnePlan(_ plan: SpaceSavingSafeCleanupPlan) async {
        let freeBefore = currentDiskCapacity()?.free ?? diskFreeBytes
        var movedToTrashBytes: Int64 = 0
        var warnings: [String] = []

        // 1. Recommended system & developer caches -> Trash + Ledger
        let recommended = cleanupCandidates.filter(\.isRecommended)
        if !recommended.isEmpty {
            spaceAdvisorExecutionStageText = CNL10n.string("正在将系统与开发推荐缓存移入废纸篓…")
            selectedCleanupIDs = Set(recommended.map(\.id))
            let beforeCount = cleanupCandidates.count
            await trashSelectedCleanup()
            if cleanupCandidates.count < beforeCount {
                movedToTrashBytes += plan.recommendedCleanupBytes
            }
        }

        // 2. AI Agent settled caches/logs/temp across all detected providers -> Trash
        if plan.agentSafeCacheBytes > 0, let agentSnap = agentWorkspaceSnapshot {
            spaceAdvisorExecutionStageText = CNL10n.string("正在无损清理各款 AI 助手缓存与旧日志（保留登录与聊天记录）…")
            do {
                let agentOut = try await AgentSafeCacheMutator().trashSafeAgentCaches(snapshot: agentSnap)
                movedToTrashBytes += agentOut.estimatedMovedBytes
                if agentOut.movedItemCount > 0 {
                    recordActivityEntry(
                        ActivityEntry(
                            title: CNL10n.string("无损清理 AI 助手缓存"),
                            detail: agentOut.summary,
                            outcome: .success,
                            affectedItems: agentOut.movedItemCount,
                            bytes: max(agentOut.measuredFreedBytes, agentOut.estimatedMovedBytes),
                            category: .cleanup
                        )
                    )
                    await refreshAgentWorkspace()
                }
            } catch {
                warnings.append(error.localizedDescription)
            }
        }

        // 3. Safe Container BuildKit / <none> layers & idle Simulator caches
        if let cSnap = containerSimulatorSnapshot {
            let mutator = ContainerSimulatorMutator()
            var didMutateContainerOrSim = false
            let safeActions: [ContainerSimulatorActionKind] = [
                .pruneDockerBuildCache,
                .pruneDockerDanglingImages,
                .deleteUnavailableSimulators,
                .trashCoreSimulatorCaches
            ]
            for act in safeActions where cSnap.isActionEligible(act) {
                spaceAdvisorExecutionStageText = CNL10n.format("正在执行：%@…", CNL10n.string(act.title))
                do {
                    let out = try await mutator.execute(act)
                    didMutateContainerOrSim = true
                    if act == .trashCoreSimulatorCaches {
                        movedToTrashBytes += cSnap.simulator.coreSimulatorCacheBytes
                    }
                    recordActivityEntry(
                        ActivityEntry(
                            title: CNL10n.string(act.title),
                            detail: out.summary,
                            outcome: .success,
                            affectedItems: max(1, out.trashedItemCount),
                            bytes: max(out.measuredFreedBytes, cSnap.estimatedBytes(for: act)),
                            category: .cleanup
                        )
                    )
                } catch {
                    warnings.append(error.localizedDescription)
                }
            }
            if didMutateContainerOrSim {
                await refreshContainerSimulatorGovernance()
            }
        }

        // 4. Orphan Local LLM Blobs -> Trash
        if !localModelStorageLedger.orphanBlobs.isEmpty {
            spaceAdvisorExecutionStageText = CNL10n.string("正在清理无引用的大模型残留分片…")
            let blobs = localModelStorageLedger.orphanBlobs
            for blob in blobs {
                movedToTrashBytes += max(0, blob.allocatedBytes)
                await trashOllamaPartialBlob(blob)
            }
        }

        // 5. Ready Native CLI Tools (Homebrew / uv / pnpm / Hugging Face)
        for tool in plan.readyNativeTools {
            if tool == .gitWorktree && nativeGitRepository == nil { continue }
            spaceAdvisorExecutionStageText = CNL10n.format("正在通过 %@ 官方命令回收旧安装包…", tool.displayName)
            await runNativeDeveloperStorageCleanup(tool)
        }

        refreshDiskCapacity()
        let freeAfter = currentDiskCapacity()?.free ?? diskFreeBytes
        let immediateDelta = max(0, freeAfter - freeBefore)

        var parts: [String] = []
        if movedToTrashBytes > 0 {
            parts.append(CNL10n.format("已将约 %@ 缓存与旧日志移入废纸篓（清空废纸篓前可随时放回）", CleanNestFormatting.bytes(movedToTrashBytes)))
        }
        if immediateDelta > 0 {
            parts.append(CNL10n.format("APFS 即时可用空间已增加 %@", CleanNestFormatting.bytes(immediateDelta)))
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
                Task { await refreshLocalModelCatalog() }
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

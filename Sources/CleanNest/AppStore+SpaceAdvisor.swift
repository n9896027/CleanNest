import AppKit
import Foundation
import CleanNestCore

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
        guard !spaceAdvisorIsRunning else { return }

        spaceAdvisorIsRunning = true
        spaceAdvisorCompletedSteps = 0
        spaceAdvisorStageText = CNL10n.string("正在检查受保护目录状态与清理候选…")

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
            self.spaceAdvisorStageText = CNL10n.string("正在对账容器虚拟盘与 Xcode 模拟器缓存…")
            await self.refreshContainerSimulatorGovernance()
            self.spaceAdvisorCompletedSteps = 2
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 3/6: Native Developer CLI Tools (Homebrew / uv / pnpm)
            self.spaceAdvisorStageText = CNL10n.string("正在预演 Homebrew 与开发工具链可瘦身缓存…")
            await self.refreshNativeDeveloperStorage()
            self.spaceAdvisorCompletedSteps = 3
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 4/6: Local LLM weights & orphan blobs
            self.spaceAdvisorStageText = CNL10n.string("正在盘点本地大模型独占权重与孤儿分片…")
            await self.refreshLocalModelCatalog()
            self.spaceAdvisorCompletedSteps = 4
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 5/6: AI Agent Workspaces
            self.spaceAdvisorStageText = CNL10n.string("正在扫描 AI Agent 可再生缓存与历史备份…")
            await self.refreshAgentWorkspace()
            self.spaceAdvisorCompletedSteps = 5
            self.recomputeSpaceSavingAdvisorReport()
            guard !Task.isCancelled else { return }

            // Step 6/6: Installed Applications (>= 1 GB)
            self.spaceAdvisorStageText = CNL10n.string("正在统计大型应用体积…")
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

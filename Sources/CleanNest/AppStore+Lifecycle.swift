import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    func bootstrap() async {
        if demoMode { return }
        await historyLoadTask?.value
        guard !hasShutdownForTermination else { return }
        // Fast, zero-network, zero-XPC cold-start load of offline CN1 license & Pro value ledger (< 1 ms).
        await bootstrapProStateLightweight()
        let ruleCatalogStore = agentRuleCatalogStore
        let operation = ruleCatalogStore.beginOperation()
        let loadedRuleState = await Task.detached(priority: .utility) {
            ruleCatalogStore.load()
        }.value
        if ruleCatalogStore.isCurrent(operation) {
            agentWorkspaceState.applyLoadedRules(loadedRuleState)
        }
        guard !hasShutdownForTermination else { return }
        monitoringQuiet = quietMenuBar
        monitoringStarted = true
        let workloads = AppLifecyclePolicy.bootstrapWorkloads(
            menuBarMonitoringEnabled: menuBarConfiguration.isEnabled,
            localModelMenuBarEnabled: localModelMenuBarEnabled
        )
        if workloads.contains(.nativeMenuBarMonitor) {
            startNativeMonitoring()
        }
        if workloads.contains(.metricsStorage) {
            await prepareMetricsStorage()
        }
        startMetricsSampling()
        if workloads.contains(.localModelRuntimeDiscovery) {
            startLocalModelRuntimeMonitoring()
        }
        scheduleAutomaticAppUpdateCheck()
    }

    func activatePage(_ page: SidebarItem) async {
        if activeLifecyclePage != page {
            deactivatePage(activeLifecyclePage)
            activeLifecyclePage = page
        }

        if suppressNextAutomaticScanForHistory {
            suppressNextAutomaticScanForHistory = false
            return
        }

        let workloads = AppLifecyclePolicy.foregroundWorkloads(for: page.lifecycleSurface)
        switch page.lifecycleSurface {
        case .overview:
            await loadIncidentSnapshotsIfNeeded()
            guard !Task.isCancelled, selection == .overview else { return }
            await refreshUnifiedMemorySandbox()
        case .runtimeProcesses:
            runtimeProcessReleaseTask?.cancel()
            runtimeProcessReleaseTask = nil
            if workloads.contains(.agentProcessTopology) {
                await refreshAgentProcessTopology()
            }
        case .portRadar:
            portRadarReleaseTask?.cancel()
            portRadarReleaseTask = nil
            if workloads.contains(.localPortRadar) {
                await refreshLocalPortRadar()
            }
        case .devDoctor:
            if workloads.contains(.macDevDoctor) {
                await refreshMacDevDoctor()
            }
            if healthAndRepairMode == .repair {
                await preflightAllMaintenanceIfNeeded()
            }
        case .desktopWidgets:
            selectedSettingsSection = .menuBar
            loadWidgetSnapshotIfNeeded()
            await loadIncidentSnapshotsIfNeeded()
            if unifiedMemorySandbox == nil || runtimeGuardSummary.portSampledAt == nil {
                await refreshWidgetSnapshotNow()
            }
        case .maintenance:
            await preflightAllMaintenanceIfNeeded()
        case .activity:
            refreshCleanupExecutionLedgerPresence()
            await prepareAgentRecoveryRecords()
        case .cleanup, .spaceAdvisor:
            await prepareEvolutionMemory()
            refreshCleanupExecutionLedgerPresence()
            if workloads.contains(.fullDiskAccessProbe) {
                await refreshFullDiskAccessProbe()
            }
        case .containersAndSimulators:
            if workloads.contains(.containerSimulatorAudit) {
                await refreshContainerSimulatorGovernance()
            }
            if developerToolsMode == .toolCaches, nativeDeveloperStorageSnapshot == nil {
                await refreshNativeDeveloperStorage()
            }
        case .applications:
            if workloads.contains(.fullDiskAccessProbe) {
                await refreshFullDiskAccessProbe()
            }
        case .disk:
            refreshDiskPresentation()
            await ensureDiskManualDecisionsLoaded()
            if workloads.contains(.fullDiskAccessProbe) {
                await refreshFullDiskAccessProbe()
            }
        case .systemStatus:
            systemStatusReleaseTask?.cancel()
            systemStatusReleaseTask = nil
            await loadIncidentSnapshotsIfNeeded()
            guard !Task.isCancelled else { return }
            if storeNeedsHardwareLongevityRefresh {
                Task { [weak self] in
                    await self?.refreshHardwareLongevity()
                }
            }
            if workloads.contains(.metricHistory) {
                await refreshMetricHistory()
            }
            guard !Task.isCancelled else { return }
            if workloads.contains(.processInspection) {
                await refreshSystemStatus()
            }
        case .agentWorkspace:
            agentWorkspaceReleaseTask?.cancel()
            agentWorkspaceReleaseTask = nil
            await prepareAgentRecoveryRecords()
            if workloads.contains(.agentWorkspaceScan), agentWorkspaceSnapshot == nil {
                await refreshAgentWorkspace()
            }
            guard !Task.isCancelled, selection == .agentWorkspace else { return }
            if let requestedProvider = consumePendingAgentWorkspaceDetailProvider() {
                await openAgentWorkspaceDetail(requestedProvider)
            }
            guard !Task.isCancelled, selection == .agentWorkspace else { return }
            if workloads.contains(.nativeDeveloperStorage), nativeDeveloperStorageSnapshot == nil {
                await refreshNativeDeveloperStorage()
            }
            guard !Task.isCancelled, selection == .agentWorkspace else { return }
            if adeInsightPhase == .idle, !hasAnyADEInsightReport, !demoMode {
                Task { [weak self] in
                    await self?.refreshADEInsights()
                }
            }
            startAgentWorkspaceMonitoring()
        case .localModels:
            if workloads.contains(.localModelCatalog) {
                await refreshLocalModelCatalog()
            }
            guard !Task.isCancelled else { return }
            if workloads.contains(.localModelRuntimeDiscovery) {
                await refreshLocalModelRuntimes(force: true)
            }
            guard !Task.isCancelled else { return }
            if workloads.contains(.localAIProbe), localAIEnabled { await probeLocalAI() }
        case .learning:
            await prepareEvolutionMemory()
        case .proCockpit:
            proCockpitReleaseTask?.cancel()
            proCockpitReleaseTask = nil
            await activateProCockpit()
        case .settings:
            break
        }
    }

    func activateSettingsSection(_ section: CleanNestSettingsSection) async {
        guard selection == .settings else { return }
        selectedSettingsSection = section
        let workloads = AppLifecyclePolicy.foregroundWorkloads(forSettingsSection: section)
        if workloads.contains(.fullDiskAccessProbe) {
            await refreshFullDiskAccessProbe()
        }
        guard !Task.isCancelled, selection == .settings,
              selectedSettingsSection == section else { return }
        if workloads.contains(.localModelCatalog) {
            await refreshLocalModelCatalog()
        }
        guard !Task.isCancelled, selection == .settings,
              selectedSettingsSection == section else { return }
        if workloads.contains(.localModelRuntimeDiscovery) {
            await refreshLocalModelRuntimes(force: true)
        }
        guard !Task.isCancelled, selection == .settings,
              selectedSettingsSection == section else { return }
        if workloads.contains(.localAIProbe), localAIEnabled {
            await probeLocalAI()
        }
        guard !Task.isCancelled, selection == .settings,
              selectedSettingsSection == section else { return }
        if section == .historyAndStorage {
            await loadIncidentSnapshotsIfNeeded()
        } else if section == .advanced {
            refreshCLIMCPIntegrationStatus()
        } else if section == .thermal {
            refreshThermalSettings()
        }
    }

    func openSettings(_ section: CleanNestSettingsSection) {
        if section == .thermal {
            refreshThermalSettings()
            selectedProSection = .turboAndTelemetry
            requestedSnapshotScrollTarget = "thermal-control"
            selection = .proCockpit
            return
        }
        selectedSettingsSection = section
        selection = .settings
    }

    private var storeNeedsHardwareLongevityRefresh: Bool {
        !demoMode && hardwareLongevity == nil && !hardwareLongevityIsRefreshing
    }

    func openAgentNativeTools() {
        pendingAgentWorkspaceDetailProvider = nil
        agentWorkspaceState.selectedProvider = nil
        agentWorkspaceState.showingNativeTools = false
        openDeveloperTools(mode: .toolCaches)
    }

    func openActivityDetail(_ id: UUID) {
        requestedActivityDetailID = id
        selection = .activity
    }

    func setMainWindowVisible(_ visible: Bool) {
        if visible {
            mainWindowReleaseTask?.cancel()
            mainWindowReleaseTask = nil
            if !isMainWindowVisible {
                isMainWindowVisible = true
                fitMainWindowToVisibility()
                syncThermalDetailSampling()
            }
            return
        }

        guard isMainWindowVisible || mainWindowReleaseTask == nil else { return }
        if CleanNestLaunchContext.menuBarOnly && isMainWindowVisible {
            isMainWindowVisible = false
            fitMainWindowToVisibility()
            releaseHiddenMainWindowResources()
            syncThermalDetailSampling()
            return
        }

        mainWindowReleaseTask?.cancel()
        mainWindowReleaseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            if let mainWin = NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }),
               mainWin.isVisible && !mainWin.isMiniaturized {
                self.mainWindowReleaseTask = nil
                return
            }
            if self.isMainWindowVisible {
                self.isMainWindowVisible = false
            }
            self.fitMainWindowToVisibility()
            self.releaseHiddenMainWindowResources()
            self.syncThermalDetailSampling()
            self.mainWindowReleaseTask = nil
        }
    }

    /// A silent menu-bar process keeps a 1×1 ordered-out window so SwiftUI can
    /// connect the status items without a full-size layer and IOAccelerator surface.
    func fitMainWindowToVisibility() {
        let visible = isMainWindowVisible
        for window in NSApp.windows where window.canBecomeMain && !(window is NSPanel) {
            if visible {
                window.isRestorable = true
                if window.frame.width < 800 || window.frame.height < 500 {
                    window.setContentSize(NSSize(width: 1120, height: 760))
                }
            } else if CleanNestLaunchContext.menuBarOnly {
                window.isRestorable = false
                window.setFrame(NSRect(x: 0, y: 0, width: 1, height: 1), display: false)
                window.orderOut(nil)
            }
        }
    }

    private func releaseHiddenMainWindowResources() {
        deactivatePage(activeLifecyclePage)
        activeLifecyclePage = nil
        isSystemStatusProcessTabVisible = false
        syncLiveProcessSampling()

        if !isWorking && !cleanupScanIsActive && activeDiskScanTask == nil && !spaceAdvisorIsRunning {
            diskReport = nil
            diskPartialReport = nil
            diskEvidenceReport = nil
            diskPreviousEvidenceReport = nil
            diskAIChildContexts.removeAll(keepingCapacity: false)
            if !isMenuBarPopoverVisible {
                memoryProcesses.removeAll(keepingCapacity: false)
                memoryAnalysis = nil
            }
            metricHistory.removeAll(keepingCapacity: false)
            runtimeGuardSummary.record(processTopology: agentProcessTopology)
            agentProcessTopology = .empty
            runtimeGuardSummary.record(portRadar: localPortRadar)
            localPortRadar = .empty
            agentWorkspaceState.releaseHeavyDetails()
            releaseProCockpitHeavyState()
            FileThumbnailCache.shared.invalidate()
        }

        Task { [weak self] in
            _ = await self?.relieveAllocatorPressure()
        }
    }

    func deactivatePage(_ page: SidebarItem?) {
        guard let page else { return }
        guard AppLifecyclePolicy.releasesHeavyPresentationData(whenLeaving: page.lifecycleSurface) else {
            return
        }
        switch page.lifecycleSurface {
        case .agentWorkspace:
            pendingAgentWorkspaceDetailProvider = nil
            activeAgentWorkspaceScanTask?.cancel()
            if adeInsightPhase.isScanning {
                cancelADEInsightsScan()
            }
            agentWorkspaceMonitorTask?.cancel()
            agentWorkspaceMonitorTask = nil
            scheduleAgentWorkspaceRelease()
        case .systemStatus:
            scheduleSystemStatusRelease()
        case .runtimeProcesses:
            scheduleRuntimeProcessRelease()
        case .portRadar:
            schedulePortRadarRelease()
        case .proCockpit:
            if !proLicenseOverview.isProUnlocked {
                discardProAutopilotDraft()
            }
            updateTelemetrySurfaceVisibility(.closedReleased, for: .mainWindowProWorkbench)
            scheduleProCockpitRelease()
        default:
            break
        }
    }

    func scheduleAgentWorkspaceRelease() {
        agentWorkspaceReleaseTask?.cancel()
        agentWorkspaceReleaseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(15))
            } catch {
                return
            }
            guard let self, self.selection != .agentWorkspace,
                  !self.agentWorkspaceRecoveryPhase.isBusy else { return }
            self.agentWorkspaceState.releaseHeavyDetails()
            self.scheduleAgentWorkspaceAllocatorRelief()
        }
    }

    func scheduleSystemStatusRelease() {
        systemStatusReleaseTask?.cancel()
        systemStatusReleaseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(15))
            } catch {
                return
            }
            guard let self, self.selection != .status, !self.isMenuBarPopoverVisible else { return }
            self.memoryProcesses.removeAll(keepingCapacity: false)
            self.memoryAnalysis = nil
            self.metricHistory.removeAll(keepingCapacity: false)
            self.forceTerminationProcessID = nil
            self.systemStatusReleaseTask = nil
            self.scheduleAgentWorkspaceAllocatorRelief()
        }
    }

    func setMonitorSleep(system: Bool? = nil, display: Bool? = nil) {
        if (system == true && !systemSleeping) || (display == true && !displaySleeping) {
            sleepGeneration &+= 1
        }
        if let system { systemSleeping = system }
        if let display { displaySleeping = display }
        let sleeping = systemSleeping || displaySleeping
        guard monitorSleeping.value != sleeping else { return }
        if !sleeping { wakeBoundary = Date() }
        monitorSleeping.send(sleeping)
        if sleeping { nativeMonitorSample = nil }
        if !sleeping && monitoringStarted && !hasShutdownForTermination && menuBarConfiguration.isEnabled {
            startNativeMonitoring()
        }
    }

    func systemWillSleep() {
        setMonitorSleep(system: true)
        setMenuBarPopoverVisible(false)
        isSystemStatusProcessTabVisible = false
        syncLiveProcessSampling()
        syncThermalDetailSampling()
        handBackThermalControlForSleep()
        let recorder = incidentFlightRecorder
        Task.detached(priority: .utility) {
            await recorder.resetRuntimeState()
        }
        systemDataState.cancel()
        automaticAppUpdateCheckTask?.cancel()
        automaticAppUpdateCheckTask = nil
        periodicAppUpdateCheckTask?.cancel()
        periodicAppUpdateCheckTask = nil
        if appUpdateCheckIsAutomatic {
            appUpdateCheckID = UUID()
            appUpdateCheckIsAutomatic = false
            appUpdateState = .idle
        }
        if appUpdateDownloadState.isBusy { invalidateAppUpdateDownload(removeFile: true) }
        if activeCleanupScanTask != nil { cancelCleanupScan() }
        if activeDiskScanTask != nil { cancelDiskAnalysis() }
        if activeAgentWorkspaceScanTask != nil {
            pendingAgentWorkspaceDetailProvider = nil
            agentWorkspaceScanID = UUID()
            activeAgentWorkspaceScanTask?.cancel()
            activeAgentWorkspaceScanTask = nil
            agentWorkspaceDetailScanningProvider = nil
            agentWorkspacePhase = agentWorkspaceSnapshot == nil ? .idle : .ready
            agentWorkspaceDiagnostic = "Mac 即将休眠；Agent 扫描已取消，上一次完整结果保持不变。"
        }
        localModelRuntimeDiagnostic = "Mac 即将休眠；CleanNest 不停止模型服务，唤醒后会重新核对进程、端口、模型和守护关系。"
    }

    func systemDidWake() async {
        setMonitorSleep(system: false)
        thermalCoordinator.noteWake()
        thermalSuspended = false
        let now = Date()
        localModelLastWakeCheckAt = now
        localModelRuntimeTransitions.insert(
            LocalModelRuntimeTransition(
                date: now,
                kind: .wakeRecheck,
                runtimeID: "system:wake",
                title: "唤醒后重新核对模型服务",
                detail: "正在重新读取进程、端口、客户端连接、平台 API 与自动拉起来源。"
            ),
            at: 0
        )
        localModelRuntimeTransitions = Array(localModelRuntimeTransitions.prefix(24))
        await refreshLocalModelRuntimes(force: true)
        if localAIEnabled { await probeLocalAI() }
        scheduleAutomaticAppUpdateCheck()
    }

    func refreshFullDiskAccessProbe() async {
        waitingForFullDiskAccessReturn = false
        didResignAfterOpeningFullDiskAccessSettings = false
        guard !demoMode else {
            fullDiskAccessProbeResult = .accessible
            fullDiskAccessProbeIsRunning = false
            fullDiskAccessProbeCompletedAt = Date()
            return
        }

        let requestID = UUID()
        fullDiskAccessProbeID = requestID
        fullDiskAccessProbeIsRunning = true
        let homeDirectory = FileManager.default.homeDirectoryForCurrentUser
        let result = await Task.detached(priority: .utility) {
            Self.performFullDiskAccessProbe(homeDirectory: homeDirectory)
        }.value
        guard fullDiskAccessProbeID == requestID else { return }

        fullDiskAccessProbeResult = result
        fullDiskAccessProbeIsRunning = false
        fullDiskAccessProbeCompletedAt = Date()
        if result == .accessible {
            diskPrivacyBlockMessage = nil
        }
        if let selectedApplication {
            await loadLeftovers(for: selectedApplication)
        }
    }

    func applicationDidResignActive() {
        applicationIsActive = false
        agentWorkspaceMonitorTask?.cancel()
        agentWorkspaceMonitorTask = nil
        guard waitingForFullDiskAccessReturn else { return }
        didResignAfterOpeningFullDiskAccessSettings = true
    }

    func applicationDidBecomeActive() async {
        applicationIsActive = true
        scheduleAutomaticAppUpdateCheck()
        presentDeferredUpdatePromptIfIdle()
        if selection == .agentWorkspace, activeLifecyclePage == .agentWorkspace {
            startAgentWorkspaceMonitoring()
        }
        if selection == .cleanup {
            refreshCleanupExecutionLedgerPresence()
        }
        if !demoMode,
           Date().timeIntervalSince(localModelRuntimeSnapshot.capturedAt) >= 15 {
            await refreshLocalModelRuntimes()
        }
        guard waitingForFullDiskAccessReturn,
              didResignAfterOpeningFullDiskAccessSettings else { return }
        waitingForFullDiskAccessReturn = false
        didResignAfterOpeningFullDiskAccessSettings = false
        await refreshFullDiskAccessProbe()
    }

    nonisolated static func performFullDiskAccessProbe(
        homeDirectory: URL
    ) -> FullDiskAccessProbeResult {
        // Some Macs have no per-user TCC.db. Test the system location too,
        // without reading database contents or inferring a permission switch.
        let probeURLs = [
            homeDirectory.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db"),
            URL(fileURLWithPath: "/Library/Application Support/com.apple.TCC/TCC.db")
        ]
        var errorCodes: [Int32] = []
        for probeURL in probeURLs {
            let result = probeURL.path.withCString { path -> (Int32, Int32) in
                let descriptor = Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
                return (descriptor, descriptor >= 0 ? 0 : errno)
            }
            errorCodes.append(result.1)
            if result.0 >= 0 {
                Darwin.close(result.0)
                return .accessible
            }
        }
        return FullDiskAccessProbeResult.classifyProbeResults(errorCodes)
    }

    // A sleeping hourly autopilot Task is a scheduler. Its mutating pass owns
    // the write flag, including while cancellation is unwinding. An empty Turbo
    // journal has no apps to restore. Updater bookkeeping never blocks itself.
    var activeDestructiveOrWriteOperationReasons: [String] {
        var reasons: [String] = []
        if ledgerWriteInFlight { reasons.append(CNL10n.string("清理记录写入")) }
        if case .executing = phase { reasons.append(CNL10n.string("清理与执行")) }
        if cleanupRestoringItemID != nil || cleanupRestoringRecordID != nil {
            reasons.append(CNL10n.string("恢复清理项目"))
        }
        if ejectingMountedInstallerID != nil { reasons.append(CNL10n.string("推出安装磁盘")) }
        if proIsExecutingAction { reasons.append(CNL10n.string("Pro 操作")) }
        if proTurboJournal?.terminatedApps.isEmpty == false {
            reasons.append(CNL10n.string("待恢复的 Turbo 会话"))
        }
        if proAutopilotBackgroundPassExecuting { reasons.append(CNL10n.string("后台自动清理")) }
        if spaceAdvisorIsExecutingAction { reasons.append(CNL10n.string("空间优化")) }
        if localModelStorageActionID != nil || stoppingExternalLocalModelRuntimeID != nil
            || localAIServiceState == .starting || localAIServiceState == .stopping {
            reasons.append(CNL10n.string("本地模型操作"))
        }
        if let session = applicationUninstallSession, session.completedAt == nil {
            reasons.append(CNL10n.string("卸载应用"))
        }
        if containerSimulatorRunningAction != nil || containerSimulatorIsRunningTargetedAction {
            reasons.append(CNL10n.string("容器与模拟器清理"))
        }
        if agentWorkspaceState.recoveryPhase.isBusy || nativeDeveloperStorageActionTool != nil {
            reasons.append(CNL10n.string("工作区恢复或开发工具清理"))
        }
        if maintenanceIsBusy || maintenanceTokenLock.activeToken != nil {
            reasons.append(CNL10n.string("系统维护"))
        }
        if orphanProcessReapIsRunning || terminatingMemoryProcessID != nil
            || trashingBrokenLaunchAgents || trashingBrokenSymlinks {
            reasons.append(CNL10n.string("结束进程或清理失效项目"))
        }
        if thermalControlInFlight || thermalCoordinator.hasActiveControl
            || thermalAutopilotEnabled || thermalManualPercent != nil {
            reasons.append(CNL10n.string("风扇温控接管"))
        }
        return reasons
    }

    var hasActiveDestructiveOrWriteOperation: Bool {
        !activeDestructiveOrWriteOperationReasons.isEmpty
    }

    var activeOperationDescription: String {
        activeDestructiveOrWriteOperationReasons.joined(separator: " · ")
    }

    func shutdownLocalAI() {
        localAIRuntime.stopOwnedProcess()
        localAIProcessOwned = false
    }

    func syncActiveWriteOperationLock() {
        guard !demoMode else { return }
        let summary = hasActiveDestructiveOrWriteOperation ? activeOperationDescription : nil
        guard summary != lastSyncedActiveWriteLockSummary else { return }
        lastSyncedActiveWriteLockSummary = summary
        let overrideURL = activeWriteLockCacheDirectoryOverride
        if let summary {
            let lock = AppUpdateActiveWriteLock(operationSummary: summary)
            if let overrideURL {
                if let cache = try? AppUpdateCacheDirectory(overrideURL) {
                    try? cache.writeActiveWriteLock(lock)
                }
            } else if let cache = try? AppUpdateCacheDirectory.prepare() {
                try? cache.writeActiveWriteLock(lock)
            }
        } else {
            clearActiveWriteOperationLock()
        }
    }

    func clearActiveWriteOperationLock() {
        lastSyncedActiveWriteLockSummary = nil
        guard !demoMode else { return }
        if let overrideURL = activeWriteLockCacheDirectoryOverride {
            if let cache = try? AppUpdateCacheDirectory(overrideURL) {
                try? cache.removeActiveWriteLock()
            }
        } else if let cache = AppUpdateCacheDirectory.existing() {
            try? cache.removeActiveWriteLock()
        }
    }

    func shutdownForTermination() {
        guard !hasShutdownForTermination else { return }
        hasShutdownForTermination = true
        stopAgentAutopilotServices()
        activeWriteLockObserver?.cancel()
        activeWriteLockObserver = nil
        clearActiveWriteOperationLock()
        bootstrapTask?.cancel()
        bootstrapTask = nil
        restoreVerifiedAppUpdateTask?.cancel()
        restoreVerifiedAppUpdateTask = nil
        proLedgerTask?.cancel()
        proLedgerTask = nil
        periodicAppUpdateCheckTask?.cancel()
        periodicAppUpdateCheckTask = nil
        pendingDeferredUpdatePromptRelease = nil
        workspaceValidationTask?.cancel()
        thermalExpiryTask?.cancel()
        thermalExpiryTask = nil
        if thermalCoordinator.hasActiveControl || thermalAutopilotEnabled || thermalManualPercent != nil || thermalControlInFlight {
            handBackThermalControlForSleep()
        }
        QuickLookPreviewController.shared.dismiss()
        FileThumbnailCache.shared.invalidate()
        isMenuBarPopoverVisible = false
        isSystemStatusProcessTabVisible = false
        liveProcessSamplingID = UUID()
        liveProcessSamplingTask?.cancel()
        liveProcessSamplingTask = nil
        systemDataState.cancel()
        metricsSamplingTask?.cancel()
        metricsSamplingTask = nil
        nativeMonitorSamplingID = UUID()
        nativeMonitorTask?.cancel()
        nativeMonitorTask = nil
        localModelDiscoveryID = UUID()
        localModelRuntimeMonitorTask?.cancel()
        localModelRuntimeMonitorTask = nil
        localModelDiscoveryIsRunning = false
        pendingAgentWorkspaceDetailProvider = nil
        agentWorkspaceScanID = UUID()
        activeAgentWorkspaceScanTask?.cancel()
        activeAgentWorkspaceScanTask = nil
        agentWorkspaceMonitorTask?.cancel()
        agentWorkspaceMonitorTask = nil
        agentWorkspaceReleaseTask?.cancel()
        agentWorkspaceReleaseTask = nil
        systemStatusReleaseTask?.cancel()
        systemStatusReleaseTask = nil
        runtimeProcessReleaseTask?.cancel()
        runtimeProcessReleaseTask = nil
        activeSpaceAdvisorTask?.cancel()
        activeSpaceAdvisorTask = nil
        portRadarReleaseTask?.cancel()
        portRadarReleaseTask = nil
        proCockpitReleaseTask?.cancel()
        proCockpitReleaseTask = nil
        proBandwidthSamplingTask?.cancel()
        proBandwidthSamplingTask = nil
        activeLocalModelDescriptorsRefreshTask?.cancel()
        activeLocalModelDescriptorsRefreshTask = nil
        proAutopilotBackgroundTask?.cancel()
        proAutopilotBackgroundTask = nil
        proModelVaultScanTask?.cancel()
        proModelVaultScanTask = nil
        mainWindowReleaseTask?.cancel()
        mainWindowReleaseTask = nil
        widgetSnapshotSyncTask?.cancel()
        widgetSnapshotSyncTask = nil
        runtimeProcessRefreshID = UUID()
        portRadarRefreshID = UUID()
        memorySandboxRefreshID = UUID()
        devDoctorRefreshID = UUID()
        hardwareLongevityRefreshID = UUID()
        containerSimulatorRefreshID = UUID()
        systemAlertPersistenceTask?.cancel()
        systemAlertPersistenceTask = nil
        if !demoMode {
            enqueueAlertSave()
            saveMaintenanceHistory()
        }
        fullDiskAccessProbeID = UUID()
        appUpdateCheckID = UUID()
        appUpdateCheckIsAutomatic = false
        automaticAppUpdateCheckTask?.cancel()
        automaticAppUpdateCheckTask = nil
        if appUpdateDownloadState.isBusy { invalidateAppUpdateDownload(removeFile: true) }
        activeCleanupScanTask?.cancel()
        activeCleanupScanTask = nil
        cleanupScanIsActive = false
        activeDiskScanTask?.cancel()
        activeDiskScanTask = nil
        invalidateCleanupAI()
        _ = invalidateDiskAI()
        pendingDiskAICancellationTask = nil
        commandRunner.terminateAll()
        shutdownLocalAI()
    }
}

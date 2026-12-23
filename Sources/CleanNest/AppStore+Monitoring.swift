import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    func refreshMetricHistory() async {
        guard !demoMode else { return }
        do {
            metricHistory = try await metricsStore.samples(range: metricHistoryRange)
            metricsDiagnostic = metricHistory.isEmpty
                ? "历史记录已开启，等待首次采样。"
                : CNL10n.format("每 60 秒本机采样；当前显示 %@ 个数据点。", String(describing: metricHistory.count))
        } catch {
            metricHistory = []
            metricsDiagnostic = CNL10n.format("暂时无法读取历史记录：%@", String(describing: error.localizedDescription))
        }
    }

    func setMetricHistoryRange(_ range: MetricHistoryRange) async {
        metricHistoryRange = range
        await refreshMetricHistory()
    }

    func setMetricsRetentionDays(_ days: Int) async {
        let validDays = Self.validMetricsRetentionDays(days)
        metricsRetentionDays = validDays
        guard !demoMode else {
            metricsDiagnostic = "演示模式：保留期只更新当前合成界面。"
            return
        }
        settings.set(validDays, forKey: "metricsRetentionDays")
        do {
            _ = try await metricsStore.prune(retainingDays: validDays)
            lastMetricsPruneDate = Date()
            await refreshMetricHistory()
        } catch {
            metricsDiagnostic = CNL10n.format("无法更新保留期限：%@", String(describing: error.localizedDescription))
        }
    }

    func clearMetricHistory() async {
        guard !demoMode else {
            metricHistory = []
            metricsDiagnostic = "演示模式：合成历史已从当前界面清空。"
            return
        }
        do {
            try await metricsStore.clear()
            metricHistory = []
            metricsDiagnostic = "本机历史记录已清空；后续采样会重新开始。"
        } catch {
            metricsDiagnostic = CNL10n.format("无法清空历史记录：%@", String(describing: error.localizedDescription))
        }
    }

    func prepareMetricsStorage() async {
        do {
            try await metricsStore.prepare()
            _ = try await metricsStore.prune(retainingDays: metricsRetentionDays)
            lastMetricsPruneDate = Date()
            metricsDiagnostic = "历史记录已开启；进入系统状态时加载图表。"
        } catch {
            metricsDiagnostic = CNL10n.format("历史记录未能启用：%@", String(describing: error.localizedDescription))
        }
    }

    func startMetricsSampling() {
        metricsSamplingTask?.cancel()
        metricsSamplingIsActive = true
        metricsSamplingTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    break
                }
                guard let self, !self.isWorking else { continue }
                await self.refreshSystemStatus(
                    silent: true,
                    includeProcesses: !self.quietMenuBar && self.selection == .status
                )
            }
            self?.metricsSamplingIsActive = false
        }
    }

    func recordMetric(_ snapshot: SystemSnapshot) async {
        do {
            try await metricsStore.append(
                MetricSample(
                    snapshot: snapshot,
                    diskUsedPercent: nativeMonitorSample?.diskUsedPercent,
                    diskFreeBytes: nativeMonitorSample?.diskFreeBytes,
                    batteryLevel: nativeMonitorSample?.batteryLevel,
                    temperatureCelsius: nativeMonitorSample?.temperatureCelsius
                )
            )
            if lastMetricsPruneDate.map({ Date().timeIntervalSince($0) >= 86_400 }) ?? true {
                _ = try await metricsStore.prune(retainingDays: metricsRetentionDays)
                lastMetricsPruneDate = Date()
            }
            if selection == .status {
                metricHistory = try await metricsStore.samples(range: metricHistoryRange)
            }
            let updatedDiagnostic = CNL10n.format("每 60 秒本机采样；保留 %@ 天，不上传。", String(describing: metricsRetentionDays))
            if metricsDiagnostic != updatedDiagnostic {
                metricsDiagnostic = updatedDiagnostic
            }
        } catch {
            metricsDiagnostic = CNL10n.format("本次历史采样未保存：%@", String(describing: error.localizedDescription))
        }
    }

    func setMenuBarMonitoringEnabled(_ enabled: Bool) {
        guard menuBarConfiguration.isEnabled != enabled else { return }
        menuBarConfiguration.isEnabled = enabled
        persistMenuBarConfiguration()
        if enabled {
            startNativeMonitoring()
        } else {
            nativeMonitorSamplingID = UUID()
            nativeMonitorTask?.cancel()
            nativeMonitorTask = nil
            nativeMonitorIsActive = false
            if thermalCoordinator.hasActiveControl || thermalAutopilotEnabled || thermalManualPercent != nil || thermalControlInFlight {
                _ = handBackThermalControl()
            }
            nativeMonitorDiagnostic = "菜单栏监测已关闭；CleanNest 不再进行 2 秒采样。"
        }
    }

    func setMenuBarMetricEnabled(_ enabled: Bool, metric: MenuBarMetric) {
        updateMenuBarConfiguration { $0.setEnabled(enabled, for: metric) }
    }

    func setMenuBarMetricStyle(_ style: MenuBarMetricStyle, metric: MenuBarMetric) {
        updateMenuBarConfiguration { $0.setStyle(style, for: metric) }
    }

    func setMenuBarPresentationMode(_ mode: MenuBarPresentationMode) {
        updateMenuBarConfiguration { $0.presentationMode = mode }
    }

    func setMenuBarGroupingMode(_ mode: MenuBarGroupingMode) {
        updateMenuBarConfiguration { $0.groupingMode = mode }
    }

    func setMenuBarAutoHideIdleMetrics(_ enabled: Bool) {
        updateMenuBarConfiguration { $0.autoHideIdleMetrics = enabled }
    }

    func setMenuBarShowLoadMicroBars(_ enabled: Bool) {
        updateMenuBarConfiguration { $0.showLoadMicroBars = enabled }
    }

    func setMenuBarShowRuntimeGuardBadge(_ enabled: Bool) {
        updateMenuBarConfiguration { $0.showRuntimeGuardBadge = enabled }
    }

    func setMenuBarDiskDisplayMode(_ mode: MenuBarDiskDisplayMode) {
        updateMenuBarConfiguration { $0.diskDisplayMode = mode }
    }

    func reorderMenuBarMetric(_ source: MenuBarMetric, to destination: MenuBarMetric) {
        updateMenuBarConfiguration { $0.moveMetric(source, to: destination) }
    }

    func setMenuBarCompactMetric(_ metric: MenuBarMetric) {
        updateMenuBarConfiguration { $0.compactMetric = metric }
    }

    func setMenuBarTemperatureUnit(_ unit: MenuBarTemperatureUnit) {
        updateMenuBarConfiguration { $0.temperatureUnit = unit }
    }

    func setMenuBarRefreshInterval(_ interval: MenuBarRefreshInterval) {
        updateMenuBarConfiguration(restartMonitoring: true) { $0.refreshInterval = interval }
    }

    func setMenuBarNetworkMode(_ mode: MenuBarNetworkMode) {
        updateMenuBarConfiguration(restartMonitoring: true) { $0.networkMode = mode }
    }

    func setMenuBarNetworkInterface(_ name: String?) {
        updateMenuBarConfiguration(restartMonitoring: true) { $0.selectedNetworkInterface = name }
    }

    func setMenuBarGlobalHotKeyEnabled(_ enabled: Bool) {
        updateMenuBarConfiguration { $0.globalHotKeyEnabled = enabled }
    }

    func updateNativeAlertThresholds(
        _ update: (inout NativeAlertThresholds) -> Void
    ) {
        updateMenuBarConfiguration(refreshNow: true) { configuration in
            var thresholds = configuration.alertThresholds
            update(&thresholds)
            configuration.alertThresholds = thresholds.normalized
        }
    }

    func resetNativeAlertThresholds() {
        updateMenuBarConfiguration(refreshNow: true) { $0.alertThresholds = .defaults }
    }

    func moveMenuBarMetric(_ metric: MenuBarMetric, by offset: Int) {
        updateMenuBarConfiguration { $0.move(metric, by: offset) }
    }

    func updateMenuBarConfiguration(
        restartMonitoring: Bool = false,
        refreshNow: Bool = false,
        _ mutate: (inout MenuBarMonitorConfiguration) -> Void
    ) {
        var updated = menuBarConfiguration
        mutate(&updated)
        updated = updated.normalized
        guard updated != menuBarConfiguration else { return }
        menuBarConfiguration = updated
        persistMenuBarConfiguration()
        if restartMonitoring {
            startNativeMonitoring()
        } else if refreshNow {
            Task { await refreshNativeMonitorNow() }
        }
    }

    func setMenuBarVisibilityDiagnostic(_ value: String) {
        guard menuBarVisibilityDiagnostic != value else { return }
        menuBarVisibilityDiagnostic = value
    }

    func setGlobalHotKeyDiagnostic(_ value: String) {
        guard globalHotKeyDiagnostic != value else { return }
        globalHotKeyDiagnostic = value
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try loginItemService.register()
            } else {
                try loginItemService.unregister()
            }
        } catch {
            launchAtLoginDiagnostic = "登录启动设置未生效：" + error.localizedDescription
        }
        refreshLaunchAtLoginStatus()
    }

    func refreshLaunchAtLoginStatus() {
        let enabled: Bool
        let requiresApproval: Bool
        let diagnostic: String
        switch loginItemService.status {
        case .enabled:
            enabled = true
            requiresApproval = false
            diagnostic = "已由 macOS 登录项管理；下次登录后只在菜单栏安静启动。"
        case .requiresApproval:
            enabled = true
            requiresApproval = true
            diagnostic = "已注册，但 macOS 需要你在“登录项”中允许 CleanNest。"
        case .notRegistered:
            enabled = false
            requiresApproval = false
            diagnostic = "未设为登录时启动。"
        case .notFound:
            enabled = false
            requiresApproval = false
            diagnostic = "尚未注册登录项；首次开启后会由 macOS 接管。"
        @unknown default:
            enabled = false
            requiresApproval = false
            diagnostic = "macOS 返回了未知的登录启动状态。"
        }
        if launchAtLoginEnabled != enabled { launchAtLoginEnabled = enabled }
        if launchAtLoginRequiresApproval != requiresApproval { launchAtLoginRequiresApproval = requiresApproval }
        if launchAtLoginDiagnostic != diagnostic { launchAtLoginDiagnostic = diagnostic }
    }

    func openLoginItemsSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    // Static desktop cards consume a compact snapshot. They do not need the
    // interactive sensor cadence or a system-wide process walk.
    var quietMenuBar: Bool {
        !isMainWindowVisible && !isMenuBarPopoverVisible && !modelPopoverVisible &&
        !proFloatingHUDEnabled && !proIsExecutingAction &&
        !thermalEscortActive && !thermalAutopilotEnabled && thermalManualPercent == nil &&
        !thermalControlInFlight && !thermalCoordinator.hasActiveControl && !isWorking &&
        !proAutopilotBackgroundPassExecuting && activeCleanupScanTask == nil &&
        activeDiskScanTask == nil && activeAgentWorkspaceScanTask == nil &&
        activeMaintenanceTask == nil && activeSpaceAdvisorTask == nil && activeADEInsightTask == nil &&
        !agentWorkspacePhase.isScanning && !orphanedLeftoversIsScanning && !agentProcessTopologyIsScanning &&
        !localPortRadarIsScanning && !macDevDoctorIsScanning && !containerSimulatorIsScanning &&
        !proModelVaultIsScanning
    }

    func samplingDemandChanged() {
        guard monitoringStarted, !demoMode, !hasShutdownForTermination else { return }
        let quiet = quietMenuBar
        guard quiet != monitoringQuiet else { return }
        monitoringQuiet = quiet
        if !quiet && !monitorSleeping.value {
            if menuBarConfiguration.isEnabled { startNativeMonitoring() }
            if localModelRuntimeMonitorTask != nil { startLocalModelRuntimeMonitoring() }
        }
    }

    func acceptsNativeSample(at date: Date, generation: UInt64) -> Bool {
        generation == sleepGeneration && !monitorSleeping.value && !hasShutdownForTermination && date >= wakeBoundary
    }

    // The minute recorder and the menu timer can wake in the same run loop.
    // Share the in-flight read, including when the first consumer has just returned.
    struct QuietNativePoll {
        private var pending: (session: UUID, wake: UInt64, configuration: MenuBarMonitorConfiguration,
                              started: ContinuousClock.Instant,
                              task: Task<NativeMonitorSample, Never>)?

        mutating func read(session: UUID, wake: UInt64, configuration: MenuBarMonitorConfiguration,
                           now: ContinuousClock.Instant = .now,
                           sample: @escaping @Sendable () async -> NativeMonitorSample) -> Task<NativeMonitorSample, Never> {
            if let pending, pending.session == session, pending.wake == wake,
               pending.configuration == configuration,
               now < pending.started.advanced(by: .seconds(1)) {
                return pending.task
            }
            let task = Task { await sample() }
            pending = (session, wake, configuration, now, task)
            return task
        }
    }

    func nativeSampleDue(thermal: ProcessInfo.ThermalState, now: ContinuousClock.Instant = .now) -> Bool {
        !quietMenuBar || thermal == .serious || thermal == .critical || now >= nextQuietNativeSample
    }

    func sampleForCurrentWake(_ configuration: MenuBarMonitorConfiguration,
                              backgroundThermal: ProcessInfo.ThermalState? = nil) async -> NativeMonitorSample? {
        guard !monitorSleeping.value, !hasShutdownForTermination else { return nil }
        let generation = sleepGeneration
        let sample: NativeMonitorSample
        if backgroundThermal == .nominal && quietMenuBar {
            let monitor = nativeSystemMonitor
            let poll = quietNativePoll.read(session: nativeMonitorSamplingID, wake: generation,
                                           configuration: configuration) {
                await monitor.sample(configuration: configuration)
            }
            sample = await poll.value
        } else {
            sample = await nativeSystemMonitor.sample(configuration: configuration)
        }
        guard !Task.isCancelled, acceptsNativeSample(at: sample.sampledAt, generation: generation) else { return nil }
        return sample
    }

    func refreshNativeMonitorNow() async {
        guard menuBarConfiguration.isEnabled else { return }
        guard let sample = await sampleForCurrentWake(menuBarConfiguration) else { return }
        applyNativeMonitorSample(sample)
        await publishThermalSeries(now: sample.sampledAt)
    }

    func startNativeMonitoring() {
        nativeMonitorSamplingID = UUID()
        nativeMonitorTask?.cancel()
        guard menuBarConfiguration.isEnabled else {
            nativeMonitorIsActive = false
            if thermalCoordinator.hasActiveControl || thermalAutopilotEnabled || thermalManualPercent != nil || thermalControlInFlight {
                _ = handBackThermalControl()
            }
            return
        }

        let samplingID = nativeMonitorSamplingID
        nextQuietNativeSample = .now
        nativeMonitorIsActive = true
        let refreshSeconds = menuBarConfiguration.refreshInterval.rawValue
        nativeMonitorDiagnostic = CNL10n.format("每 %@ 秒由内置原生引擎本机采样；不上传。", String(describing: refreshSeconds))
        let detailSampling = ThermalDetailSamplingGate.enabled(
            mainWindowVisible: isMainWindowVisible,
            menuBarPopoverVisible: isMenuBarPopoverVisible
        )
        thermalDetailSamplingEnabled = detailSampling
        nativeMonitorTask = Task { [weak self] in
            if let self, !Task.isCancelled, self.nativeMonitorSamplingID == samplingID {
                await self.nativeSystemMonitor.setClusterFrequencySamplingEnabled(self.thermalDetailSamplingEnabled)
            }
            while !Task.isCancelled {
                guard let self else { break }
                let configuration = self.menuBarConfiguration
                // Keep a cheap pressure check at the configured cadence. Heavy sensors
                // run immediately for heat, a consumer, or any active control.
                let thermal = ProcessInfo.processInfo.thermalState
                if self.nativeSampleDue(thermal: thermal) {
                    if let sample = await self.sampleForCurrentWake(configuration, backgroundThermal: thermal) {
                        guard !Task.isCancelled, self.nativeMonitorSamplingID == samplingID else { break }
                        self.applyNativeMonitorSample(sample)
                        if self.thermalDetailSamplingEnabled { await self.publishThermalSeries(now: sample.sampledAt) }
                    }
                }
                do {
                    try await Task.sleep(for: .seconds(configuration.refreshInterval.rawValue))
                } catch {
                    break
                }
            }
            guard let self, self.nativeMonitorSamplingID == samplingID else { return }
            self.nativeMonitorIsActive = false
        }
    }

    func applyNativeMonitorSample(_ sample: NativeMonitorSample) {
        // A shared sample must not append history, evaluate alerts or draw the strip twice.
        guard nativeMonitorSample != sample else { return }
        nextQuietNativeSample = .now.advanced(by: .seconds(15))
        nativeMonitorHistory.append(sample)
        if nativeMonitorHistory.count > 90 {
            nativeMonitorHistory.removeFirst(nativeMonitorHistory.count - 90)
        }

        var available = 0
        for metric in MenuBarMetric.allCases where sample.value(for: metric) != nil {
            available += 1
        }
        let unavailableSensors = [
            sample.temperatureCelsius == nil ? "温度" : nil,
            sample.gpuUsage == nil ? "GPU" : nil,
            sample.fanCount == nil ? "风扇" : nil,
            sample.batteryStatus == nil ? "电池" : nil
        ].compactMap { $0 }
        let diagnostic: String
        if unavailableSensors.isEmpty {
            diagnostic = "已读取 " + String(available) + " 项本机指标；每 "
                + String(menuBarConfiguration.refreshInterval.rawValue) + " 秒刷新，不上传。"
        } else {
            diagnostic = "已读取 " + String(available) + " 项；"
                + unavailableSensors.joined(separator: "、") + "本次未取得有效值。"
        }
        if nativeMonitorDiagnostic != diagnostic {
            nativeMonitorDiagnostic = diagnostic
        }
        if systemAlertTimeline.record(
            sample: sample,
            thresholds: menuBarConfiguration.alertThresholds
        ) {
            systemAlertEvents = systemAlertTimeline.events
            scheduleSystemAlertPersistence()
        }
        // Publish one coherent UI update after the sample, history and diagnostics agree.
        nativeMonitorSample = sample
        if let count = sample.fanCount {
            let fanless = count == 0
            if thermalFanless != fanless { thermalFanless = fanless }
        }
        considerThermalAutopilot(sample)
    }

    func openThermalPowerPanel() {
        requestedSystemStatusSection = "实时监测"
        focusThermalPowerPanel = true
        showMainWindow(selection: .status)
    }

    func selectThermalSeriesWindow(_ window: ThermalSeriesWindow) {
        guard thermalSeriesWindow != window else { return }
        thermalSeriesWindow = window
        let sampledAt = nativeMonitorSample?.sampledAt ?? Date()
        Task { await publishThermalSeries(now: sampledAt) }
    }

    func publishThermalSeries(now: Date) async {
        if demoMode, let buffer = demoThermalBuffer {
            thermalSeriesSlice = buffer.slice(window: thermalSeriesWindow, now: now)
        } else if !demoMode {
            let window = thermalSeriesWindow
            let slice = await nativeSystemMonitor.thermalSeries(window: window, now: now)
            guard window == thermalSeriesWindow else { return }
            if thermalSeriesSlice != slice { thermalSeriesSlice = slice }
        }
    }

    func scheduleSystemAlertPersistence() {
        guard !demoMode else { return }
        systemAlertPersistenceTask?.cancel()
        systemAlertPersistenceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.enqueueAlertSave()
        }
    }

    func clearSystemAlerts() {
        if historyLoadID != nil { clearedStartupAlerts = true }
        systemAlertTimeline.clear()
        systemAlertEvents = []
        guard !demoMode else { return }
        systemAlertPersistenceTask?.cancel()
        enqueueAlertSave()
    }

    func persistMenuBarConfiguration() {
        guard !demoMode,
              let data = try? JSONEncoder().encode(menuBarConfiguration.normalized) else { return }
        settings.set(data, forKey: "menuBarMonitorConfiguration")
    }

    func setMenuBarPopoverVisible(_ visible: Bool) {
        guard isMenuBarPopoverVisible != visible else { return }
        isMenuBarPopoverVisible = visible
        syncLiveProcessSampling()
        syncThermalDetailSampling()
    }

    /// Starts IOReport cluster sampling only while the main window or the
    /// menu-bar popover is actually on screen, and drops the probe when both close.
    func syncThermalDetailSampling() {
        let enabled = ThermalDetailSamplingGate.enabled(
            mainWindowVisible: isMainWindowVisible,
            menuBarPopoverVisible: isMenuBarPopoverVisible
        )
        guard enabled != thermalDetailSamplingEnabled else { return }
        thermalDetailSamplingEnabled = enabled
        Task { [weak self] in
            guard let self, self.thermalDetailSamplingEnabled == enabled else { return }
            await self.nativeSystemMonitor.setClusterFrequencySamplingEnabled(enabled)
            if enabled, self.menuBarConfiguration.isEnabled {
                guard let sample = await self.sampleForCurrentWake(self.menuBarConfiguration),
                      self.thermalDetailSamplingEnabled else { return }
                self.applyNativeMonitorSample(sample)
                await self.publishThermalSeries(now: sample.sampledAt)
            } else if !enabled {
                _ = await self.relieveAllocatorPressure()
            }
        }
    }

    func setSystemStatusProcessTabVisible(_ visible: Bool) {
        guard isSystemStatusProcessTabVisible != visible else { return }
        isSystemStatusProcessTabVisible = visible
        syncLiveProcessSampling()
    }

    func openSystemStatusProcesses(
        sortMode: ProcessSortMode,
        highlightGroupID: String? = nil
    ) {
        requestedSystemStatusSection = "内存进程"
        requestedProcessSortMode = sortMode
        requestedHighlightedProcessGroupID = highlightGroupID
        showMainWindow(selection: .status)
    }

    func syncLiveProcessSampling() {
        let shouldSample = isMenuBarPopoverVisible || isSystemStatusProcessTabVisible
        guard !demoMode else { return }

        if !shouldSample {
            liveProcessSamplingID = UUID()
            liveProcessSamplingTask?.cancel()
            liveProcessSamplingTask = nil
            let sampler = processAttributionSampler
            Task.detached(priority: .utility) {
                await sampler.reset()
            }
            return
        }

        guard liveProcessSamplingTask == nil else { return }
        let samplingID = UUID()
        liveProcessSamplingID = samplingID
        let sampler = processAttributionSampler
        liveProcessSamplingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.liveProcessSamplingID == samplingID else { break }
                let sampled = await sampler.sample(
                    topMemoryLimit: 40,
                    topCPULimit: 40,
                    warmupMilliseconds: 250
                )
                guard !Task.isCancelled, self.liveProcessSamplingID == samplingID else { break }
                if !sampled.isEmpty {
                    self.memoryProcesses = sampled
                    if let snapshot = self.systemSnapshot, self.isSystemStatusProcessTabVisible {
                        let nextAnalysis = MemoryAnalyzer.analyze(
                            snapshot: snapshot,
                            processes: sampled
                        )
                        if self.memoryAnalysis != nextAnalysis {
                            self.memoryAnalysis = nextAnalysis
                        }
                    }
                }
                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    break
                }
            }
            guard let self, self.liveProcessSamplingID == samplingID else { return }
            self.liveProcessSamplingTask = nil
        }
    }

    func needsStatusDetails(silent: Bool, includeProcesses: Bool, thermal: NativeThermalState) -> Bool {
        !silent || includeProcesses || thermal != .nominal || !quietMenuBar
    }

    func refreshSystemStatus(
        silent: Bool = false,
        includeProcesses: Bool = true
    ) async {
        guard !demoMode else { return }
        let requestID = UUID()
        let scanningMessage = CNL10n.string("正在读取这台 Mac 的状态…")
        let ownedScanningPhase: OperationPhase = .scanning(scanningMessage)
        let didClaimPhase = systemStatusPhaseLock.begin(
            requestID: requestID,
            silent: silent,
            currentPhaseIsBusy: phase.isBusy
        )
        if didClaimPhase {
            phase = ownedScanningPhase
        }
        defer {
            if systemStatusPhaseLock.end(
                requestID: requestID,
                didClaimPhase: didClaimPhase,
                currentPhaseMatchesOwnedScanningPhase: phase == ownedScanningPhase
            ) {
                phase = .idle
            }
        }

        let inspector = processMemoryInspector
        let attributionSampler = processAttributionSampler
        let nativeMemoryTask = Task.detached(priority: .utility) {
            SystemMemoryProbe.sample()
        }
        let processTask: Task<[MemoryProcessSnapshot], Never>? = includeProcesses
            ? Task.detached(priority: .utility) {
                await attributionSampler.sample(
                    topMemoryLimit: 40,
                    topCPULimit: 40,
                    warmupMilliseconds: 250
                )
            }
            : nil
        let processCountTask = silent && quietMenuBar ? nil : Task.detached(priority: .utility) {
            inspector.processCount()
        }
        let generation = sleepGeneration
        let thermal = silent ? ProcessInfo.processInfo.thermalState : nil
        guard var monitor = await sampleForCurrentWake(menuBarConfiguration, backgroundThermal: thermal) else { return }
        if monitor.cpuUsage == nil {
            if let recent = nativeMonitorSample,
               recent.cpuUsage != nil,
               monitor.sampledAt.timeIntervalSince(recent.sampledAt) <= 5 {
                monitor = recent
            } else {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                guard generation == sleepGeneration, let retry = await sampleForCurrentWake(menuBarConfiguration) else { return }
                monitor = retry
            }
        }
        applyNativeMonitorSample(monitor)
        let quietTick = silent && quietMenuBar && monitor.thermalState == .nominal
        if !quietTick || thermalDetailSamplingEnabled { await publishThermalSeries(now: monitor.sampledAt) }

        let nativeMemory = await nativeMemoryTask.value
        let processes = await processTask?.value ?? []
        let processCount = await processCountTask?.value
        // IOPS already supplies the fields recorded by the minute sampler. Only the
        // interactive battery panel needs pmset's diagnostic detail.
        var battery: BatteryProbeResult?
        if !quietTick || !monitor.hasCompleteBatteryReading {
            battery = await Task.detached(priority: .utility) { PowerSourceProbe.sample() }.value
        }
        guard acceptsNativeSample(at: monitor.sampledAt, generation: generation) else { return }
        if let battery, batteryProbeResult != battery { batteryProbeResult = battery }
        // Recheck demand after the probes. Neither the recorder nor the widget
        // uses host identity or uptime. Resolving NSHost can block the main actor.
        let showDetails = needsStatusDetails(
            silent: silent, includeProcesses: includeProcesses, thermal: monitor.thermalState
        )
        let snapshot = NativeSystemSnapshotBuilder.makeSnapshot(
            monitor: monitor,
            memoryProbe: nativeMemory,
            batteryProbe: battery,
            processCount: processCount,
            host: showDetails ? ProcessInfo.processInfo.hostName : "",
            logicalCPUCount: showDetails ? ProcessInfo.processInfo.processorCount : 0,
            uptimeSeconds: showDetails ? ProcessInfo.processInfo.systemUptime : nil
        )
        if showDetails { systemSnapshot = snapshot }
        if includeProcesses {
            memoryProcesses = processes
            let nextAnalysis = MemoryAnalyzer.analyze(
                snapshot: snapshot,
                processes: processes
            )
            if memoryAnalysis != nextAnalysis {
                memoryAnalysis = nextAnalysis
            }
        }
        if let forceID = forceTerminationProcessID,
           includeProcesses,
           !processes.contains(where: { $0.id == forceID }) {
            forceTerminationProcessID = nil
        }
        let technicalSummary = "系统状态由 CleanNest 内置原生引擎读取；无法取得的传感器或指标显示为空。"
        if showDetails && lastTechnicalDetail != technicalSummary {
            lastTechnicalDetail = technicalSummary
        }
        refreshDiskCapacity()
        await recordMetric(snapshot)
        await evaluateIncidentFlightRecorderAndWidgetSnapshot(
            monitorSample: monitor,
            systemSnapshot: snapshot,
            backgroundTick: silent
        )
    }

    func terminateMemoryProcess(_ process: MemoryProcessSnapshot, force: Bool = false) async {
        guard !demoMode else {
            memoryProcessMessage = "演示模式不会结束任何进程。"
            memoryProcessMessageIsWarning = false
            return
        }
        guard terminatingMemoryProcessID == nil else { return }
        terminatingMemoryProcessID = process.id
        memoryProcessMessage = nil
        memoryProcessMessageIsWarning = false

        let inspector = processMemoryInspector
        let result = await Task.detached(priority: .userInitiated) {
            inspector.terminate(process, force: force)
        }.value
        terminatingMemoryProcessID = nil

        switch result {
        case .terminated:
            forceTerminationProcessID = nil
            memoryProcessMessage = force
                ? CNL10n.format("“%@”已被强制结束。", String(describing: process.name))
                : CNL10n.format("“%@”已正常退出。", String(describing: process.name))
            addActivity(
                title: force ? "强制结束进程" : "结束进程",
                detail: "\(process.name) · PID \(process.pid)",
                outcome: .success,
                affectedItems: 1
            )

        case .stillRunning:
            forceTerminationProcessID = process.id
            memoryProcessMessage = CNL10n.format("“%@”没有退出。它可能正在保存数据、没有响应，或已被所属 App 重新启动；如确有需要，可再次确认后强制结束。", String(describing: process.name))
            memoryProcessMessageIsWarning = true

        case .alreadyExited, .identityChanged:
            forceTerminationProcessID = nil
            memoryProcessMessage = "原进程已经退出或被重新启动，CleanNest 没有向新的进程发送信号。"

        case .refused(let reason):
            forceTerminationProcessID = nil
            memoryProcessMessage = reason
            memoryProcessMessageIsWarning = true

        case .failed(let reason):
            forceTerminationProcessID = nil
            memoryProcessMessage = CNL10n.format("没有结束“%@”：%@", String(describing: process.name), String(describing: reason))
            memoryProcessMessageIsWarning = true
        }

        let sampler = processAttributionSampler
        let refreshed = await Task.detached(priority: .utility) {
            await sampler.sample(
                topMemoryLimit: 40,
                topCPULimit: 40,
                warmupMilliseconds: 250
            )
        }.value
        memoryProcesses = refreshed
        if let systemSnapshot {
            memoryAnalysis = MemoryAnalyzer.analyze(snapshot: systemSnapshot, processes: refreshed)
        }
        if let forceID = forceTerminationProcessID,
           !refreshed.contains(where: { $0.id == forceID }) {
            forceTerminationProcessID = nil
        }
    }
}

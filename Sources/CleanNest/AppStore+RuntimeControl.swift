import AppKit
import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif
import CleanNestCore
import CleanNestMutation

@MainActor
extension AppStore {
    // MARK: - Primary Workspace Navigation

    func recordWorkspaceSubItem(_ item: SidebarItem) {
        let canonical = item.canonicalTabItem
        lastSubItemByWorkspace[canonical.workspace] = canonical
        syncMergedMode(for: item)
    }

    func syncMergedMode(for item: SidebarItem) {
        switch item {
        case .spaceAdvisor:
            if cleanupSpaceMode != .recommended {
                cleanupSpaceMode = .recommended
            }
        case .evolution:
            if cleanupSpaceMode != .preferences {
                cleanupSpaceMode = .preferences
            }
        case .cleanup:
            if cleanupSpaceMode != .allItems {
                cleanupSpaceMode = .allItems
            }
        case .portRadar:
            if processesAndPortsMode != .ports {
                processesAndPortsMode = .ports
            }
        case .runtimeProcesses:
            if processesAndPortsMode != .backgroundProcesses {
                processesAndPortsMode = .backgroundProcesses
            }
        case .maintenance:
            if healthAndRepairMode != .repair {
                healthAndRepairMode = .repair
            }
        case .devDoctor:
            if healthAndRepairMode != .healthCheck {
                healthAndRepairMode = .healthCheck
            }
        case .desktopWidgets:
            selectedSettingsSection = .menuBar
        default:
            break
        }
    }

    func selectWorkspace(_ workspace: PrimaryWorkspace) {
        let target: SidebarItem
        if let remembered = lastSubItemByWorkspace[workspace],
           workspace.subItems.contains(remembered) {
            target = remembered
        } else {
            target = workspace.defaultSubItem
        }
        if selection != target {
            selection = target
        }
    }

    func selectKeyboardShortcut(_ shortcut: NavigationKeyboardShortcut) {
        var rememberedByTarget: [CleanNestTargetWorkspace: CleanNestRouteDestination] = [:]
        for (workspace, item) in lastSubItemByWorkspace {
            rememberedByTarget[workspace.targetWorkspace] = item.targetRoute.destination
        }
        let resolved = NavigationRouteResolver.resolve(
            shortcut: shortcut,
            rememberedDestinationByWorkspace: rememberedByTarget
        )
        let targetItem = SidebarItem(surface: NavigationRouteResolver.legacySurface(for: resolved))
        if selection != targetItem {
            selection = targetItem
        }
    }

    func openCleanupSpace(mode: CleanupSpaceSegment) {
        cleanupSpaceMode = mode
        switch mode {
        case .recommended:
            selection = .spaceAdvisor
        case .allItems:
            selection = .cleanup
        case .preferences:
            selection = .evolution
        }
    }

    func openProcessesAndPorts(mode: ProcessesAndPortsSegment) {
        processesAndPortsMode = mode
        selection = (mode == .ports) ? .portRadar : .runtimeProcesses
    }

    func openHealthAndRepair(mode: HealthAndRepairSegment) {
        healthAndRepairMode = mode
        selection = (mode == .repair) ? .maintenance : .devDoctor
    }

    func openDeveloperTools(mode: DeveloperToolsSegment = .containers) {
        developerToolsMode = mode
        selection = .containersAndSimulators
    }

    /// Unified history and recovery feed aggregating cleanup ledger, assistant recovery points,
    /// system maintenance PID records, Pro autopilot runs, and activity summaries.
    var unifiedHistoryRecords: [UnifiedHistoryRecord] {
        let assistantPoints: [(id: String, title: String, createdAt: Date, bytes: Int64)] =
            agentWorkspaceRecoveryRecords
                .filter { $0.restoredAt == nil }
                .map { record in
                    let providerName = record.items.first?.candidate.provider.displayName ?? CNL10n.string("AI 助手")
                    return (
                        id: record.id.uuidString,
                        title: CNL10n.format("%@ 恢复点", providerName),
                        createdAt: record.createdAt,
                        bytes: record.archiveAllocatedBytes > 0 ? record.archiveAllocatedBytes : record.originalAllocatedBytes
                    )
                }
        return UnifiedHistoryAggregator.aggregate(
            activities: activities,
            cleanupRecords: cleanupExecutionLedger.records,
            maintenanceRecords: maintenanceHistory,
            autopilotRuns: proValueLedger.recentAutopilotRuns,
            liveCounts: ledgerPresence.mapValues { $0.restorable.count },
            assistantRecoveryPoints: assistantPoints
        )
    }

    func openPortRadar(searchQuery: String? = nil) {
        if let searchQuery, !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            localPortRadarFilter = .all
            requestedPortRadarSearchQuery = searchQuery
        }
        processesAndPortsMode = .ports
        showMainWindow(selection: .portRadar)
    }

    func openSystemStatusTrends() {
        requestedSystemStatusSection = "趋势与告警"
        selection = .status
    }

    func openSystemStatusDeviceInfo() {
        requestedSystemStatusSection = "设备信息"
        selection = .status
    }

    // MARK: - Retained Runtime Summary Accessors

    var lastKnownListeningPortCount: Int {
        runtimeGuardSummary.listeningPortCount
    }

    var lastKnownLANExposedPortCount: Int {
        runtimeGuardSummary.lanExposedPortCount
    }

    var lastKnownOrphanMCPCount: Int {
        runtimeGuardSummary.orphanMCPCount
    }

    var effectiveListeningPortCount: Int {
        runtimeGuardSummary.resolvedListeningPortCount(activeSnapshot: localPortRadar)
    }

    var effectiveLANExposedPortCount: Int {
        runtimeGuardSummary.resolvedLANExposedPortCount(activeSnapshot: localPortRadar)
    }

    var effectiveOrphanMCPCount: Int {
        runtimeGuardSummary.resolvedOrphanMCPCount(activeSnapshot: agentProcessTopology)
    }

    // MARK: - Module 1: Orphaned MCP & Agent Process Topology

    var selectedOrphanProcessNodes: [AgentProcessNode] {
        agentProcessTopology.orphanedCandidates.filter {
            selectedOrphanProcessIDs.contains($0.id) && $0.isReapableOrphan
        }
    }

    var orphanProcessReapPreview: OrphanProcessReapPreview {
        orphanProcessReaper.preview(for: selectedOrphanProcessNodes)
    }

    func refreshAgentProcessTopology(force: Bool = false) async {
        guard !demoMode else { return }
        if !force,
           agentProcessTopology.capturedAt != .distantPast,
           Date().timeIntervalSince(agentProcessTopology.capturedAt) < 12 {
            return
        }

        let requestID = UUID()
        runtimeProcessRefreshID = requestID
        agentProcessTopologyIsScanning = true

        let scanner = agentProcessTopologyScanner
        let snapshot = await scanner.scan()
        guard runtimeProcessRefreshID == requestID else { return }

        agentProcessTopology = snapshot
        runtimeGuardSummary.record(processTopology: snapshot)
        agentProcessTopologyIsScanning = false
        let liveReapableIDs = Set(snapshot.orphanedCandidates.filter(\.isReapableOrphan).map(\.id))
        selectedOrphanProcessIDs = selectedOrphanProcessIDs.intersection(liveReapableIDs)
        pendingForceKillOrphanNodes = pendingForceKillOrphanNodes.filter { liveReapableIDs.contains($0.id) }
        scheduleWidgetSnapshotSync()
    }

    func toggleOrphanProcessSelection(_ node: AgentProcessNode) {
        guard node.isReapableOrphan else { return }
        if selectedOrphanProcessIDs.contains(node.id) {
            selectedOrphanProcessIDs.remove(node.id)
        } else {
            selectedOrphanProcessIDs.insert(node.id)
        }
    }

    func selectAllReapableOrphans() {
        selectedOrphanProcessIDs = Set(
            agentProcessTopology.orphanedCandidates
                .filter(\.isReapableOrphan)
                .map(\.id)
        )
    }

    func clearOrphanProcessSelection() {
        selectedOrphanProcessIDs.removeAll()
    }

    func makeConfirmedOrphanProcessPlan(
        for targets: [AgentProcessNode],
        snapshotID: String = UUID().uuidString,
        now: Date = Date()
    ) -> ConfirmedExecutionPlan {
        let descriptors = targets.map { node in
            ExecutionTargetDescriptor(
                id: node.id,
                displayName: node.displayName,
                sourceDomain: "runtime-processes",
                path: node.executablePath,
                consequence: .sessionInterruption,
                estimatedBytes: 0,
                recoveryPromise: "仅向已失去宿主的孤儿进程发送退出信号，无法自动恢复运行现场"
            )
        }
        return ConfirmedExecutionPlan(
            confirmedSnapshotID: snapshotID,
            createdAt: now,
            expiresAt: now.addingTimeInterval(300),
            targets: descriptors,
            protectedExclusions: [],
            allowsMixedConsequences: false
        )
    }

    func executeConfirmedOrphanProcessReap(
        targets: [AgentProcessNode],
        plan: ConfirmedExecutionPlan,
        requestedTargetIDs: [String],
        confirmed: Bool,
        allowForceKill: Bool,
        now: Date = Date()
    ) async -> ExecutionBatchReceipt? {
        guard !demoMode else {
            orphanProcessReapMessage = CNL10n.string("演示模式不会向任何进程发送终止信号。")
            orphanProcessReapMessageIsWarning = false
            return nil
        }
        guard !orphanProcessReapIsRunning else { return nil }

        let authorized: [ExecutionTargetDescriptor]
        do {
            authorized = try plan.authorizeExecution(
                requestedTargetIDs: requestedTargetIDs,
                confirmed: confirmed,
                now: now
            )
        } catch {
            orphanProcessReapMessage = error.localizedDescription
            orphanProcessReapMessageIsWarning = true
            phase = .failed(error.localizedDescription)
            return nil
        }
        guard !authorized.isEmpty else {
            return ExecutionBatchReceipt(planID: plan.id, items: [], ledgerPersisted: true)
        }
        let authorizedIDs = Set(authorized.map(\.id))
        let scopedTargets = targets.filter { authorizedIDs.contains($0.id) }
        guard scopedTargets.count == authorizedIDs.count else {
            let guardError = ExecutionPlanGuardError.targetOutsideConfirmedSnapshot("orphan-mismatch")
            orphanProcessReapMessage = guardError.localizedDescription
            orphanProcessReapMessageIsWarning = true
            phase = .failed(guardError.localizedDescription)
            return nil
        }
        lastConfirmedExecutionPlan = plan

        await executeOrphanProcessReap(targets: scopedTargets, allowForceKill: allowForceKill)
        return lastExecutionBatchReceipt
    }

    @discardableResult
    func prepareOrphanReapConfirmationPlan(forceKill: Bool, now: Date = Date()) -> ConfirmedExecutionPlan? {
        let targets = forceKill ? pendingForceKillOrphanNodes : selectedOrphanProcessNodes
        guard !targets.isEmpty else {
            pendingOrphanReapConfirmationPlan = nil
            return nil
        }
        let plan = makeConfirmedOrphanProcessPlan(for: targets, now: now)
        pendingOrphanReapConfirmationPlan = plan
        return plan
    }

    func cancelOrphanReapConfirmationPlan() {
        pendingOrphanReapConfirmationPlan = nil
    }

    func reapSelectedOrphanProcesses(allowForceKill: Bool = false) async {
        let targets = selectedOrphanProcessNodes
        guard !targets.isEmpty else {
            pendingOrphanReapConfirmationPlan = nil
            return
        }
        let frozenPlan = pendingOrphanReapConfirmationPlan
        pendingOrphanReapConfirmationPlan = nil
        guard let frozenPlan else {
            let message = CNL10n.string("缺少确认弹窗冻结快照，已中止进程退出，请重新打开确认面板复核。")
            orphanProcessReapMessage = message
            orphanProcessReapMessageIsWarning = true
            phase = .failed(message)
            return
        }
        _ = await executeConfirmedOrphanProcessReap(
            targets: targets,
            plan: frozenPlan,
            requestedTargetIDs: targets.map(\.id),
            confirmed: true,
            allowForceKill: allowForceKill
        )
    }

    func forceKillPendingOrphanProcesses() async {
        let targets = pendingForceKillOrphanNodes
        guard !targets.isEmpty else {
            pendingOrphanReapConfirmationPlan = nil
            return
        }
        let frozenPlan = pendingOrphanReapConfirmationPlan
        pendingOrphanReapConfirmationPlan = nil
        guard let frozenPlan else {
            let message = CNL10n.string("缺少确认弹窗冻结快照，已中止强制结束，请重新打开确认面板复核。")
            orphanProcessReapMessage = message
            orphanProcessReapMessageIsWarning = true
            phase = .failed(message)
            return
        }
        _ = await executeConfirmedOrphanProcessReap(
            targets: targets,
            plan: frozenPlan,
            requestedTargetIDs: targets.map(\.id),
            confirmed: true,
            allowForceKill: true
        )
    }

    private func executeOrphanProcessReap(
        targets: [AgentProcessNode],
        allowForceKill: Bool
    ) async {
        guard !demoMode else {
            orphanProcessReapMessage = CNL10n.string("演示模式不会向任何进程发送终止信号。")
            orphanProcessReapMessageIsWarning = false
            return
        }
        guard !orphanProcessReapIsRunning else { return }

        orphanProcessReapIsRunning = true
        orphanProcessReapMessage = nil
        orphanProcessReapMessageIsWarning = false
        phase = .executing(
            allowForceKill
                ? CNL10n.format("正在按四元组复核并强制结束 %d 个孤儿进程…", targets.count)
                : CNL10n.format("正在按四元组复核并优雅结束 %d 个孤儿进程…", targets.count)
        )

        let batch = await orphanProcessReaper.reapAsync(
            nodes: targets,
            allowForceKill: allowForceKill
        )

        orphanProcessReapIsRunning = false
        lastOrphanProcessReapBatch = batch
        recordActivityEntry(batch.activityEntry)

        let terminatedIDs = Set(
            batch.results
                .filter { $0.outcome == .terminated }
                .map(\.node.id)
        )
        selectedOrphanProcessIDs.subtract(terminatedIDs)

        let stillRunningNodes = batch.results
            .filter { $0.outcome == .stillRunning }
            .map(\.node)
        pendingForceKillOrphanNodes = allowForceKill ? [] : stillRunningNodes

        let reclaimedText = CleanNestFormatting.memoryBytes(batch.reclaimedFootprintBytes)
        let batchReceipt = ExecutionBatchReceipt(
            items: batch.results.map { item in
                let state: ExecutionItemState
                switch item.outcome {
                case .terminated: state = .succeeded
                case .stillRunning: state = .indeterminate
                case .identityChanged, .notOrphanedAnymore, .refused: state = .skipped
                }
                return ExecutionItemReceipt(
                    targetID: item.node.id,
                    displayName: item.node.displayName,
                    consequence: .sessionInterruption,
                    state: state,
                    reason: item.detail
                )
            }
        )
        lastExecutionBatchReceipt = batchReceipt
        if batchReceipt.status == .completed {
            let summary = CNL10n.format(
                "已安全回收 %d 个孤儿进程，预计释放约 %@ 物理内存。",
                batch.terminatedCount,
                reclaimedText
            )
            orphanProcessReapMessage = summary
            orphanProcessReapMessageIsWarning = false
            phase = .success(summary)
        } else if !stillRunningNodes.isEmpty && !allowForceKill {
            let summary = CNL10n.format(
                "已结束 %d 个进程，另有 %d 个在 SIGTERM 后 1.5 秒仍未退出；如需强杀请二次确认。",
                batch.terminatedCount,
                stillRunningNodes.count
            )
            orphanProcessReapMessage = summary
            orphanProcessReapMessageIsWarning = true
            phase = .warning(summary)
        } else {
            let summary = CNL10n.format(
                "本次结束 %d 个进程，%d 个因身份变化、已非孤儿或安全规则被跳过。",
                batch.terminatedCount,
                batch.results.count - batch.terminatedCount
            )
            orphanProcessReapMessage = summary
            orphanProcessReapMessageIsWarning = batchReceipt.status != .completed
            switch batchReceipt.status {
            case .completed:
                phase = .success(summary)
            case .partial, .needsVerification, .notExecuted:
                phase = .warning(summary)
            case .failed:
                phase = .failed(summary)
            }
        }

        lastTechnicalDetail = batch.results.map { item in
            "\(item.node.displayName) (PID \(item.node.pid)): \(item.detail)"
        }.joined(separator: "\n")

        await refreshAgentProcessTopology(force: true)
    }

    // MARK: - Module 2: Local Port & Worktree Radar

    func refreshLocalPortRadar(force: Bool = false) async {
        guard !demoMode else { return }
        if !force,
           localPortRadar.capturedAt != .distantPast,
           Date().timeIntervalSince(localPortRadar.capturedAt) < 12 {
            return
        }

        let requestID = UUID()
        portRadarRefreshID = requestID
        localPortRadarIsScanning = true

        let scanner = localPortRadarScanner
        let snapshot = await scanner.scanAsync(currentUserOnly: true)
        guard portRadarRefreshID == requestID else { return }

        localPortRadar = snapshot
        runtimeGuardSummary.record(portRadar: snapshot)
        localPortRadarIsScanning = false
        scheduleWidgetSnapshotSync()
    }

    func openPortProcessForTermination(_ entry: ListeningPortEntry) {
        let matchedGroupID: String? = memoryApplicationGroups.first { group in
            group.processes.contains(where: { $0.pid == entry.pid })
        }?.id ?? inferredProcessGroupID(
            processName: entry.processName,
            executablePath: entry.executablePath
        )
        openSystemStatusProcesses(sortMode: .memory, highlightGroupID: matchedGroupID)
    }

    private func inferredProcessGroupID(processName: String, executablePath: String?) -> String? {
        if let executablePath,
           let appComponent = executablePath.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
            return "bundle:" + String(appComponent).lowercased()
        }
        let cleaned = processName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return "proc:" + cleaned.lowercased()
    }

    // MARK: - Module 3: Unified Memory Sandbox & Incident Flight Recorder

    func refreshUnifiedMemorySandbox(force: Bool = false) async {
        guard !demoMode else { return }
        if !force,
           let existing = unifiedMemorySandbox,
           Date().timeIntervalSince(existing.capturedAt) < 15 {
            return
        }

        let requestID = UUID()
        memorySandboxRefreshID = requestID
        unifiedMemorySandboxIsRefreshing = true

        let modelPIDs = Set(localModelRuntimeSnapshot.instances.compactMap { $0.process?.pid })
        let agentPIDs = Set(agentProcessTopology.nodes.map(\.pid))
        let inspector = processMemoryInspector
        let snapshot = await Task.detached(priority: .utility) {
            UnifiedMemorySandboxCalculator.sample(
                localModelPIDs: modelPIDs,
                agentPIDs: agentPIDs,
                inspector: inspector
            )
        }.value

        guard memorySandboxRefreshID == requestID else { return }
        unifiedMemorySandbox = snapshot
        unifiedMemorySandboxIsRefreshing = false
        scheduleWidgetSnapshotSync()
    }

    func loadIncidentSnapshotsIfNeeded() async {
        guard !demoMode, !hasLoadedIncidentSnapshots else { return }
        hasLoadedIncidentSnapshots = true
        let recorder = incidentFlightRecorder
        do {
            let loaded = try await recorder.load()
            incidentSnapshots = loaded
            incidentFlightRecorderDiagnostic = loaded.isEmpty
                ? CNL10n.string("尚未触发异常抓拍；触发压力跃升、Swap 激增或高温告警时自动记录（最多保留 50 条）。")
                : CNL10n.format("已保存 %d 条脱敏异常快照（上限 50 条，单条小于 8 KB）。", loaded.count)
        } catch {
            incidentSnapshots = []
            incidentFlightRecorderDiagnostic = CNL10n.format(
                "暂时无法读取异常黑匣子记录：%@",
                error.localizedDescription
            )
        }
    }

    func clearIncidentSnapshots() async {
        guard !demoMode else {
            incidentSnapshots = []
            incidentFlightRecorderDiagnostic = CNL10n.string("演示模式：已清空当前演示异常快照。")
            return
        }
        let recorder = incidentFlightRecorder
        do {
            try await recorder.clear()
            incidentSnapshots = []
            incidentFlightRecorderDiagnostic = CNL10n.string("异常黑匣子快照已清空；后续再次满足触发条件时会重新抓拍。")
            phase = .success(CNL10n.string("已清空异常黑匣子快照"))
            scheduleWidgetSnapshotSync()
        } catch {
            incidentFlightRecorderDiagnostic = CNL10n.format(
                "无法清空异常黑匣子快照：%@",
                error.localizedDescription
            )
            phase = .failed(incidentFlightRecorderDiagnostic ?? error.localizedDescription)
        }
    }

    /// Check pressure, swap and temperature before a quiet tick can enumerate
    /// processes or ports. A real incident still gets full attribution immediately.
    func requiresGuardInspection(pressure: MemoryPressureLevel, swap: Int64, temperature: Double?,
                                 thermal: NativeThermalState, sampledAt: Date,
                                 now: ContinuousClock.Instant = .now) async -> Bool {
        await guardInspection(pressure: pressure, swap: swap, temperature: temperature,
                              thermal: thermal, sampledAt: sampledAt, now: now) != .none
    }

    enum GuardInspection { case none, summary, attribution }

    func guardInspection(pressure: MemoryPressureLevel, swap: Int64, temperature: Double?,
                         thermal: NativeThermalState, sampledAt: Date,
                         now: ContinuousClock.Instant = .now) async -> GuardInspection {
        guard quietMenuBar else { return .attribution }
        let triggered = await incidentFlightRecorder.recordQuietSampleIfNoTrigger(
            sampledAt: sampledAt, pressureLevel: pressure, swapUsedBytes: swap,
            cpuTemperatureCelsius: temperature, thermalState: thermal, persistLoadIfNeeded: !demoMode
        )
        if triggered || !quietMenuBar { return .attribution }
        guard menuBarConfiguration.isEnabled, now >= nextQuietGuardRefresh,
              menuBarConfiguration.showRuntimeGuardBadge || (desktopWidgetsEnabled && desktopWidgetShowGuardCard)
        else { return .none }
        nextQuietGuardRefresh = now.advanced(by: .seconds(300))
        return .summary
    }

    /// Evaluates edge-triggered flight-recorder anomalies and updates the compact
    /// `< 4 KB` desktop widget snapshot on the 60-second monitoring tick (off MainActor).
    func evaluateIncidentFlightRecorderAndWidgetSnapshot(
        monitorSample: NativeMonitorSample?,
        systemSnapshot: SystemSnapshot,
        backgroundTick: Bool
    ) async {
        guard !demoMode else { return }

        let hasAppGroupMirror = widgetSnapshotStore.appGroupMirrorURL != nil
        let needsAppGroupWidgetRefresh = WidgetBackgroundRefreshPolicy.shouldRefreshAppGroupSnapshot(
            desktopWidgetsEnabled: desktopWidgetsEnabled,
            hasAppGroupMirror: hasAppGroupMirror,
            lastSnapshotAt: latestWidgetSnapshot?.generatedAt,
            now: systemSnapshot.sampledAt
        )
        let quietTick = backgroundTick && quietMenuBar
        if quietTick {
            let inspect = await guardInspection(
                pressure: systemSnapshot.memoryPressureLevel, swap: systemSnapshot.memorySwapUsedBytes ?? 0,
                temperature: monitorSample?.temperatureCelsius, thermal: monitorSample?.thermalState ?? .unknown,
                sampledAt: systemSnapshot.sampledAt
            )
            guard !Task.isCancelled, !hasShutdownForTermination else { return }
            if inspect != .attribution {
                if inspect == .summary && menuBarConfiguration.isEnabled {
                    async let ports = localPortRadarScanner.scanListeningSummaryAsync(currentUserOnly: true)
                    let topology = await agentProcessTopologyScanner.scan()
                    let summary = await ports
                    guard !Task.isCancelled, !hasShutdownForTermination else { return }
                    runtimeGuardSummary.record(processTopology: topology)
                    runtimeGuardSummary.record(portSummary: summary)
                }
                if desktopWidgetsEnabled || needsAppGroupWidgetRefresh {
                    scheduleWidgetSnapshotSync()
                }
                return
            }
        }
        let modelPIDs = Set(localModelRuntimeSnapshot.instances.compactMap { $0.process?.pid })
        let activeModelNames = activeLocalModelDisplayNames()
        let retainedListeningPortCount = effectiveListeningPortCount
        let shouldProbePortsInTick = (
            (desktopWidgetsEnabled && desktopWidgetShowGuardCard)
                || needsAppGroupWidgetRefresh
                || menuBarConfiguration.isEnabled
        ) && runtimeGuardSummary.isPortSampleStale(maxAge: 45)
        let shouldProbeOrphansInTick = (
            (desktopWidgetsEnabled && desktopWidgetShowGuardCard)
                || needsAppGroupWidgetRefresh
                || menuBarConfiguration.isEnabled
        ) && runtimeGuardSummary.isOrphanSampleStale(maxAge: 60)
        var latestTopologyNodes = agentProcessTopology.nodes
        if shouldProbeOrphansInTick {
            let freshTopology = await agentProcessTopologyScanner.scan()
            guard !Task.isCancelled else { return }
            runtimeGuardSummary.record(processTopology: freshTopology)
            latestTopologyNodes = freshTopology.nodes
            if selection == .runtimeProcesses {
                agentProcessTopology = freshTopology
            }
        }
        let orphanCount = effectiveOrphanMCPCount
        let agentPIDs = Set(latestTopologyNodes.map(\.pid))
        let needsFullSandboxUpdate = quietTick || desktopWidgetsEnabled
            || needsAppGroupWidgetRefresh
            || (applicationIsActive && (selection == .overview || selection == .desktopWidgets))
            || unifiedMemorySandbox == nil
        let portScanner = localPortRadarScanner
        let freeDiskBytes = diskFreeBytes > 0 ? diskFreeBytes : (systemSnapshot.diskFreeBytes ?? 0)
        let reclaimableBytes = effectiveReclaimableCandidateBytes
        let inspector = processMemoryInspector
        let recorder = incidentFlightRecorder
        let widgetStore = widgetSnapshotStore
        let cpuTemp = monitorSample?.temperatureCelsius
        let thermalState = monitorSample?.thermalState ?? .unknown
        let fanRPM = monitorSample?.fanRPM
        let sampledAt = systemSnapshot.sampledAt

        let result = await Task.detached(priority: .utility) { () -> (
            sandbox: UnifiedMemorySandboxSnapshot?,
            incidents: [IncidentSnapshot]?,
            widgetSnapshot: CleanNestWidgetSnapshot?,
            widgetBytes: Int?,
            portSummary: LocalPortRadarScanner.ListeningPortSummary?
        ) in
            let memProbe = SystemMemoryProbe.sample()
            let refreshedPortSummary: LocalPortRadarScanner.ListeningPortSummary? = shouldProbePortsInTick
                ? portScanner.scanListeningSummary(currentUserOnly: true)
                : nil
            let listeningPortCount = refreshedPortSummary?.uniquePortCount ?? retainedListeningPortCount

            if !needsFullSandboxUpdate {
                let triggerWouldFire = await recorder.recordQuietSampleIfNoTrigger(
                    sampledAt: sampledAt,
                    pressureLevel: memProbe.pressureLevel,
                    swapUsedBytes: memProbe.swapUsedBytes ?? 0,
                    cpuTemperatureCelsius: cpuTemp,
                    thermalState: thermalState
                )
                if !triggerWouldFire {
                    return (nil, nil, nil, nil, refreshedPortSummary)
                }
            }

            let totalPhysical = UnifiedMemorySandboxCalculator.physicalMemoryBytes()
            let vmBreakdown = UnifiedMemorySandboxCalculator.vmMemoryBreakdown()
            let processes = inspector.topProcesses(limit: 4_096)
            let sandbox = UnifiedMemorySandboxCalculator.calculate(
                totalPhysicalBytes: totalPhysical,
                wiredBytes: vmBreakdown?.wiredBytes ?? 0,
                compressedBytes: vmBreakdown?.compressedBytes ?? memProbe.compressedBytes ?? 0,
                processSnapshots: processes,
                localModelPIDs: modelPIDs,
                agentPIDs: agentPIDs,
                swapUsedBytes: memProbe.swapUsedBytes ?? 0,
                swapTotalBytes: memProbe.swapTotalBytes ?? 0,
                pressureLevel: memProbe.pressureLevel,
                capturedAt: sampledAt,
                systemUsedBytes: vmBreakdown?.systemUsedBytes
            )

            let culprits = IncidentCulpritProcess.topCulprits(
                from: processes,
                localModelPIDs: modelPIDs,
                agentPIDs: agentPIDs
            )
            let telemetry = IncidentTelemetrySample(
                sampledAt: sampledAt,
                memorySandbox: sandbox,
                cpuTemperatureCelsius: cpuTemp,
                thermalState: thermalState,
                fanRPM: fanRPM,
                culprits: culprits,
                activeModelNames: activeModelNames,
                orphanMCPCount: orphanCount
            )
            _ = try? await recorder.evaluate(telemetry, persist: true)
            let allIncidents = await recorder.currentSnapshots()

            let widget = CleanNestWidgetSnapshot(
                generatedAt: sampledAt,
                sandbox: sandbox,
                activeLocalModelNames: activeModelNames,
                apfsAvailableBytes: freeDiskBytes,
                reclaimableCandidateBytes: reclaimableBytes,
                orphanMCPCount: orphanCount,
                listeningPortCount: listeningPortCount,
                latestIncident: allIncidents.last
            )
            let writtenBytes = try? widgetStore.save(widget)
            return (sandbox, allIncidents, widget, writtenBytes, refreshedPortSummary)
        }.value

        if let portSummary = result.portSummary {
            runtimeGuardSummary.record(portSummary: portSummary)
        }
        if let updatedSandbox = result.sandbox {
            unifiedMemorySandbox = updatedSandbox
        }
        if let updatedIncidents = result.incidents {
            hasLoadedIncidentSnapshots = true
            if incidentSnapshots != updatedIncidents {
                incidentSnapshots = updatedIncidents
            }
            incidentFlightRecorderDiagnostic = updatedIncidents.isEmpty
                ? CNL10n.string("尚未触发异常抓拍；触发压力跃升、Swap 激增或高温告警时自动记录（最多保留 50 条）。")
                : CNL10n.format("已保存 %d 条脱敏异常快照（上限 50 条，单条小于 8 KB）。", updatedIncidents.count)
        }
        if let widget = result.widgetSnapshot {
            latestWidgetSnapshot = widget
            hasLoadedWidgetSnapshot = true
            if let bytes = result.widgetBytes {
                #if canImport(WidgetKit)
                if WidgetBackgroundRefreshPolicy.shouldReloadWidgetKitTimelines(
                    hasAppGroupMirror: widgetSnapshotStore.appGroupMirrorURL != nil,
                    lastReloadAt: lastWidgetKitTimelineReloadAt,
                    now: widget.generatedAt
                ) {
                    WidgetCenter.shared.reloadAllTimelines()
                    lastWidgetKitTimelineReloadAt = widget.generatedAt
                }
                #endif
                widgetSnapshotDiagnostic = CNL10n.format(
                    "已于 %@ 写入脱敏快照（%d 字节，上限 4096 字节）。",
                    widget.generatedAt.formatted(date: .omitted, time: .shortened),
                    bytes
                )
            }
        }
    }

    private func activeLocalModelDisplayNames() -> [String] {
        var names: [String] = []
        for instance in localModelRuntimeSnapshot.instances where instance.phase == .runningHealthy || instance.phase == .runningUnverified {
            if let defaultID = instance.defaultModelID, !defaultID.isEmpty {
                names.append(defaultID)
            }
            names.append(contentsOf: instance.modelIDs)
        }
        if names.isEmpty, case .ready(let modelID) = localAIServiceState, !modelID.isEmpty {
            names.append(modelID)
        }
        return names
    }

    // MARK: - Module 4: Mac Dev Doctor & Hardware Longevity

    func refreshHardwareLongevity(force: Bool = false) async {
        guard !demoMode else { return }
        if !force,
           let existing = hardwareLongevity,
           Date().timeIntervalSince(existing.capturedAt) < 60 {
            return
        }

        let requestID = UUID()
        hardwareLongevityRefreshID = requestID
        hardwareLongevityIsRefreshing = true

        let snapshot = await HardwareLongevityProbe.sample()
        guard hardwareLongevityRefreshID == requestID else { return }

        hardwareLongevity = snapshot
        hardwareLongevityIsRefreshing = false
    }

    func refreshMacDevDoctor(force: Bool = false) async {
        guard !demoMode else { return }
        if !force,
           let existing = macDevDoctorReport,
           Date().timeIntervalSince(existing.capturedAt) < 30 {
            return
        }

        let requestID = UUID()
        devDoctorRefreshID = requestID
        macDevDoctorIsScanning = true

        let scanner = macDevDoctorScanner
        let report = await scanner.scan()
        guard devDoctorRefreshID == requestID else { return }

        macDevDoctorReport = report
        hardwareLongevity = report.hardwareLongevity
        macDevDoctorIsScanning = false

        let validTrashableIDs = Set(report.orphanedUserLaunchAgents.map(\.id))
        selectedBrokenLaunchAgentIDs = selectedBrokenLaunchAgentIDs.intersection(validTrashableIDs)
        let validBrokenSymlinkIDs = Set(
            report.toolchainHealth.brokenSymlinks
                .filter(\.canSafelyMoveToTrash)
                .map(\.id)
        )
        selectedBrokenSymlinkIDs = selectedBrokenSymlinkIDs.intersection(validBrokenSymlinkIDs)
    }

    var selectedBrokenLaunchAgents: [LaunchAgentAuditEntry] {
        (macDevDoctorReport?.orphanedUserLaunchAgents ?? []).filter {
            selectedBrokenLaunchAgentIDs.contains($0.id)
                && $0.scope == .userAgent
                && $0.status == .orphanedBrokenPlist
                && $0.canSafelyMoveToTrash
        }
    }

    func toggleBrokenLaunchAgentSelection(_ entry: LaunchAgentAuditEntry) {
        guard entry.scope == .userAgent,
              entry.status == .orphanedBrokenPlist,
              entry.canSafelyMoveToTrash else {
            return
        }
        if selectedBrokenLaunchAgentIDs.contains(entry.id) {
            selectedBrokenLaunchAgentIDs.remove(entry.id)
        } else {
            selectedBrokenLaunchAgentIDs.insert(entry.id)
        }
    }

    func clearBrokenLaunchAgentSelection() {
        selectedBrokenLaunchAgentIDs.removeAll()
    }

    func trashSelectedBrokenLaunchAgents() async {
        let targets = selectedBrokenLaunchAgents
        guard !targets.isEmpty else { return }
        guard !demoMode else {
            launchAgentCleanupMessage = CNL10n.string("演示模式不会移动任何 LaunchAgent 配置文件。")
            launchAgentCleanupMessageIsWarning = false
            return
        }
        guard !trashingBrokenLaunchAgents else { return }

        trashingBrokenLaunchAgents = true
        launchAgentCleanupMessage = nil
        launchAgentCleanupMessageIsWarning = false
        phase = .executing(CNL10n.format("正在复核并移入废纸篓（%d 个失效用户 LaunchAgent）…", targets.count))

        let candidates: [CleanupCandidate] = targets.map { entry in
            let url = URL(fileURLWithPath: entry.plistPath, isDirectory: false).standardizedFileURL
            return CleanupCandidate(
                id: "launchagent:\(url.path)",
                name: url.lastPathComponent,
                url: url,
                kind: .leftover,
                allocatedBytes: entry.fileIdentity?.logicalBytes ?? 0,
                modifiedAt: entry.fileIdentity?.modifiedAt,
                isRecommended: false,
                detail: entry.detail,
                fileIdentity: entry.fileIdentity
            )
        }

        guard let executionRecord = await beginCleanupExecution(candidates: candidates) else { trashingBrokenLaunchAgents = false; return }

        let service = await makeCleanupTrashService()
        var outcomes: [TrashOutcome] = []
        outcomes.reserveCapacity(targets.count)
        for entry in targets {
            let outcome = await service.trashOrphanedUserLaunchAgent(entry)
            outcomes.append(outcome)
        }

        let (completedRecord, ledgerPersisted) = await completeCleanupExecution(executionRecord, outcomes: outcomes)

        let movedCount = completedRecord.items.filter { $0.status == .movedToTrash }.count
        let failedCount = completedRecord.items.count - movedCount
        let movedBytes = completedRecord.movedBytes

        trashingBrokenLaunchAgents = false
        selectedBrokenLaunchAgentIDs.removeAll()
        lastLaunchAgentCleanupExecutionID = ledgerPersisted ? completedRecord.id : nil
        guard ledgerPersisted else {
            launchAgentCleanupMessage = warnUnrecordedCleanup(completedRecord, title: "清理失效用户启动项")
            launchAgentCleanupMessageIsWarning = true
            await refreshMacDevDoctor(force: true)
            return
        }

        if movedCount > 0 && failedCount == 0 {
            let message = CNL10n.format("已将 %d 个失效用户 LaunchAgent 移入废纸篓，可在执行账本中恢复。", movedCount)
            launchAgentCleanupMessage = message
            launchAgentCleanupMessageIsWarning = false
            phase = .success(message)
            addActivity(
                title: "清理失效用户启动项",
                detail: CNL10n.format("已将 %d 个失效 LaunchAgent plist 移入废纸篓，可在清理执行账本恢复。", movedCount),
                outcome: .success,
                affectedItems: movedCount,
                bytes: movedBytes,
                category: .cleanup,
                executionID: completedRecord.id
            )
        } else if movedCount > 0 {
            let message = CNL10n.format("已移入废纸篓 %d 项，另有 %d 项因身份或状态变化未移动。", movedCount, failedCount)
            launchAgentCleanupMessage = message
            launchAgentCleanupMessageIsWarning = true
            phase = .success(message)
            addActivity(
                title: "清理失效用户启动项",
                detail: message,
                outcome: .partial,
                affectedItems: movedCount,
                bytes: movedBytes,
                category: .cleanup,
                executionID: completedRecord.id
            )
        } else {
            let firstError = outcomes.compactMap(\.errorDescription).first ?? CNL10n.string("目标文件已变化或不在允许的用户 LaunchAgents 目录中。")
            launchAgentCleanupMessage = firstError
            launchAgentCleanupMessageIsWarning = true
            phase = .failed(firstError)
        }

        lastTechnicalDetail = outcomes.map { outcome in
            if outcome.succeeded {
                return "\(outcome.source.lastPathComponent) -> \(outcome.trashedURL?.lastPathComponent ?? ".Trash")"
            }
            return "\(outcome.source.lastPathComponent): \(outcome.errorDescription ?? "failed")"
        }.joined(separator: "\n")

        await refreshMacDevDoctor(force: true)
    }

    var trashableBrokenSymlinks: [BrokenSymlinkFinding] {
        (macDevDoctorReport?.toolchainHealth.brokenSymlinks ?? []).filter(\.canSafelyMoveToTrash)
    }

    var selectedBrokenSymlinks: [BrokenSymlinkFinding] {
        trashableBrokenSymlinks.filter { selectedBrokenSymlinkIDs.contains($0.id) }
    }

    func toggleBrokenSymlinkSelection(_ finding: BrokenSymlinkFinding) {
        guard finding.canSafelyMoveToTrash else { return }
        if selectedBrokenSymlinkIDs.contains(finding.id) {
            selectedBrokenSymlinkIDs.remove(finding.id)
        } else {
            selectedBrokenSymlinkIDs.insert(finding.id)
        }
    }

    func selectBrokenSymlinks(_ findings: [BrokenSymlinkFinding]) {
        let validIDs = Set(findings.filter(\.canSafelyMoveToTrash).map(\.id))
        selectedBrokenSymlinkIDs = validIDs
    }

    func retainBrokenSymlinkSelections(in visibleFindings: [BrokenSymlinkFinding]) {
        let visibleIDs = Set(visibleFindings.filter(\.canSafelyMoveToTrash).map(\.id))
        selectedBrokenSymlinkIDs = selectedBrokenSymlinkIDs.intersection(visibleIDs)
    }

    func clearBrokenSymlinkSelection() {
        selectedBrokenSymlinkIDs.removeAll()
    }

    func trashSelectedBrokenSymlinks() async {
        let targets = selectedBrokenSymlinks
        guard !targets.isEmpty else { return }
        guard !demoMode else {
            brokenSymlinkCleanupMessage = CNL10n.string("演示模式不会移动任何残留快捷方式。")
            brokenSymlinkCleanupMessageIsWarning = false
            return
        }
        guard !trashingBrokenSymlinks, !isWorking else { return }

        trashingBrokenSymlinks = true
        brokenSymlinkCleanupMessage = nil
        brokenSymlinkCleanupMessageIsWarning = false
        phase = .executing(CNL10n.format("正在复核并移入废纸篓（%d 个失效快捷方式）…", targets.count))

        let candidates: [CleanupCandidate] = targets.map { finding in
            let url = URL(fileURLWithPath: finding.symlinkPath, isDirectory: false).standardizedFileURL
            return CleanupCandidate(
                id: "broken-symlink:\(url.path)",
                name: url.lastPathComponent,
                url: url,
                kind: .leftover,
                allocatedBytes: 0,
                modifiedAt: nil,
                isRecommended: false,
                detail: finding.reason
            )
        }

        guard let executionRecord = await beginCleanupExecution(candidates: candidates) else { trashingBrokenSymlinks = false; return }

        let service = await makeCleanupTrashService()
        var outcomes: [TrashOutcome] = []
        outcomes.reserveCapacity(targets.count)
        for finding in targets {
            let outcome = await service.trashBrokenSymlink(finding)
            outcomes.append(outcome)
        }

        let (completedRecord, ledgerPersisted) = await completeCleanupExecution(executionRecord, outcomes: outcomes)

        let movedCount = completedRecord.items.filter { $0.status == .movedToTrash }.count
        let failedCount = completedRecord.items.count - movedCount

        trashingBrokenSymlinks = false
        selectedBrokenSymlinkIDs.removeAll()
        lastBrokenSymlinkCleanupExecutionID = ledgerPersisted ? completedRecord.id : nil
        guard ledgerPersisted else {
            brokenSymlinkCleanupMessage = warnUnrecordedCleanup(completedRecord, title: "清理失效快捷方式")
            brokenSymlinkCleanupMessageIsWarning = true
            await refreshMacDevDoctor(force: true)
            return
        }

        if movedCount > 0 && failedCount == 0 {
            let message = CNL10n.format("已将 %d 个失效快捷方式移入废纸篓，可在执行账本中恢复。", movedCount)
            brokenSymlinkCleanupMessage = message
            brokenSymlinkCleanupMessageIsWarning = false
            phase = .success(message)
            addActivity(
                title: "清理失效快捷方式",
                detail: message,
                outcome: .success,
                affectedItems: movedCount,
                bytes: 0,
                category: .cleanup,
                executionID: completedRecord.id
            )
        } else if movedCount > 0 {
            let message = CNL10n.format("已移入废纸篓 %d 项，另有 %d 项因身份或目录权限变化未移动。", movedCount, failedCount)
            brokenSymlinkCleanupMessage = message
            brokenSymlinkCleanupMessageIsWarning = true
            phase = .success(message)
            addActivity(
                title: "清理失效快捷方式",
                detail: message,
                outcome: .partial,
                affectedItems: movedCount,
                bytes: 0,
                category: .cleanup,
                executionID: completedRecord.id
            )
        } else {
            let firstError = outcomes.compactMap(\.errorDescription).first
                ?? CNL10n.string("目标快捷方式已恢复有效、身份已变更或不在用户可写目录中。")
            brokenSymlinkCleanupMessage = firstError
            brokenSymlinkCleanupMessageIsWarning = true
            phase = .failed(firstError)
        }

        lastTechnicalDetail = outcomes.map { outcome in
            if outcome.succeeded {
                return "\(outcome.source.lastPathComponent) -> \(outcome.trashedURL?.lastPathComponent ?? ".Trash")"
            }
            return "\(outcome.source.lastPathComponent): \(outcome.errorDescription ?? "failed")"
        }.joined(separator: "\n")

        await refreshMacDevDoctor(force: true)
    }

    // MARK: - Module 5: Desktop Widget Preferences & Snapshot Store

    func setDesktopWidgetsEnabled(_ enabled: Bool) {
        guard desktopWidgetsEnabled != enabled else { return }
        desktopWidgetsEnabled = enabled
        if !demoMode {
            settings.set(enabled, forKey: "desktopWidgetsEnabled")
        }
        if enabled {
            Task { await ensureWidgetSnapshotReadyForHUD() }
        }
    }

    func setDesktopWidgetCardEnabled(_ card: DesktopWidgetCardKind, enabled: Bool) {
        switch card {
        case .memoryAndModels:
            guard desktopWidgetShowMemoryCard != enabled else { return }
            desktopWidgetShowMemoryCard = enabled
            if !demoMode { settings.set(enabled, forKey: "desktopWidgetShowMemoryCard") }
        case .spaceAndWorkspace:
            guard desktopWidgetShowStorageCard != enabled else { return }
            desktopWidgetShowStorageCard = enabled
            if !demoMode { settings.set(enabled, forKey: "desktopWidgetShowStorageCard") }
        case .runtimeGuard:
            guard desktopWidgetShowGuardCard != enabled else { return }
            desktopWidgetShowGuardCard = enabled
            if !demoMode { settings.set(enabled, forKey: "desktopWidgetShowGuardCard") }
            if enabled && desktopWidgetsEnabled {
                Task { await ensureWidgetSnapshotReadyForHUD() }
            }
        }
    }

    func ensureWidgetSnapshotReadyForHUD() async {
        guard !demoMode else { return }
        loadWidgetSnapshotIfNeeded()
        guard !widgetSnapshotIsRefreshing else { return }
        if quietMenuBar {
            // Get the independent guard summary once. A manual refresh and
            // genuine incidents still request complete attribution.
            if desktopWidgetShowGuardCard && runtimeGuardSummary.isOrphanSampleStale(maxAge: 60) {
                async let ports = localPortRadarScanner.scanListeningSummaryAsync(currentUserOnly: true)
                let topology = await agentProcessTopologyScanner.scan()
                let summary = await ports
                guard !Task.isCancelled, quietMenuBar, !hasShutdownForTermination else { return }
                runtimeGuardSummary.record(processTopology: topology)
                runtimeGuardSummary.record(portSummary: summary)
            }
            await loadIncidentSnapshotsIfNeeded()
            scheduleWidgetSnapshotSync()
        } else if runtimeGuardSummary.isPortSampleStale(maxAge: 30) || latestWidgetSnapshot == nil {
            await refreshWidgetSnapshotNow()
        }
    }

    func resetDesktopWidgetPositions() {
        desktopWidgetPositionResetToken = UUID()
    }

    /// Debounced non-blocking sync that keeps `widget-snapshot.json` fresh
    /// whenever scans, process topology, port radar, or model runtimes update.
    func scheduleWidgetSnapshotSync() {
        guard !demoMode else { return }
        widgetSnapshotSyncTask?.cancel()
        widgetSnapshotSyncTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(1_500))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            let store = self.widgetSnapshotStore
            if !self.hasLoadedWidgetSnapshot {
                let loaded = await Task.detached(priority: .utility) {
                    try? store.load()
                }.value
                guard !Task.isCancelled else { return }
                self.hasLoadedWidgetSnapshot = true
                if let loaded {
                    self.runtimeGuardSummary.seedIfUninitialized(from: loaded)
                    if self.latestWidgetSnapshot == nil {
                        self.latestWidgetSnapshot = loaded
                    }
                }
            }

            let guardVisible = self.menuBarConfiguration.isEnabled &&
                (self.menuBarConfiguration.showRuntimeGuardBadge ||
                 (self.desktopWidgetsEnabled && self.desktopWidgetShowGuardCard))
            if (!self.quietMenuBar || guardVisible) &&
                self.runtimeGuardSummary.needsInitialPortProbe(activeSnapshot: self.localPortRadar) {
                let portScanner = self.localPortRadarScanner
                let initialPortSummary = await portScanner.scanListeningSummaryAsync(currentUserOnly: true)
                guard !Task.isCancelled else { return }
                self.runtimeGuardSummary.record(portSummary: initialPortSummary)
            }

            let sandbox: UnifiedMemorySandboxSnapshot
            if self.quietMenuBar {
                guard let summary = await Task.detached(priority: .utility, operation: {
                    Self.desktopMemorySummary()
                }).value, !Task.isCancelled, !self.hasShutdownForTermination else { return }
                sandbox = summary
            } else if let existing = self.unifiedMemorySandbox {
                sandbox = existing
            } else {
                let modelPIDs = Set(self.localModelRuntimeSnapshot.instances.compactMap { $0.process?.pid })
                let agentPIDs = Set(self.agentProcessTopology.nodes.map(\.pid))
                let inspector = self.processMemoryInspector
                sandbox = await Task.detached(priority: .utility) {
                    UnifiedMemorySandboxCalculator.sample(
                        localModelPIDs: modelPIDs,
                        agentPIDs: agentPIDs,
                        inspector: inspector
                    )
                }.value
                guard !Task.isCancelled else { return }
            }

            let snapshot = CleanNestWidgetSnapshot(
                generatedAt: Date(),
                sandbox: sandbox,
                activeLocalModelNames: self.activeLocalModelDisplayNames(),
                apfsAvailableBytes: self.diskFreeBytes,
                reclaimableCandidateBytes: self.effectiveReclaimableCandidateBytes,
                orphanMCPCount: self.effectiveOrphanMCPCount,
                listeningPortCount: self.effectiveListeningPortCount,
                latestIncident: self.incidentSnapshots.last
            )
            let byteCount: Int? = await Task.detached(priority: .utility) {
                try? store.save(snapshot)
            }.value
            guard !Task.isCancelled else { return }
            self.latestWidgetSnapshot = snapshot
            self.hasLoadedWidgetSnapshot = true
            if let byteCount {
                #if canImport(WidgetKit)
                if store.appGroupMirrorURL != nil {
                    WidgetCenter.shared.reloadAllTimelines()
                    self.lastWidgetKitTimelineReloadAt = snapshot.generatedAt
                }
                #endif
                self.widgetSnapshotDiagnostic = CNL10n.format(
                    "已于 %@ 写入脱敏快照（%d 字节，上限 4096 字节）。",
                    snapshot.generatedAt.formatted(date: .omitted, time: .shortened),
                    byteCount
                )
            }
            self.widgetSnapshotSyncTask = nil
        }
    }

    func setDesktopWidgetAutoDim(_ enabled: Bool) {
        guard desktopWidgetAutoDimWhenCovered != enabled else { return }
        desktopWidgetAutoDimWhenCovered = enabled
        if !demoMode {
            settings.set(enabled, forKey: "desktopWidgetAutoDimWhenCovered")
        }
    }

    func setDesktopWidgetLockPosition(_ locked: Bool) {
        guard desktopWidgetLockPosition != locked else { return }
        desktopWidgetLockPosition = locked
        if !demoMode {
            settings.set(locked, forKey: "desktopWidgetLockPosition")
        }
    }

    func loadWidgetSnapshotIfNeeded() {
        guard !demoMode, !hasLoadedWidgetSnapshot else { return }
        hasLoadedWidgetSnapshot = true
        let store = widgetSnapshotStore
        Task.detached(priority: .utility) {
            let loaded = try? store.load()
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let loaded {
                    self.runtimeGuardSummary.seedIfUninitialized(from: loaded)
                    if self.latestWidgetSnapshot == nil {
                        self.latestWidgetSnapshot = loaded
                        self.widgetSnapshotDiagnostic = CNL10n.format(
                            "已载入本机快照（更新于 %@）。",
                            loaded.generatedAt.formatted(date: .abbreviated, time: .shortened)
                        )
                    }
                }
            }
        }
    }

    // Only publish kernel totals to the compact widget. Never replace the
    // detailed, process-attributed sandbox with a summary-only measurement.
    nonisolated static func desktopMemorySummary() -> UnifiedMemorySandboxSnapshot? {
        guard let vm = UnifiedMemorySandboxCalculator.vmMemoryBreakdown() else { return nil }
        let probe = SystemMemoryProbe.sample()
        return UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: UnifiedMemorySandboxCalculator.physicalMemoryBytes(),
            wiredBytes: vm.wiredBytes, compressedBytes: vm.compressedBytes, processes: [],
            swapUsedBytes: probe.swapUsedBytes ?? 0, swapTotalBytes: probe.swapTotalBytes ?? 0,
            pressureLevel: probe.pressureLevel, systemUsedBytes: vm.systemUsedBytes,
            unattributedAppBytes: vm.appMemoryBytes
        )
    }

    func currentWidgetPreviewSnapshot() -> CleanNestWidgetSnapshot {
        if let latestWidgetSnapshot {
            // Demo / snapshot mode is isolated from the host sampler: only the seeded demo snapshot is shown.
            let newer = demoMode
                ? nil
                : unifiedMemorySandbox.flatMap { $0.capturedAt >= latestWidgetSnapshot.generatedAt ? $0 : nil }
            let liveSandbox = newer.map(WidgetMemorySandboxSummary.init(sandbox:))
                ?? latestWidgetSnapshot.memorySandbox
            let liveHeadroom = newer?.safeModelHeadroomBytes
                ?? latestWidgetSnapshot.safeModelHeadroomBytes
            let livePressure = newer?.pressureLevel
                ?? latestWidgetSnapshot.pressureLevel
            let liveModels = activeLocalModelDisplayNames()
            let liveIncident = hasLoadedIncidentSnapshots
                ? incidentSnapshots.last?.triggerSummary
                : latestWidgetSnapshot.latestIncidentSummary
            let liveIncidentAt = hasLoadedIncidentSnapshots
                ? incidentSnapshots.last?.capturedAt
                : latestWidgetSnapshot.latestIncidentAt

            return CleanNestWidgetSnapshot(
                schemaVersion: latestWidgetSnapshot.schemaVersion,
                generatedAt: latestWidgetSnapshot.generatedAt,
                memorySandbox: liveSandbox,
                activeLocalModelNames: liveModels.isEmpty ? latestWidgetSnapshot.activeLocalModelNames : liveModels,
                safeModelHeadroomBytes: liveHeadroom,
                apfsAvailableBytes: diskFreeBytes > 0 ? diskFreeBytes : latestWidgetSnapshot.apfsAvailableBytes,
                // Same reclaimable figure as the main window overview (single truth across surfaces).
                reclaimableCandidateBytes: overviewReclaimableBytes > 0
                    ? overviewReclaimableBytes
                    : latestWidgetSnapshot.reclaimableCandidateBytes,
                orphanMCPCount: effectiveOrphanMCPCount,
                listeningPortCount: effectiveListeningPortCount,
                latestIncidentSummary: liveIncident,
                latestIncidentAt: liveIncidentAt,
                pressureLevel: livePressure
            )
        }
        let sandbox: UnifiedMemorySandboxSnapshot
        if demoMode {
            sandbox = DemoTelemetryTruth.memorySandbox(capturedAt: unifiedMemorySandbox?.capturedAt ?? Date())
        } else {
            sandbox = unifiedMemorySandbox ?? UnifiedMemorySandboxCalculator.calculate(
                totalPhysicalBytes: UnifiedMemorySandboxCalculator.physicalMemoryBytes(),
                wiredBytes: 0,
                compressedBytes: 0,
                processes: []
            )
        }
        let fallbackTimestamp = unifiedMemorySandbox?.capturedAt
            ?? incidentSnapshots.last?.capturedAt
            ?? Date(timeIntervalSince1970: 0)
        return CleanNestWidgetSnapshot(
            generatedAt: fallbackTimestamp,
            sandbox: sandbox,
            activeLocalModelNames: activeLocalModelDisplayNames(),
            apfsAvailableBytes: diskFreeBytes,
            reclaimableCandidateBytes: effectiveReclaimableCandidateBytes,
            orphanMCPCount: effectiveOrphanMCPCount,
            listeningPortCount: effectiveListeningPortCount,
            latestIncident: incidentSnapshots.last
        )
    }

    func refreshWidgetSnapshotNow() async {
        guard !demoMode else {
            widgetSnapshotDiagnostic = CNL10n.string("演示模式：已更新内存态预览快照，不写入磁盘。")
            return
        }

        let requestID = UUID()
        widgetSnapshotRefreshID = requestID
        widgetSnapshotIsRefreshing = true
        defer {
            if widgetSnapshotRefreshID == requestID {
                widgetSnapshotIsRefreshing = false
            }
        }

        let portScanner = localPortRadarScanner
        let topologyScanner = agentProcessTopologyScanner

        async let portSummaryTask = portScanner.scanListeningSummaryAsync(currentUserOnly: true)
        async let orphanTopologyTask: AgentProcessTopologySnapshot = topologyScanner.scan()

        await refreshLocalModelRuntimes(force: true)
        let portSummary = await portSummaryTask
        let refreshedTopology = await orphanTopologyTask
        guard widgetSnapshotRefreshID == requestID, !Task.isCancelled else { return }

        runtimeGuardSummary.record(portSummary: portSummary)
        runtimeGuardSummary.record(processTopology: refreshedTopology)
        agentProcessTopology = refreshedTopology

        await refreshUnifiedMemorySandbox(force: true)
        await loadIncidentSnapshotsIfNeeded()
        refreshDiskCapacity()
        guard widgetSnapshotRefreshID == requestID, !Task.isCancelled else { return }

        // Supersede any pending debounced write triggered by refreshUnifiedMemorySandbox.
        widgetSnapshotSyncTask?.cancel()
        widgetSnapshotSyncTask = nil

        let sandbox = unifiedMemorySandbox ?? UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: UnifiedMemorySandboxCalculator.physicalMemoryBytes(),
            wiredBytes: 0,
            compressedBytes: 0,
            processes: []
        )
        let snapshot = CleanNestWidgetSnapshot(
            generatedAt: Date(),
            sandbox: sandbox,
            activeLocalModelNames: activeLocalModelDisplayNames(),
            apfsAvailableBytes: diskFreeBytes,
            reclaimableCandidateBytes: effectiveReclaimableCandidateBytes,
            orphanMCPCount: effectiveOrphanMCPCount,
            listeningPortCount: effectiveListeningPortCount,
            latestIncident: incidentSnapshots.last
        )
        let store = widgetSnapshotStore
        let outcome: Result<Int, Error> = await Task.detached(priority: .utility) {
            Result { try store.save(snapshot) }
        }.value
        guard widgetSnapshotRefreshID == requestID, !Task.isCancelled else { return }

        latestWidgetSnapshot = snapshot
        hasLoadedWidgetSnapshot = true
        switch outcome {
        case .success(let byteCount):
            #if canImport(WidgetKit)
            if store.appGroupMirrorURL != nil {
                WidgetCenter.shared.reloadAllTimelines()
                lastWidgetKitTimelineReloadAt = snapshot.generatedAt
            }
            #endif
            widgetSnapshotDiagnostic = CNL10n.format(
                "已于 %@ 写入脱敏快照（%d 字节，上限 4096 字节）。",
                snapshot.generatedAt.formatted(date: .omitted, time: .shortened),
                byteCount
            )
        case .failure(let error):
            widgetSnapshotDiagnostic = CNL10n.format(
                "写入脱敏快照失败：%@",
                error.localizedDescription
            )
        }
    }

    // MARK: - Delayed Release for Heavy Runtime Surfaces

    func scheduleRuntimeProcessRelease() {
        runtimeProcessReleaseTask?.cancel()
        runtimeProcessReleaseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(15))
            } catch {
                return
            }
            guard let self,
                  self.selection != .runtimeProcesses,
                  !self.orphanProcessReapIsRunning else {
                return
            }
            self.runtimeGuardSummary.record(processTopology: self.agentProcessTopology)
            self.agentProcessTopology = .empty
            self.selectedOrphanProcessIDs.removeAll(keepingCapacity: false)
            self.pendingForceKillOrphanNodes.removeAll(keepingCapacity: false)
            self.runtimeProcessReleaseTask = nil
        }
    }

    func schedulePortRadarRelease() {
        portRadarReleaseTask?.cancel()
        portRadarReleaseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(15))
            } catch {
                return
            }
            guard let self, self.selection != .portRadar else { return }
            self.runtimeGuardSummary.record(portRadar: self.localPortRadar)
            self.localPortRadar = .empty
            self.portRadarReleaseTask = nil
        }
    }
}

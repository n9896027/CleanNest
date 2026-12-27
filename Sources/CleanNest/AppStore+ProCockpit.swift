import AppKit
import Combine
import Darwin
import Foundation
import UniformTypeIdentifiers
import CleanNestCore
import CleanNestMutation
import CleanNestThermalContract

struct VolumeReceipt: Equatable {
    let volume: String
    let group: String
    let operation: UUID
    let copies: Int
    let delta: Int64?

    func matches(_ plan: SameVolumeSpacePlan?) -> Bool {
        guard let plan, copies > 0, plan.planID == operation.uuidString,
              plan.checkpointReceipt.planID == plan.planID else { return false }
        return plan.eligibleGroups.contains { $0.id == group && $0.volumeUUID == volume }
    }
}

@MainActor
extension AppStore {
    private func refreshProLedgers() async {
        let request = UUID()
        proLedgerRequest = request
        let result = await Task.detached(priority: .utility) {
            [proValueLedgerStore, proTurboCoordinator, proModelCoWDeduplicator, proAutopilotService] in
            (proValueLedgerStore.load(), proTurboCoordinator.currentRestoreJournal(),
             proModelCoWDeduplicator.loadDedupLedger().entries, proAutopilotService.loadAppliedTeamPolicyPack())
        }.value
        guard proLedgerRequest == request, !Task.isCancelled, !hasShutdownForTermination else { return }
        proValueLedger = result.0
        proTurboJournal = result.1
        proModelCoWLedgerEntries = result.2
        proAppliedTeamPolicy = result.3
    }

    // MARK: - Cold-Start Lightweight Bootstrap (< 1 ms, Zero Network / Zero XPC)

    func bootstrapProStateLightweight() async {
        let overview = await Task.detached(priority: .utility) { [proLicenseGate] in
            proLicenseGate.currentOverview()
        }.value
        guard !hasShutdownForTermination, !Task.isCancelled else { return }
        proLicenseOverview = overview
        if overview.isProUnlocked {
            isCosmicPreviewActive = false
            showingUpgradeClassicDefaultNotice = false
            adoptDefaultCosmicSkinForUnlockedProIfNeeded()
        }
        applyProOverviewToThermalLabelsIfNeeded(overview)
        proLedgerTask?.cancel()
        proLedgerTask = Task { [weak self] in
            await self?.refreshProLedgers()
        }
        let persistedSnapshot = AutomationPolicySnapshot(
            diskPolicy: DiskCleanupAutomationPolicy(
                enabled: overview.isProUnlocked && proAutopilotEnabled,
                mode: proAutopilotMode,
                diskFreeThresholdPercent: proAutopilotDiskThresholdPercent,
                coldBuildCacheRetentionDays: proAutopilotRetentionDays
            ),
            processPolicy: BackgroundProcessAutomationPolicy(
                gentleOrphanExitAuthorized: proAutopilotOrphanReapEnabled,
                userExplicitlyConfirmedAutoExit: overview.isProUnlocked
                    && proAutopilotOrphanReapEnabled
                    && proAutopilotOrphanExitConfirmed
            ),
            defaultThermalPreset: proAutopilotThermalPreset,
            adeRuleDriftTolerance: proAutopilotADEDriftTolerance
        )
        proAutopilotDraftController = AutomationPolicyDraftController(
            effective: persistedSnapshot,
            isProUnlocked: overview.isProUnlocked,
            licenseTier: overview.tier
        )
        syncDraftBoundAutopilotFieldsFromController()
        syncProAutopilotBackgroundLoop()
    }

    func syncProLicenseOverviewFromThermalState() {
        if demoMode {
            let tier: ProLicenseTier
            switch thermalLicenseTierKey {
            case "团队席位":
                tier = .teamPack
            case "创始专业版":
                tier = .foundingPro
            default:
                tier = .unlicensed
            }
            let masked = thermalLicenseSuffix.isEmpty ? nil : "CN1.•••••\(thermalLicenseSuffix)"
            proLicenseOverview = ProLicenseOverview(
                tier: tier,
                seats: thermalLicenseSeats,
                maskedLicenseID: masked,
                issuedAt: tier == .unlicensed ? nil : Date().addingTimeInterval(-86_400 * 14)
            )
        } else {
            proLicenseOverview = proLicenseGate.currentOverview()
        }
        proAutopilotDraftController.handleLicenseTransition(
            isProUnlocked: proLicenseOverview.isProUnlocked,
            tier: proLicenseOverview.tier
        )
        if proLicenseOverview.isProUnlocked {
            isCosmicPreviewActive = false
            showingUpgradeClassicDefaultNotice = false
            adoptDefaultCosmicSkinForUnlockedProIfNeeded()
        } else {
            proAutopilotOrphanExitConfirmed = false
            if proAutopilotEnabled {
                proAutopilotEnabled = false
                if !demoMode {
                    settings.set(false, forKey: "proAutopilotEnabled")
                }
            }
            if !demoMode {
                settings.set(false, forKey: "proAutopilotOrphanExitConfirmed")
            }
            if proFloatingHUDEnabled {
                proFloatingHUDEnabled = false
                updateTelemetrySurfaceVisibility(.closedReleased, for: .proFloatingCapsule)
                if !demoMode {
                    settings.set(false, forKey: "proFloatingHUDEnabled")
                }
            }
            startProBandwidthSamplingIfNeeded()
        }
        syncDraftBoundAutopilotFieldsFromController()
        syncProAutopilotBackgroundLoop()
    }

    private func applyProOverviewToThermalLabelsIfNeeded(_ overview: ProLicenseOverview) {
        switch overview.tier {
        case .unlicensed:
            thermalLicenseTierKey = "未激活"
            thermalLicenseSuffix = ""
            thermalLicenseSeats = 0
        case .foundingPro:
            thermalLicenseTierKey = "创始专业版"
            thermalLicenseSuffix = Self.extractLicenseSuffix(from: overview.maskedLicenseID)
            thermalLicenseSeats = overview.seats
        case .teamPack:
            thermalLicenseTierKey = "团队席位"
            thermalLicenseSuffix = Self.extractLicenseSuffix(from: overview.maskedLicenseID)
            thermalLicenseSeats = overview.seats
        }
    }

    private static func extractLicenseSuffix(from masked: String?) -> String {
        guard let masked, !masked.isEmpty else { return "" }
        return String(masked.suffix(4))
    }

    // MARK: - Navigation & Non-Intrusive Activation Guidance

    func openProCockpit(section: ProCockpitSection? = nil) {
        if let section {
            selectedProSection = section
        }
        showMainWindow(selection: .proCockpit)
    }

    func promptProActivation(benefitHint: String) {
        proActivationPromptHint = benefitHint
        proActivationFocusRequestID = UUID()
        proActionMessage = benefitHint
        proActionMessageIsWarning = false
    }

    func clearProActivationHint() {
        proActivationPromptHint = nil
    }

    // MARK: - Lifecycle & Heavy Cache Release (< 50 MiB Resident Invariant)

    func activateProCockpit() async {
        proCockpitReleaseTask?.cancel()
        proCockpitReleaseTask = nil
        if demoMode {
            if proModelVaultReport != nil && proSameVolumeSpacePlan == nil {
                await refreshSameVolumeSpacePlan()
            }
            return
        }
        await refreshProLedgers()
        proBandwidthChannelAvailable = await Task.detached { SiliconBandwidthProbe.hostExposesBandwidthChannels() }.value
        proWiredVRAMGuard = await Task.detached { WiredVRAMGuardProbe.captureLive() }.value
        await refreshProTurboPlan()
        guard !Task.isCancelled, selection == .proCockpit else { return }
        if localPortRadar.capturedAt == .distantPast && !localPortRadarIsScanning {
            Task { [weak self] in
                await self?.refreshLocalPortRadar(force: false)
            }
        }
        if localModelRuntimeSnapshot.instances.isEmpty && !localModelDiscoveryIsRunning {
            Task { [weak self] in
                await self?.refreshLocalModelRuntimes()
            }
        }
        if localModelStorageLedger.entries.isEmpty && !localModelStorageLedgerIsRefreshing {
            Task { [weak self] in
                await self?.refreshLocalModelStorageLedger()
            }
        }
        startProBandwidthSamplingIfNeeded()
        if selectedProSection == .modelVaultLens, proModelVaultReport == nil, !proModelVaultIsScanning {
            await scanProModelVault()
        } else if proModelVaultReport != nil {
            await refreshSameVolumeSpacePlan()
        }
    }

    func refreshProCockpit() async {
        if demoMode {
            proActionMessage = CNL10n.string("演示快照已刷新。")
            proActionMessageIsWarning = false
            return
        }
        await refreshProLedgers()
        proWiredVRAMGuard = await Task.detached { WiredVRAMGuardProbe.captureLive() }.value
        await refreshProTurboPlan()
        if selectedProSection == .modelVaultLens || proModelVaultReport != nil {
            await scanProModelVault()
        }
    }

    func scheduleProCockpitRelease() {
        proCockpitReleaseTask?.cancel()
        proCockpitReleaseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(15))
            } catch {
                return
            }
            guard let self, self.selection != .proCockpit, !self.proIsExecutingAction else { return }
            self.releaseProCockpitHeavyState()
            _ = await self.relieveAllocatorPressure()
        }
    }

    func releaseProCockpitHeavyState() {
        proModelVaultScanID = UUID()
        volumePlanRequest = UUID()
        proModelVaultScanTask?.cancel()
        proModelVaultScanTask = nil
        proModelVaultIsScanning = false
        if !proFloatingHUDEnabled {
            stopProBandwidthSampling()
            proBandwidthSnapshot = nil
        }
        if !demoMode {
            proModelVaultReport = nil
            proSameVolumeSpacePlan = nil
            proTurboPlan = nil
        }
    }

    // MARK: - Floating Holographic HUD Toggle

    func setProFloatingHUDEnabled(_ enabled: Bool) {
        if enabled && !proLicenseOverview.isProUnlocked {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可开启桌面遥测胶囊，随时掌握整机功耗、带宽与热护航状态。")
            )
            openProCockpit(section: .turboAndTelemetry)
            return
        }
        proFloatingHUDEnabled = enabled
        // A preference is not proof that the panel is on screen. Only its probe can start sampling.
        if !enabled {
            updateTelemetrySurfaceVisibility(.closedReleased, for: .proFloatingCapsule)
        }
        if !demoMode {
            settings.set(enabled, forKey: "proFloatingHUDEnabled")
        }
    }

    func updateTelemetrySurfaceVisibility(
        _ state: SurfaceVisibilityState,
        for surface: TelemetryConsumerSurface,
        sampling: Bool = true
    ) {
        let changed = telemetryVisibilityCoordinator.setVisibility(state, for: surface)
        let wants = sampling && state == .visibleUnoccluded
        guard changed || bandwidthConsumers.contains(surface) != wants else { return }
        if wants { bandwidthConsumers.insert(surface) } else { bandwidthConsumers.remove(surface) }
        startProBandwidthSamplingIfNeeded()
    }

    // MARK: - Section 1: LLM Turbo & Silicon Bandwidth Telemetry

    var activeLocalModelDescriptors: [ActiveLocalModelDescriptor] {
        cachedActiveLocalModelDescriptors
    }

    func scheduleActiveLocalModelDescriptorsRefresh() {
        let snapshot = localModelRuntimeSnapshot
        activeLocalModelDescriptorsGeneration &+= 1
        let generation = activeLocalModelDescriptorsGeneration
        let demo = demoMode
        activeLocalModelDescriptorsRefreshTask?.cancel()
        activeLocalModelDescriptorsRefreshTask = Task { [weak self] in
            let computed = await Task.detached(priority: .utility) {
                ActiveLocalModelMatcher.descriptors(
                    from: snapshot,
                    homeDirectory: demo ? nil : FileManager.default.homeDirectoryForCurrentUser
                )
            }.value
            guard !Task.isCancelled, let self else { return }
            guard self.activeLocalModelDescriptorsGeneration == generation else { return }
            if self.cachedActiveLocalModelDescriptors != computed {
                self.cachedActiveLocalModelDescriptors = computed
            }
            self.activeLocalModelDescriptorsRefreshTask = nil
        }
    }

    // Nil means the runtime did not settle. An empty array would incorrectly authorize
    // operations on potentially active models. Keep the shared refresh running for other callers.
    func refreshActiveLocalModelDescriptorsNow(timeout: Duration = .seconds(3)) async -> [ActiveLocalModelDescriptor]? {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        guard !Task.isCancelled, !hasShutdownForTermination else { return nil }
        if activeLocalModelDescriptorsRefreshTask == nil {
            scheduleActiveLocalModelDescriptorsRefresh()
        }
        while let pendingTask = activeLocalModelDescriptorsRefreshTask {
            let generation = activeLocalModelDescriptorsGeneration
            guard await waitForDescriptors(pendingTask, until: deadline),
                  !Task.isCancelled, !hasShutdownForTermination, ContinuousClock.now < deadline else { return nil }
            guard generation == activeLocalModelDescriptorsGeneration else { continue }
            guard !pendingTask.isCancelled else { return nil }
            break
        }
        return cachedActiveLocalModelDescriptors
    }

    // Structured task groups wait for uncooperative children on exit. Only race
    // the waiter: never cancel the shared computation needed by other consumers.
    private func waitForDescriptors(_ task: Task<Void, Never>, until deadline: ContinuousClock.Instant) async -> Bool {
        guard !Task.isCancelled, ContinuousClock.now < deadline else { return false }
        let (events, continuation) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingOldest(1))
        // A replacement can cancel a predecessor that is still waiting on
        // detached I/O. Wake now and re-check the generation on the main actor.
        let replacement = descriptorGenerationChanged.sink { _ in continuation.yield(true) }
        let observer = Task {
            await task.value
            continuation.yield(true)
        }
        let timer = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            continuation.yield(false)
        }
        defer { replacement.cancel(); continuation.finish(); timer.cancel(); observer.cancel() }
        var iterator = events.makeAsyncIterator()
        return await iterator.next() == true && !Task.isCancelled && ContinuousClock.now < deadline
    }

    var estimatedProMenuBarReclaimBytes: Int64 {
        if let plan = proTurboPlan {
            return plan.estimatedTotalReclaimableBytes
        }
        let orphanBytes = agentProcessTopology.nodes
            .filter { $0.disposition == .orphanedCandidate && $0.role != .agentHost }
            .reduce(Int64(0)) { $0 + max(0, $1.physicalFootprintBytes) }
        return orphanBytes
    }

    func startProBandwidthSamplingIfNeeded() {
        guard !demoMode else { return }
        guard !bandwidthConsumers.isEmpty, !hasShutdownForTermination else {
            stopProBandwidthSampling()
            return
        }
        guard proBandwidthSamplingTask == nil else { return }
        let probe = proBandwidthProbe
        bandwidthGeneration &+= 1
        let generation = bandwidthGeneration
        proBandwidthSamplingTask = Task { [weak self] in
            let available = await Task.detached(priority: .utility) {
                SiliconBandwidthProbe.hostExposesBandwidthChannels()
            }.value
            guard let self, self.bandwidthGeneration == generation, !Task.isCancelled else { return }
            defer { if self.bandwidthGeneration == generation { self.proBandwidthSamplingTask = nil } }
            if self.proBandwidthChannelAvailable != available { self.proBandwidthChannelAvailable = available }
            guard available else { return }
            while !Task.isCancelled && !self.bandwidthConsumers.isEmpty {
                let descriptors = self.activeLocalModelDescriptors
                let snapshot = await Task.detached(priority: .utility) {
                    probe.sampleSnapshot(activeModels: descriptors)
                }.value
                guard !Task.isCancelled, self.bandwidthGeneration == generation else { return }
                if self.proBandwidthSnapshot != snapshot { self.proBandwidthSnapshot = snapshot }
                do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            }
        }
    }

    func stopProBandwidthSampling() {
        bandwidthGeneration &+= 1
        proBandwidthSamplingTask?.cancel()
        proBandwidthSamplingTask = nil
        guard proBandwidthSnapshot != nil else { return }
        // An AppKit visibility callback may run during a SwiftUI view update.
        let generation = bandwidthGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.bandwidthGeneration == generation, self.proBandwidthSnapshot != nil else { return }
            self.proBandwidthSnapshot = nil
        }
    }

    func refreshProTurboPlan() async {
        guard !demoMode else { return }
        let requestID = UUID()
        proTurboRefreshID = requestID

        await refreshUnifiedMemorySandbox(force: false)
        await refreshAgentProcessTopology()
        guard proTurboRefreshID == requestID, !Task.isCancelled else { return }

        let sandbox = unifiedMemorySandbox ?? UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: Int64(clamping: ProcessInfo.processInfo.physicalMemory),
            wiredBytes: 0,
            compressedBytes: 0,
            processSnapshots: [],
            systemUsedBytes: nativeMonitorSample?.memoryUsedBytes
        )
        let descriptors = await refreshActiveLocalModelDescriptorsNow()
        guard proTurboRefreshID == requestID, !Task.isCancelled else { return }
        guard let activeDescriptors = descriptors else {
            proTurboPlan = nil
            return
        }
        let orphans = agentProcessTopology.nodes.filter {
            $0.disposition == .orphanedCandidate && $0.role != .agentHost
        }
        let backgroundApps = collectBackgroundGUIAppCandidates(activeModels: activeDescriptors)
        let plan = LLMTurboPlanner.buildPlan(
            memorySnapshot: sandbox,
            activeModels: activeDescriptors,
            orphanCandidates: orphans,
            backgroundAppCandidates: backgroundApps
        )
        proTurboPlan = plan
        proWiredVRAMGuard = await Task.detached { WiredVRAMGuardProbe.captureLive() }.value

        reconcileProTurboSelectionDrafts(for: plan)
    }

    func reconcileProTurboSelectionDrafts(for plan: LLMTurboPlan) {
        let validOrphanIDs = Set(plan.eligibleOrphanProcesses.map(\.id))
        let validAppIDs = Set(plan.eligibleBackgroundApps.map(\.id))
        let heavyAppIDs = plan.eligibleBackgroundApps
            .filter { $0.physicalFootprintBytes >= 250 * 1_048_576 }
            .map(\.id)
        let suggestedAppIDs = Set(heavyAppIDs.isEmpty ? plan.eligibleBackgroundApps.prefix(4).map(\.id) : heavyAppIDs)

        proTurboOrphanDraft.reconcileRefresh(validIDs: validOrphanIDs, suggestedIDs: validOrphanIDs)
        proTurboAppDraft.reconcileRefresh(validIDs: validAppIDs, suggestedIDs: suggestedAppIDs)

        proSuggestedOrphanIDs = proTurboOrphanDraft.suggestedIDs
        proSuggestedBackgroundAppIDs = proTurboAppDraft.suggestedIDs
        proSelectedOrphanIDs = proTurboOrphanDraft.selectedIDs
        proSelectedBackgroundAppIDs = proTurboAppDraft.selectedIDs
    }

    func toggleProTurboOrphan(id: String) {
        let validIDs = Set((proTurboPlan?.eligibleOrphanProcesses ?? []).map(\.id))
        let isCurrentlySelected = proTurboOrphanDraft.selectedIDs.contains(id)
        proTurboOrphanDraft.setSelected(id, isSelected: !isCurrentlySelected, validIDs: validIDs)
        proSelectedOrphanIDs = proTurboOrphanDraft.selectedIDs
    }

    func toggleProTurboBackgroundApp(id: String) {
        let validIDs = Set((proTurboPlan?.eligibleBackgroundApps ?? []).map(\.id))
        let isCurrentlySelected = proTurboAppDraft.selectedIDs.contains(id)
        proTurboAppDraft.setSelected(id, isSelected: !isCurrentlySelected, validIDs: validIDs)
        proSelectedBackgroundAppIDs = proTurboAppDraft.selectedIDs
    }

    func selectSuggestedProTurboTargets() {
        proTurboOrphanDraft.applySuggestions()
        proTurboAppDraft.applySuggestions()
        proSelectedOrphanIDs = proTurboOrphanDraft.selectedIDs
        proSelectedBackgroundAppIDs = proTurboAppDraft.selectedIDs
    }

    func clearProTurboSelection() {
        proTurboOrphanDraft.clearSelection()
        proTurboAppDraft.clearSelection()
        proSelectedOrphanIDs = proTurboOrphanDraft.selectedIDs
        proSelectedBackgroundAppIDs = proTurboAppDraft.selectedIDs
    }

    var selectedProTurboOrphans: [AgentProcessNode] {
        (proTurboPlan?.eligibleOrphanProcesses ?? []).filter { proSelectedOrphanIDs.contains($0.id) }
    }

    var selectedProTurboApps: [LLMTurboBackgroundAppCandidate] {
        (proTurboPlan?.eligibleBackgroundApps ?? []).filter { proSelectedBackgroundAppIDs.contains($0.id) }
    }

    var selectedProTurboEstimatedReclaimBytes: Int64 {
        let orphanBytes = selectedProTurboOrphans.reduce(Int64(0)) { $0 + max(0, $1.physicalFootprintBytes) }
        let appBytes = selectedProTurboApps.reduce(Int64(0)) { $0 + max(0, $1.physicalFootprintBytes) }
        return orphanBytes + appBytes
    }

    var proTurboThermalEscortEligible: Bool {
        !thermalFanless
            && (nativeMonitorSample?.fanCount ?? 0) > 0
            && thermalHelperStatusKey == "已启用"
    }

    func setProTurboLinkThermalEscort(_ enabled: Bool) {
        proTurboLinkThermalEscort = enabled
        if !demoMode {
            settings.set(enabled, forKey: "proTurboLinkThermalEscort")
        }
    }

    func executeLLMTurbo() async {
        let estimatedText = CleanNestFormatting.memoryBytes(
            max(selectedProTurboEstimatedReclaimBytes, proTurboPlan?.estimatedTotalReclaimableBytes ?? 0)
        )
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.format("输入离线 CN1 凭证即可启动 LLM Turbo，一键优雅腾退约 %@ 统一内存并记录可恢复会话。", estimatedText)
            )
            return
        }

        let orphans = selectedProTurboOrphans
        let apps = selectedProTurboApps
        guard !orphans.isEmpty || !apps.isEmpty else {
            proActionMessage = CNL10n.string("请至少勾选一项孤儿进程或闲置后台应用。")
            proActionMessageIsWarning = true
            return
        }

        if demoMode {
            proIsExecutingAction = true
            let beforeAvailable = proTurboPlan?.currentSafeHeadroomBytes
                ?? unifiedMemorySandbox?.safeModelHeadroomBytes
            let reclaimed = selectedProTurboEstimatedReclaimBytes
            let journalEntries = apps.map {
                TurboSessionJournalEntry(
                    bundleIdentifier: $0.bundleIdentifier,
                    displayName: $0.displayName,
                    bundlePath: $0.bundleURL.path,
                    physicalFootprintBytes: $0.physicalFootprintBytes
                )
            }
            if !journalEntries.isEmpty {
                proTurboJournal = TurboSessionJournal(createdAt: Date(), terminatedApps: journalEntries)
            }
            proValueLedger.cumulativeTurboSessionsCount += 1
            proValueLedger.cumulativeTurboReclaimedBytes += reclaimed
            proValueLedger.cumulativeOrphansReapedCount += orphans.count
            if let beforeAvailable {
                proLastTurboMeasuredBeforeAvailableBytes = beforeAvailable
                proLastTurboMeasuredAfterAvailableBytes = beforeAvailable + reclaimed
            }
            proActionMessage = CNL10n.format(
                "LLM Turbo 已执行：预计腾退 %@，处理 %d 个孤儿进程与 %d 个后台应用（演示态）。",
                CleanNestFormatting.memoryBytes(reclaimed),
                orphans.count,
                apps.count
            )
            proActionMessageIsWarning = false
            proIsExecutingAction = false
            return
        }

        proIsExecutingAction = true
        defer { proIsExecutingAction = false }

        let beforeAvailable = proTurboPlan?.currentSafeHeadroomBytes
            ?? unifiedMemorySandbox?.safeModelHeadroomBytes
        proLastTurboMeasuredBeforeAvailableBytes = beforeAvailable
        proLastTurboMeasuredAfterAvailableBytes = nil

        let coordinator = proTurboCoordinator
        let descriptors = activeLocalModelDescriptors
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try coordinator.activateTurbo(
                    orphanNodes: orphans,
                    backgroundApps: apps,
                    activeModels: descriptors
                )
            }.value
            if proTurboLinkThermalEscort && proTurboThermalEscortEligible {
                thermalCurveChoice = .strong
                setThermalAutopilotEnabled(true)
            }
            let replayBoundary = result.replayBoundary
            proLastTurboReplayBoundary = replayBoundary
            await refreshProLedgers()
            if !replayBoundary.canPromiseOneClickRestore { proTurboJournal = nil }
            let reaped = result.orphanBatchResult?.terminatedCount ?? 0
            if !result.terminatedApps.isEmpty && !replayBoundary.canPromiseOneClickRestore {
                proActionMessage = CNL10n.format(
                    "LLM Turbo 已完成：腾退约 %@，温和回收 %d 个孤儿进程、优雅退出 %d 个后台应用；但会话恢复账本写入失败，无法承诺一键重开应用。",
                    CleanNestFormatting.memoryBytes(result.estimatedReclaimedBytes),
                    reaped,
                    result.terminatedApps.count
                )
                proActionMessageIsWarning = true
            } else {
                proActionMessage = CNL10n.format(
                    "LLM Turbo 已完成：腾退约 %@，温和回收 %d 个孤儿进程、优雅退出 %d 个后台应用（仅支持重新打开合格应用，不承诺复原文稿或进程现场）。",
                    CleanNestFormatting.memoryBytes(result.estimatedReclaimedBytes),
                    reaped,
                    result.terminatedApps.count
                )
                proActionMessageIsWarning = !result.failedToTerminateBundleIDs.isEmpty
            }
            await refreshProTurboPlan()
            proLastTurboMeasuredAfterAvailableBytes = proTurboPlan?.currentSafeHeadroomBytes
                ?? unifiedMemorySandbox?.safeModelHeadroomBytes
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
        }
    }

    /// Unconditionally restores the last Turbo session journal without checking CN1 license.
    func restoreLastTurboSession() async {
        guard proTurboJournal != nil else {
            proActionMessage = CNL10n.string("当前没有待恢复的 Turbo 会话记录。")
            proActionMessageIsWarning = false
            return
        }

        if demoMode {
            let count = proTurboJournal?.terminatedApps.count ?? 0
            proTurboJournal = nil
            proActionMessage = CNL10n.format("已恢复上次 Turbo 会话中的 %d 个后台应用（演示态）。", count)
            proActionMessageIsWarning = false
            return
        }

        proIsExecutingAction = true
        defer { proIsExecutingAction = false }

        do {
            let result = try await proTurboCoordinator.restoreLastTurboSession()
            await refreshProLedgers()
            if result.failedBundleIDs.isEmpty {
                proActionMessage = CNL10n.format("已无条件恢复上次会话中的 %d 个应用，会话记录已清空。", result.restoredBundleIDs.count)
                proActionMessageIsWarning = false
            } else {
                proActionMessage = CNL10n.format(
                    "已恢复 %d 个应用，仍有 %d 个未能重新启动（已保留记录供重试）。",
                    result.restoredBundleIDs.count,
                    result.failedBundleIDs.count
                )
                proActionMessageIsWarning = true
            }
            await refreshProTurboPlan()
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
        }
    }

    private func collectBackgroundGUIAppCandidates(
        activeModels: [ActiveLocalModelDescriptor]
    ) -> [LLMTurboBackgroundAppCandidate] {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications
        var result: [LLMTurboBackgroundAppCandidate] = []
        result.reserveCapacity(32)

        for app in apps {
            guard app.activationPolicy == .regular,
                  !app.isTerminated,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty,
                  let bundleURL = app.bundleURL else {
                continue
            }
            let pid = app.processIdentifier
            let isSelf = pid == currentPID || bundleID == Bundle.main.bundleIdentifier
            let footprint = Self.readProcessPhysicalFootprint(pid: pid)
            let displayName = app.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
            let candidate = LLMTurboBackgroundAppCandidate(
                bundleIdentifier: bundleID,
                displayName: displayName,
                bundleURL: bundleURL,
                pid: pid,
                physicalFootprintBytes: footprint,
                isFrontmost: app.isActive,
                isSystemProcess: bundleID.hasPrefix("com.apple."),
                isCleanNestSelf: isSelf,
                isActiveInferenceRuntime: false
            )
            // Keep candidates with measurable memory (>= 32 MiB) or protected for transparent reporting.
            if footprint >= 32 * 1_048_576 || LLMTurboPlanner.isProtectedBackgroundApp(candidate, activeModels: activeModels) {
                result.append(candidate)
            }
        }
        return result.sorted { $0.physicalFootprintBytes > $1.physicalFootprintBytes }
    }

    private static func readProcessPhysicalFootprint(pid: Int32) -> Int64 {
        guard pid > 0 else { return 0 }
        var usage = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard rc == 0 else { return 0 }
        return Int64(clamping: usage.ri_phys_footprint)
    }

    // MARK: - Section 2: Model Vault & APFS Radial Space Lens

    func scanProModelVault() async {
        if demoMode {
            await refreshSameVolumeSpacePlan()
            proActionMessage = CNL10n.string("演示模型金库与 APFS 空间透镜已刷新。")
            proActionMessageIsWarning = false
            return
        }
        proModelVaultScanTask?.cancel()
        let scanID = UUID()
        proModelVaultScanID = scanID
        proModelVaultIsScanning = true

        let task = Task.detached(priority: .userInitiated) {
            AIModelVaultScanner().scan()
        }
        proModelVaultScanTask = task
        let report = await task.value
        guard proModelVaultScanID == scanID, !Task.isCancelled else { return }
        proModelVaultReport = report
        await refreshProLedgers()
        guard proModelVaultScanID == scanID, !Task.isCancelled else { return }
        await refreshSameVolumeSpacePlan()
        guard proModelVaultScanID == scanID else { return }
        proModelVaultIsScanning = false
        proModelVaultScanTask = nil
    }

    /// Probes real APFS volume flags, active model inference locks, live `lstat` drift, and
    /// ledger writability off the main actor so the Same-Volume Model Space Plan strictly enforces
    /// Fail-Closed guards and attaches real checkpoint receipts.
    func refreshSameVolumeSpacePlan() async {
        let request = UUID()
        volumePlanRequest = request
        guard let report = proModelVaultReport else {
            proSameVolumeSpacePlan = nil
            return
        }
        let groups = report.duplicateGroups
        // A rescan is a new plan. Prior operations remain in the history section.

        if demoMode {
            let demoInputs = groups.map { group in
                SameVolumeSpaceGroupInput(
                    id: group.id,
                    displayName: group.files.first?.fileName ?? group.id,
                    sourceVolumeUUID: String(group.deviceID),
                    duplicateVolumeUUIDs: group.files.dropFirst().map { String($0.deviceID) },
                    isAPFSVolume: true,
                    anyFileInUse: false,
                    anyFileChangedSinceScan: false,
                    logicalBytes: group.fileSizeBytes * Int64(max(1, group.files.count)),
                    estimatedShareableUpperBoundBytes: group.estimatedReclaimablePhysicalBytes,
                    replicaCount: max(1, group.files.count)
                )
            }
            proSameVolumeSpacePlan = SameVolumeModelSpacePlanner.buildPlan(
                groups: demoInputs,
                ledgerWritable: true
            )
            return
        }

        guard let descriptors = await refreshActiveLocalModelDescriptorsNow() else {
            proSameVolumeSpacePlan = nil
            return
        }
        let plan = await Task.detached(priority: .utility) {
            let ledgerURL = CleanNestDataPaths.modelCoWDedupLedger()
            let homeDir = FileManager.default.homeDirectoryForCurrentUser
            let ledgerWritable = SameVolumeModelSpacePlanner.isLedgerWritable(at: ledgerURL)
            let inputs = groups.map { group in
                SameVolumeModelSpacePlanner.probeGroupInput(
                    from: group,
                    activeModelDescriptors: descriptors,
                    homeDirectory: homeDir
                )
            }
            return SameVolumeModelSpacePlanner.buildPlan(
                groups: inputs,
                ledgerWritable: ledgerWritable
            )
        }.value

        guard volumePlanRequest == request, !Task.isCancelled, proModelVaultReport?.capturedAt == report.capturedAt else { return }
        proSameVolumeSpacePlan = plan
    }

    nonisolated private static func volumeAvailableCapacityBytes(for path: String) -> Int64? {
        let url = URL(fileURLWithPath: path).deletingLastPathComponent()
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    func deduplicateModelGroup(_ group: ModelDuplicateCandidateGroup) async {
        let saveText = CleanNestFormatting.bytes(group.estimatedReclaimablePhysicalBytes)
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.format("输入离线 CN1 凭证即可执行 APFS 零损克隆去重，预计释放 %@ 物理空间。", saveText)
            )
            return
        }
        guard group.files.count >= 2, !proIsExecutingAction else { return }
        let operation = UUID()
        volumePlanRequest = operation
        proLastModelDedupVolumeFreeDeltaBytes = nil
        proSameVolumeSpacePlan = nil

        if demoMode {
            proValueLedger.cumulativeCoWDeduplicatedBytes += group.estimatedReclaimablePhysicalBytes
            if !proCompletedDedupGroupIDs.contains(group.id) {
                proCompletedDedupGroupIDs.append(group.id)
            }
            proLastModelDedupVolumeFreeDeltaBytes = nil
            if let existing = proModelVaultReport {
                let remaining = existing.duplicateGroups.filter { $0.id != group.id }
                proModelVaultReport = AIModelVaultScanReport(
                    capturedAt: Date(),
                    scannedRoots: existing.scannedRoots,
                    totalLogicalBytes: existing.totalLogicalBytes,
                    totalExclusivePhysicalBytes: max(0, existing.totalExclusivePhysicalBytes - group.estimatedReclaimablePhysicalBytes),
                    totalSharedBlockBytes: existing.totalSharedBlockBytes + group.estimatedReclaimablePhysicalBytes,
                    totalFileCount: existing.totalFileCount,
                    rootNodes: existing.rootNodes,
                    duplicateGroups: remaining,
                    stalePartialArtifacts: existing.stalePartialArtifacts,
                    truncatedByLimit: existing.truncatedByLimit
                )
            }
            await refreshSameVolumeSpacePlan()
            proActionMessage = CNL10n.format("APFS 零损克隆去重完成：释放 %@ 物理块（演示态）。", saveText)
            proActionMessageIsWarning = false
            return
        }

        proIsExecutingAction = true
        defer { proIsExecutingAction = false }

        let canonicalURL = URL(fileURLWithPath: group.files[0].path)
        let duplicateURLs = group.files.dropFirst().map { URL(fileURLWithPath: $0.path) }
        let deduplicator = proModelCoWDeduplicator
        guard let descriptors = await refreshActiveLocalModelDescriptorsNow() else {
            proActionMessage = CNL10n.format("%@ 已发生变化，请重新扫描后再试", CNL10n.string("本地模型运行时"))
            proActionMessageIsWarning = true
            return
        }
        let generation = activeLocalModelDescriptorsGeneration
        let checked = await Task.detached(priority: .userInitiated) {
            let input = SameVolumeModelSpacePlanner.probeGroupInput(from: group,
                activeModelDescriptors: descriptors, homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
            let writable = SameVolumeModelSpacePlanner.isLedgerWritable(at: CleanNestDataPaths.modelCoWDedupLedger())
            return SameVolumeModelSpacePlanner.buildPlan(groups: [input], ledgerWritable: writable, planID: operation.uuidString)
        }.value
        guard !Task.isCancelled, proLicenseOverview.isProUnlocked,
              generation == activeLocalModelDescriptorsGeneration, volumePlanRequest == operation,
              checked.eligibleGroups.first?.volumeUUID == String(group.deviceID) else {
            proActionMessage = checked.blockedGroups.first?.blockReason.map { CNL10n.string($0.displayKey) }
                ?? CNL10n.format("%@ 已发生变化，请重新扫描后再试", CNL10n.string("本地模型运行时"))
            proActionMessageIsWarning = true
            await refreshSameVolumeSpacePlan()
            return
        }
        do {
            let (outcome, delta, entries, valueLedger) = try await Task.detached(priority: .userInitiated) {
                [proValueLedgerStore] in
                let beforeFree = Self.volumeAvailableCapacityBytes(for: canonicalURL.path)
                let outcome = try deduplicator.deduplicateGroup(
                    canonicalFile: canonicalURL,
                    duplicateFiles: duplicateURLs,
                    activeModelDescriptors: descriptors
                )
                let afterFree = Self.volumeAvailableCapacityBytes(for: canonicalURL.path)
                let delta = beforeFree.flatMap { before in afterFree.map { $0 - before } }
                return (outcome, delta, deduplicator.loadDedupLedger().entries, proValueLedgerStore.load())
            }.value
            proLedgerRequest = UUID()
            proValueLedger = valueLedger
            proModelCoWLedgerEntries = entries
            proLastModelDedupVolumeFreeDeltaBytes = delta
            if outcome.entriesRecorded > 0, outcome.entriesRecorded == outcome.deduplicatedPaths.count,
               entries.contains(where: { $0.sha256 == outcome.sha256 }) {
                if volumePlanRequest == operation { proSameVolumeSpacePlan = checked }
                volumeReceipt = VolumeReceipt(volume: String(group.deviceID), group: group.id,
                    operation: operation, copies: outcome.entriesRecorded, delta: delta)
            }
            if !proCompletedDedupGroupIDs.contains(group.id) {
                proCompletedDedupGroupIDs.append(group.id)
            }
            proActionMessage = CNL10n.format(
                "APFS 零损克隆去重完成：已通过全量 SHA-256 校验，预计共享 %@ 物理空间（%d 个副本已共享数据块）。",
                CleanNestFormatting.bytes(outcome.estimatedSavedBytes),
                outcome.deduplicatedPaths.count
            )
            proActionMessageIsWarning = false
            await scanProModelVault()
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
        }
    }

    func setModelDirectoryTimeMachineExcluded(_ excluded: Bool, path: String) async {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可将大型模型目录标记为 Time Machine 排除，避免备份盘被百 GB 权重撑爆。")
            )
            return
        }

        if demoMode {
            if let report = proModelVaultReport {
                let updatedRoots = report.rootNodes.map { node -> SpaceLensNode in
                    guard node.path == path else { return node }
                    return SpaceLensNode(
                        id: node.id,
                        name: node.name,
                        path: node.path,
                        isDirectory: node.isDirectory,
                        logicalBytes: node.logicalBytes,
                        exclusivePhysicalBytes: node.exclusivePhysicalBytes,
                        sharedBlockBytes: node.sharedBlockBytes,
                        fileCount: node.fileCount,
                        isTimeMachineExcluded: excluded,
                        children: node.children
                    )
                }
                proModelVaultReport = AIModelVaultScanReport(
                    capturedAt: Date(),
                    scannedRoots: report.scannedRoots,
                    totalLogicalBytes: report.totalLogicalBytes,
                    totalExclusivePhysicalBytes: report.totalExclusivePhysicalBytes,
                    totalSharedBlockBytes: report.totalSharedBlockBytes,
                    totalFileCount: report.totalFileCount,
                    rootNodes: updatedRoots,
                    duplicateGroups: report.duplicateGroups,
                    stalePartialArtifacts: report.stalePartialArtifacts,
                    truncatedByLimit: report.truncatedByLimit
                )
            }
            proActionMessage = excluded
                ? CNL10n.string("已为模型目录启用 Time Machine 排除属性（演示态）。")
                : CNL10n.string("已取消该模型目录的 Time Machine 排除属性（演示态）。")
            proActionMessageIsWarning = false
            return
        }

        let deduplicator = proModelCoWDeduplicator
        let url = URL(fileURLWithPath: path, isDirectory: true)
        do {
            try await Task.detached(priority: .userInitiated) {
                try deduplicator.setTimeMachineExcluded(excluded, forDirectory: url)
            }.value
            proActionMessage = excluded
                ? CNL10n.string("已为模型目录写入用户态 Time Machine 排除属性（无需管理员权限）。")
                : CNL10n.string("已移除该模型目录的 Time Machine 排除属性。")
            proActionMessageIsWarning = false
            await scanProModelVault()
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
        }
    }

    // MARK: - Section 3: Unattended Autopilot & Circuit Breaker

    var currentLocalTeamPolicyPack: ProTeamPolicyPack {
        let effective = proAutopilotDraftController.effective
        return ProTeamPolicyPack(
            policyName: proAppliedTeamPolicy?.policyName ?? "CleanNest Local Workstation",
            diskFreeThresholdPercent: effective.diskPolicy.diskFreeThresholdPercent,
            coldBuildCacheRetentionDays: effective.diskPolicy.coldBuildCacheRetentionDays,
            orphanAgentAutoReapEnabled: effective.processPolicy.gentleOrphanExitAuthorized,
            defaultThermalPreset: effective.defaultThermalPreset,
            adeRuleDriftTolerance: effective.adeRuleDriftTolerance
        )
    }

    var proTeamPolicyComplianceReport: ProTeamPolicyComplianceReport {
        let baseline = proAppliedTeamPolicy ?? ProTeamPolicyPack(
            policyName: "Engineering AI Rig Baseline",
            diskFreeThresholdPercent: 15,
            coldBuildCacheRetentionDays: 14,
            orphanAgentAutoReapEnabled: true,
            defaultThermalPreset: .strong,
            adeRuleDriftTolerance: 5
        )
        return baseline.evaluateCompliance(against: currentLocalTeamPolicyPack)
    }

    private func syncDraftBoundAutopilotFieldsFromController() {
        let activeView = proAutopilotDraftController.draft
        proAutopilotEnabled = activeView.diskPolicy.enabled
        proAutopilotMode = activeView.diskPolicy.mode
        proAutopilotDiskThresholdPercent = activeView.diskPolicy.diskFreeThresholdPercent
        proAutopilotRetentionDays = activeView.diskPolicy.coldBuildCacheRetentionDays
        proAutopilotOrphanReapEnabled = activeView.processPolicy.gentleOrphanExitAuthorized
        proAutopilotOrphanExitConfirmed = activeView.processPolicy.userExplicitlyConfirmedAutoExit
        proAutopilotThermalPreset = activeView.defaultThermalPreset
        proAutopilotADEDriftTolerance = activeView.adeRuleDriftTolerance
    }

    private func persistEffectiveAutopilotPolicy(_ effective: AutomationPolicySnapshot) {
        guard !demoMode else { return }
        settings.set(effective.diskPolicy.enabled, forKey: "proAutopilotEnabled")
        settings.set(effective.diskPolicy.mode.rawValue, forKey: "proAutopilotMode")
        settings.set(effective.diskPolicy.diskFreeThresholdPercent, forKey: "proAutopilotDiskThresholdPercent")
        settings.set(effective.diskPolicy.coldBuildCacheRetentionDays, forKey: "proAutopilotRetentionDays")
        settings.set(effective.processPolicy.gentleOrphanExitAuthorized, forKey: "proAutopilotOrphanReapEnabled")
        settings.set(effective.processPolicy.userExplicitlyConfirmedAutoExit, forKey: "proAutopilotOrphanExitConfirmed")
        settings.set(effective.defaultThermalPreset.rawValue, forKey: "proAutopilotThermalPreset")
        settings.set(effective.adeRuleDriftTolerance, forKey: "proAutopilotADEDriftTolerance")
    }

    /// True ONLY when a valid Pro license is active AND the persisted effective policy
    /// enables unattended background autopilot (never illuminated by unlicensed or unsaved drafts).
    var isProAutopilotEffectivelyActive: Bool {
        proLicenseOverview.isProUnlocked
            && proAutopilotDraftController.effective.diskPolicy.enabled
            && (demoMode || proAutopilotBackgroundTask != nil)
    }

    func setProAutopilotEnabled(_ enabled: Bool) {
        if enabled && !proLicenseOverview.isProUnlocked {
            proAutopilotDraftController.updateDraft { $0.diskPolicy.enabled = true }
            proAutopilotEnabled = true
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可开启无人值守巡航与孤儿进程熔断守护。")
            )
            return
        }
        proAutopilotDraftController.updateDraft { $0.diskPolicy.enabled = enabled }
        proAutopilotEnabled = enabled
    }

    func setProAutopilotMode(_ mode: ProAutopilotMode) {
        proAutopilotMode = mode
        proAutopilotDraftController.updateDraft { $0.diskPolicy.mode = mode }
    }

    func setProAutopilotDiskThresholdPercent(_ percent: Int) {
        let clamped = min(
            ProTeamPolicyPack.diskThresholdRange.upperBound,
            max(ProTeamPolicyPack.diskThresholdRange.lowerBound, percent)
        )
        proAutopilotDiskThresholdPercent = clamped
        proAutopilotDraftController.updateDraft { $0.diskPolicy.diskFreeThresholdPercent = clamped }
    }

    func setProAutopilotRetentionDays(_ days: Int) {
        let clamped = min(
            ProTeamPolicyPack.retentionDaysRange.upperBound,
            max(ProTeamPolicyPack.retentionDaysRange.lowerBound, days)
        )
        proAutopilotRetentionDays = clamped
        proAutopilotDraftController.updateDraft { $0.diskPolicy.coldBuildCacheRetentionDays = clamped }
    }

    func setProAutopilotOrphanReapEnabled(_ enabled: Bool) {
        proAutopilotOrphanReapEnabled = enabled
        if !enabled {
            proAutopilotOrphanExitConfirmed = false
        }
        proAutopilotDraftController.updateDraft {
            $0.processPolicy.gentleOrphanExitAuthorized = enabled
            if !enabled {
                $0.processPolicy.userExplicitlyConfirmedAutoExit = false
            }
        }
    }

    func setProAutopilotOrphanExitConfirmed(_ confirmed: Bool) {
        let effectiveConfirmed = confirmed && proAutopilotOrphanReapEnabled
        proAutopilotOrphanExitConfirmed = effectiveConfirmed
        proAutopilotDraftController.updateDraft {
            $0.processPolicy.userExplicitlyConfirmedAutoExit = effectiveConfirmed
        }
    }

    func setProAutopilotThermalPreset(_ preset: ProThermalPreset) {
        proAutopilotThermalPreset = preset
        proAutopilotDraftController.updateDraft { $0.defaultThermalPreset = preset }
    }

    func setProAutopilotADEDriftTolerance(_ value: Int) {
        let clamped = min(
            ProTeamPolicyPack.adeDriftToleranceRange.upperBound,
            max(ProTeamPolicyPack.adeDriftToleranceRange.lowerBound, value)
        )
        proAutopilotADEDriftTolerance = clamped
        proAutopilotDraftController.updateDraft { $0.adeRuleDriftTolerance = clamped }
    }

    @discardableResult
    func confirmApplyProAutopilotDraft() -> Bool {
        do {
            let applied = try proAutopilotDraftController.confirmApplyDraft()
            persistEffectiveAutopilotPolicy(applied)
            syncDraftBoundAutopilotFieldsFromController()
            syncProAutopilotBackgroundLoop()
            proActionMessage = CNL10n.string("已保存并应用自动管理策略。")
            proActionMessageIsWarning = false
            return true
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
            return false
        }
    }

    func discardProAutopilotDraft() {
        proAutopilotDraftController.discardDraft()
        syncDraftBoundAutopilotFieldsFromController()
        proActionMessage = CNL10n.string("已放弃草稿更改，保留当前已生效策略。")
        proActionMessageIsWarning = false
    }

    /// Low-frequency hourly background autopilot hook:
    /// - Only runs when Pro license is active AND user explicitly enabled Autopilot in the effective policy.
    /// - Always waits a full interval before first background pass so `--menubar-only`
    ///   cold launch never allocates heavy scan buffers.
    /// - Releases temporary scan state and calls `relieveAllocatorPressure()` immediately after each pass.
    func syncProAutopilotBackgroundLoop() {
        proAutopilotBackgroundTask?.cancel()
        proAutopilotBackgroundTask = nil
        guard !demoMode,
              proLicenseOverview.isProUnlocked,
              proAutopilotDraftController.effective.diskPolicy.enabled else {
            return
        }

        proAutopilotBackgroundTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(3_600))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                guard self.proLicenseOverview.isProUnlocked,
                      self.proAutopilotDraftController.effective.diskPolicy.enabled else {
                    break
                }
                await self.runProAutopilotPassInternal(isBackground: true, previewOnly: false)
                _ = await self.relieveAllocatorPressure()
            }
            if let self {
                self.proAutopilotBackgroundTask = nil
            }
        }
    }

    /// Strictly read-only preview check: NEVER moves files or terminates processes.
    func runProAutopilotCheckNow() async {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可立即执行无人巡航预演检查，核对动作后再确认执行。")
            )
            return
        }

        if demoMode {
            let now = Date()
            let effective = proAutopilotDraftController.effective
            let freePercent = diskTotalBytes > 0 ? (Double(diskFreeBytes) / Double(diskTotalBytes)) * 100.0 : 18.4
            let triggered = freePercent <= Double(effective.diskPolicy.diskFreeThresholdPercent)
            let plannedActionCount = (triggered ? 3 : 0) + (effective.processPolicy.isExecutionAuthorized ? 2 : 0)
            proAutopilotDraftController.recordPreviewActions(count: plannedActionCount)
            let summaryText = CNL10n.format(
                "预演检查完成（零改动）：当前磁盘可用 %.1f%%，发现 3 处超期冷构建缓存（约 4.6 GB）与 2 个孤儿无头进程候选；未移动文件、未退出进程。",
                freePercent
            )
            let result = ProAutopilotPassResult(
                ranAt: now,
                mode: .dryRunAlert,
                triggeredByDiskThreshold: triggered,
                evaluatedColdCacheCount: 3,
                trashedColdCacheCount: 0,
                trashedBytes: 0,
                reapedOrphanCount: 0,
                executionRecord: nil,
                ledgerRecordPersisted: false,
                summary: summaryText
            )
            proLastAutopilotResult = result
            proValueLedger.recentAutopilotRuns.insert(
                ProAutopilotRunSummary(
                    ranAt: now,
                    mode: ProAutopilotMode.dryRunAlert.rawValue,
                    diskFreePercent: freePercent,
                    trashedItemCount: 0,
                    trashedBytes: 0,
                    reapedOrphanCount: 0,
                    summary: summaryText,
                    executionRecordID: nil
                ),
                at: 0
            )
            proActionMessage = summaryText
            proActionMessageIsWarning = false
            return
        }

        await runProAutopilotPassInternal(isBackground: false, previewOnly: true)
    }

    /// Explicitly confirmed manual execution of the current previewed effective autopilot policy.
    func executeConfirmedProAutopilotPass() async {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证后才可执行自动管理操作。")
            )
            return
        }
        guard proAutopilotDraftController.pendingPreviewActionCount > 0 else {
            proActionMessage = CNL10n.string("请先运行只读预演检查，再确认执行。")
            proActionMessageIsWarning = true
            return
        }
        if demoMode {
            let now = Date()
            let effective = proAutopilotDraftController.effective
            let freePercent = diskTotalBytes > 0 ? (Double(diskFreeBytes) / Double(diskTotalBytes)) * 100.0 : 18.4
            let decision = AutopilotDecisionMatrix.evaluate(
                diskFreePercent: freePercent,
                diskPolicy: effective.diskPolicy,
                processPolicy: effective.processPolicy,
                eligibleColdCacheCount: 3,
                eligibleOrphanCount: 2,
                previewOnly: false
            )
            let trashedCount = decision.plannedColdCacheCount
            let trashedBytes: Int64 = trashedCount > 0 ? 4_600_000_000 : 0
            let reapedCount = decision.plannedOrphanExitCount
            proAutopilotDraftController.recordPreviewActions(count: 0)
            let summaryText = CNL10n.format(
                "已按确认策略执行（演示态）：移入废纸篓 %d 处冷缓存，温和退出 %d 个孤儿进程。",
                trashedCount,
                reapedCount
            )
            proLastAutopilotResult = ProAutopilotPassResult(
                ranAt: now,
                mode: effective.diskPolicy.mode,
                triggeredByDiskThreshold: decision.diskPolicyTriggered,
                evaluatedColdCacheCount: 3,
                trashedColdCacheCount: trashedCount,
                trashedBytes: trashedBytes,
                reapedOrphanCount: reapedCount,
                executionRecord: nil,
                ledgerRecordPersisted: false,
                summary: summaryText
            )
            proActionMessage = summaryText
            proActionMessageIsWarning = false
            return
        }

        await runProAutopilotPassInternal(isBackground: false, previewOnly: false)
    }

    private func runProAutopilotPassInternal(isBackground: Bool, previewOnly: Bool) async {
        if !previewOnly {
            guard !ledgerWriteInFlight, cleanupRestoringItemID == nil, cleanupRestoringRecordID == nil else { return }
            ledgerWriteInFlight = true
        }
        defer { if !previewOnly { ledgerWriteInFlight = false } }
        if !isBackground {
            proIsExecutingAction = true
        } else if !previewOnly {
            proAutopilotBackgroundPassExecuting = true
        }
        defer {
            if !isBackground {
                proIsExecutingAction = false
            } else if !previewOnly {
                proAutopilotBackgroundPassExecuting = false
            }
        }

        let capacity = await currentDiskCapacity()
        let totalBytes = capacity?.total ?? max(diskTotalBytes, 1)
        let freeBytes = capacity?.free ?? diskFreeBytes
        let freePercent = totalBytes > 0 ? (Double(freeBytes) / Double(totalBytes)) * 100.0 : 100.0

        let effective = proAutopilotDraftController.effective
        let policy = currentLocalTeamPolicyPack
        let mode = effective.diskPolicy.mode
        let orphanExitConfirmed = effective.processPolicy.isExecutionAuthorized
        let existingColdCandidates = cleanupCandidates.filter {
            $0.kind.isWorkspaceProjectArtifact || $0.kind == .developer || $0.kind == .packageManager
        }
        let trashService = await makeCleanupTrashService()
        let service = ProAutopilotAndPolicyService(
            licenseGate: proLicenseGate,
            trashService: trashService,
            valueLedgerStore: proValueLedgerStore
        )

        do {
            let result = try await Task.detached(priority: isBackground ? .background : .userInitiated) {
                let orphans = await AgentProcessTopologyScanner().scan().nodes.filter {
                    $0.disposition == .orphanedCandidate && $0.role != .agentHost
                }
                let coldCandidates: [CleanupCandidate]
                if !existingColdCandidates.isEmpty {
                    coldCandidates = existingColdCandidates
                } else {
                    coldCandidates = await CleanupScanner()
                        .scan(includeApplicationCaches: false)
                        .filter {
                            $0.kind.isWorkspaceProjectArtifact || $0.kind == .developer || $0.kind == .packageManager
                        }
                }
                let input = ProAutopilotPassInput(
                    mode: mode,
                    diskFreePercent: freePercent,
                    diskFreeBytesBefore: freeBytes,
                    policy: policy,
                    coldBuildCacheCandidates: coldCandidates,
                    orphanCandidates: orphans,
                    previewOnly: previewOnly,
                    orphanExitExplicitlyConfirmed: orphanExitConfirmed
                )
                return try await service.runAutopilotPass(input)
            }.value

            await refreshProLedgers()
            if result.ledgerRecordPersisted || result.ledgerWriteFailed { publishLedger(await ledgerWorker.read(reload: true)) }
            if previewOnly {
                _ = recordProAutopilotPreviewOutcome(result, diskFreePercent: freePercent)
            } else {
                proAutopilotDraftController.recordPreviewActions(count: 0)
            }
            if !isBackground {
                proLastAutopilotResult = result
                proActionMessage = CNL10n.string(result.summary)
                proActionMessageIsWarning = result.ledgerWriteFailed
            }
        } catch {
            if !isBackground {
                proActionMessage = error.localizedDescription
                proActionMessageIsWarning = true
            }
        }
    }

    @discardableResult
    func recordProAutopilotPreviewOutcome(
        _ result: ProAutopilotPassResult,
        diskFreePercent: Double
    ) -> AutopilotPassDecision {
        let effective = proAutopilotDraftController.effective
        let previewDecision = AutopilotDecisionMatrix.evaluate(
            diskFreePercent: diskFreePercent,
            diskPolicy: effective.diskPolicy,
            processPolicy: effective.processPolicy,
            eligibleColdCacheCount: result.evaluatedColdCacheCount,
            eligibleOrphanCount: result.evaluatedOrphanCount,
            previewOnly: false
        )
        let plannedCount = previewDecision.plannedColdCacheCount + previewDecision.plannedOrphanExitCount
        proAutopilotDraftController.recordPreviewActions(count: plannedCount)
        return previewDecision
    }

    // MARK: - Section 4: AI Rig Card, Weekly Report & Team Policy Pack

    func currentProWeeklyReportOutput(language: ProReportLanguage? = nil) -> ProWeeklyReportOutput {
        let resolvedLanguage: ProReportLanguage = language ?? {
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
            return preferred.hasPrefix("en") ? .en : .zhHans
        }()

        let chip = SiliconBandwidthCalculator.currentChipBrand()
            ?? (demoMode ? "Apple M4 Max" : "Apple Silicon")
        let sandbox = unifiedMemorySandbox ?? UnifiedMemorySandboxCalculator.calculate(
            totalPhysicalBytes: Int64(clamping: ProcessInfo.processInfo.physicalMemory),
            wiredBytes: 0,
            compressedBytes: 0,
            processSnapshots: [],
            systemUsedBytes: nativeMonitorSample?.memoryUsedBytes
        )
        let guardRec = proWiredVRAMGuard ?? WiredVRAMGuardProbe.captureLive()
        let notes = proValueLedger.recentAutopilotRuns.prefix(5).map(\.summary)

        let input = ProWeeklyReportInput(
            generatedAt: Date(),
            chipLabel: chip,
            licenseOverview: proLicenseOverview,
            memorySandbox: sandbox,
            bandwidthSnapshot: proBandwidthSnapshot,
            wiredVRAMGuard: guardRec,
            adeContextTax: adeContextTaxReport,
            vaultReport: proModelVaultReport,
            valueLedger: proValueLedger,
            notes: notes
        )
        return ProWeeklyReportBuilder.build(input: input, language: resolvedLanguage)
    }

    func exportProWeeklyReport(asJSON: Bool) {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可导出脱敏 7 日 AI 算力与空间周报（Markdown / JSON）。")
            )
            return
        }

        let output = currentProWeeklyReportOutput()
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = asJSON ? [.json] : [.plainText]
        panel.nameFieldStringValue = asJSON
            ? "cleannest-pro-weekly-report.json"
            : "cleannest-pro-weekly-report.md"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    let data = asJSON ? output.jsonData : Data(output.markdown.utf8)
                    try data.write(to: url, options: .atomic)
                }.value
                proActionMessage = CNL10n.format("已导出脱敏周期周报至 %@", url.lastPathComponent)
                proActionMessageIsWarning = false
            } catch {
                proActionMessage = error.localizedDescription
                proActionMessageIsWarning = true
            }
        }
    }

    func exportProTeamPolicyPack() {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可导出标准化团队策略包 JSON。")
            )
            return
        }

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "cleannest-team-policy.json"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let pack = currentLocalTeamPolicyPack, demo = demoMode, service = proAutopilotService
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    if demo {
                        let data = try pack.encodeCanonicalJSON()
                        try data.write(to: url, options: .atomic)
                    } else {
                        try service.exportTeamPolicyPack(pack, to: url)
                    }
                }.value
                proActionMessage = CNL10n.format("已导出团队策略包：%@", url.lastPathComponent)
                proActionMessageIsWarning = false
            } catch {
                proActionMessage = error.localizedDescription
                proActionMessageIsWarning = true
            }
        }
    }

    @discardableResult
    func stageTeamPolicyPackForReview(_ pack: ProTeamPolicyPack) -> Bool {
        do {
            let staged = try proAutopilotDraftController.stageTeamPolicyImport(pack)
            proActionMessage = CNL10n.format(
                "已校验团队策略包「%@」（%d 项配置差异），请核对后确认应用或取消。",
                staged.pack.policyName,
                staged.changes.count
            )
            proActionMessageIsWarning = false
            return true
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
            return false
        }
    }

    @discardableResult
    func confirmStagedTeamPolicyImport() -> Bool {
        guard let stagedPack = proAutopilotDraftController.stagedTeamImport?.pack else {
            proActionMessage = AutomationDraftError.noStagedTeamImport.localizedDescription
            proActionMessageIsWarning = true
            return false
        }
        do {
            let applied = try proAutopilotDraftController.confirmStagedTeamImport()
            if !demoMode {
                try proAutopilotService.exportTeamPolicyPack(
                    stagedPack,
                    to: CleanNestDataPaths.proTeamPolicyConfig()
                )
            }
            proAppliedTeamPolicy = stagedPack
            persistEffectiveAutopilotPolicy(applied)
            syncDraftBoundAutopilotFieldsFromController()
            syncProAutopilotBackgroundLoop()
            proActionMessage = CNL10n.format("已确认并应用团队策略包「%@」，本机配置已全部对齐。", stagedPack.policyName)
            proActionMessageIsWarning = false
            return true
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
            return false
        }
    }

    func cancelStagedTeamPolicyImport() {
        proAutopilotDraftController.cancelTeamPolicyImport()
        syncDraftBoundAutopilotFieldsFromController()
        proActionMessage = CNL10n.string("已取消导入团队策略包，本机生效配置未改动。")
        proActionMessageIsWarning = false
    }

    func importAndApplyTeamPolicyPack() {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 团队席位版凭证即可导入并核对团队策略包。")
            )
            return
        }
        guard proLicenseOverview.isTeamPolicyApplyUnlocked else {
            proActionMessage = ProLicenseGateError.teamPackRequired(currentTier: proLicenseOverview.tier).localizedDescription
            proActionMessageIsWarning = true
            return
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let id = UUID()
        policyImportID = id
        Task {
            do {
                let parsed = try await Task.detached(priority: .utility) {
                    let data = try Data(contentsOf: url)
                    return try ProTeamPolicyPack.decodeAndValidate(from: data)
                }.value
                guard id == policyImportID, !hasShutdownForTermination else { return }
                _ = stageTeamPolicyPackForReview(parsed)
            } catch {
                guard id == policyImportID, !hasShutdownForTermination else { return }
                proActionMessage = error.localizedDescription
                proActionMessageIsWarning = true
            }
        }
    }

    func copyTextToPasteboard(_ text: String, feedback: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        proActionMessage = feedback
        proActionMessageIsWarning = false
    }
}

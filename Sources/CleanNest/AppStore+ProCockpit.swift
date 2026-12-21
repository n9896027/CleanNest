import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers
import CleanNestCore
import CleanNestMutation
import CleanNestThermalContract

@MainActor
extension AppStore {
    // MARK: - Cold-Start Lightweight Bootstrap (< 1 ms, Zero Network / Zero XPC)

    func bootstrapProStateLightweight() {
        let overview = proLicenseGate.currentOverview()
        proLicenseOverview = overview
        applyProOverviewToThermalLabelsIfNeeded(overview)
        proValueLedger = proValueLedgerStore.load()
        proTurboJournal = proTurboCoordinator.currentRestoreJournal()
        proAppliedTeamPolicy = proAutopilotService.loadAppliedTeamPolicyPack()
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
        if !proLicenseOverview.isProUnlocked {
            if proAutopilotEnabled {
                proAutopilotEnabled = false
                if !demoMode {
                    settings.set(false, forKey: "proAutopilotEnabled")
                }
            }
            if proFloatingHUDEnabled {
                proFloatingHUDEnabled = false
                if !demoMode {
                    settings.set(false, forKey: "proFloatingHUDEnabled")
                }
            }
        }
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
        if demoMode { return }
        proValueLedger = proValueLedgerStore.load()
        proTurboJournal = proTurboCoordinator.currentRestoreJournal()
        proAppliedTeamPolicy = proAutopilotService.loadAppliedTeamPolicyPack()
        proBandwidthChannelAvailable = SiliconBandwidthProbe.hostExposesBandwidthChannels()
        proWiredVRAMGuard = WiredVRAMGuardProbe.captureLive()
        await refreshProTurboPlan()
        guard !Task.isCancelled, selection == .proCockpit else { return }
        startProBandwidthSamplingIfNeeded()
        if selectedProSection == .modelVaultLens, proModelVaultReport == nil, !proModelVaultIsScanning {
            await scanProModelVault()
        }
    }

    func refreshProCockpit() async {
        if demoMode {
            proActionMessage = CNL10n.string("演示快照已刷新。")
            proActionMessageIsWarning = false
            return
        }
        proValueLedger = proValueLedgerStore.load()
        proTurboJournal = proTurboCoordinator.currentRestoreJournal()
        proWiredVRAMGuard = WiredVRAMGuardProbe.captureLive()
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
        proModelVaultScanTask?.cancel()
        proModelVaultScanTask = nil
        proModelVaultIsScanning = false
        if !proFloatingHUDEnabled {
            stopProBandwidthSampling()
            proBandwidthSnapshot = nil
        }
        if !demoMode {
            proModelVaultReport = nil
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
        if !demoMode {
            settings.set(enabled, forKey: "proFloatingHUDEnabled")
        }
        if enabled {
            startProBandwidthSamplingIfNeeded()
        } else if selection != .proCockpit || !isMainWindowVisible {
            stopProBandwidthSampling()
        }
    }

    // MARK: - Section 1: LLM Turbo & Silicon Bandwidth Telemetry

    var activeLocalModelDescriptors: [ActiveLocalModelDescriptor] {
        ActiveLocalModelMatcher.descriptors(
            from: localModelRuntimeSnapshot,
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser
        )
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
        let needsSampling = (isMainWindowVisible && selection == .proCockpit) || proFloatingHUDEnabled
        guard needsSampling else {
            stopProBandwidthSampling()
            return
        }
        guard proBandwidthSamplingTask == nil else { return }
        proBandwidthChannelAvailable = SiliconBandwidthProbe.hostExposesBandwidthChannels()
        guard proBandwidthChannelAvailable else { return }

        let probe = proBandwidthProbe
        proBandwidthSamplingTask = Task { [weak self] in
            // First call captures baseline counter; subsequent ticks return valid delta GB/s.
            while !Task.isCancelled {
                guard let self else { return }
                let stillNeeded = (self.isMainWindowVisible && self.selection == .proCockpit) || self.proFloatingHUDEnabled
                guard stillNeeded else { break }
                let descriptors = self.activeLocalModelDescriptors
                let snapshot = await Task.detached(priority: .utility) {
                    probe.sampleSnapshot(activeModels: descriptors)
                }.value
                guard !Task.isCancelled else { return }
                if let snapshot {
                    self.proBandwidthSnapshot = snapshot
                }
                try? await Task.sleep(for: .seconds(2.5))
            }
            if let self {
                self.proBandwidthSamplingTask = nil
            }
        }
    }

    func stopProBandwidthSampling() {
        proBandwidthSamplingTask?.cancel()
        proBandwidthSamplingTask = nil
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
        let activeDescriptors = activeLocalModelDescriptors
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
        proWiredVRAMGuard = WiredVRAMGuardProbe.captureLive()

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

        // Preserve explicit user selection and explicit clears across refreshes; never auto-reselect an emptied set.
        if !proTurboOrphanDraft.userExplicitlyCleared {
            proSelectedOrphanIDs = proSelectedOrphanIDs.intersection(validOrphanIDs)
        } else {
            proSelectedOrphanIDs.removeAll()
        }
        if !proTurboAppDraft.userExplicitlyCleared {
            proSelectedBackgroundAppIDs = proSelectedBackgroundAppIDs.intersection(validAppIDs)
        } else {
            proSelectedBackgroundAppIDs.removeAll()
        }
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
        proSelectedOrphanIDs.removeAll()
        proSelectedBackgroundAppIDs.removeAll()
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
            proTurboJournal = proTurboCoordinator.currentRestoreJournal()
            proValueLedger = proValueLedgerStore.load()
            let reaped = result.orphanBatchResult?.terminatedCount ?? 0
            proActionMessage = CNL10n.format(
                "LLM Turbo 已完成：腾退约 %@，温和回收 %d 个孤儿进程、优雅退出 %d 个后台应用。",
                CleanNestFormatting.memoryBytes(result.estimatedReclaimedBytes),
                reaped,
                result.terminatedApps.count
            )
            proActionMessageIsWarning = !result.failedToTerminateBundleIDs.isEmpty
            await refreshProTurboPlan()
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
            proTurboJournal = proTurboCoordinator.currentRestoreJournal()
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
        proModelVaultIsScanning = false
        proModelVaultScanTask = nil
    }

    func deduplicateModelGroup(_ group: ModelDuplicateCandidateGroup) async {
        let saveText = CleanNestFormatting.bytes(group.estimatedReclaimablePhysicalBytes)
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.format("输入离线 CN1 凭证即可执行 APFS 零损克隆去重，预计释放 %@ 物理空间。", saveText)
            )
            return
        }
        guard group.files.count >= 2 else { return }

        if demoMode {
            proValueLedger.cumulativeCoWDeduplicatedBytes += group.estimatedReclaimablePhysicalBytes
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
            proActionMessage = CNL10n.format("APFS 零损克隆去重完成：释放 %@ 物理块（演示态）。", saveText)
            proActionMessageIsWarning = false
            return
        }

        proIsExecutingAction = true
        defer { proIsExecutingAction = false }

        let canonicalURL = URL(fileURLWithPath: group.files[0].path)
        let duplicateURLs = group.files.dropFirst().map { URL(fileURLWithPath: $0.path) }
        let deduplicator = proModelCoWDeduplicator
        let descriptors = activeLocalModelDescriptors

        do {
            let outcome = try await Task.detached(priority: .userInitiated) {
                try deduplicator.deduplicateGroup(
                    canonicalFile: canonicalURL,
                    duplicateFiles: duplicateURLs,
                    activeModelDescriptors: descriptors
                )
            }.value
            proValueLedger = proValueLedgerStore.load()
            proActionMessage = CNL10n.format(
                "APFS 零损克隆去重完成：已通过全量 SHA-256 校验，释放 %@ 物理空间（%d 个副本已共享数据块）。",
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
        ProTeamPolicyPack(
            policyName: proAppliedTeamPolicy?.policyName ?? "CleanNest Local Workstation",
            diskFreeThresholdPercent: proAutopilotDiskThresholdPercent,
            coldBuildCacheRetentionDays: proAutopilotRetentionDays,
            orphanAgentAutoReapEnabled: proAutopilotOrphanReapEnabled,
            defaultThermalPreset: proAutopilotThermalPreset,
            adeRuleDriftTolerance: proAutopilotADEDriftTolerance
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

    func setProAutopilotEnabled(_ enabled: Bool) {
        if enabled && !proLicenseOverview.isProUnlocked {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可开启无人值守巡航与孤儿进程熔断守护。")
            )
            return
        }
        proAutopilotEnabled = enabled
        if !demoMode {
            settings.set(enabled, forKey: "proAutopilotEnabled")
        }
        syncProAutopilotBackgroundLoop()
    }

    func setProAutopilotMode(_ mode: ProAutopilotMode) {
        proAutopilotMode = mode
        proAutopilotDraftController.updateDraft { $0.diskPolicy.mode = mode }
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(mode.rawValue, forKey: "proAutopilotMode")
        }
    }

    func setProAutopilotDiskThresholdPercent(_ percent: Int) {
        let clamped = min(
            ProTeamPolicyPack.diskThresholdRange.upperBound,
            max(ProTeamPolicyPack.diskThresholdRange.lowerBound, percent)
        )
        proAutopilotDiskThresholdPercent = clamped
        proAutopilotDraftController.updateDraft { $0.diskPolicy.diskFreeThresholdPercent = clamped }
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(clamped, forKey: "proAutopilotDiskThresholdPercent")
        }
    }

    func setProAutopilotRetentionDays(_ days: Int) {
        let clamped = min(
            ProTeamPolicyPack.retentionDaysRange.upperBound,
            max(ProTeamPolicyPack.retentionDaysRange.lowerBound, days)
        )
        proAutopilotRetentionDays = clamped
        proAutopilotDraftController.updateDraft { $0.diskPolicy.coldBuildCacheRetentionDays = clamped }
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(clamped, forKey: "proAutopilotRetentionDays")
        }
    }

    func setProAutopilotOrphanReapEnabled(_ enabled: Bool) {
        proAutopilotOrphanReapEnabled = enabled
        proAutopilotDraftController.updateDraft { $0.processPolicy.gentleOrphanExitAuthorized = enabled }
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(enabled, forKey: "proAutopilotOrphanReapEnabled")
        }
    }

    func setProAutopilotThermalPreset(_ preset: ProThermalPreset) {
        proAutopilotThermalPreset = preset
        proAutopilotDraftController.updateDraft { $0.defaultThermalPreset = preset }
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(preset.rawValue, forKey: "proAutopilotThermalPreset")
        }
    }

    func setProAutopilotADEDriftTolerance(_ value: Int) {
        let clamped = min(
            ProTeamPolicyPack.adeDriftToleranceRange.upperBound,
            max(ProTeamPolicyPack.adeDriftToleranceRange.lowerBound, value)
        )
        proAutopilotADEDriftTolerance = clamped
        proAutopilotDraftController.updateDraft { $0.adeRuleDriftTolerance = clamped }
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(clamped, forKey: "proAutopilotADEDriftTolerance")
        }
    }

    /// Low-frequency hourly background autopilot hook:
    /// - Only runs when Pro license is active AND user explicitly enabled Autopilot.
    /// - Always waits a full interval before first background pass so `--menubar-only`
    ///   cold launch never allocates heavy scan buffers.
    /// - Releases temporary scan state and calls `relieveAllocatorPressure()` immediately after each pass.
    func syncProAutopilotBackgroundLoop() {
        proAutopilotBackgroundTask?.cancel()
        proAutopilotBackgroundTask = nil
        guard !demoMode, proLicenseOverview.isProUnlocked, proAutopilotEnabled else {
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
                guard self.proLicenseOverview.isProUnlocked, self.proAutopilotEnabled else {
                    break
                }
                await self.runProAutopilotPassInternal(isBackground: true)
                _ = await self.relieveAllocatorPressure()
            }
            if let self {
                self.proAutopilotBackgroundTask = nil
            }
        }
    }

    func runProAutopilotCheckNow() async {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可立即执行无人巡航检查，并可按水位自动将超期冷构建缓存安全移入废纸篓。")
            )
            return
        }

        if demoMode {
            let now = Date()
            let freePercent = diskTotalBytes > 0 ? (Double(diskFreeBytes) / Double(diskTotalBytes)) * 100.0 : 18.4
            let summaryText = proAutopilotMode == .dryRunAlert
                ? CNL10n.format("自动巡航完成：当前磁盘可用 %.1f%%，发现 3 处超期冷构建缓存（约 4.6 GB）与 2 个孤儿无头进程（仅提醒，未改动文件）。", freePercent)
                : CNL10n.format("自动巡航完成：已将 3 处超期冷构建缓存（4.6 GB）安全移入废纸篓并记入可恢复账本，温和收割 2 个孤儿进程（演示态）。")
            let result = ProAutopilotPassResult(
                ranAt: now,
                mode: proAutopilotMode,
                triggeredByDiskThreshold: freePercent <= Double(proAutopilotDiskThresholdPercent),
                evaluatedColdCacheCount: 3,
                trashedColdCacheCount: proAutopilotMode == .trashColdBuildCaches ? 3 : 0,
                trashedBytes: proAutopilotMode == .trashColdBuildCaches ? 4_600_000_000 : 0,
                reapedOrphanCount: proAutopilotOrphanReapEnabled && proAutopilotMode == .trashColdBuildCaches ? 2 : 0,
                executionRecord: nil,
                ledgerRecordPersisted: proAutopilotMode == .trashColdBuildCaches,
                summary: summaryText
            )
            proLastAutopilotResult = result
            proValueLedger.recentAutopilotRuns.insert(
                ProAutopilotRunSummary(
                    ranAt: now,
                    mode: proAutopilotMode.rawValue,
                    diskFreePercent: freePercent,
                    trashedItemCount: result.trashedColdCacheCount,
                    trashedBytes: result.trashedBytes,
                    reapedOrphanCount: result.reapedOrphanCount,
                    summary: summaryText
                ),
                at: 0
            )
            proActionMessage = summaryText
            proActionMessageIsWarning = false
            return
        }

        await runProAutopilotPassInternal(isBackground: false)
    }

    private func runProAutopilotPassInternal(isBackground: Bool) async {
        if !isBackground {
            proIsExecutingAction = true
        }
        defer {
            if !isBackground {
                proIsExecutingAction = false
            }
        }

        let capacity = currentDiskCapacity()
        let totalBytes = capacity?.total ?? max(diskTotalBytes, 1)
        let freeBytes = capacity?.free ?? diskFreeBytes
        let freePercent = totalBytes > 0 ? (Double(freeBytes) / Double(totalBytes)) * 100.0 : 100.0

        let policy = currentLocalTeamPolicyPack
        let mode = proAutopilotMode
        let existingColdCandidates = cleanupCandidates.filter {
            $0.kind.isWorkspaceProjectArtifact || $0.kind == .developer || $0.kind == .packageManager
        }
        let trashService = makeCleanupTrashService()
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
                    orphanCandidates: orphans
                )
                return try await service.runAutopilotPass(input)
            }.value

            proValueLedger = proValueLedgerStore.load()
            if !isBackground {
                proLastAutopilotResult = result
                proActionMessage = result.summary
                proActionMessageIsWarning = false
                if result.ledgerRecordPersisted {
                    loadCleanupExecutionLedger()
                }
            }
        } catch {
            if !isBackground {
                proActionMessage = error.localizedDescription
                proActionMessageIsWarning = true
            }
        }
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
        do {
            let data = asJSON ? output.jsonData : Data(output.markdown.utf8)
            try data.write(to: url, options: .atomic)
            proActionMessage = CNL10n.format("已导出脱敏周期周报至 %@", url.lastPathComponent)
            proActionMessageIsWarning = false
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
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
        do {
            if demoMode {
                let data = try currentLocalTeamPolicyPack.encodeCanonicalJSON()
                try data.write(to: url, options: .atomic)
            } else {
                try proAutopilotService.exportTeamPolicyPack(currentLocalTeamPolicyPack, to: url)
            }
            proActionMessage = CNL10n.format("已导出团队策略包：%@", url.lastPathComponent)
            proActionMessageIsWarning = false
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
        }
    }

    func importAndApplyTeamPolicyPack() {
        guard proLicenseOverview.isProUnlocked else {
            promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 团队席位版凭证即可一键导入并批量应用团队策略包。")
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

        do {
            let applied: ProTeamPolicyPack
            if demoMode {
                let data = try Data(contentsOf: url)
                applied = try ProTeamPolicyPack.decodeAndValidate(from: data)
            } else {
                applied = try proAutopilotService.applyTeamPolicyPack(fromFileURL: url)
            }
            proAppliedTeamPolicy = applied
            setProAutopilotDiskThresholdPercent(applied.diskFreeThresholdPercent)
            setProAutopilotRetentionDays(applied.coldBuildCacheRetentionDays)
            setProAutopilotOrphanReapEnabled(applied.orphanAgentAutoReapEnabled)
            setProAutopilotThermalPreset(applied.defaultThermalPreset)
            setProAutopilotADEDriftTolerance(applied.adeRuleDriftTolerance)
            proActionMessage = CNL10n.format("已导入并应用团队策略包「%@」，本机配置已全部对齐。", applied.policyName)
            proActionMessageIsWarning = false
        } catch {
            proActionMessage = error.localizedDescription
            proActionMessageIsWarning = true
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

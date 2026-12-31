import CleanNestCore
import CleanNestMutation
import Foundation

/// App-side lifecycle host and native UI binding surface for Agent-Native Pro Autopilot:
/// IPC Broker, Tier 1 native approval queue, exit-triggered deferred cleanup queue,
/// cross-AI protection shield ledger, and `< 900B` `cleannest-autopilot` micro-skill symlinks.
@MainActor
extension AppStore {
    var actionablePendingAgentPlans: [PendingAgentOptimizationPlan] {
        pendingAgentOptimizationPlans.filter {
            $0.status == .pendingUserConfirmation && !$0.items.isEmpty
        }
    }

    var activeAgentApprovalPlan: PendingAgentOptimizationPlan? {
        guard let activeID = activeAgentApprovalPlanID else { return nil }
        return actionablePendingAgentPlans.first { $0.id == activeID }
    }

    func startAgentAutopilotServices() {
        guard !demoMode, agentAutopilotBroker == nil else { return }

        let prefStore = ProPreferenceLedgerStore()
        let workspaceRoots = optedInWorkspaceRoots
        let deferred = DeferredCleanupQueueService(
            preferenceStore: prefStore,
            authorizedWorkspaceRoots: workspaceRoots
        )
        let plans = PendingAgentOptimizationPlanStore()
        let engine = ProAutopilotExecutionEngine(
            licenseGate: proLicenseGate,
            preferenceStore: prefStore,
            deferredQueue: deferred,
            planStore: plans,
            authorizedWorkspaceRoots: workspaceRoots
        )
        let broker = ProAutopilotIPCBrokerServer(engine: engine)

        agentAutopilotPreferenceStore = prefStore
        agentAutopilotDeferredQueue = deferred
        agentAutopilotPlanStore = plans
        agentAutopilotEngine = engine
        agentAutopilotBroker = broker

        deferred.start()
        do {
            try broker.start()
            agentAutopilotBrokerRunning = broker.isRunning
        } catch {
            agentAutopilotBrokerRunning = false
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }

        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            .cleanNestPendingOptimizationPlanDidChange,
            .cleanNestDeferredCleanupQueueDidChange,
            .cleanNestProPreferenceLedgerDidChange
        ]
        agentAutopilotObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshAgentAutopilotState()
                }
            }
        }
        refreshAgentAutopilotState()
    }

    func stopAgentAutopilotServices() {
        for observer in agentAutopilotObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        agentAutopilotObservers.removeAll()
        agentAutopilotBroker?.stop()
        agentAutopilotDeferredQueue?.stop()
        agentAutopilotBroker = nil
        agentAutopilotBrokerRunning = false
    }

    func syncAgentAutopilotWorkspaceRoots() {
        let roots = optedInWorkspaceRoots
        agentAutopilotEngine?.updateAuthorizedWorkspaceRoots(roots)
        if let deferred = agentAutopilotDeferredQueue,
           deferred !== agentAutopilotEngine?.deferredQueue {
            deferred.updateAuthorizedWorkspaceRoots(roots)
        }
    }

    func refreshAgentAutopilotState() {
        guard !demoMode else {
            syncActiveAgentApprovalPlanIfNeeded(autoPresentIfWindowVisible: false)
            return
        }
        if let plans = agentAutopilotPlanStore {
            pendingAgentOptimizationPlans = plans.allPlans()
        }
        if let deferred = agentAutopilotDeferredQueue {
            deferredCleanupQueueItems = deferred.allItems()
        }
        if let prefs = agentAutopilotPreferenceStore {
            proPreferenceLedger = prefs.load(mergingEvolutionMemory: true)
        }
        if let skillDir = AgentAutopilotSkillInspector.defaultBundledSkillDirectory() {
            agentAutopilotSkillStatuses = AgentAutopilotSkillInspector().inspectAllTargets(
                bundledSkillDirectory: skillDir
            )
        } else {
            agentAutopilotSkillStatuses = []
        }
        syncActiveAgentApprovalPlanIfNeeded(autoPresentIfWindowVisible: true)
    }

    func openAgentApprovalSheet(planID: String? = nil) {
        let target: PendingAgentOptimizationPlan?
        if let planID {
            target = actionablePendingAgentPlans.first { $0.id == planID }
        } else {
            target = actionablePendingAgentPlans.first
        }
        guard let target else { return }
        dismissedAgentApprovalPlanIDs.remove(target.id)
        activeAgentApprovalPlanID = target.id
    }

    func deferAgentApprovalSheet(planID: String) {
        dismissedAgentApprovalPlanIDs.insert(planID)
        if activeAgentApprovalPlanID == planID {
            activeAgentApprovalPlanID = nil
        }
    }

    func clearAgentAutopilotMessage() {
        agentAutopilotMessage = nil
        agentAutopilotMessageIsWarning = false
    }

    func approvePendingOptimizationPlan(
        planID: String,
        excludedItemIDs: Set<String> = []
    ) async {
        guard !agentAutopilotActionInFlight else { return }
        if demoMode {
            guard let index = pendingAgentOptimizationPlans.firstIndex(where: { $0.id == planID }) else { return }
            let plan = pendingAgentOptimizationPlans[index]
            let approvedItems = plan.items.filter { !excludedItemIDs.contains($0.id) }
            guard !approvedItems.isEmpty else {
                agentAutopilotMessage = CNL10n.string("请至少保留一项再执行批准。")
                agentAutopilotMessageIsWarning = true
                return
            }
            var updated = plan
            updated.status = excludedItemIDs.isEmpty ? .completed : .partiallyApproved
            updated.updatedAt = Date()
            pendingAgentOptimizationPlans[index] = updated
            activeAgentApprovalPlanID = actionablePendingAgentPlans.first?.id
            agentAutopilotMessage = CNL10n.format(
                "演示模式：已确认批准 %d 项操作，真实系统文件未被改动。",
                approvedItems.count
            )
            agentAutopilotMessageIsWarning = false
            return
        }

        guard let engine = agentAutopilotEngine else { return }
        agentAutopilotActionInFlight = true
        defer { agentAutopilotActionInFlight = false }
        do {
            _ = try await engine.approvePlan(planID: planID, excludedItemIDs: excludedItemIDs)
            agentAutopilotMessage = CNL10n.string("已按确认方案执行并记录可回滚事务。")
            agentAutopilotMessageIsWarning = false
            refreshAgentAutopilotState()
            if activeAgentApprovalPlanID == planID {
                activeAgentApprovalPlanID = actionablePendingAgentPlans.first?.id
            }
            loadCleanupExecutionLedger()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func rejectAndProtectOptimizationItem(planID: String, itemID: String) {
        if demoMode {
            guard let index = pendingAgentOptimizationPlans.firstIndex(where: { $0.id == planID }) else { return }
            let plan = pendingAgentOptimizationPlans[index]
            guard let item = plan.items.first(where: { $0.id == itemID }) else { return }
            if let family = item.modelFamilyKey, !family.isEmpty {
                proPreferenceLedger.addModelFamilyShield(family)
            } else if let path = item.targetPath, !path.isEmpty {
                proPreferenceLedger.addPathShield(path)
            }
            let remaining = plan.items.filter { $0.id != itemID }
            let nextPlan = PendingAgentOptimizationPlan(
                id: plan.id,
                snapshotID: plan.snapshotID,
                goalSummary: plan.goalSummary,
                createdAt: plan.createdAt,
                updatedAt: Date(),
                status: remaining.isEmpty ? .rejected : plan.status,
                items: remaining,
                executedOutcomes: plan.executedOutcomes,
                transactionID: plan.transactionID,
                reconciliation: plan.reconciliation,
                deferredItemIDs: plan.deferredItemIDs,
                diagnostic: plan.diagnostic
            )
            pendingAgentOptimizationPlans[index] = nextPlan
            if remaining.isEmpty, activeAgentApprovalPlanID == planID {
                activeAgentApprovalPlanID = actionablePendingAgentPlans.first?.id
            }
            agentAutopilotMessage = CNL10n.string("已加入本地跨 AI 共享保护白名单。")
            agentAutopilotMessageIsWarning = false
            return
        }

        guard let engine = agentAutopilotEngine else { return }
        do {
            _ = try engine.rejectAndProtectItem(planID: planID, itemID: itemID)
            agentAutopilotMessage = CNL10n.string("已加入本地跨 AI 共享保护白名单。")
            agentAutopilotMessageIsWarning = false
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func rejectPendingOptimizationPlan(planID: String) {
        if demoMode {
            if let index = pendingAgentOptimizationPlans.firstIndex(where: { $0.id == planID }) {
                pendingAgentOptimizationPlans[index].status = .rejected
                pendingAgentOptimizationPlans[index].updatedAt = Date()
            }
            if activeAgentApprovalPlanID == planID {
                activeAgentApprovalPlanID = actionablePendingAgentPlans.first?.id
            }
            agentAutopilotMessage = CNL10n.string("已拒绝该待审优化方案，未改动任何文件。")
            agentAutopilotMessageIsWarning = false
            return
        }
        agentAutopilotEngine?.rejectPlan(planID: planID)
        if activeAgentApprovalPlanID == planID {
            activeAgentApprovalPlanID = nil
        }
        agentAutopilotMessage = CNL10n.string("已拒绝该待审优化方案，未改动任何文件。")
        agentAutopilotMessageIsWarning = false
        refreshAgentAutopilotState()
    }

    func setTier0DomainAuthorized(_ domain: ProAutopilotDomain, enabled: Bool) {
        guard domain.isTier0Eligible else { return }
        if demoMode {
            var set = Set(proPreferenceLedger.authorizedTier0Domains)
            if enabled {
                set.insert(domain)
            } else {
                set.remove(domain)
            }
            proPreferenceLedger.authorizedTier0Domains = set.sorted { $0.rawValue < $1.rawValue }
            proPreferenceLedger.updatedAt = Date()
            return
        }
        guard let store = agentAutopilotPreferenceStore else { return }
        do {
            _ = try store.mutateGUI { ledger in
                var set = Set(ledger.authorizedTier0Domains)
                if enabled {
                    set.insert(domain)
                } else {
                    set.remove(domain)
                }
                ledger.authorizedTier0Domains = set.sorted { $0.rawValue < $1.rawValue }
            }
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func removeProtectedPathShield(_ pathPrefix: String) {
        if demoMode {
            proPreferenceLedger.protectedPathPrefixes.removeAll { $0 == pathPrefix }
            proPreferenceLedger.protectedGitRepoRoots.removeAll { $0 == pathPrefix }
            proPreferenceLedger.updatedAt = Date()
            agentAutopilotMessage = CNL10n.string("已从本地保护白名单移除路径保护盾。")
            agentAutopilotMessageIsWarning = false
            return
        }
        guard let store = agentAutopilotPreferenceStore else { return }
        do {
            _ = try store.mutateGUI { ledger in
                ledger.protectedPathPrefixes.removeAll { $0 == pathPrefix }
                ledger.protectedGitRepoRoots.removeAll { $0 == pathPrefix }
            }
            agentAutopilotMessage = CNL10n.string("已从本地保护白名单移除路径保护盾。")
            agentAutopilotMessageIsWarning = false
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func removeProtectedModelFamilyShield(_ familyKey: String) {
        if demoMode {
            proPreferenceLedger.protectedModelFamilies.removeAll { $0 == familyKey }
            proPreferenceLedger.updatedAt = Date()
            agentAutopilotMessage = CNL10n.string("已从本地保护白名单移除模型家族保护盾。")
            agentAutopilotMessageIsWarning = false
            return
        }
        guard let store = agentAutopilotPreferenceStore else { return }
        do {
            _ = try store.mutateGUI { ledger in
                ledger.protectedModelFamilies.removeAll { $0 == familyKey }
            }
            agentAutopilotMessage = CNL10n.string("已从本地保护白名单移除模型家族保护盾。")
            agentAutopilotMessageIsWarning = false
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func cancelDeferredCleanupItem(id: String) {
        if demoMode {
            if let idx = deferredCleanupQueueItems.firstIndex(where: { $0.id == id }) {
                deferredCleanupQueueItems[idx].status = .cancelled
                deferredCleanupQueueItems[idx].updatedAt = Date()
            }
            agentAutopilotMessage = CNL10n.string("已取消该项的退出后延迟清理排队。")
            agentAutopilotMessageIsWarning = false
            return
        }
        guard let deferred = agentAutopilotDeferredQueue else { return }
        do {
            _ = try deferred.cancelItem(id: id)
            agentAutopilotMessage = CNL10n.string("已取消该项的退出后延迟清理排队。")
            agentAutopilotMessageIsWarning = false
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func installAutopilotSkillSymlinks(
        targets: [AgentAutopilotSkillTargetKind] = AgentAutopilotSkillTargetKind.allCases
    ) {
        if demoMode {
            let demoTarget = "/Applications/CleanNest.app/Contents/Resources/AgentSkills/cleannest-autopilot"
            let requestedSet = Set(targets)
            agentAutopilotSkillStatuses = agentAutopilotSkillStatuses.map { status in
                guard requestedSet.contains(status.target) else { return status }
                if case .conflictNonCleanNest = status.state {
                    return status
                }
                return AgentAutopilotSkillTargetStatus(
                    target: status.target,
                    displayPath: status.displayPath,
                    state: .linkedToCurrentApp(
                        symlinkPath: status.target.installURL(homeDirectory: Self.demoHome).path,
                        targetPath: demoTarget
                    )
                )
            }
            agentAutopilotMessage = CNL10n.string("演示模式：已演练微技能软链同步，未修改本机技能目录。")
            agentAutopilotMessageIsWarning = false
            return
        }

        guard let skillDir = AgentAutopilotSkillInspector.defaultBundledSkillDirectory() else {
            agentAutopilotMessage = CNL10n.string("当前运行环境未打包官方微技能目录。")
            agentAutopilotMessageIsWarning = true
            return
        }
        let installer = AgentAutopilotSkillInstaller()
        var installedCount = 0
        var errors: [String] = []
        for target in targets {
            do {
                _ = try installer.installSymlink(for: target, bundledSkillDirectory: skillDir)
                installedCount += 1
            } catch {
                errors.append("\(target.displayName): \(error.localizedDescription)")
            }
        }
        if errors.isEmpty {
            agentAutopilotMessage = CNL10n.format("已向 %d 个技能目录同步官方微技能软链。", installedCount)
            agentAutopilotMessageIsWarning = false
        } else {
            agentAutopilotMessage = errors.joined(separator: "；")
            agentAutopilotMessageIsWarning = true
        }
        refreshAgentAutopilotState()
    }

    func uninstallAutopilotSkillSymlinks(
        targets: [AgentAutopilotSkillTargetKind] = AgentAutopilotSkillTargetKind.allCases
    ) {
        if demoMode {
            let requestedSet = Set(targets)
            agentAutopilotSkillStatuses = agentAutopilotSkillStatuses.map { status in
                guard requestedSet.contains(status.target) else { return status }
                if case .conflictNonCleanNest = status.state {
                    return status
                }
                return AgentAutopilotSkillTargetStatus(
                    target: status.target,
                    displayPath: status.displayPath,
                    state: .notInstalled(
                        symlinkPath: status.target.installURL(homeDirectory: Self.demoHome).path,
                        parentDetected: true
                    )
                )
            }
            agentAutopilotMessage = CNL10n.string("演示模式：已演练微技能软链移除，未修改本机技能目录。")
            agentAutopilotMessageIsWarning = false
            return
        }

        guard let skillDir = AgentAutopilotSkillInspector.defaultBundledSkillDirectory() else { return }
        let installer = AgentAutopilotSkillInstaller()
        for target in targets {
            _ = try? installer.uninstallSymlink(for: target, bundledSkillDirectory: skillDir)
        }
        agentAutopilotMessage = CNL10n.string("已移除所选官方微技能软链。")
        agentAutopilotMessageIsWarning = false
        refreshAgentAutopilotState()
    }

    private func syncActiveAgentApprovalPlanIfNeeded(autoPresentIfWindowVisible: Bool) {
        let actionable = actionablePendingAgentPlans
        if let activeID = activeAgentApprovalPlanID,
           !actionable.contains(where: { $0.id == activeID }) {
            activeAgentApprovalPlanID = nil
        }
        let actionableIDs = Set(actionable.map(\.id))
        dismissedAgentApprovalPlanIDs = dismissedAgentApprovalPlanIDs.intersection(actionableIDs)

        guard autoPresentIfWindowVisible,
              isMainWindowVisible,
              activeAgentApprovalPlanID == nil,
              !CleanNestLaunchContext.isSnapshotOrDemoRun else {
            return
        }
        if let nextPlan = actionable.first(where: { !dismissedAgentApprovalPlanIDs.contains($0.id) }) {
            activeAgentApprovalPlanID = nextPlan.id
        }
    }
}

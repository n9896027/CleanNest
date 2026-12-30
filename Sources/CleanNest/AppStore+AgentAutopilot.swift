import CleanNestCore
import CleanNestMutation
import Foundation

/// App-side lifecycle host and native UI binding surface for Agent-Native Pro Autopilot:
/// IPC Broker, Tier 1 native approval queue, exit-triggered deferred cleanup queue,
/// cross-AI protection shield ledger, and `< 900B` `cleannest-autopilot` micro-skill symlinks.
@MainActor
extension AppStore {
    func startAgentAutopilotServices() {
        guard agentAutopilotBroker == nil else { return }

        let prefStore = ProPreferenceLedgerStore()
        let deferred = DeferredCleanupQueueService()
        let plans = PendingAgentOptimizationPlanStore()
        let engine = ProAutopilotExecutionEngine(
            licenseGate: proLicenseGate,
            preferenceStore: prefStore,
            deferredQueue: deferred,
            planStore: plans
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

    func refreshAgentAutopilotState() {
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
    }

    func approvePendingOptimizationPlan(
        planID: String,
        excludedItemIDs: Set<String> = []
    ) async {
        guard let engine = agentAutopilotEngine else { return }
        do {
            _ = try await engine.approvePlan(planID: planID, excludedItemIDs: excludedItemIDs)
            agentAutopilotMessage = "已按确认方案执行并记录可回滚事务。"
            agentAutopilotMessageIsWarning = false
            refreshAgentAutopilotState()
            loadCleanupExecutionLedger()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func rejectAndProtectOptimizationItem(planID: String, itemID: String) {
        guard let engine = agentAutopilotEngine else { return }
        do {
            _ = try engine.rejectAndProtectItem(planID: planID, itemID: itemID)
            agentAutopilotMessage = "已加入本地跨 AI 共享保护白名单。"
            agentAutopilotMessageIsWarning = false
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func rejectPendingOptimizationPlan(planID: String) {
        agentAutopilotEngine?.rejectPlan(planID: planID)
        refreshAgentAutopilotState()
    }

    func setTier0DomainAuthorized(_ domain: ProAutopilotDomain, enabled: Bool) {
        guard domain.isTier0Eligible, let store = agentAutopilotPreferenceStore else { return }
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
        guard let store = agentAutopilotPreferenceStore else { return }
        do {
            _ = try store.mutateGUI { ledger in
                ledger.protectedPathPrefixes.removeAll { $0 == pathPrefix }
                ledger.protectedGitRepoRoots.removeAll { $0 == pathPrefix }
            }
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func removeProtectedModelFamilyShield(_ familyKey: String) {
        guard let store = agentAutopilotPreferenceStore else { return }
        do {
            _ = try store.mutateGUI { ledger in
                ledger.protectedModelFamilies.removeAll { $0 == familyKey }
            }
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func cancelDeferredCleanupItem(id: String) {
        guard let deferred = agentAutopilotDeferredQueue else { return }
        do {
            _ = try deferred.cancelItem(id: id)
            refreshAgentAutopilotState()
        } catch {
            agentAutopilotMessage = error.localizedDescription
            agentAutopilotMessageIsWarning = true
        }
    }

    func installAutopilotSkillSymlinks(
        targets: [AgentAutopilotSkillTargetKind] = AgentAutopilotSkillTargetKind.allCases
    ) {
        guard let skillDir = AgentAutopilotSkillInspector.defaultBundledSkillDirectory() else {
            agentAutopilotMessage = "当前运行环境未打包官方微技能目录。"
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
            agentAutopilotMessage = "已向 \(installedCount) 个技能目录同步官方微技能软链。"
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
        guard let skillDir = AgentAutopilotSkillInspector.defaultBundledSkillDirectory() else { return }
        let installer = AgentAutopilotSkillInstaller()
        for target in targets {
            _ = try? installer.uninstallSymlink(for: target, bundledSkillDirectory: skillDir)
        }
        refreshAgentAutopilotState()
    }
}

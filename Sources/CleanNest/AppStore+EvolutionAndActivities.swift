import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    func learnedCleanupPreference(for candidate: CleanupCandidate) -> LearnedCleanupPreference? {
        evolutionMemory.cleanupPreference(for: candidate)
    }

    func cleanupLearningSignal(for candidate: CleanupCandidate) -> CleanupLearningSignal? {
        evolutionMemory.cleanupSignal(for: candidate)
    }

    func cleanupRuleProposal(for candidate: CleanupCandidate) -> CleanupRuleProposal? {
        evolutionMemory.ruleProposal(for: candidate)
    }

    func cleanupLearningRank(for candidate: CleanupCandidate) -> Int {
        switch learnedCleanupPreference(for: candidate) {
        case .preferCleanup: return 0
        case nil: return 1
        case .preferKeep: return 2
        }
    }

    var cleanupLearningSortingImpact: CleanupRuleSortingImpact {
        evolutionMemory.sortingImpact(on: cleanupCandidates)
    }

    func rememberCleanupPreference(
        _ candidate: CleanupCandidate,
        preference: LearnedCleanupPreference
    ) {
        ensureEvolutionMemoryLoaded()
        evolutionMemory.proposeCleanupPreference(
            for: candidate,
            preference: preference,
            reason: preference == .preferCleanup
                ? "你明确提出以后优先复核这个项目。"
                : "你明确提出以后优先保留这个项目。"
        )
        saveEvolutionMemory()
    }

    func forgetCleanupPreference(_ candidate: CleanupCandidate) {
        ensureEvolutionMemoryLoaded()
        evolutionMemory.removeRuleProposal(id: EvolutionMemory.cleanupKey(for: candidate))
        saveEvolutionMemory()
    }

    func enableCleanupRule(_ id: String) {
        ensureEvolutionMemoryLoaded()
        evolutionMemory.enableRuleProposal(id: id)
        saveEvolutionMemory()
    }

    func pauseCleanupRule(_ id: String) {
        ensureEvolutionMemoryLoaded()
        evolutionMemory.pauseRuleProposal(id: id)
        saveEvolutionMemory()
    }

    func removeCleanupRule(_ id: String) {
        ensureEvolutionMemoryLoaded()
        evolutionMemory.removeRuleProposal(id: id)
        saveEvolutionMemory()
    }

    func enableCleanupRuleCluster(_ cluster: CleanupRuleCluster) {
        ensureEvolutionMemoryLoaded()
        let ids = cluster.proposalIDs.filter { id in
            guard let proposal = evolutionMemory.ruleProposals[id] else { return false }
            return proposal.state != .enabled || proposal.isTrial
        }
        evolutionMemory.enableRuleProposals(ids: ids)
        saveEvolutionMemory()
    }

    func trialCleanupRuleCluster(_ cluster: CleanupRuleCluster) {
        ensureEvolutionMemoryLoaded()
        let ids = cluster.proposalIDs.filter { id in
            evolutionMemory.ruleProposals[id]?.state != .enabled
        }
        evolutionMemory.startTrialRuleProposals(ids: ids)
        saveEvolutionMemory()
    }

    func pauseCleanupRuleCluster(_ cluster: CleanupRuleCluster) {
        ensureEvolutionMemoryLoaded()
        let ids = cluster.proposalIDs.filter { id in
            evolutionMemory.ruleProposals[id]?.state == .enabled
        }
        evolutionMemory.pauseRuleProposals(ids: ids)
        saveEvolutionMemory()
    }

    func removeCleanupRuleCluster(_ cluster: CleanupRuleCluster) {
        ensureEvolutionMemoryLoaded()
        evolutionMemory.removeRuleProposals(ids: cluster.proposalIDs)
        saveEvolutionMemory()
    }

    func removeExpiredCleanupRules() {
        ensureEvolutionMemoryLoaded()
        _ = evolutionMemory.removeExpiredRuleProposals()
        saveEvolutionMemory()
    }

    func pruneExcessPendingCleanupRules(maxPerCluster: Int = 20) {
        ensureEvolutionMemoryLoaded()
        let removed = evolutionMemory.pruneExcessPendingProposals(maxPerCluster: maxPerCluster)
        if removed > 0 {
            saveEvolutionMemory()
        }
    }

    func recordCleanupAIFeedback(helpful: Bool) {
        ensureEvolutionMemoryLoaded()
        guard cleanupAIFeedback == nil, let analysis = cleanupAIAnalysis else { return }
        cleanupAIFeedback = helpful
        evolutionMemory.recordModelFeedback(
            modelID: analysis.modelID,
            displayName: localAIModelDisplayName,
            helpful: helpful,
            scope: "清理建议"
        )
        saveEvolutionMemory()
    }

    func recordDiskAIFeedback(helpful: Bool) {
        ensureEvolutionMemoryLoaded()
        guard diskAIFeedback == nil, let analysis = diskAIAnalysis else { return }
        diskAIFeedback = helpful
        evolutionMemory.recordModelFeedback(
            modelID: analysis.modelID,
            displayName: localAIModelDisplayName,
            helpful: helpful,
            scope: "磁盘解读"
        )
        saveEvolutionMemory()
    }

    func resetEvolutionMemory() {
        evolutionMemory = EvolutionMemory()
        hasLoadedEvolutionMemory = true
        cleanupAIFeedback = nil
        diskAIFeedback = nil
        saveEvolutionMemory()
    }

    func prepareEvolutionMemory() async {
        guard !demoMode, !hasLoadedEvolutionMemory else { return }
        let result = await Task.detached(priority: .utility) {
            Result { try EvolutionMemoryPersistence.load(from: CleanNestDataPaths.evolutionMemory()) }
        }.value
        guard !hasLoadedEvolutionMemory else { return }
        hasLoadedEvolutionMemory = true
        switch result {
        case .success(var memory):
            let expired = memory.expireTrials()
            evolutionMemory = memory
            if expired > 0 { saveEvolutionMemory() }
        case .failure(let error):
            lastTechnicalDetail = CNL10n.format("清理习惯记录无法读取，已使用空白记忆：%@", error.localizedDescription)
        }
    }

    func loadEvolutionMemory() {
        var expiredTrials = 0
        do {
            evolutionMemory = try EvolutionMemoryPersistence.load(
                from: CleanNestDataPaths.evolutionMemory()
            )
            expiredTrials = evolutionMemory.expireTrials()
        } catch {
            evolutionMemory = EvolutionMemory()
            lastTechnicalDetail = CNL10n.format("清理习惯记录无法读取，已使用空白记忆：%@", String(describing: error.localizedDescription))
        }
        hasLoadedEvolutionMemory = true
        if expiredTrials > 0 { saveEvolutionMemory() }
    }

    func ensureEvolutionMemoryLoaded() {
        guard !demoMode, !hasLoadedEvolutionMemory else { return }
        loadEvolutionMemory()
    }

    func saveEvolutionMemory() {
        guard !demoMode else { return }
        receiptWrites.async { [evolutionMemory, weak self] in
            do {
                try EvolutionMemoryPersistence.save(
                    evolutionMemory,
                    to: CleanNestDataPaths.evolutionMemory()
                )
            } catch {
                DispatchQueue.main.async { [weak self] in self?.lastTechnicalDetail = CNL10n.format("本机学习记录无法保存：%@", String(describing: error.localizedDescription)) }
            }
        }
    }

    func addActivity(
        title: String,
        detail: String,
        outcome: ActivityEntry.Outcome,
        affectedItems: Int = 0,
        bytes: Int64 = 0,
        category: ActivityEntry.Category? = nil,
        cleanupResult: CleanupActivityResult? = nil,
        executionID: String? = nil
    ) {
        let entry = ActivityEntry(
            title: title,
            detail: detail,
            outcome: outcome,
            affectedItems: affectedItems,
            bytes: bytes,
            category: category,
            cleanupResult: cleanupResult,
            executionID: executionID
        )
        activities.insert(entry, at: 0)
        activities = Array(activities.prefix(100))
        activityLifetimeTotals.record(entry)
        saveActivities()
        saveActivityLifetimeTotals()
    }

    func recordActivityEntry(_ entry: ActivityEntry) {
        activities.insert(entry, at: 0)
        activities = Array(activities.prefix(100))
        activityLifetimeTotals.record(entry)
        saveActivities()
        saveActivityLifetimeTotals()
    }

    func exportActivities(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(activities).write(to: url, options: .atomic)
    }

    func clearActivities() {
        activities = []
        saveActivities()
        requestedActivityDetailID = nil
        lastTechnicalDetail = "CleanNest 活动明细已清空；累计成果、扫描结果、文件和废纸篓未改变。"
    }

    func resetActivityLifetimeTotals() {
        activityLifetimeTotals = ActivityLifetimeTotals()
        saveActivityLifetimeTotals()
        lastTechnicalDetail = "CleanNest 累计成果已归零；活动明细、文件和废纸篓未改变。"
    }

    var activityFileURL: URL {
        CleanNestDataPaths.activityLog()
    }

    func loadActivities() {
        let url = activityFileURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([ActivityEntry].self, from: data) else { return }
        activities = decoded
    }

    func saveActivities() {
        guard !demoMode else { return }
        receiptWrites.async { [activities] in
            let url = CleanNestDataPaths.activityLog()
            guard let data = try? JSONEncoder().encode(activities) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    func loadActivityLifetimeTotals() {
        let url = CleanNestDataPaths.activityLifetimeTotals()
        do {
            if let saved = try ActivityLifetimeTotalsPersistence.load(from: url) {
                activityLifetimeTotals = saved
                return
            }
            activityLifetimeTotals = ActivityLifetimeTotals(entries: activities)
            if !activities.isEmpty { saveActivityLifetimeTotals() }
        } catch {
            activityLifetimeTotals = ActivityLifetimeTotals(entries: activities)
            lastTechnicalDetail = CNL10n.format("累计成果记录无法读取，已从现有活动明细重建：%@", String(describing: error.localizedDescription))
            saveActivityLifetimeTotals()
        }
    }

    func saveActivityLifetimeTotals() {
        guard !demoMode else { return }
        receiptWrites.async { [activityLifetimeTotals, weak self] in
            do {
                try ActivityLifetimeTotalsPersistence.save(
                    activityLifetimeTotals,
                    to: CleanNestDataPaths.activityLifetimeTotals()
                )
            } catch {
                DispatchQueue.main.async { [weak self] in self?.lastTechnicalDetail = CNL10n.format("累计成果记录无法保存：%@", String(describing: error.localizedDescription)) }
            }
        }
    }
}

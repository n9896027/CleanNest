import AppKit
import Foundation
import CleanNestCore

extension DispatchQueue {
    func readOrdered<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            async { continuation.resume(returning: work()) }
        }
    }
}

struct StartupHistory: Sendable {
    var timeline: SystemAlertTimeline?
    var activities: [ActivityEntry] = []
    var totals: ActivityLifetimeTotals?
    var maintenance: [MaintenanceRunRecord] = []
    var summary: AgentWorkspaceSummary?
    var diagnostic: String?
    var alertSaveFailure: String?

    static func load() -> Self {
        var result = Self()
        let alerts = CleanNestDataPaths.systemAlertTimeline()
        if var timeline = try? SystemAlertTimelinePersistence.load(from: alerts) {
            if timeline.closeUnfinishedEventsFromPreviousRun() {
                do { try SystemAlertTimelinePersistence.save(timeline, to: alerts) }
                catch { result.alertSaveFailure = CNL10n.format("告警历史保存失败：%@", error.localizedDescription) }
            }
            result.timeline = timeline
        }
        if let bytes = try? Data(contentsOf: CleanNestDataPaths.activityLog()),
           let entries = try? JSONDecoder().decode([ActivityEntry].self, from: bytes) {
            result.activities = entries
        }
        do {
            result.totals = try ActivityLifetimeTotalsPersistence.load(from: CleanNestDataPaths.activityLifetimeTotals())
        } catch {
            result.diagnostic = CNL10n.format("累计成果记录无法读取，已从现有活动明细重建：%@", error.localizedDescription)
        }
        do {
            result.maintenance = try MaintenanceHistoryPersistence.load(from: CleanNestDataPaths.maintenanceHistory())
        } catch {
            result.diagnostic = CNL10n.format("最近维护证据无法读取，已保留空白记录：%@", error.localizedDescription)
        }
        do {
            result.summary = try AgentWorkspaceSummaryPersistence.load(from: CleanNestDataPaths.agentWorkspaceSummary())
        } catch {
            result.diagnostic = CNL10n.format("Agent 聚合摘要无法读取；文件级扫描尚未运行：%@", error.localizedDescription)
        }
        return result
    }
}

@MainActor
extension AppStore {
    func startHistoryLoad() {
        let id = UUID()
        historyLoadID = id
        historyLoadTask = Task { [weak self, receiptWrites] in
            let history = await receiptWrites.readOrdered { StartupHistory.load() }
            guard let self, self.historyLoadID == id else { return }
            self.publishHistory(history)
        }
    }

    func publishHistory(_ history: StartupHistory) {
        let writeDetails = !activities.isEmpty || clearedStartupActivities
        let writeTotals = !startupEntries.isEmpty || resetStartupTotals || (history.totals == nil && !history.activities.isEmpty)
        let writeMaintenance = !maintenanceHistory.isEmpty
        let writeAlerts = clearedStartupAlerts || !systemAlertTimeline.events.isEmpty
        if !clearedStartupActivities {
            let seen = Set(activities.map(\.id))
            activities = Array((activities + history.activities.filter { !seen.contains($0.id) }).prefix(100))
        }
        if !resetStartupTotals {
            var totals = history.totals ?? ActivityLifetimeTotals(entries: history.activities)
            for entry in startupEntries { totals.record(entry) }
            activityLifetimeTotals = totals
        }
        if !clearedStartupAlerts, var timeline = history.timeline {
            timeline = SystemAlertTimeline(events: systemAlertTimeline.events + timeline.events,
                maximumEventCount: timeline.maximumEventCount, maximumContinuousSampleGap: timeline.maximumContinuousSampleGap)
            systemAlertTimeline = timeline
            systemAlertEvents = timeline.events
        }
        maintenanceHistory = Array((maintenanceHistory + history.maintenance).prefix(MaintenanceHistoryPersistence.maximumRecords))
        hasLoadedMaintenanceHistory = true
        if agentWorkspaceSummary == nil { agentWorkspaceSummary = history.summary }
        if let diagnostic = history.diagnostic { lastTechnicalDetail = diagnostic }
        if let failure = history.alertSaveFailure {
            lastAlertSaveFailure = failure
            lastTechnicalDetail = failure
        }
        startupEntries.removeAll()
        historyLoadID = nil
        historyLoadTask = nil
        if writeDetails { saveActivities() }
        if writeTotals { saveActivityLifetimeTotals() }
        if writeMaintenance { saveMaintenanceHistory() }
        if writeAlerts { enqueueAlertSave() }
    }

    func enqueueAlertSave(destination: URL? = nil) {
        guard !demoMode, historyLoadID == nil else { return }
        receiptWrites.async { [weak self, timeline = systemAlertTimeline] in
            do {
                try SystemAlertTimelinePersistence.save(timeline, to: destination ?? CleanNestDataPaths.systemAlertTimeline())
            } catch {
                let message = CNL10n.format("告警历史保存失败：%@", error.localizedDescription)
                // Match the final receipt barrier's modes, including termination.
                RunLoop.main.perform(inModes: [.common, .modalPanel]) { [weak self] in
                    MainActor.assumeIsolated {
                        self?.lastAlertSaveFailure = message
                        self?.lastTechnicalDetail = message
                    }
                }
                CFRunLoopWakeUp(CFRunLoopGetMain())
            }
        }
    }

    /// AppKit may only be servicing its modal run loop after .terminateLater.
    /// Deliver the reply there, after all previously enqueued writes, without
    /// blocking either the main actor or the writer.
    func afterFinalReceiptWrite(_ completion: @escaping @MainActor @Sendable () -> Void) {
        if let historyLoadTask {
            Task {
                await historyLoadTask.value
                self.afterFinalReceiptWrite(completion)
            }
            return
        }
        receiptWrites.async {
            RunLoop.main.perform(inModes: [.common, .modalPanel]) {
                MainActor.assumeIsolated { completion() }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }

    func flushPersistentStateForUpgrade() async {
        guard !demoMode else { return }
        await historyLoadTask?.value
        systemAlertPersistenceTask?.cancel()
        systemAlertPersistenceTask = nil
        enqueueAlertSave()
        saveMaintenanceHistory()
        await receiptWrites.readOrdered { () }
    }
}

enum PathPresence {
    static func inspectModel(path: String, catalog: LocalModelCatalog) async
        -> (exists: Bool, descriptor: LocalModelDescriptor?, omlxAvailable: Bool) {
        await Task.detached(priority: .utility) {
            let exists = !path.isEmpty && FileManager.default.fileExists(atPath: path)
            let descriptor = exists ? catalog.descriptor(at: URL(fileURLWithPath: path, isDirectory: true)) : nil
            return (exists, descriptor, FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/omlx"))
        }.value
    }

    static func first(in paths: [String]) async -> String? {
        await Task.detached(priority: .utility) {
            paths.first { FileManager.default.fileExists(atPath: $0) }
        }.value
    }
}

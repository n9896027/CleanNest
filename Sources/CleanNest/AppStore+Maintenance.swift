import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    var maintenanceIsBusy: Bool {
        switch maintenanceStage {
        case .diagnosing, .executing, .verifying:
            return true
        case .idle, .ready, .finished:
            return false
        }
    }

    func cancelMaintenance() {
        let hadActive = maintenanceTokenLock.cancelActive()
        activeMaintenanceTask?.cancel()
        activeMaintenanceTask = nil
        if hadActive || maintenanceIsBusy {
            maintenanceStage = .idle
            if phase.isBusy {
                phase = .idle
            }
        }
    }

    private func isMaintenanceActive(_ token: UUID) -> Bool {
        !Task.isCancelled && maintenanceTokenLock.isCurrent(token)
    }

    func preflightAllMaintenanceIfNeeded() async {
        if !hasLoadedMaintenanceHistory && !demoMode {
            loadMaintenanceHistory()
        }
        guard !demoMode else { return }
        guard !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
        let snapshot = await Task.detached(priority: .utility) {
            MaintenanceNativeProbe.capture(sampleCPUWindowMilliseconds: 150)
        }.value
        guard !Task.isCancelled, !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
        for action in MaintenanceAction.allCases {
            maintenanceEvidence[action] = MaintenanceDiagnosticPolicy.assess(
                action: action,
                nativeSnapshot: snapshot
            )
        }
    }

    func startDiagnoseMaintenance(_ action: MaintenanceAction) {
        guard !isWorking, !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
        let token = maintenanceTokenLock.begin()
        activeMaintenanceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.diagnoseMaintenance(action, operationToken: token)
        }
    }

    func startDiagnoseAllMaintenance() {
        guard !isWorking, !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
        let token = maintenanceTokenLock.begin()
        activeMaintenanceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.diagnoseAllMaintenance(operationToken: token)
        }
    }

    func startRunMaintenance(_ action: MaintenanceAction) {
        guard !isWorking, !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
        let token = maintenanceTokenLock.begin()
        activeMaintenanceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runMaintenance(action, operationToken: token)
        }
    }

    func diagnoseMaintenance(
        _ action: MaintenanceAction,
        operationToken: UUID? = nil
    ) async {
        let token: UUID
        if let operationToken {
            guard maintenanceTokenLock.isCurrent(operationToken) else { return }
            token = operationToken
        } else {
            guard !isWorking, !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
            token = maintenanceTokenLock.begin()
        }
        var completedNormally = false
        defer {
            if maintenanceTokenLock.finish(token: token) {
                activeMaintenanceTask = nil
                if !completedNormally {
                    maintenanceStage = .idle
                    if phase.isBusy { phase = .idle }
                }
            }
        }

        let actionTitle = CNL10n.string(action.displayName)
        maintenanceStage = .diagnosing(action)
        phase = .scanning(CNL10n.format("正在只读检查%@…", actionTitle))
        let evidence = demoMode
            ? demoMaintenanceEvidence(action)
            : await maintenanceEvidenceSnapshot(action, sampleCPUWindowMilliseconds: 180)
        guard isMaintenanceActive(token) else { return }

        maintenanceEvidence[action] = evidence
        maintenanceStage = .ready(evidence)
        phase = .idle
        completedNormally = true
    }

    func diagnoseAllMaintenance(operationToken: UUID? = nil) async {
        let token: UUID
        if let operationToken {
            guard maintenanceTokenLock.isCurrent(operationToken) else { return }
            token = operationToken
        } else {
            guard !isWorking, !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
            token = maintenanceTokenLock.begin()
        }
        var completedNormally = false
        defer {
            if maintenanceTokenLock.finish(token: token) {
                activeMaintenanceTask = nil
                if !completedNormally {
                    maintenanceStage = .idle
                    if phase.isBusy { phase = .idle }
                }
            }
        }

        phase = .scanning(CNL10n.string("正在对全部维护项执行只读诊断…"))
        var collectedEvidences: [MaintenanceEvidence] = []
        if demoMode {
            for action in MaintenanceAction.allCases {
                guard isMaintenanceActive(token) else { return }
                maintenanceStage = .diagnosing(action)
                let evidence = demoMaintenanceEvidence(action)
                maintenanceEvidence[action] = evidence
                collectedEvidences.append(evidence)
            }
        } else {
            maintenanceStage = .diagnosing(.quickLook)
            let snapshot = await Task.detached(priority: .userInitiated) {
                MaintenanceNativeProbe.capture(sampleCPUWindowMilliseconds: 180)
            }.value
            guard isMaintenanceActive(token) else { return }
            for action in MaintenanceAction.allCases {
                let evidence = MaintenanceDiagnosticPolicy.assess(
                    action: action,
                    nativeSnapshot: snapshot
                )
                maintenanceEvidence[action] = evidence
                collectedEvidences.append(evidence)
            }
        }
        guard isMaintenanceActive(token) else { return }
        if let first = MaintenanceAction.allCases.first, let evidence = maintenanceEvidence[first] {
            maintenanceStage = .ready(evidence)
        } else {
            maintenanceStage = .idle
        }
        let summary = MaintenanceBatchDiagnosticSummary.summarize(collectedEvidences)
        switch summary.outcome {
        case .noAnomalyDetected:
            phase = .success(CNL10n.string("已完成全部只读诊断，未发现明显异常"))
        case .uncertainOnly(let uncertainCount):
            phase = .warning(CNL10n.format("已完成全部只读诊断，%d 项无法确认", uncertainCount))
        case .anomalyDetected(let anomalyCount, let uncertainCount):
            if uncertainCount > 0 {
                phase = .warning(
                    CNL10n.format("已完成全部诊断，发现 %d 项异常，%d 项无法确认", anomalyCount, uncertainCount)
                )
            } else {
                phase = .warning(CNL10n.format("已完成全部诊断，发现 %d 项异常", anomalyCount))
            }
        }
        completedNormally = true
    }

    func runMaintenance(
        _ action: MaintenanceAction,
        operationToken: UUID? = nil
    ) async {
        let token: UUID
        if let operationToken {
            guard maintenanceTokenLock.isCurrent(operationToken) else { return }
            token = operationToken
        } else {
            guard !isWorking, !maintenanceIsBusy, maintenanceTokenLock.activeToken == nil else { return }
            token = maintenanceTokenLock.begin()
        }
        var completedNormally = false
        defer {
            if maintenanceTokenLock.finish(token: token) {
                activeMaintenanceTask = nil
                if !completedNormally {
                    maintenanceStage = .idle
                    if phase.isBusy { phase = .idle }
                }
            }
        }

        let startedAt = Date()
        let actionTitle = CNL10n.string(action.displayName)
        maintenanceStage = .diagnosing(action)
        phase = .scanning(CNL10n.format("执行前正在重新检查%@…", actionTitle))
        let before = demoMode
            ? demoMaintenanceEvidence(action)
            : await maintenanceEvidenceSnapshot(action, sampleCPUWindowMilliseconds: 120)
        guard isMaintenanceActive(token) else { return }
        maintenanceEvidence[action] = before

        maintenanceStage = .executing(action)
        phase = .executing(CNL10n.format("正在%@…", actionTitle))
        let steps = MaintenanceExecutionPlanner.plan(action: action, before: before)
        let renderedCommands = steps.map(\.renderedCommand).joined(separator: " && ")
        var commandSucceeded = false
        var commandOutputParts: [String] = []

        if demoMode {
            commandSucceeded = true
            commandOutputParts.append(CNL10n.string("演示模式没有运行系统命令。"))
        } else if steps.isEmpty {
            commandSucceeded = false
            commandOutputParts.append(CNL10n.string("没有可用的安全执行命令。"))
        } else {
            var allStepsSucceeded = true
            for step in steps {
                guard isMaintenanceActive(token) else { return }
                do {
                    let result = try await commandRunner.runChecked(
                        executable: step.executable,
                        arguments: step.arguments,
                        timeout: 15
                    )
                    let trimmed = (result.standardOutput + result.standardError)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        commandOutputParts.append(trimmed)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    allStepsSucceeded = false
                    commandOutputParts.append("\(step.renderedCommand): \(error.localizedDescription)")
                }
            }
            commandSucceeded = allStepsSucceeded
        }

        guard isMaintenanceActive(token) else { return }

        maintenanceStage = .verifying(action)
        phase = .scanning(CNL10n.format("正在复核%@是否恢复…", actionTitle))
        let after = if demoMode {
            demoMaintenanceEvidence(action, afterExecution: true)
        } else {
            await maintenancePostflight(action, before: before, operationToken: token)
        }
        guard isMaintenanceActive(token) else { return }
        maintenanceEvidence[action] = after

        if !demoMode && (action == .menuBar || action == .dock) {
            reconcileOwnUIHostingAfterSystemReload(action: action)
        }

        let record = MaintenanceDiagnosticPolicy.verify(
            action: action,
            startedAt: startedAt,
            before: before,
            after: after,
            commandSucceeded: commandSucceeded,
            commandSummary: renderedCommands.isEmpty ? nil : renderedCommands
        )
        maintenanceHistory.insert(record, at: 0)
        maintenanceHistory = Array(maintenanceHistory.prefix(MaintenanceHistoryPersistence.maximumRecords))
        saveMaintenanceHistory()
        maintenanceStage = .finished(record)

        let activityOutcome: ActivityEntry.Outcome = switch record.outcome {
        case .verifiedRecovered, .basicVerificationPassed: .success
        case .inconclusive: .partial
        case .notRecovered, .commandFailed: .failed
        }
        let localizedOutcomeTitle = CNL10n.string(record.outcome.title)
        phase = activityOutcome == .success
            ? .success(localizedOutcomeTitle)
            : .failed(localizedOutcomeTitle)

        let commandDetail = commandOutputParts.joined(separator: "\n")
        lastTechnicalDetail = technicalDetailText(
            for: record,
            commandDetail: commandDetail
        )
        addActivity(
            title: action.displayName,
            detail: record.summary,
            outcome: activityOutcome,
            affectedItems: commandSucceeded ? 1 : 0
        )
        completedNormally = true
    }

    func technicalDetailText(
        for record: MaintenanceRunRecord,
        commandDetail: String = ""
    ) -> String {
        let beforePIDs = record.before.pidSummary(emptyLabel: CNL10n.string("无进程"))
        let afterPIDs = record.after.pidSummary(emptyLabel: CNL10n.string("无进程"))
        let commandLine = record.commandSummary
            ?? ([record.action.executable.path] + record.action.arguments).joined(separator: " ")
        return [
            CNL10n.format("执行前：%@", CNL10n.maintenanceText(record.before.headline)),
            CNL10n.format("执行前进程：%@", beforePIDs),
            record.commandSucceeded
                ? CNL10n.format("命令已返回成功：%@", commandLine)
                : CNL10n.format("命令未成功：%@", commandDetail.isEmpty ? commandLine : commandDetail),
            CNL10n.format("执行后：%@", CNL10n.maintenanceText(record.after.headline)),
            CNL10n.format("执行后进程：%@", afterPIDs),
            CNL10n.maintenanceText(record.summary),
            CNL10n.format("恢复建议：%@", CNL10n.string(record.action.recovery)),
            commandDetail.isEmpty || !record.commandSucceeded ? nil : commandDetail
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }

    private func reconcileOwnUIHostingAfterSystemReload(action: MaintenanceAction) {
        NotificationCenter.default.post(
            name: .cleanNestSystemUIReloaded,
            object: action.rawValue
        )
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            NotificationCenter.default.post(
                name: .cleanNestSystemUIReloaded,
                object: action.rawValue
            )
        }
    }

    func maintenancePostflight(
        _ action: MaintenanceAction,
        before: MaintenanceEvidence,
        operationToken: UUID? = nil
    ) async -> MaintenanceEvidence {
        let stillActive: () -> Bool = {
            if let operationToken {
                return self.isMaintenanceActive(operationToken)
            }
            return !Task.isCancelled
        }

        if action == .quickLook {
            try? await Task.sleep(for: .milliseconds(300))
            guard stillActive() else { return before }
            return await maintenanceEvidenceSnapshot(action, sampleCPUWindowMilliseconds: 0)
        }

        var latest = await maintenanceEvidenceSnapshot(action, sampleCPUWindowMilliseconds: 0)
        for attempt in 0..<18 {
            guard stillActive() else { return latest }
            let assessments = MaintenanceDiagnosticPolicy.perTargetRecoveryAssessments(
                action: action,
                before: before,
                after: latest
            )
            if latest.state == .noAnomalyDetected,
               !assessments.isEmpty,
               assessments.allSatisfy(\.isRecovered) {
                return latest
            }
            if attempt < 17 {
                try? await Task.sleep(for: .milliseconds(250))
                guard stillActive() else { return latest }
                latest = await maintenanceEvidenceSnapshot(action, sampleCPUWindowMilliseconds: 0)
            }
        }
        return latest
    }

    func maintenanceEvidenceSnapshot(
        _ action: MaintenanceAction,
        sampleCPUWindowMilliseconds: UInt64 = 150
    ) async -> MaintenanceEvidence {
        let snapshot = await Task.detached(priority: .userInitiated) {
            MaintenanceNativeProbe.capture(
                sampleCPUWindowMilliseconds: sampleCPUWindowMilliseconds
            )
        }.value
        return MaintenanceDiagnosticPolicy.assess(
            action: action,
            nativeSnapshot: snapshot
        )
    }

    func demoMaintenanceEvidence(
        _ action: MaintenanceAction,
        afterExecution: Bool = false
    ) -> MaintenanceEvidence {
        if action == .quickLook {
            return MaintenanceDiagnosticPolicy.assess(
                action: action,
                readOnlyProbeSucceeded: true
            )
        }
        if action == .menuBar {
            let basePID: Int32 = afterExecution ? 4202 : 4101
            let telemetry = [
                MaintenanceProcessTelemetry(
                    processName: "SystemUIServer",
                    pid: basePID,
                    physicalFootprintBytes: 42 * 1_024 * 1_024,
                    cpuPercent: 0.4
                ),
                MaintenanceProcessTelemetry(
                    processName: "ControlCenter",
                    pid: basePID + 1,
                    physicalFootprintBytes: 68 * 1_024 * 1_024,
                    cpuPercent: 0.7
                )
            ]
            return MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: telemetry.map(\.pid),
                readOnlyProbeSucceeded: true,
                processTelemetry: telemetry
            )
        }
        let targetName = action.targetProcessNames().first ?? action.displayName
        let pid: Int32 = afterExecution ? 4202 : 4101
        return MaintenanceDiagnosticPolicy.assess(
            action: action,
            processIDs: [pid],
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(
                    processName: targetName,
                    pid: pid,
                    physicalFootprintBytes: 96 * 1_024 * 1_024,
                    cpuPercent: 0.5
                )
            ]
        )
    }

    func loadMaintenanceHistory() {
        hasLoadedMaintenanceHistory = true
        do {
            maintenanceHistory = try MaintenanceHistoryPersistence.load(
                from: CleanNestDataPaths.maintenanceHistory()
            )
        } catch {
            maintenanceHistory = []
            lastTechnicalDetail = CNL10n.format(
                "最近维护证据无法读取，已保留空白记录：%@",
                error.localizedDescription
            )
        }
    }

    func saveMaintenanceHistory() {
        guard !demoMode else { return }
        do {
            try MaintenanceHistoryPersistence.save(
                maintenanceHistory,
                to: CleanNestDataPaths.maintenanceHistory()
            )
        } catch {
            lastTechnicalDetail = CNL10n.format(
                "最近维护证据无法保存：%@",
                error.localizedDescription
            )
        }
    }
}

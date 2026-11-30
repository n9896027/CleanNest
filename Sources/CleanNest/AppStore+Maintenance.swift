import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    func diagnoseMaintenance(_ action: MaintenanceAction) async {
        guard !isWorking else { return }
        maintenanceStage = .diagnosing(action)
        phase = .scanning(CNL10n.format("正在只读检查%@…", String(describing: action.rawValue)))
        let evidence = demoMode
            ? demoMaintenanceEvidence(action)
            : await maintenanceEvidenceSnapshot(action)
        maintenanceEvidence[action] = evidence
        maintenanceStage = .ready(evidence)
        phase = .idle
    }

    func diagnoseAllMaintenance() async {
        guard !isWorking else { return }
        phase = .scanning("正在对全部维护项执行只读诊断…")
        var anomalyCount = 0
        for action in MaintenanceAction.allCases {
            maintenanceStage = .diagnosing(action)
            let evidence = demoMode
                ? demoMaintenanceEvidence(action)
                : await maintenanceEvidenceSnapshot(action)
            maintenanceEvidence[action] = evidence
            if evidence.state == .anomalyDetected {
                anomalyCount += 1
            }
        }
        if let first = MaintenanceAction.allCases.first, let evidence = maintenanceEvidence[first] {
            maintenanceStage = .ready(evidence)
        }
        phase = anomalyCount > 0
            ? .success(CNL10n.format("已完成全部诊断，发现 %d 项异常", anomalyCount))
            : .success("已完成全部只读诊断，未发现明显异常")
    }

    func runMaintenance(_ action: MaintenanceAction) async {
        guard !isWorking else { return }
        let startedAt = Date()
        maintenanceStage = .diagnosing(action)
        phase = .scanning(CNL10n.format("执行前正在重新检查%@…", String(describing: action.rawValue)))
        let before = demoMode
            ? demoMaintenanceEvidence(action)
            : await maintenanceEvidenceSnapshot(action)
        maintenanceEvidence[action] = before

        maintenanceStage = .executing(action)
        phase = .executing(CNL10n.format("正在%@…", String(describing: action.rawValue)))
        var commandSucceeded = false
        var commandDetail = ""

        if demoMode {
            commandSucceeded = true
            commandDetail = "演示模式没有运行系统命令。"
        } else {
            do {
                let result = try await commandRunner.runChecked(
                    executable: action.executable,
                    arguments: action.arguments,
                    timeout: 15
                )
                commandSucceeded = true
                commandDetail = (result.standardOutput + result.standardError)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                commandDetail = error.localizedDescription
            }
        }

        maintenanceStage = .verifying(action)
        phase = .scanning(CNL10n.format("正在复核%@是否恢复…", String(describing: action.rawValue)))
        let after = if demoMode {
            demoMaintenanceEvidence(action, afterExecution: true)
        } else {
            await maintenancePostflight(action, before: before)
        }
        maintenanceEvidence[action] = after

        let record = MaintenanceDiagnosticPolicy.verify(
            action: action,
            startedAt: startedAt,
            before: before,
            after: after,
            commandSucceeded: commandSucceeded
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
        phase = activityOutcome == .success
            ? .success(record.outcome.title)
            : .failed(record.outcome.title)
        lastTechnicalDetail = [
            CNL10n.format("执行前：%@", String(describing: before.headline)),
            commandSucceeded
                ? CNL10n.format("命令已返回成功：%@ %@", String(describing: action.executable.path), String(describing: action.arguments.joined(separator: " ")))
                : CNL10n.format("命令未成功：%@", String(describing: commandDetail)),
            CNL10n.format("执行后：%@", String(describing: after.headline)),
            record.summary,
            commandDetail.isEmpty || !commandSucceeded ? nil : commandDetail
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
        addActivity(
            title: action.rawValue,
            detail: record.summary,
            outcome: activityOutcome,
            affectedItems: commandSucceeded ? 1 : 0
        )
    }

    func maintenancePostflight(
        _ action: MaintenanceAction,
        before: MaintenanceEvidence
    ) async -> MaintenanceEvidence {
        if action == .quickLook {
            try? await Task.sleep(for: .milliseconds(300))
            return await maintenanceEvidenceSnapshot(action)
        }

        var latest = await maintenanceEvidenceSnapshot(action)
        for attempt in 0..<15 {
            if !Set(latest.processIDs).subtracting(Set(before.processIDs)).isEmpty {
                return latest
            }
            if attempt < 14 {
                try? await Task.sleep(for: .milliseconds(250))
                latest = await maintenanceEvidenceSnapshot(action)
            }
        }
        return latest
    }

    func maintenanceEvidenceSnapshot(_ action: MaintenanceAction) async -> MaintenanceEvidence {
        if action == .quickLook {
            do {
                let result = try await commandRunner.run(
                    executable: URL(fileURLWithPath: "/usr/bin/qlmanage"),
                    arguments: ["-m"],
                    timeout: 5
                )
                return MaintenanceDiagnosticPolicy.assess(
                    action: action,
                    readOnlyProbeSucceeded: result.exitCode == 0
                )
            } catch {
                return MaintenanceDiagnosticPolicy.assess(
                    action: action,
                    readOnlyProbeSucceeded: nil
                )
            }
        }

        guard let processName = action.verificationProcessName else {
            return MaintenanceDiagnosticPolicy.assess(
                action: action,
                readOnlyProbeSucceeded: nil
            )
        }
        do {
            let result = try await commandRunner.run(
                executable: URL(fileURLWithPath: "/usr/bin/pgrep"),
                arguments: ["-U", String(getuid()), "-x", processName],
                timeout: 2
            )
            let processIDs = result.standardOutput
                .split(whereSeparator: \.isNewline)
                .compactMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: processIDs,
                readOnlyProbeSucceeded: result.exitCode == 0 || result.exitCode == 1
            )
        } catch {
            return MaintenanceDiagnosticPolicy.assess(
                action: action,
                readOnlyProbeSucceeded: nil
            )
        }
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
        return MaintenanceDiagnosticPolicy.assess(
            action: action,
            processIDs: [afterExecution ? 4202 : 4101],
            readOnlyProbeSucceeded: true
        )
    }

    func loadMaintenanceHistory() {
        do {
            maintenanceHistory = try MaintenanceHistoryPersistence.load(
                from: CleanNestDataPaths.maintenanceHistory()
            )
        } catch {
            maintenanceHistory = []
            lastTechnicalDetail = CNL10n.format("最近维护证据无法读取，已保留空白记录：%@", String(describing: error.localizedDescription))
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
            lastTechnicalDetail = CNL10n.format("最近维护证据无法保存：%@", String(describing: error.localizedDescription))
        }
    }
}

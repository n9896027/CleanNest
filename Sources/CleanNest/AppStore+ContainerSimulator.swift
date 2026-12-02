import AppKit
import Foundation
import CleanNestCore
import CleanNestMutation

@MainActor
extension AppStore {
    func refreshContainerSimulatorGovernance() async {
        if demoMode {
            if containerSimulatorSnapshot == nil {
                seedDemoData()
            }
            return
        }

        let requestID = UUID()
        containerSimulatorRefreshID = requestID
        containerSimulatorIsScanning = true

        let snapshot = await ContainerSimulatorAuditor().audit()
        guard containerSimulatorRefreshID == requestID else { return }

        containerSimulatorSnapshot = snapshot
        containerSimulatorIsScanning = false
    }

    func requestContainerSimulatorAction(_ action: ContainerSimulatorActionKind) {
        guard containerSimulatorRunningAction == nil else { return }
        containerSimulatorPendingAction = action
    }

    func cancelContainerSimulatorAction() {
        containerSimulatorPendingAction = nil
    }

    func confirmContainerSimulatorAction(_ action: ContainerSimulatorActionKind) async {
        containerSimulatorPendingAction = nil
        guard containerSimulatorRunningAction == nil else { return }

        if demoMode {
            containerSimulatorMessage = CNL10n.format(
                "演示模式：已模拟执行「%@」，本机容器与模拟器未做任何修改。",
                CNL10n.string(action.title)
            )
            containerSimulatorMessageIsWarning = false
            return
        }

        containerSimulatorRunningAction = action
        containerSimulatorMessage = nil
        containerSimulatorMessageIsWarning = false

        let estimatedBefore = containerSimulatorSnapshot?.estimatedBytes(for: action) ?? 0
        do {
            let outcome = try await ContainerSimulatorMutator().execute(action)
            refreshDiskCapacity()
            await refreshContainerSimulatorGovernance()

            let effectiveBytes = max(outcome.measuredFreedBytes, estimatedBefore)
            let affectedCount = max(1, outcome.trashedItemCount)
            recordActivityEntry(
                ActivityEntry(
                    title: CNL10n.string(action.title),
                    detail: outcome.summary,
                    outcome: .success,
                    affectedItems: affectedCount,
                    bytes: effectiveBytes,
                    category: .cleanup
                )
            )
            containerSimulatorMessage = outcome.summary
            containerSimulatorMessageIsWarning = false
        } catch {
            let errText = error.localizedDescription
            recordActivityEntry(
                ActivityEntry(
                    title: CNL10n.string(action.title),
                    detail: errText,
                    outcome: .failed,
                    affectedItems: 0,
                    bytes: 0,
                    category: .cleanup
                )
            )
            containerSimulatorMessage = errText
            containerSimulatorMessageIsWarning = true
        }

        containerSimulatorRunningAction = nil
    }

    func revealContainerOrSimulatorPath(_ rawPath: String) {
        guard !demoMode else { return }
        let expanded: String
        if rawPath == "~" {
            expanded = FileManager.default.homeDirectoryForCurrentUser.path
        } else if rawPath.hasPrefix("~/") {
            expanded = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(String(rawPath.dropFirst(2)))
                .path
        } else {
            expanded = rawPath
        }
        let url = URL(fileURLWithPath: expanded)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

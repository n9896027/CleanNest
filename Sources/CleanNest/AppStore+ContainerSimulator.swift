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
        if spaceAdvisorReport != nil {
            recomputeSpaceSavingAdvisorReport()
        }
    }

    func requestContainerSimulatorAction(_ action: ContainerSimulatorActionKind) {
        guard containerSimulatorRunningAction == nil, !containerSimulatorIsRunningTargetedAction else { return }
        containerSimulatorPendingAction = action
    }

    func cancelContainerSimulatorAction() {
        containerSimulatorPendingAction = nil
    }

    func confirmContainerSimulatorAction(_ action: ContainerSimulatorActionKind) async {
        containerSimulatorPendingAction = nil
        guard containerSimulatorRunningAction == nil, !containerSimulatorIsRunningTargetedAction else { return }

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
        recomputeSpaceSavingAdvisorReport()
    }

    @discardableResult
    func performShutdownBootedSimulators() async -> Result<ContainerTargetedMutationOutcome, Error> {
        if demoMode {
            let outcome = ContainerTargetedMutationOutcome(
                title: CNL10n.string("关闭后台虚拟手机"),
                freeBytesBefore: 0,
                freeBytesAfter: 0,
                summary: CNL10n.string("演示模式：已模拟关闭后台虚拟手机模拟器。")
            )
            containerSimulatorMessage = outcome.summary
            containerSimulatorMessageIsWarning = false
            return .success(outcome)
        }
        guard !containerSimulatorIsRunningTargetedAction else {
            return .failure(ContainerSimulatorMutationError.activeWorkloadLocked(CNL10n.string("另一项容器或模拟器治理动作正在执行中。")))
        }
        containerSimulatorIsRunningTargetedAction = true
        defer {
            containerSimulatorIsRunningTargetedAction = false
            recomputeSpaceSavingAdvisorReport()
        }

        do {
            let outcome = try await ContainerSimulatorMutator().shutdownBootedSimulators()
            await refreshContainerSimulatorGovernance()
            refreshDiskCapacity()
            recordActivityEntry(
                ActivityEntry(
                    title: outcome.title,
                    detail: outcome.summary,
                    outcome: .success,
                    affectedItems: 1,
                    bytes: 0,
                    category: .other
                )
            )
            containerSimulatorMessage = outcome.summary
            containerSimulatorMessageIsWarning = false
            return .success(outcome)
        } catch {
            let errText = error.localizedDescription
            containerSimulatorMessage = errText
            containerSimulatorMessageIsWarning = true
            return .failure(error)
        }
    }

    @discardableResult
    func performDeleteSimulatorRuntime(
        id: String,
        displayName: String,
        allowShutdownBooted: Bool
    ) async -> Result<ContainerTargetedMutationOutcome, Error> {
        if demoMode {
            let outcome = ContainerTargetedMutationOutcome(
                title: CNL10n.format("移除 Xcode 虚拟手机系统 %@", displayName),
                freeBytesBefore: 0,
                freeBytesAfter: 0,
                summary: CNL10n.format("演示模式：已模拟移除 %@ 虚拟手机系统镜像，本机未做修改。", displayName)
            )
            containerSimulatorMessage = outcome.summary
            containerSimulatorMessageIsWarning = false
            return .success(outcome)
        }
        guard !containerSimulatorIsRunningTargetedAction else {
            return .failure(ContainerSimulatorMutationError.activeWorkloadLocked(CNL10n.string("另一项容器或模拟器治理动作正在执行中。")))
        }
        containerSimulatorIsRunningTargetedAction = true
        defer {
            containerSimulatorIsRunningTargetedAction = false
            recomputeSpaceSavingAdvisorReport()
        }

        do {
            let outcome = try await ContainerSimulatorMutator().deleteSimulatorRuntime(
                id: id,
                displayName: displayName,
                allowShutdownBooted: allowShutdownBooted
            )
            refreshDiskCapacity()
            await refreshContainerSimulatorGovernance()
            await refreshNativeDeveloperStorage()
            let recordedBytes = max(outcome.measuredFreedBytes, outcome.estimatedBytes)
            recordActivityEntry(
                ActivityEntry(
                    title: outcome.title,
                    detail: outcome.summary,
                    outcome: .success,
                    affectedItems: 1,
                    bytes: recordedBytes,
                    category: .cleanup
                )
            )
            containerSimulatorMessage = outcome.summary
            containerSimulatorMessageIsWarning = false
            return .success(outcome)
        } catch {
            let errText = error.localizedDescription
            recordActivityEntry(
                ActivityEntry(
                    title: CNL10n.format("移除 Xcode 虚拟手机系统 %@", displayName),
                    detail: errText,
                    outcome: .failed,
                    affectedItems: 0,
                    bytes: 0,
                    category: .cleanup
                )
            )
            containerSimulatorMessage = errText
            containerSimulatorMessageIsWarning = true
            return .failure(error)
        }
    }

    @discardableResult
    func performTrashStoppedVirtualDisk(
        engine: ContainerEngineKind
    ) async -> Result<ContainerTargetedMutationOutcome, Error> {
        if demoMode {
            let outcome = ContainerTargetedMutationOutcome(
                title: CNL10n.format("将 %@ 虚拟磁盘移入废纸篓", engine.displayName),
                freeBytesBefore: 0,
                freeBytesAfter: 0,
                summary: CNL10n.format("演示模式：已模拟将 %@ 虚拟磁盘移入废纸篓，本机未做修改。", engine.displayName)
            )
            containerSimulatorMessage = outcome.summary
            containerSimulatorMessageIsWarning = false
            return .success(outcome)
        }
        guard !containerSimulatorIsRunningTargetedAction else {
            return .failure(ContainerSimulatorMutationError.activeWorkloadLocked(CNL10n.string("另一项容器或模拟器治理动作正在执行中。")))
        }
        containerSimulatorIsRunningTargetedAction = true
        defer {
            containerSimulatorIsRunningTargetedAction = false
            recomputeSpaceSavingAdvisorReport()
        }

        do {
            let outcome = try await ContainerSimulatorMutator().trashStoppedVirtualDisk(engine: engine)
            refreshDiskCapacity()
            await refreshContainerSimulatorGovernance()
            let recordedBytes = max(outcome.measuredFreedBytes, outcome.estimatedBytes)
            recordActivityEntry(
                ActivityEntry(
                    title: outcome.title,
                    detail: outcome.summary,
                    outcome: .success,
                    affectedItems: 1,
                    bytes: recordedBytes,
                    category: .cleanup
                )
            )
            containerSimulatorMessage = outcome.summary
            containerSimulatorMessageIsWarning = false
            return .success(outcome)
        } catch {
            let errText = error.localizedDescription
            recordActivityEntry(
                ActivityEntry(
                    title: CNL10n.format("将 %@ 虚拟磁盘移入废纸篓", engine.displayName),
                    detail: errText,
                    outcome: .failed,
                    affectedItems: 0,
                    bytes: 0,
                    category: .cleanup
                )
            )
            containerSimulatorMessage = errText
            containerSimulatorMessageIsWarning = true
            return .failure(error)
        }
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

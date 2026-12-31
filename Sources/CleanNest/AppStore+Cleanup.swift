import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    func scanCleanup() async {
        guard !demoMode else { return }
        await prepareEvolutionMemory()
        guard !isWorking, activeCleanupScanTask == nil else { return }
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.performCleanupScan()
        }
        activeCleanupScanTask = task
        cleanupScanIsActive = true
        await task.value
        activeCleanupScanTask = nil
        cleanupScanIsActive = false
        if case .scanning = phase { phase = .idle }
    }

    func cancelCleanupScan() {
        cleanupScanRequest = nil
        cleanupStage = nil
        activeCleanupScanTask?.cancel()
        phase = .scanning("正在取消清理扫描…")
        lastTechnicalDetail = "本次独立扫描已取消；上一次完整结果保持不变。"
    }

    func performCleanupScan() async {
        await workspaceValidationTask?.value
        guard !Task.isCancelled else { return }
        invalidateCleanupAI()
        phase = .scanning("正在启动独立扫描服务…")
        let request = CleanupScannerRequest(
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
            includeApplicationCaches: includeApplicationCaches,
            includeMediaAndDuplicates: includeMediaAndDuplicates,
            developerMode: developerMode,
            workspaceRoots: optedInWorkspaceRoots,
            projectArtifactMinimumInactiveDays: projectArtifactMinimumInactiveDays
        )
        cleanupScanRequest = request.requestID
        let total = request.workspaceRoots.isEmpty ? 2 : 3
        cleanupStage = CleanupStage(request: request.requestID, finished: 0, total: total, examined: 0)
        defer {
            if cleanupScanRequest == request.requestID {
                cleanupScanRequest = nil
                if cleanupStage?.finished != total { cleanupStage = nil }
            }
        }
        do {
            let response = try await scannerServiceClient.scanCleanup(request) { [weak self] progress in
                await self?.acceptCleanupStage(progress)
            }
            try Task.checkCancellation()
            guard cleanupScanRequest == request.requestID, response.requestID == request.requestID,
                  response.session.requestID == request.requestID else {
                throw ScannerServiceClientError.invalidResponse
            }
            cleanupStage = CleanupStage(request: request.requestID, finished: total, total: total,
                                        examined: response.session.examinedFileCount)
            cleanupScanRequest = nil
            cleanupCandidates = response.candidates
            cleanupProtectedHotArtifacts = response.protectedHotArtifacts
            cleanupPreflightSkippedMessage = nil
            cleanupReviewItems = []
            cleanupReviewRetryingID = nil
            cleanupScanInsights = response.insights
            cleanupScanSession = response.session
            cleanupScanIncludedMediaAndDuplicates = includeMediaAndDuplicates
            cleanupScanIncludedApplicationCaches = includeApplicationCaches
            cleanupScanWorkspaceRoots = request.workspaceRoots
            cleanupScanProjectArtifactInactiveDays = projectArtifactMinimumInactiveDays
            selectedCleanupIDs = Set(response.candidates.filter {
                $0.isRecommended && $0.isSelectableInCleanupUI
            }.map(\.id))
            cleanupHasScanned = true
            cleanupScanCompletedAt = response.session.completedAt
            await refreshMountedInstallerVolumes(reportFailure: true)
            persistCleanupPreview()
            if spaceAdvisorReport != nil {
                recomputeSpaceSavingAdvisorReport()
            } else {
                scheduleWidgetSnapshotSync()
            }
            lastTechnicalDetail = CNL10n.format("独立扫描服务已完成 %@ 项结果，耗时 %@ 秒；高成本文件遍历未在 CleanNest 主进程内执行。", String(describing: response.candidates.count), String(describing: String(format: "%.2f", response.elapsedSeconds)))
            phase = .idle
        } catch is CancellationError {
            phase = .idle
            lastTechnicalDetail = "清理扫描已取消；上一次完整结果保持不变。"
        } catch {
            phase = .failed("清理扫描没有完成")
            lastTechnicalDetail = error.localizedDescription
        }
    }

    func acceptCleanupStage(_ progress: ScannerServiceProgress) {
        guard progress.operation == .cleanup, progress.requestID == cleanupScanRequest,
              let current = cleanupStage, current.request == progress.requestID else { return }
        let completed: Int
        switch progress.stage {
        case .preparing, .cleanupCaches: completed = 0
        case .cleanupPersonalFiles: completed = 1
        case .cleanupWorkspaceArtifacts: completed = 2
        default: return // Only a validated response completes a scan.
        }
        guard completed >= current.finished, completed < current.total else { return }
        let stage = CleanupStage(request: progress.requestID, finished: completed, total: current.total,
                                 examined: max(progress.scannedCount, current.examined))
        if stage != current { cleanupStage = stage }
        applyScannerProgress(progress)
    }

    func toggleCleanup(_ candidate: CleanupCandidate) {
        applyCleanupSelection(.invert, candidates: [candidate])
    }

    func selectAllCleanup() {
        applyCleanupSelection(.selectAll, candidates: cleanupCandidates)
    }

    func setCleanupSelection(_ candidates: [CleanupCandidate], selected: Bool) {
        applyCleanupSelection(selected ? .selectAll : .clear, candidates: candidates)
    }

    func invertCleanupSelection(_ candidates: [CleanupCandidate]) {
        applyCleanupSelection(.invert, candidates: candidates)
    }

    func clearCleanupSelection() {
        applyCleanupSelection(.clear, candidates: cleanupCandidates)
    }

    func applyCleanupSelection(
        _ action: CleanupBatchSelectionAction,
        candidates: [CleanupCandidate]
    ) {
        selectedCleanupIDs = CleanupSelectionPolicy.applying(
            action,
            candidates: candidates,
            to: selectedCleanupIDs
        )
    }

    func refreshMountedInstallerVolumes(reportFailure: Bool = false) async {
        guard !demoMode else {
            mountedInstallerVolumes = []
            return
        }
        do {
            mountedInstallerVolumes = try await MountedInstallerProbe().discover(using: commandRunner)
            mountedInstallerMessage = nil
            mountedInstallerMessageIsWarning = false
        } catch {
            mountedInstallerVolumes = []
            if reportFailure {
                mountedInstallerMessage = CNL10n.format(
                    "已完成文件扫描，但没有读到已挂载的安装介质：%@",
                    error.localizedDescription
                )
                mountedInstallerMessageIsWarning = true
                lastTechnicalDetail += CNL10n.format("\n挂载安装介质检测：%@", String(describing: error.localizedDescription))
            }
        }
    }

    func ejectMountedInstaller(_ candidate: MountedInstallerVolume) async {
        guard !demoMode, ejectingMountedInstallerID == nil else { return }
        ejectingMountedInstallerID = candidate.id
        mountedInstallerMessage = nil
        mountedInstallerMessageIsWarning = false
        phase = .executing(CNL10n.format("正在安全推出 %@…", candidate.displayName))
        defer { ejectingMountedInstallerID = nil }

        do {
            let liveVolumes = try await MountedInstallerProbe().discover(using: commandRunner)
            guard let live = liveVolumes.first(where: {
                MountedInstallerProbe.hasSameLiveIdentity(candidate, $0)
            }) else {
                mountedInstallerVolumes = liveVolumes
                mountedInstallerMessage = CNL10n.string("挂载卷已经消失或身份发生变化，CleanNest 没有发送推出命令。")
                mountedInstallerMessageIsWarning = true
                phase = .failed(CNL10n.string("安装介质状态已变化"))
                return
            }
            guard MountedInstallerProbe.isSafeEjectTarget(live) else {
                mountedInstallerMessage = CNL10n.string("安全校验未通过：目标不是 /Volumes 下的当前用户磁盘映像。")
                mountedInstallerMessageIsWarning = true
                phase = .failed(CNL10n.string("没有推出安装介质"))
                return
            }

            let result = try await commandRunner.run(
                executable: MountedInstallerProbe.hdiutilURL,
                arguments: ["detach", live.mountURL.path],
                timeout: 20
            )
            guard result.exitCode == 0 else {
                let detail = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
                mountedInstallerVolumes = liveVolumes
                mountedInstallerMessage = detail.isEmpty
                    ? CNL10n.string("系统没有接受推出请求，可能仍有安装程序正在使用该卷。")
                    : CNL10n.format("未能推出：%@", detail)
                mountedInstallerMessageIsWarning = true
                phase = .failed(CNL10n.string("未能推出安装介质"))
                return
            }

            let remaining = try await MountedInstallerProbe().discover(using: commandRunner)
            mountedInstallerVolumes = remaining
            if remaining.contains(where: {
                MountedInstallerProbe.hasSameLiveIdentity(candidate, $0)
            }) {
                mountedInstallerMessage = CNL10n.string("系统返回成功，但该挂载卷仍然存在；请重新扫描后再试。")
                mountedInstallerMessageIsWarning = true
                phase = .failed(CNL10n.string("安装介质仍然存在"))
                return
            }

            mountedInstallerMessage = CNL10n.format(
                "已安全推出“%@”；没有删除或移动任何文件。",
                candidate.displayName
            )
            mountedInstallerMessageIsWarning = false
            phase = .success(CNL10n.format("已安全推出 %@", candidate.displayName))
        } catch is CancellationError {
            phase = .idle
        } catch {
            mountedInstallerMessage = CNL10n.format(
                "没有推出“%@”：%@",
                candidate.displayName,
                error.localizedDescription
            )
            mountedInstallerMessageIsWarning = true
            phase = .failed(CNL10n.string("未能推出安装介质"))
        }
    }

    func makeConfirmedCleanupPlan(
        for candidates: [CleanupCandidate],
        snapshotID: String = UUID().uuidString,
        now: Date = Date()
    ) -> ConfirmedExecutionPlan {
        let targets = candidates.map { candidate in
            ExecutionTargetDescriptor(
                id: candidate.id,
                displayName: candidate.name,
                sourceDomain: "cleanup",
                path: candidate.url.standardizedFileURL.path,
                consequence: .moveToTrash,
                estimatedBytes: candidate.allocatedBytes,
                recoveryPromise: "移入废纸篓，清空前可原位放回"
            )
        }
        return ConfirmedExecutionPlan(
            confirmedSnapshotID: snapshotID,
            createdAt: now,
            expiresAt: now.addingTimeInterval(900),
            targets: targets,
            protectedExclusions: [],
            allowsMixedConsequences: false
        )
    }

    @discardableResult
    func prepareCleanupConfirmationPlan(now: Date = Date()) -> ConfirmedExecutionPlan? {
        spaceSelectionCoordinator.setManualSelection(selectedCleanupIDs)
        let currentIDs = Set(cleanupCandidates.map(\.id))
        let effectiveIDs = selectedCleanupIDs.intersection(currentIDs)
        let requestedSelection = cleanupCandidates.filter {
            effectiveIDs.contains($0.id) && $0.isSelectableInCleanupUI
        }
        guard !requestedSelection.isEmpty else {
            pendingCleanupConfirmationPlan = nil
            return nil
        }
        let plan = makeConfirmedCleanupPlan(for: requestedSelection, now: now)
        pendingCleanupConfirmationPlan = plan
        return plan
    }

    func cancelCleanupConfirmationPlan() {
        pendingCleanupConfirmationPlan = nil
    }

    func trashSelectedCleanup() async {
        guard !demoMode else {
            pendingCleanupConfirmationPlan = nil
            phase = .success("演示模式不会更改任何文件")
            return
        }
        guard !cleanupScanIsActive, !isWorking else { return }
        spaceSelectionCoordinator.setManualSelection(selectedCleanupIDs)
        let currentIDs = Set(cleanupCandidates.map(\.id))
        let effectiveIDs = selectedCleanupIDs.intersection(currentIDs)
        let requestedSelection = cleanupCandidates.filter {
            effectiveIDs.contains($0.id) && $0.isSelectableInCleanupUI
        }
        guard !requestedSelection.isEmpty else {
            pendingCleanupConfirmationPlan = nil
            return
        }

        // Fail-closed: execution must authorize against the plan frozen when the confirmation dialog opened.
        let frozenPlan = pendingCleanupConfirmationPlan
        pendingCleanupConfirmationPlan = nil
        guard let frozenPlan else {
            let message = CNL10n.string("缺少确认弹窗冻结快照，已中止执行，请重新打开确认面板复核。")
            phase = .failed(message)
            lastTechnicalDetail = message
            return
        }

        guard Set(frozenPlan.targets) == Set(makeConfirmedCleanupPlan(for: requestedSelection).targets),
              frozenPlan.targets.count == requestedSelection.count else {
            phase = .failed(CNL10n.string("清理范围已变化，请重新确认。"))
            return
        }
        _ = await executeConfirmedCleanup(
            candidates: requestedSelection,
            plan: frozenPlan,
            requestedTargetIDs: requestedSelection.map(\.id),
            confirmed: true,
            preserveManualSelection: false
        )
    }

    @discardableResult
    func executeConfirmedCleanup(
        candidates: [CleanupCandidate],
        plan: ConfirmedExecutionPlan,
        requestedTargetIDs: [String],
        confirmed: Bool,
        preserveManualSelection: Bool,
        now: Date = Date()
    ) async -> ExecutionBatchReceipt? {
        guard !demoMode else {
            phase = .success("演示模式不会更改任何文件")
            return nil
        }

        let authorizedTargets: [ExecutionTargetDescriptor]
        do {
            authorizedTargets = try plan.authorizeExecution(
                requestedTargetIDs: requestedTargetIDs,
                confirmed: confirmed,
                now: now
            )
        } catch {
            phase = .failed(error.localizedDescription)
            lastTechnicalDetail = error.localizedDescription
            return nil
        }
        guard !authorizedTargets.isEmpty else {
            return ExecutionBatchReceipt(planID: plan.id, items: [], ledgerPersisted: true)
        }

        let authorizedIDs = Set(authorizedTargets.map(\.id))
        let requestedSelection = candidates.filter {
            authorizedIDs.contains($0.id) && $0.isSelectableInCleanupUI
        }
        guard requestedSelection.count == authorizedIDs.count else {
            let guardError = ExecutionPlanGuardError.targetOutsideConfirmedSnapshot("selection-mismatch")
            phase = .failed(guardError.localizedDescription)
            lastTechnicalDetail = guardError.localizedDescription
            return nil
        }
        lastConfirmedExecutionPlan = plan

        cleanupPreflightSkippedMessage = nil
        phase = .executing("正在复核所选项目活跃度…")
        let partition = await CleanupActivityPreflight.partitionForExecution(
            candidates: requestedSelection
        )
        if !partition.skippedProjectArtifacts.isEmpty {
            let skippedIDs = Set(partition.skippedProjectArtifacts.map(\.candidate.id))
            if !preserveManualSelection {
                selectedCleanupIDs.subtract(skippedIDs)
                spaceSelectionCoordinator.setManualSelection(selectedCleanupIDs)
            }
            let skippedNames = partition.skippedProjectArtifacts
                .map(\.candidate.name)
                .joined(separator: "、")
            cleanupPreflightSkippedMessage = CNL10n.format(
                "这个项目刚刚有了新活动，已跳过：%@。请重新扫描以刷新最新活跃状态。",
                skippedNames
            )
            lastTechnicalDetail = partition.skippedProjectArtifacts
                .map { "\($0.candidate.name): \($0.message)" }
                .joined(separator: "\n")
        }

        let selected = partition.eligibleCandidates
        guard !selected.isEmpty else {
            phase = .failed(CNL10n.string("这个项目刚刚有了新活动，已跳过"))
            return nil
        }
        guard let execution = await beginCleanupExecution(candidates: selected) else { return nil }

        phase = .executing("正在把所选内容移到废纸篓…")
        let outcomes = await makeCleanupTrashService().trashCleanupCandidates(selected)
        let (completed, ledgerPersisted) = await completeCleanupExecution(execution, outcomes: outcomes)
        let succeededPaths = Set(completed.items.filter { $0.status == .movedToTrash }.map {
            $0.sourceURL.standardizedFileURL.path
        })
        let failedItems = completed.items.filter {
            $0.status == .failed || $0.status == .indeterminate || $0.status == .pending
        }
        let succeededCandidates = selected.filter {
            succeededPaths.contains($0.url.standardizedFileURL.path)
        }
        let trashedBytes = completed.movedBytes

        for candidate in succeededCandidates {
            evolutionMemory.recordCleanup(candidate, decision: .cleaned)
        }
        if !succeededCandidates.isEmpty { saveEvolutionMemory() }

        cleanupCandidates.removeAll { succeededPaths.contains($0.url.standardizedFileURL.path) }
        cleanupReviewItems = CleanupReviewItem.reconciling(
            current: cleanupReviewItems,
            candidates: cleanupCandidates,
            outcomes: outcomes
        )
        cleanupScanInsights = cleanupScanInsights.updatingCandidateCounts(from: cleanupCandidates)
        if preserveManualSelection {
            let remainingValidIDs = Set(cleanupCandidates.map(\.id))
            selectedCleanupIDs = selectedCleanupIDs.intersection(remainingValidIDs)
        } else {
            selectedCleanupIDs.subtract(selected.map(\.id))
        }
        spaceSelectionCoordinator.setManualSelection(selectedCleanupIDs)
        invalidateCleanupAI()
        let cleanupResult = CleanupActivityResult(
            candidateBytes: completed.candidateBytes,
            trashedBytes: trashedBytes,
            apfsFreeBytesDelta: completed.immediateAPFSFreeBytesDelta
        )
        persistCleanupPreview()
        if spaceAdvisorReport != nil {
            recomputeSpaceSavingAdvisorReport()
        } else {
            scheduleWidgetSnapshotSync()
        }

        let cleanupBatchReceipt = ExecutionBatchReceipt(
            from: completed,
            ledgerPersisted: ledgerPersisted
        )
        cleanupSkippedCount = partition.skippedProjectArtifacts.count
        lastExecutionBatchReceipt = cleanupBatchReceipt

        if cleanupBatchReceipt.status == .completed {
            phase = ledgerPersisted
                ? .success(CNL10n.format("已把 %@ 项移到废纸篓", String(describing: succeededPaths.count)))
                : .warning(CNL10n.format("已把 %@ 项移到废纸篓，但恢复账本未能保存", String(describing: succeededPaths.count)))
            let detailText = ledgerPersisted
                ? CNL10n.format(
                    "已将 %d 项（%@）移入废纸篓；可在清空前于清理页恢复。",
                    succeededPaths.count,
                    CleanNestFormatting.bytes(trashedBytes)
                )
                : CNL10n.format(
                    "已将 %d 项（%@）移入废纸篓；但恢复账本未能保存，无法承诺一键恢复，请直接前往废纸篓核对。",
                    succeededPaths.count,
                    CleanNestFormatting.bytes(trashedBytes)
                )
            addActivity(
                title: "清理空间",
                detail: detailText,
                outcome: ledgerPersisted ? cleanupBatchReceipt.activityOutcome : .partial,
                affectedItems: cleanupBatchReceipt.totalPlannedCount,
                bytes: trashedBytes,
                category: .cleanup,
                cleanupResult: cleanupResult,
                executionID: ledgerPersisted ? execution.id : nil
            )
        } else {
            let statusMessage = CNL10n.format(
                "已完成 %@ 项，%@ 项未成功",
                String(describing: succeededPaths.count),
                String(describing: failedItems.count)
            )
            phase = cleanupBatchReceipt.status == .failed ? .failed(statusMessage) : .warning(statusMessage)
            lastTechnicalDetail = failedItems.map {
                CNL10n.format("%@: %@", $0.sourceURL.path, $0.errorDescription ?? "未知错误")
            }.joined(separator: "\n")
            let partialDetail = ledgerPersisted
                ? CNL10n.format(
                    "共计划 %d 项，已将 %d 项（%@）移入废纸篓，另有 %d 项未通过复核或结果不确定。",
                    cleanupBatchReceipt.totalPlannedCount,
                    succeededPaths.count,
                    CleanNestFormatting.bytes(trashedBytes),
                    failedItems.count
                )
                : CNL10n.format(
                    "共计划 %d 项，已将 %d 项（%@）移入废纸篓，另有 %d 项未成功；且恢复账本未能保存，请直接前往废纸篓核对。",
                    cleanupBatchReceipt.totalPlannedCount,
                    succeededPaths.count,
                    CleanNestFormatting.bytes(trashedBytes),
                    failedItems.count
                )
            addActivity(
                title: "清理空间",
                detail: partialDetail,
                outcome: cleanupBatchReceipt.activityOutcome,
                affectedItems: cleanupBatchReceipt.totalPlannedCount,
                bytes: trashedBytes,
                category: .cleanup,
                cleanupResult: cleanupResult,
                executionID: ledgerPersisted ? execution.id : nil
            )
        }
        return cleanupBatchReceipt
    }

    func retryCleanupReview(_ item: CleanupReviewItem) async {
        guard !demoMode, item.action == .retry else { return }
        guard !isWorking, cleanupReviewRetryingID == nil else { return }
        guard let candidate = cleanupCandidates.first(where: {
            $0.id == item.id && $0.url.standardizedFileURL == item.candidate.url.standardizedFileURL
        }) else {
            phase = .failed("候选已不在本次扫描中，请重新扫描")
            return
        }

        cleanupReviewRetryingID = item.id
        defer { cleanupReviewRetryingID = nil }
        cleanupPreflightSkippedMessage = nil
        phase = .executing(CNL10n.format("正在重新复核“%@”…", candidate.name))
        let partition = await CleanupActivityPreflight.partitionForExecution(candidates: [candidate])
        if let skipped = partition.skippedProjectArtifacts.first {
            selectedCleanupIDs.remove(candidate.id)
            cleanupPreflightSkippedMessage = CNL10n.format(
                "这个项目刚刚有了新活动，已跳过：%@。请重新扫描以刷新最新活跃状态。",
                skipped.candidate.name
            )
            lastTechnicalDetail = skipped.message
            phase = .failed(CNL10n.string("这个项目刚刚有了新活动，已跳过"))
            return
        }
        guard !partition.eligibleCandidates.isEmpty else {
            phase = .failed(CNL10n.string("这个项目刚刚有了新活动，已跳过"))
            return
        }
        guard let execution = await beginCleanupExecution(candidates: partition.eligibleCandidates) else { return }
        let outcomes = await makeCleanupTrashService().trashCleanupCandidates(partition.eligibleCandidates)
        let (completed, ledgerPersisted) = await completeCleanupExecution(execution, outcomes: outcomes)
        cleanupSkippedCount = 0
        lastExecutionBatchReceipt = ExecutionBatchReceipt(from: completed, ledgerPersisted: ledgerPersisted)
        let ledgerItem = completed.items[0]

        cleanupReviewItems = CleanupReviewItem.reconciling(
            current: cleanupReviewItems,
            candidates: cleanupCandidates,
            outcomes: outcomes
        )
        guard ledgerItem.status == .movedToTrash else {
            guard ledgerPersisted else {
                warnUnrecordedCleanup(completed, title: "单项复核清理")
                return
            }
            phase = .failed(ledgerItem.errorDescription ?? "单项复核仍未通过，文件未移动")
            lastTechnicalDetail = ledgerItem.technicalDescription
                ?? CNL10n.format("%@: %@", candidate.url.path, ledgerItem.errorDescription ?? "未知错误")
            addActivity(
                title: "单项复核清理",
                detail: CNL10n.format("“%@”未能移动：%@", candidate.name, ledgerItem.errorDescription ?? "未知错误"),
                outcome: .failed,
                category: .cleanup,
                executionID: execution.id
            )
            return
        }

        evolutionMemory.recordCleanup(candidate, decision: .cleaned)
        saveEvolutionMemory()
        cleanupCandidates.removeAll { $0.id == candidate.id }
        cleanupScanInsights = cleanupScanInsights.updatingCandidateCounts(from: cleanupCandidates)
        selectedCleanupIDs.remove(candidate.id)
        invalidateCleanupAI()
        let candidateBytes = max(0, candidate.allocatedBytes)
        let cleanupResult = CleanupActivityResult(
            candidateBytes: candidateBytes,
            trashedBytes: candidateBytes,
            apfsFreeBytesDelta: completed.immediateAPFSFreeBytesDelta
        )
        persistCleanupPreview()
        if spaceAdvisorReport != nil {
            recomputeSpaceSavingAdvisorReport()
        } else {
            scheduleWidgetSnapshotSync()
        }
        guard ledgerPersisted else {
            warnUnrecordedCleanup(completed, title: "单项复核清理")
            return
        }
        phase = .success("复核通过，已把 1 项移到废纸篓")
        lastTechnicalDetail = CNL10n.format("执行 %@；路径、身份、活跃和废纸篓结果均已复核。", execution.id)
        addActivity(
            title: "单项复核清理",
            detail: CNL10n.format("已将“%@”（%@）移入废纸篓，可在清空前恢复。", candidate.name, CleanNestFormatting.bytes(candidateBytes)),
            outcome: .success,
            affectedItems: 1,
            bytes: candidateBytes,
            category: .cleanup,
            cleanupResult: cleanupResult,
            executionID: execution.id
        )
    }

    func chooseOptedInWorkspaceRoots() {
        let panel = NSOpenPanel()
        panel.title = CNL10n.string("选择要扫描构建产物的工作区目录")
        panel.message = CNL10n.string("CleanNest 只会以只读方式遍历你明确选择的项目或 worktree 目录，仅匹配清单锚定的构建产物。")
        panel.prompt = CNL10n.string("添加工作区")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        addOptedInWorkspaceRoots(panel.urls)
    }

    func loadWorkspaceRoots(_ paths: [String]) {
        workspaceValidationTask?.cancel()
        let revision = workspaceRootRevision
        workspaceValidationTask = Task { [weak self] in
            let roots = await Task.detached(priority: .utility) {
                paths.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
                    .filter { SafePathPolicy.isAllowedWorkspaceRoot($0) }
            }.value
            guard let self, !Task.isCancelled, !self.hasShutdownForTermination,
                  self.workspaceRootRevision == revision else { return }
            self.optedInWorkspaceRoots = roots
            self.syncAgentAutopilotWorkspaceRoots()
        }
    }

    func addOptedInWorkspaceRoots(_ urls: [URL]) {
        let previous = workspaceValidationTask
        workspaceValidationTask = Task { [weak self] in
            await previous?.value
            let accepted = await Task.detached(priority: .userInitiated) {
                urls.map(\.standardizedFileURL).filter { SafePathPolicy.isAllowedWorkspaceRoot($0) }
            }.value
            guard let self, !Task.isCancelled, !self.hasShutdownForTermination else { return }
            self.mergeWorkspaceRoots(accepted, rejectedCount: urls.count - accepted.count)
        }
    }

    private func mergeWorkspaceRoots(_ accepted: [URL], rejectedCount: Int) {
        var seen = Set(optedInWorkspaceRoots.map(\.path))
        let additions = accepted.filter { seen.insert($0.path).inserted }
        let addedCount = additions.count
        optedInWorkspaceRoots += additions
        persistOptedInWorkspaceSettings()
        syncAgentAutopilotWorkspaceRoots()

        if rejectedCount > 0 && addedCount == 0 {
            workspaceRootFeedbackMessage = CNL10n.string("不能将整个主目录、系统目录、Library 或符号链接添加为工作区；请选择具体的项目或代码文件夹。")
            workspaceRootFeedbackIsWarning = true
        } else if rejectedCount > 0 {
            workspaceRootFeedbackMessage = CNL10n.format("已添加 %d 个工作区目录，并拒绝 %d 个受保护或符号链接路径。", addedCount, rejectedCount)
            workspaceRootFeedbackIsWarning = true
        } else if addedCount > 0 {
            workspaceRootFeedbackMessage = CNL10n.format("已添加 %d 个工作区目录（只读扫描；不会改动源码或 .git）。", addedCount)
            workspaceRootFeedbackIsWarning = false
        }
    }

    func removeOptedInWorkspaceRoot(_ url: URL) {
        let targetPath = url.standardizedFileURL.path
        optedInWorkspaceRoots.removeAll { $0.standardizedFileURL.path == targetPath }
        persistOptedInWorkspaceSettings()
        syncAgentAutopilotWorkspaceRoots()
        workspaceRootFeedbackMessage = nil
        workspaceRootFeedbackIsWarning = false
    }

    func setProjectArtifactMinimumInactiveDays(_ days: Int) {
        let clamped = ProjectArtifactScanConfiguration.supportedInactiveDayOptions.contains(days)
            ? days
            : ProjectArtifactScanConfiguration.defaultMinimumInactiveDays
        guard projectArtifactMinimumInactiveDays != clamped else { return }
        projectArtifactMinimumInactiveDays = clamped
        if !demoMode { settings.set(clamped, forKey: "projectArtifactMinimumInactiveDays") }
    }

    func persistOptedInWorkspaceSettings() {
        guard !demoMode else { return }
        settings.set(optedInWorkspaceRoots.map(\.path), forKey: "optedInWorkspaceRoots")
        settings.set(projectArtifactMinimumInactiveDays, forKey: "projectArtifactMinimumInactiveDays")
    }

    func persistCleanupPreview() {
        guard !demoMode else { return }
        let snapshot = CleanupPreviewSnapshot.make(candidates: cleanupCandidates)
        receiptWrites.async { [snapshot, weak self] in
            do {
                try CleanupPreviewPersistence.save(
                    snapshot,
                    to: CleanNestDataPaths.cleanupPreviewSnapshot()
                )
            } catch {
                DispatchQueue.main.async { [weak self] in self?.lastTechnicalDetail = CNL10n.format("清理预览索引未能保存：%@", String(describing: error.localizedDescription)) }
            }
        }
        scheduleWidgetSnapshotSync()
    }
}

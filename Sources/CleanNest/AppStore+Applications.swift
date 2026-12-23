import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    func scanApplications() async {
        guard !demoMode else { return }
        guard !isWorking else { return }
        phase = .scanning("正在读取已安装的 App…")
        await ApplicationIconCache.shared.invalidate()
        applications = await applicationScanner.scan()
        applicationsHaveScanned = true
        phase = .idle
        if let selectedApplication,
           let refreshed = applications.first(where: { $0.id == selectedApplication.id }) {
            self.selectedApplication = refreshed
        } else {
            selectedApplication = applications.first
        }
        if let selectedApplication { await loadLeftovers(for: selectedApplication) }
    }

    func chooseApplication(_ application: InstalledApplication) async {
        selectedApplication = application
        if applicationUninstallSession?.applicationID != application.id {
            applicationUninstallSession = nil
            applicationUninstallRetryNodes = []
        }
        await loadLeftovers(for: application)
    }

    /// Read-only `.app` drag-and-drop / file-picker preview. Opens the existing
    /// dependency graph without initiating uninstall.
    func previewDroppedApplication(at url: URL) async {
        let standardized = url.standardizedFileURL
        applicationDropMessage = nil
        applicationDropMessageIsWarning = false

        if let existing = applications.first(where: { $0.url.standardizedFileURL == standardized }) {
            await chooseApplication(existing)
            applicationDropMessage = CNL10n.format("已载入“%@”的只读依赖预览，未发起卸载。", existing.name)
            applicationDropMessageIsWarning = false
            return
        }

        guard let inspected = await applicationScanner.inspectApplication(at: standardized) else {
            applicationDropMessage = CNL10n.string("只支持拖入有效的本地 .app 应用包进行只读依赖预览；未执行任何操作。")
            applicationDropMessageIsWarning = true
            return
        }

        await chooseApplication(inspected)
        applicationDropMessage = CNL10n.format("已载入“%@”的只读依赖预览，未发起卸载。", inspected.name)
        applicationDropMessageIsWarning = false
    }

    func chooseApplicationForReadOnlyPreview() {
        let panel = NSOpenPanel()
        panel.title = CNL10n.string("选择要只读预览依赖的 .app")
        panel.prompt = CNL10n.string("预览依赖")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await previewDroppedApplication(at: url) }
    }

    func scanOrphanedLeftovers() async {
        guard !demoMode else { return }
        guard !orphanedLeftoversIsScanning, !isWorking else { return }
        orphanedLeftoversIsScanning = true
        orphanedLeftoversMessage = nil
        orphanedLeftoversMessageIsWarning = false
        phase = .scanning("正在交叉验证孤立应用残留…")
        defer {
            orphanedLeftoversIsScanning = false
            if case .scanning = phase { phase = .idle }
        }

        let runningIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        let environment = OrphanedLeftoverEnvironment.live(
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
            additionalRunningBundleIdentifiers: runningIDs
        )
        let scanner = OrphanedLeftoverScanner(
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
            minimumAgeDays: OrphanedLeftoverScanner.minimumAgeDays,
            environment: environment
        )
        let result = await scanner.scan()
        orphanedLeftovers = result.items
        standaloneOrphanedPreferences = result.standalonePreferenceItems
        lastOrphanedCleanupExecutionID = nil
        // Strictly keep every item unchecked by default.
        selectedOrphanedLeftoverIDs = []
        orphanedLeftoversHaveScanned = true

        if result.items.isEmpty {
            if result.standalonePreferenceItems.isEmpty {
                orphanedLeftoversMessage = CNL10n.format(
                    "已核查 %d 条记录，未发现同时满足反向 DNS、未安装与嵌套组件核验且超过 30 天未修改的孤立残留。",
                    result.examinedEntryCount
                )
            } else {
                orphanedLeftoversMessage = CNL10n.format(
                    "已核查 %d 条记录，未发现有非偏好目录佐证的孤立残留；另有 %d 项独立偏好设置已隔离在下方只读参考区。",
                    result.examinedEntryCount,
                    result.standalonePreferenceItems.count
                )
            }
            orphanedLeftoversMessageIsWarning = false
        } else {
            orphanedLeftoversMessage = CNL10n.format(
                "已核查 %d 条记录，发现 %d 项可核验的孤立残留（默认全部不勾选，请逐项核对）。",
                result.examinedEntryCount,
                result.items.count
            )
            orphanedLeftoversMessageIsWarning = false
        }
    }

    func toggleOrphanedLeftover(_ item: OrphanedLeftoverItem) {
        if selectedOrphanedLeftoverIDs.contains(item.id) {
            selectedOrphanedLeftoverIDs.remove(item.id)
        } else {
            selectedOrphanedLeftoverIDs.insert(item.id)
        }
    }

    func clearOrphanedLeftoverSelection() {
        selectedOrphanedLeftoverIDs.removeAll()
    }

    func trashSelectedOrphanedLeftovers() async {
        guard !demoMode else {
            phase = .success("演示模式不会更改任何文件")
            return
        }
        guard !isWorking else { return }
        let selected = orphanedLeftovers.filter { selectedOrphanedLeftoverIDs.contains($0.id) }
        guard !selected.isEmpty else { return }

        let candidates = selected.map(\.asCleanupCandidate)
        guard let execution = await beginCleanupExecution(candidates: candidates) else { return }

        phase = .executing("正在把所选孤立残留移到废纸篓…")
        let outcomes = await trashService.trashCleanupCandidates(candidates)
        let (completed, ledgerPersisted) = await completeCleanupExecution(execution, outcomes: outcomes)

        let succeededPaths = Set(
            completed.items
                .filter { $0.status == .movedToTrash }
                .map { $0.sourceURL.standardizedFileURL.path }
        )
        let failedItems = completed.items.filter {
            $0.status == .failed || $0.status == .indeterminate || $0.status == .pending
        }
        let movedBytes = completed.movedBytes
        let cleanupResult = CleanupActivityResult(
            candidateBytes: completed.candidateBytes,
            trashedBytes: movedBytes,
            apfsFreeBytesDelta: completed.immediateAPFSFreeBytesDelta
        )

        orphanedLeftovers.removeAll { succeededPaths.contains($0.url.standardizedFileURL.path) }
        selectedOrphanedLeftoverIDs.subtract(selected.map(\.id))
        lastOrphanedCleanupExecutionID = !ledgerPersisted || succeededPaths.isEmpty ? nil : execution.id
        guard ledgerPersisted else {
            orphanedLeftoversMessage = warnUnrecordedCleanup(completed, title: "清理孤立应用残留")
            orphanedLeftoversMessageIsWarning = true
            return
        }

        if failedItems.isEmpty {
            phase = .success(CNL10n.format("已把 %d 项孤立残留移到废纸篓", succeededPaths.count))
            orphanedLeftoversMessage = CNL10n.format(
                "已将 %d 项孤立残留（%@）移入废纸篓并记入执行账本；清空前可一键恢复。",
                succeededPaths.count,
                CleanNestFormatting.bytes(movedBytes)
            )
            orphanedLeftoversMessageIsWarning = false
            addActivity(
                title: "清理孤立应用残留",
                detail: CNL10n.format("已将 %d 项孤立残留（%@）移入废纸篓并记入执行账本。", succeededPaths.count, CleanNestFormatting.bytes(movedBytes)),
                outcome: .success,
                affectedItems: succeededPaths.count,
                bytes: movedBytes,
                category: .cleanup,
                cleanupResult: cleanupResult,
                executionID: execution.id
            )
        } else {
            phase = .failed(CNL10n.format("已完成 %d 项，%d 项未成功", succeededPaths.count, failedItems.count))
            orphanedLeftoversMessage = CNL10n.format(
                "已将 %d 项移入废纸篓，另有 %d 项因身份变化、文件活跃或结果不确定保持原位。",
                succeededPaths.count,
                failedItems.count
            )
            orphanedLeftoversMessageIsWarning = true
            lastTechnicalDetail = failedItems
                .map { CNL10n.format("%@: %@", $0.sourceURL.path, $0.errorDescription ?? CNL10n.string("未知错误")) }
                .joined(separator: "\n")
            addActivity(
                title: "清理孤立应用残留",
                detail: CNL10n.format("已将 %d 项移入废纸篓，%d 项未通过复核。", succeededPaths.count, failedItems.count),
                outcome: succeededPaths.isEmpty ? .failed : .partial,
                affectedItems: succeededPaths.count,
                bytes: movedBytes,
                category: .cleanup,
                cleanupResult: cleanupResult,
                executionID: execution.id
            )
        }
    }

    func loadLeftovers(for application: InstalledApplication) async {
        guard !demoMode else { return }
        let requestID = UUID()
        leftoverRequestID = requestID
        selectedApplicationLeftovers = []
        selectedApplicationDependencyIDs = []
        selectedApplicationDependencyGraph = nil
        applicationDependencyGraphIsLoading = true
        defer {
            if leftoverRequestID == requestID {
                applicationDependencyGraphIsLoading = false
            }
        }
        let product = agentRuleCatalog.desktopProducts.first {
            $0.verification == .verifiedOfficialSample
                && $0.bundleIdentifiers.contains(application.bundleIdentifier ?? "")
        }
        let graph = await applicationScanner.dependencyGraph(
            for: application,
            includeProtectedAppData: fullDiskAccessProbePassed,
            applicationIsRunning: applicationIsRunning(application),
            desktopProduct: product
        )
        guard leftoverRequestID == requestID, selectedApplication?.id == application.id else { return }
        selectedApplicationDependencyGraph = graph
        selectedApplicationDependencyIDs = Set(graph.separatelyRemovableNodes.map(\.id))
        selectedApplicationLeftovers = graph.separatelyRemovableNodes.map { node in
            CleanupCandidate(
                name: node.name,
                url: node.url,
                kind: .leftover,
                allocatedBytes: node.allocatedBytes,
                modifiedAt: node.identity?.modifiedAt,
                isRecommended: true,
                detail: node.evidence.joined(separator: " · ")
            )
        }
    }

    func applicationIsRunning(_ application: InstalledApplication) -> Bool {
        guard !demoMode else { return false }
        guard let bundleID = application.bundleIdentifier else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    func applicationRemovalRequirement(
        for application: InstalledApplication
    ) -> ApplicationRemovalRequirement? {
        guard !demoMode else { return .standard }
        guard let expectedIdentity = application.fileIdentity else { return nil }
        return try? trashService.applicationRemovalRequirement(
            for: application.url,
            expectedIdentity: expectedIdentity,
            expectedBundleIdentifier: application.bundleIdentifier
        )
    }

    func askApplicationToQuit(_ application: InstalledApplication) {
        guard !demoMode else { return }
        guard let bundleID = application.bundleIdentifier else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach { $0.terminate() }
    }

    func buildConfirmedUninstallPlan(
        application: InstalledApplication,
        dependencyGraph: ApplicationDependencyGraph,
        includeLeftovers: Bool,
        selectedDependencyIDs: Set<String>,
        now: Date = Date()
    ) throws -> ConfirmedExecutionPlan {
        var candidates: [AppUninstallOrderingGuard.UninstallCandidate] = [
            .init(
                id: application.id,
                displayName: application.name,
                path: application.url.standardizedFileURL.path,
                role: .applicationBundle,
                allocatedBytes: application.allocatedBytes
            )
        ]

        let removableIDs = Set(dependencyGraph.separatelyRemovableNodes.map(\.id))
        for node in dependencyGraph.nodes {
            if removableIDs.contains(node.id) {
                if includeLeftovers && selectedDependencyIDs.contains(node.id) {
                    candidates.append(
                        .init(
                            id: node.id,
                            displayName: node.name,
                            path: node.url.standardizedFileURL.path,
                            role: .privateRelatedFile,
                            allocatedBytes: node.allocatedBytes
                        )
                    )
                }
            } else {
                candidates.append(
                    .init(
                        id: node.id,
                        displayName: node.name,
                        path: node.url.standardizedFileURL.path,
                        role: .sharedDependency,
                        allocatedBytes: node.allocatedBytes
                    )
                )
            }
        }
        return try AppUninstallOrderingGuard.buildOrderedPlan(
            confirmedSnapshotID: "uninstall-\(application.id)",
            candidates: candidates,
            now: now
        )
    }

    @discardableResult
    func prepareUninstallConfirmationPlan(includeLeftovers: Bool, now: Date = Date()) -> ConfirmedExecutionPlan? {
        guard let application = selectedApplication,
              let dependencyGraph = selectedApplicationDependencyGraph,
              dependencyGraph.applicationID == application.id else {
            pendingUninstallConfirmationPlan = nil
            return nil
        }
        do {
            let plan = try buildConfirmedUninstallPlan(
                application: application,
                dependencyGraph: dependencyGraph,
                includeLeftovers: includeLeftovers,
                selectedDependencyIDs: selectedApplicationDependencyIDs,
                now: now
            )
            pendingUninstallConfirmationPlan = plan
            return plan
        } catch {
            pendingUninstallConfirmationPlan = nil
            phase = .failed(error.localizedDescription)
            lastTechnicalDetail = error.localizedDescription
            return nil
        }
    }

    func cancelUninstallConfirmationPlan() {
        pendingUninstallConfirmationPlan = nil
    }

    func uninstallSelectedApplication(includeLeftovers: Bool) async {
        guard let application = selectedApplication else {
            pendingUninstallConfirmationPlan = nil
            return
        }
        guard !demoMode else {
            pendingUninstallConfirmationPlan = nil
            phase = .success("演示模式不会卸载 App")
            return
        }
        guard let dependencyGraph = selectedApplicationDependencyGraph,
              dependencyGraph.applicationID == application.id else {
            pendingUninstallConfirmationPlan = nil
            phase = .failed("依赖检查尚未完成，请稍后再试")
            return
        }

        // Fail-closed: authorize the live requested targets against the plan frozen when the alert opened.
        let frozenPlan = pendingUninstallConfirmationPlan
        pendingUninstallConfirmationPlan = nil
        guard let frozenPlan else {
            let message = CNL10n.string("缺少卸载确认冻结快照，已中止执行，请重新打开确认面板复核。")
            phase = .failed(message)
            lastTechnicalDetail = message
            return
        }

        var currentRequestedIDs = [application.id]
        if includeLeftovers {
            let removable = dependencyGraph.separatelyRemovableNodes
                .filter { selectedApplicationDependencyIDs.contains($0.id) }
                .map(\.id)
            currentRequestedIDs.append(contentsOf: removable)
        }
        // Also detect if any non-removable / foreign ID was injected into `selectedApplicationDependencyIDs`.
        if includeLeftovers {
            let removableSet = Set(dependencyGraph.separatelyRemovableNodes.map(\.id))
            for selectedID in selectedApplicationDependencyIDs where !removableSet.contains(selectedID) {
                currentRequestedIDs.append(selectedID)
            }
        }

        do {
            let authorized = try frozenPlan.authorizeExecution(
                requestedTargetIDs: currentRequestedIDs,
                confirmed: true
            )
            guard AppUninstallOrderingGuard.validateBundleFirstOrder(authorized) else {
                throw ExecutionPlanGuardError.uninstallOrderingViolated
            }
            lastConfirmedExecutionPlan = frozenPlan
        } catch {
            phase = .failed(error.localizedDescription)
            lastTechnicalDetail = error.localizedDescription
            return
        }

        if let productID = dependencyGraph.productID {
            let product = agentRuleCatalog.desktopProducts.first { $0.id == productID }
            let applicationURL = application.url
            let signature = await Task.detached(priority: .userInitiated) {
                AgentDesktopProductDetector.inspectSignature(at: applicationURL)
            }.value
            guard let product,
                  product.verification == .verifiedOfficialSample,
                  product.bundleIdentifiers.contains(application.bundleIdentifier ?? ""),
                  signature.isValid,
                  signature.signingIdentifier == application.bundleIdentifier,
                  let team = signature.teamIdentifier,
                  product.allowedTeamIdentifiers.contains(team),
                  dependencyGraph.codeSignature.status == .valid else {
                phase = .failed("Agent 签名或产品规则已经变化，未改动 App 或任何关联文件。请刷新后重试。")
                return
            }
        }

        applicationUninstallSession = ApplicationUninstallSession(
            applicationID: application.id,
            applicationName: application.name
        )
        applicationUninstallRetryNodes = []
        updateApplicationUninstallStep(.quitApplication, .running)
        guard !applicationIsRunning(application) else {
            phase = .failed(CNL10n.format("请先退出 %@", String(describing: application.name)))
            updateApplicationUninstallStep(.quitApplication, .failed("App 仍在运行；没有改动文件"))
            closeApplicationUninstallAfterFailure(
                skippedReason: "App 尚未退出，后续步骤未执行",
                review: "确认 App 和相关文件均未改动"
            )
            return
        }
        updateApplicationUninstallStep(.quitApplication, .succeeded("已确认 App 当前未运行"))
        updateApplicationUninstallStep(.revalidateIdentity, .running)
        guard let expectedIdentity = application.fileIdentity else {
            phase = .failed(CNL10n.format("%@ 缺少扫描身份，请重新扫描后再试", String(describing: application.name)))
            lastTechnicalDetail = "扫描时未能记录 App 的设备号、文件号与所有者；为避免卸载错误目标，本次操作已停止。"
            updateApplicationUninstallStep(.revalidateIdentity, .failed("缺少稳定文件身份"))
            closeApplicationUninstallAfterFailure(
                skippedReason: "身份无法复核，未请求系统认证",
                review: "确认相关文件零变更"
            )
            addActivity(
                title: CNL10n.format("卸载 %@", String(describing: application.name)),
                detail: "缺少可复核的扫描身份，未改动任何文件。",
                outcome: .failed,
                category: .applicationUninstall
            )
            return
        }

        lastTechnicalDetail = ""
        guard let removalRequirement = applicationRemovalRequirement(for: application) else {
            phase = .failed(CNL10n.format("%@ 已发生变化，请重新扫描后再试", String(describing: application.name)))
            updateApplicationUninstallStep(.revalidateIdentity, .failed("路径、Bundle ID 或稳定身份已经变化"))
            closeApplicationUninstallAfterFailure(
                skippedReason: "身份复核失败，未请求系统认证",
                review: "确认相关文件零变更"
            )
            addActivity(
                title: CNL10n.format("卸载 %@", String(describing: application.name)),
                detail: "App 身份已经变化，未改动任何文件。",
                outcome: .failed,
                category: .applicationUninstall
            )
            return
        }
        updateApplicationUninstallStep(
            .revalidateIdentity,
            .succeeded("设备号、文件号、所有者和 Bundle ID 一致")
        )
        if removalRequirement == .administratorAuthentication {
            updateApplicationUninstallStep(.authenticate, .running)
        } else {
            updateApplicationUninstallStep(.authenticate, .skipped("当前账户可直接移动，无需管理员认证"))
        }
        updateApplicationUninstallStep(.confirmApplicationTrash, .running)
        phase = .executing(CNL10n.format("正在将 %@ 移到废纸篓…", String(describing: application.name)))
        let appOutcome = await trashService.trashApplication(
            application.url,
            expectedIdentity: expectedIdentity,
            expectedBundleIdentifier: application.bundleIdentifier
        )
        guard appOutcome.succeeded else {
            if appOutcome.failureKind == .authorizationCancelled {
                phase = .failed(CNL10n.format("已取消卸载 %@，没有改动任何文件", String(describing: application.name)))
                updateApplicationUninstallStep(.authenticate, .failed("你取消了 macOS 管理员认证"))
            } else if appOutcome.failureKind == .authorizationDenied {
                phase = .failed("管理员认证未通过，没有改动任何文件")
                updateApplicationUninstallStep(.authenticate, .failed("macOS 未批准管理员认证"))
            } else if appOutcome.failureKind == .targetChanged {
                phase = .failed(CNL10n.format("%@ 已发生变化，请重新扫描后再试", String(describing: application.name)))
                updateApplicationUninstallStep(.revalidateIdentity, .failed("执行前身份复核发现变化"))
            } else if appOutcome.failureKind == .automationDenied {
                phase = .failed("Finder 自动化权限被拒绝，没有改动任何文件")
                updateApplicationUninstallStep(.confirmApplicationTrash, .failed("macOS 阻止 CleanNest 控制 Finder"))
            } else {
                phase = .failed(CNL10n.format("未能卸载 %@，没有处理相关文件", String(describing: application.name)))
                updateApplicationUninstallStep(
                    .confirmApplicationTrash,
                    .failed(appOutcome.errorDescription ?? "macOS 没有确认 App 已进入废纸篓")
                )
            }
            if removalRequirement == .administratorAuthentication,
               appOutcome.failureKind != .authorizationCancelled,
               appOutcome.failureKind != .authorizationDenied {
                updateApplicationUninstallStep(.authenticate, .skipped("认证结果无法独立确认"))
            }
            closeApplicationUninstallAfterFailure(
                skippedReason: "App 本体未确认进入废纸篓，相关文件强制保持零变更",
                review: "已复核：相关文件没有执行任何移动"
            )
            let userMessage = appOutcome.errorDescription ?? "未知错误"
            lastTechnicalDetail = [userMessage, appOutcome.technicalDescription]
                .compactMap { $0 }
                .joined(separator: "\n\n")
            addActivity(
                title: CNL10n.format("卸载 %@", String(describing: application.name)),
                detail: userMessage,
                outcome: .failed,
                category: .applicationUninstall
            )
            return
        }

        if removalRequirement == .administratorAuthentication {
            updateApplicationUninstallStep(.authenticate, .succeeded("macOS 已完成认证"))
        }
        updateApplicationUninstallStep(
            .confirmApplicationTrash,
            .succeeded(appOutcome.trashedURL?.path ?? "已确认 App 离开原位置并进入废纸篓")
        )
        if var session = applicationUninstallSession {
            session.applicationTrashURL = appOutcome.trashedURL
            applicationUninstallSession = session
        }

        var leftoverOutcomes: [TrashOutcome] = []
        if includeLeftovers {
            let approved = ApplicationUninstallSafetyPolicy.approvedDependencies(
                from: dependencyGraph.nodes,
                after: appOutcome
            ).filter { selectedApplicationDependencyIDs.contains($0.id) }
            if approved.isEmpty {
                updateApplicationUninstallStep(.removeRelatedFiles, .skipped("没有可单独处理的 App 私有项目"))
            } else {
                updateApplicationUninstallStep(.removeRelatedFiles, .running)
                leftoverOutcomes = await trashService.trashApplicationDependencies(approved)
            }
        } else {
            updateApplicationUninstallStep(.removeRelatedFiles, .skipped("你选择保留全部相关文件"))
        }
        let failedLeftovers = leftoverOutcomes.filter { !$0.succeeded }
        let successfulLeftovers = leftoverOutcomes.filter(\.succeeded)
        if includeLeftovers, !leftoverOutcomes.isEmpty {
            if failedLeftovers.isEmpty {
                updateApplicationUninstallStep(
                    .removeRelatedFiles,
                    .succeeded(CNL10n.format("%@ 项已移到废纸篓", String(describing: successfulLeftovers.count)))
                )
            } else {
                updateApplicationUninstallStep(
                    .removeRelatedFiles,
                    .failed(CNL10n.format("%@ 项完成，%@ 项保留", String(describing: successfulLeftovers.count), String(describing: failedLeftovers.count)))
                )
            }
        }
        let failedPaths = Set(failedLeftovers.map { $0.source.standardizedFileURL.path })
        applicationUninstallRetryNodes = dependencyGraph.separatelyRemovableNodes.filter {
            failedPaths.contains($0.url.standardizedFileURL.path)
        }
        if var session = applicationUninstallSession {
            session.relatedTrashURLs = successfulLeftovers.compactMap(\.trashedURL)
            session.failedRelatedPaths = failedLeftovers.map { $0.source.path }
            session.set(
                .finalReview,
                .succeeded(failedLeftovers.isEmpty
                    ? "App 与所选私有项目均已复核"
                    : "App 已在废纸篓；未完成项目保持原位，可重试")
            )
            session.finish()
            applicationUninstallSession = session
        }
        let removedBytes = application.allocatedBytes + selectedApplicationLeftovers
            .filter { item in
                leftoverOutcomes.contains { $0.source.standardizedFileURL == item.url.standardizedFileURL && $0.succeeded }
            }
            .reduce(0) { $0 + $1.allocatedBytes }

        applications.removeAll { $0.id == application.id }
        selectedApplication = nil
        selectedApplicationLeftovers = []
        selectedApplicationDependencyIDs = []
        selectedApplicationDependencyGraph = nil
        refreshDiskCapacity()

        if failedLeftovers.isEmpty {
            phase = .success(CNL10n.format("%@ 已移到废纸篓", String(describing: application.name)))
            let authenticationDetail = removalRequirement == .administratorAuthentication
                ? "App 已通过 macOS 原生管理员认证移到废纸篓。"
                : "App 已移到废纸篓。"
            addActivity(
                title: CNL10n.format("卸载 %@", String(describing: application.name)),
                detail: includeLeftovers
                    ? CNL10n.format("%@ 精确匹配的相关文件也已移到废纸篓。", String(describing: authenticationDetail))
                    : CNL10n.format("%@ 相关文件已保留。", String(describing: authenticationDetail)),
                outcome: .success,
                affectedItems: 1 + leftoverOutcomes.filter(\.succeeded).count,
                bytes: removedBytes,
                category: .applicationUninstall
            )
        } else {
            phase = .failed(CNL10n.format("App 已卸载，但 %@ 个相关文件未处理", String(describing: failedLeftovers.count)))
            lastTechnicalDetail = failedLeftovers.map { CNL10n.format("%@: %@", String(describing: $0.source.path), String(describing: $0.errorDescription ?? "未知错误")) }.joined(separator: "\n")
            addActivity(
                title: CNL10n.format("卸载 %@", String(describing: application.name)),
                detail: "App 已移到废纸篓，部分相关文件因权限被保留。",
                outcome: .partial,
                affectedItems: 1 + leftoverOutcomes.filter(\.succeeded).count,
                bytes: removedBytes,
                category: .applicationUninstall
            )
        }
    }

    var canRetryApplicationUninstallRelatedFiles: Bool {
        !applicationUninstallRetryNodes.isEmpty && applicationUninstallSession?.applicationTrashURL != nil
    }

    func setApplicationDependencySelected(_ id: String, selected: Bool) {
        guard selectedApplicationDependencyGraph?.separatelyRemovableNodes.contains(where: { $0.id == id }) == true else {
            return
        }
        if selected {
            selectedApplicationDependencyIDs.insert(id)
        } else {
            selectedApplicationDependencyIDs.remove(id)
        }
    }

    func retryApplicationUninstallRelatedFiles() async {
        guard canRetryApplicationUninstallRelatedFiles,
              var session = applicationUninstallSession,
              !isWorking else { return }
        let requested = applicationUninstallRetryNodes
        session.set(.removeRelatedFiles, .running)
        session.set(.finalReview, .running)
        applicationUninstallSession = session
        phase = .executing("正在重试未完成的相关文件…")

        let outcomes = await trashService.trashApplicationDependencies(requested)
        let failed = outcomes.filter { !$0.succeeded }
        let succeeded = outcomes.filter(\.succeeded)
        let failedPaths = Set(failed.map { $0.source.standardizedFileURL.path })
        applicationUninstallRetryNodes = requested.filter {
            failedPaths.contains($0.url.standardizedFileURL.path)
        }
        session.relatedTrashURLs += succeeded.compactMap(\.trashedURL)
        session.failedRelatedPaths = failed.map { $0.source.path }
        session.set(
            .removeRelatedFiles,
            failed.isEmpty
                ? .succeeded(CNL10n.format("重试完成；%@ 项已移到废纸篓", String(describing: succeeded.count)))
                : .failed(CNL10n.format("仍有 %@ 项保持原位", String(describing: failed.count)))
        )
        session.set(
            .finalReview,
            .succeeded(failed.isEmpty ? "所有已确认项目均有废纸篓恢复位置" : "未完成项目保持原位，可再次重试")
        )
        session.finish()
        applicationUninstallSession = session
        if failed.isEmpty {
            phase = .success("未完成的相关文件已补充移到废纸篓")
        } else {
            phase = .failed(CNL10n.format("仍有 %@ 个相关文件未处理", String(describing: failed.count)))
            lastTechnicalDetail = failed.compactMap(\.technicalDescription).joined(separator: "\n\n")
        }
    }

    func updateApplicationUninstallStep(
        _ stage: ApplicationUninstallStage,
        _ state: ApplicationUninstallStageState
    ) {
        guard var session = applicationUninstallSession else { return }
        session.set(stage, state)
        applicationUninstallSession = session
    }

    func closeApplicationUninstallAfterFailure(
        skippedReason: String,
        review: String
    ) {
        guard var session = applicationUninstallSession else { return }
        for stage in [
            ApplicationUninstallStage.authenticate,
            .confirmApplicationTrash,
            .removeRelatedFiles
        ] {
            guard let state = session.steps.first(where: { $0.stage == stage })?.state else { continue }
            switch state {
            case .pending, .running:
                session.set(stage, .skipped(skippedReason))
            case .succeeded, .skipped, .failed:
                break
            }
        }
        session.set(.finalReview, .succeeded(review))
        session.finish()
        applicationUninstallSession = session
    }
}

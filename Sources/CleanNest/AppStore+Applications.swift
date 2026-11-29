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
        ApplicationIconCache.invalidate()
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

    func uninstallSelectedApplication(includeLeftovers: Bool) async {
        guard let application = selectedApplication else { return }
        guard !demoMode else {
            phase = .success("演示模式不会卸载 App")
            return
        }
        guard let dependencyGraph = selectedApplicationDependencyGraph,
              dependencyGraph.applicationID == application.id else {
            phase = .failed("依赖检查尚未完成，请稍后再试")
            return
        }

        if let productID = dependencyGraph.productID {
            let product = agentRuleCatalog.desktopProducts.first { $0.id == productID }
            let signature = AgentDesktopProductDetector.inspectSignature(at: application.url)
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

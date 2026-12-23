import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    func refreshAgentWorkspace() async {
        guard !demoMode else { return }
        guard !agentWorkspacePhase.isScanning else {
            await refreshAgentDesktopProducts()
            return
        }
        let scanID = UUID()
        agentWorkspaceScanID = scanID
        agentWorkspacePhase = .scanning
        agentWorkspaceDetailScanningProvider = nil
        agentWorkspaceDiagnostic = CNL10n.format("正在按 %@ 个有界适配器统计文件元数据和活跃写入…", String(describing: agentRuleCatalog.providers.count))
        await refreshAgentDesktopProducts()
        guard agentWorkspaceScanID == scanID else { return }
        if Task.isCancelled {
            agentWorkspacePhase = agentWorkspaceSnapshot == nil ? .idle : .ready
            return
        }
        let previous = await loadAgentWorkspaceObservation()
        guard agentWorkspaceScanID == scanID else { return }
        if Task.isCancelled {
            agentWorkspacePhase = agentWorkspaceSnapshot == nil ? .idle : .ready
            agentWorkspaceDetailScanningProvider = nil
            return
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let request = AgentWorkspaceScannerRequest(
            requestID: scanID.uuidString,
            homeDirectory: home,
            previousObservation: previous,
            // The workspace snapshot also authorizes cleanup and recovery actions.
            ruleCatalog: .builtIn,
            providers: nil,
            detailProvider: nil
        )
        let client = agentWorkspaceScannerServiceClient
        let scanTask = Task<AgentWorkspaceScannerResponse, Error> {
            try await client.scanAgentWorkspace(request)
        }
        activeAgentWorkspaceScanTask = scanTask
        do {
            let response = try await withTaskCancellationHandler {
                try await scanTask.value
            } onCancel: {
                scanTask.cancel()
            }
            let result = response.result
            guard response.requestID == scanID.uuidString,
                  agentWorkspaceScanID == scanID else { return }
            activeAgentWorkspaceScanTask = nil
            agentWorkspaceSnapshot = result.snapshot
            selectedAgentWorkspaceCandidateIDs.removeAll(keepingCapacity: false)
            let requestedProvider = selection == .agentWorkspace ? consumePendingAgentWorkspaceDetailProvider() : nil
            if requestedProvider == nil {
                selectedAgentWorkspaceProvider = nil
            }
            agentWorkspaceDetailScanningProvider = nil
            agentWorkspaceDiagnostic = CNL10n.format("%@ 耗时 %@ 秒。", String(describing: result.snapshot.diagnostic), String(describing: String(format: "%.1f", response.elapsedSeconds)))
            agentWorkspacePhase = .ready
            if result.snapshot.isComplete {
                saveAgentWorkspaceObservation(result.observation)
                saveAgentWorkspaceSummary(AgentWorkspaceSummary(snapshot: result.snapshot))
            }
            if let requestedProvider {
                await openAgentWorkspaceDetail(requestedProvider)
                return
            }
            if selection == .agentWorkspace {
                await refreshAgentDependencyGraph()
            }
            scheduleAgentWorkspaceAllocatorRelief()
        } catch is CancellationError {
            guard agentWorkspaceScanID == scanID else { return }
            activeAgentWorkspaceScanTask = nil
            agentWorkspacePhase = agentWorkspaceSnapshot == nil ? .idle : .ready
            agentWorkspaceDiagnostic = agentWorkspaceSummary == nil
                ? "Agent 工作区扫描已取消；没有发布不完整结果。"
                : "Agent 工作区扫描已取消；上次聚合结果仍保留，文件级明细需要重新验证。"
        } catch {
            guard agentWorkspaceScanID == scanID else { return }
            activeAgentWorkspaceScanTask = nil
            pendingAgentWorkspaceDetailProvider = nil
            let message = CNL10n.format("Agent 工作区扫描没有完成：%@", String(describing: error.localizedDescription))
            agentWorkspacePhase = .failed(message)
            agentWorkspaceDiagnostic = message
        }
    }

    func refreshAgentDesktopProducts() async {
        guard !demoMode, !agentDesktopInventoryIsRefreshing else { return }
        let requestID = UUID()
        agentDesktopInventoryID = requestID
        agentWorkspaceState.desktopInventoryIsRefreshing = true
        defer { agentWorkspaceState.desktopInventoryIsRefreshing = false }
        let catalog = agentRuleCatalog
        let inventory = await agentDesktopProductInventory.scan(catalog: catalog)
        guard agentDesktopInventoryID == requestID, agentRuleCatalog.revision == catalog.revision else { return }
        agentWorkspaceState.desktopInstallations = inventory.installations
        agentWorkspaceState.desktopCandidates = inventory.candidates
        agentWorkspaceState.relatedSoftware = inventory.relatedSoftware
    }

    func openAgentProductUninstall(_ installation: AgentDesktopInstallation) async {
        guard !isWorking else { return }
        await refreshAgentDesktopProducts()
        guard let refreshed = agentDesktopInstallations.first(where: { $0.copyID == installation.copyID }) else {
            phase = .failed("这个 Agent 的安装位置或签名已经变化，未打开卸载流程。")
            return
        }
        let application = refreshed.application
        if !applications.contains(where: { $0.id == application.id }) {
            applications.append(application)
            applications.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        applicationsHaveScanned = true
        selection = .applications
        await chooseApplication(application)
    }

    /// Navigates from global surfaces (such as ⌘K Command Palette) directly to a specific
    /// Agent detail view, coordinating cleanly with `activatePage(.agentWorkspace)` and any
    /// in-flight overview or detail scan so the requested provider is never silently dropped.
    func navigateToAgentWorkspaceDetail(_ provider: AgentWorkspaceProvider) {
        agentWorkspaceState.showingNativeTools = false
        pendingAgentWorkspaceDetailProvider = provider
        selectedAgentWorkspaceProvider = provider
        if selection == .agentWorkspace {
            Task { await openAgentWorkspaceDetail(provider) }
        } else {
            selection = .agentWorkspace
        }
    }

    func consumePendingAgentWorkspaceDetailProvider() -> AgentWorkspaceProvider? {
        guard let provider = pendingAgentWorkspaceDetailProvider else { return nil }
        pendingAgentWorkspaceDetailProvider = nil
        return provider
    }

    func openAgentWorkspaceDetail(_ provider: AgentWorkspaceProvider) async {
        selectedAgentWorkspaceProvider = provider
        if demoMode {
            if pendingAgentWorkspaceDetailProvider == provider {
                pendingAgentWorkspaceDetailProvider = nil
            }
            return
        }
        if agentWorkspacePhase.isScanning {
            if agentWorkspaceDetailScanningProvider == provider {
                if pendingAgentWorkspaceDetailProvider == provider {
                    pendingAgentWorkspaceDetailProvider = nil
                }
                return
            }
            pendingAgentWorkspaceDetailProvider = provider
            if agentWorkspaceDetailScanningProvider != nil {
                activeAgentWorkspaceScanTask?.cancel()
            }
            return
        }
        if pendingAgentWorkspaceDetailProvider == provider {
            pendingAgentWorkspaceDetailProvider = nil
        }
        await refreshAgentWorkspace(provider: provider)
    }

    func closeAgentWorkspaceDetail() {
        pendingAgentWorkspaceDetailProvider = nil
        // 详情扫描在途时直接返回概览会让完成回调的选择器守卫提前 return，
        // 扫描态永久卡在 scanning。先取消在途扫描，让其走取消分支正常解锁。
        if agentWorkspaceDetailScanningProvider != nil {
            activeAgentWorkspaceScanTask?.cancel()
        }
        agentWorkspaceSnapshot = agentWorkspaceSnapshot?.withoutActionCandidates()
        selectedAgentWorkspaceProvider = nil
        agentWorkspaceDetailScanningProvider = nil
        selectedAgentWorkspaceCandidateIDs.removeAll(keepingCapacity: false)
    }

    func refreshAgentWorkspace(provider: AgentWorkspaceProvider) async {
        guard !demoMode, !agentWorkspacePhase.isScanning else { return }
        let scanID = UUID()
        agentWorkspaceScanID = scanID
        agentWorkspacePhase = .scanning
        agentWorkspaceDetailScanningProvider = provider
        agentWorkspaceDiagnostic = CNL10n.format("正在重新验证 %@ 的类别、活跃文件和可恢复候选…", String(describing: provider.displayName))
        let previous = await loadAgentWorkspaceObservation()
        guard agentWorkspaceScanID == scanID else { return }
        if Task.isCancelled {
            agentWorkspacePhase = agentWorkspaceSnapshot == nil ? .idle : .ready
            agentWorkspaceDetailScanningProvider = nil
            return
        }
        let request = AgentWorkspaceScannerRequest(
            requestID: scanID.uuidString,
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
            previousObservation: previous,
            // The workspace snapshot also authorizes cleanup and recovery actions.
            ruleCatalog: .builtIn,
            providers: [provider],
            detailProvider: provider
        )
        let client = agentWorkspaceScannerServiceClient
        let scanTask = Task<AgentWorkspaceScannerResponse, Error> {
            try await client.scanAgentWorkspace(request)
        }
        activeAgentWorkspaceScanTask = scanTask
        do {
            let response = try await withTaskCancellationHandler {
                try await scanTask.value
            } onCancel: {
                scanTask.cancel()
            }
            guard response.requestID == scanID.uuidString,
                  agentWorkspaceScanID == scanID,
                  selectedAgentWorkspaceProvider == provider else {
                // 详情扫描完成时用户已返回概览或切换到其他 Agent：结果丢弃，但扫描态必须解锁，
                // 否则 isScanning 守卫会永久拒绝后续刷新。
                if agentWorkspaceScanID == scanID {
                    activeAgentWorkspaceScanTask = nil
                    agentWorkspaceDetailScanningProvider = nil
                    agentWorkspacePhase = agentWorkspaceSnapshot == nil ? .idle : .ready
                    if selection == .agentWorkspace,
                       let pending = consumePendingAgentWorkspaceDetailProvider() {
                        await openAgentWorkspaceDetail(pending)
                    }
                }
                return
            }
            activeAgentWorkspaceScanTask = nil
            agentWorkspaceDetailScanningProvider = nil
            let detail = response.result.snapshot
            if let summarySnapshot = agentWorkspaceSnapshot {
                agentWorkspaceSnapshot = summarySnapshot.mergingDetail(detail, for: provider)
            } else {
                agentWorkspaceSnapshot = detail
            }
            selectedAgentWorkspaceCandidateIDs.formIntersection(Set(detail.actionCandidates.map(\.id)))
            agentWorkspaceDiagnostic = CNL10n.format("%@ 耗时 %@ 秒。", String(describing: detail.diagnostic), String(describing: String(format: "%.1f", response.elapsedSeconds)))
            agentWorkspacePhase = .ready
            if selection == .agentWorkspace,
               let pending = consumePendingAgentWorkspaceDetailProvider(),
               pending != provider {
                await openAgentWorkspaceDetail(pending)
                return
            }
            await refreshAgentDependencyGraph()
            scheduleAgentWorkspaceAllocatorRelief()
        } catch is CancellationError {
            guard agentWorkspaceScanID == scanID else { return }
            activeAgentWorkspaceScanTask = nil
            agentWorkspaceDetailScanningProvider = nil
            agentWorkspacePhase = agentWorkspaceSnapshot == nil ? .idle : .ready
            agentWorkspaceDiagnostic = CNL10n.format("%@ 详情扫描已取消；没有发布不完整结果。", String(describing: provider.displayName))
            if selection == .agentWorkspace,
               let pending = consumePendingAgentWorkspaceDetailProvider() {
                await openAgentWorkspaceDetail(pending)
            }
        } catch {
            guard agentWorkspaceScanID == scanID else { return }
            activeAgentWorkspaceScanTask = nil
            agentWorkspaceDetailScanningProvider = nil
            pendingAgentWorkspaceDetailProvider = nil
            let message = CNL10n.format("%@ 详情扫描没有完成：%@", String(describing: provider.displayName), String(describing: error.localizedDescription))
            agentWorkspacePhase = .failed(message)
            agentWorkspaceDiagnostic = message
        }
    }

    func refreshCurrentAgentWorkspaceSurface() async {
        if let provider = selectedAgentWorkspaceProvider {
            await refreshAgentWorkspace(provider: provider)
        } else {
            await refreshAgentWorkspace()
        }
    }

    func scheduleAgentWorkspaceAllocatorRelief() {
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(1))
            _ = malloc_zone_pressure_relief(nil, 0)
        }
    }

    func refreshAgentDependencyGraph() async {
        guard !demoMode, !agentDependencyGraphIsRefreshing else { return }
        agentDependencyGraphIsRefreshing = true
        let builder = agentDependencyGraphBuilder
        let workspace = agentWorkspaceSnapshot
        let catalog = agentRuleCatalog
        let models = localModelRuntimeSnapshot
        let graph = await builder.build(
            workspace: workspace,
            catalog: catalog,
            localModels: models
        )
        agentDependencyGraph = graph
        agentDependencyGraphIsRefreshing = false
    }

    func checkForAgentRuleUpdates() async {
        guard !demoMode, !agentWorkspaceState.ruleCatalogUpdateIsRunning else { return }
        agentWorkspaceState.ruleCatalogUpdateIsRunning = true
        defer { agentWorkspaceState.ruleCatalogUpdateIsRunning = false }
        let operation = agentRuleCatalogStore.beginOperation()
        do {
            let client = AgentRuleCatalogUpdateClient(store: agentRuleCatalogStore)
            if let catalog = try await client.checkForUpdate(current: agentRuleCatalog, operation: operation) {
                guard agentRuleCatalogStore.isCurrent(operation, committed: true) else { return }
                agentRuleCatalog = catalog
                agentRuleCatalogSource = .signedBundle(agentRuleCatalogStore.installedBundleURL)
                agentRuleCatalogDiagnostic = CNL10n.format("已验证并安装在线规则 %@；识别目录和图标已刷新。", String(describing: catalog.revision))
                closeAgentWorkspaceDetail()
                agentWorkspaceSnapshot = nil
                selectedAgentWorkspaceCandidateIDs.removeAll()
                await refreshAgentWorkspace()
            } else {
                guard agentRuleCatalogStore.isCurrent(operation) else { return }
                agentRuleCatalogDiagnostic = "当前已是最新签名识别规则。"
            }
        } catch AgentRuleCatalogStoreError.commitSyncFailed(let cause) {
            guard agentRuleCatalogStore.isCurrent(operation, committed: true) else { return }
            agentRuleCatalogDiagnostic = AgentRuleCatalogStoreError.commitSyncFailed(cause).localizedDescription
        } catch {
            guard agentRuleCatalogStore.isCurrent(operation) else { return }
            // A failed download or signature check never changes the last good
            // catalog, uninstall scope or locally cached application icons.
            agentRuleCatalogDiagnostic = CNL10n.format("在线规则未更新：%@。继续保留最近通过的规则。", String(describing: error.localizedDescription))
        }
    }

    func importAgentRuleCatalog(from url: URL) async {
        let operation = agentRuleCatalogStore.beginOperation()
        do {
            let catalogStore = agentRuleCatalogStore
            let catalog = try await Task.detached(priority: .userInitiated) {
                let expected = try catalogStore.inspect(source: url)
                return try catalogStore.install(from: url, expected: expected, operation: operation)
            }.value
            guard catalogStore.isCurrent(operation, committed: true) else { return }
            agentRuleCatalog = catalog
            agentRuleCatalogSource = .signedBundle(agentRuleCatalogStore.installedBundleURL)
            agentRuleCatalogDiagnostic = CNL10n.format("规则 %@ 的代码签名、签名者和内容边界均已通过校验。", String(describing: catalog.revision))
            closeAgentWorkspaceDetail()
            agentWorkspaceSnapshot = nil
            selectedAgentWorkspaceCandidateIDs.removeAll()
            await refreshAgentWorkspace()
        } catch AgentRuleCatalogStoreError.commitSyncFailed(let cause) {
            guard agentRuleCatalogStore.isCurrent(operation, committed: true) else { return }
            agentRuleCatalogDiagnostic = AgentRuleCatalogStoreError.commitSyncFailed(cause).localizedDescription
        } catch {
            guard agentRuleCatalogStore.isCurrent(operation) else { return }
            agentRuleCatalogDiagnostic = CNL10n.format("规则没有导入：%@", String(describing: error.localizedDescription))
        }
    }

    func resetAgentRuleCatalog() async {
        do {
            try agentRuleCatalogStore.reset()
            agentRuleCatalog = .builtIn
            agentRuleCatalogSource = .builtIn
            agentRuleCatalogDiagnostic = "已恢复随 App 发布并经过测试的内置规则。"
            closeAgentWorkspaceDetail()
            agentWorkspaceSnapshot = nil
            selectedAgentWorkspaceCandidateIDs.removeAll()
            await refreshAgentWorkspace()
        } catch {
            agentRuleCatalogDiagnostic = CNL10n.format("未能恢复内置规则：%@", String(describing: error.localizedDescription))
        }
    }

    func setAgentWorkspaceCandidate(_ id: String, selected: Bool) {
        guard agentWorkspaceSnapshot?.actionCandidates.contains(where: { $0.id == id }) == true else {
            selectedAgentWorkspaceCandidateIDs.remove(id)
            return
        }
        if selected {
            selectedAgentWorkspaceCandidateIDs.insert(id)
        } else {
            selectedAgentWorkspaceCandidateIDs.remove(id)
        }
    }

    func setAgentWorkspaceCandidates(
        _ candidates: [AgentWorkspaceActionCandidate],
        selected: Bool
    ) {
        let ids = Set(candidates.map(\.id))
        if selected {
            selectedAgentWorkspaceCandidateIDs.formUnion(ids)
        } else {
            selectedAgentWorkspaceCandidateIDs.subtract(ids)
        }
    }

    func createAgentWorkspaceRecovery() async {
        guard !demoMode, !agentWorkspaceRecoveryPhase.isBusy else { return }
        guard agentWorkspaceSnapshot?.isComplete == true else {
            agentWorkspaceRecoveryMessage = "本次扫描或活跃文件确认不完整，不能执行安全处置。"
            agentWorkspaceRecoveryMessageIsWarning = true
            return
        }
        let candidates = selectedAgentWorkspaceCandidates
        guard !candidates.isEmpty else {
            agentWorkspaceRecoveryMessage = "请先选择至少一个满足静置门槛的可处置文件。"
            agentWorkspaceRecoveryMessageIsWarning = true
            return
        }
        agentWorkspaceRecoveryPhase = .creatingBackup
        agentWorkspaceRecoveryMessage = "正在创建并校验本机压缩备份；完成前不会移动原文件。"
        agentWorkspaceRecoveryMessageIsWarning = false
        do {
            let result = try await agentWorkspaceRecoveryService.createRecovery(candidates: candidates)
            selectedAgentWorkspaceCandidateIDs.subtract(candidates.map(\.id))
            await prepareAgentRecoveryRecords(force: true)
            let delta = result.record.apfsDeltaBytes ?? 0
            let deltaText: String
            if delta > 0 {
                deltaText = CNL10n.format("APFS 可用空间实测增加 %@。", String(describing: CleanNestFormatting.bytes(delta)))
            } else if delta < 0 {
                deltaText = CNL10n.format("APFS 可用空间实测减少 %@；压缩备份当前大于释放收益。", String(describing: CleanNestFormatting.bytes(-delta)))
            } else {
                deltaText = "APFS 可用空间实测没有可确认变化。"
            }
            agentWorkspaceRecoveryMessage = CNL10n.format("已处理 %@ 个文件，Agent 目录减少 %@；%@ 可随时从本页恢复。", String(describing: result.record.items.count), String(describing: CleanNestFormatting.bytes(result.record.originalAllocatedBytes)), String(describing: deltaText))
            agentWorkspaceRecoveryMessageIsWarning = delta <= 0
            addActivity(
                title: "Agent 安全处置",
                detail: CNL10n.format("压缩备份已校验并保存在本机恢复区；%@", String(describing: deltaText)),
                outcome: result.record.pendingOriginalBytes == 0 ? .success : .partial,
                affectedItems: result.record.items.count,
                bytes: max(0, delta),
                category: .cleanup
            )
            agentWorkspaceRecoveryPhase = .idle
            await refreshCurrentAgentWorkspaceSurface()
            refreshDiskCapacity()
        } catch {
            let message = error.localizedDescription
            agentWorkspaceRecoveryPhase = .failed(message)
            agentWorkspaceRecoveryMessage = message
            agentWorkspaceRecoveryMessageIsWarning = true
            addActivity(
                title: "Agent 安全处置",
                detail: CNL10n.format("没有完成：%@", String(describing: message)),
                outcome: .failed,
                affectedItems: candidates.count,
                category: .cleanup
            )
        }
    }

    func restoreAgentWorkspaceRecovery(_ record: AgentWorkspaceRecoveryRecord) async {
        guard !demoMode, !agentWorkspaceRecoveryPhase.isBusy, record.status != .restored else { return }
        agentWorkspaceRecoveryPhase = .restoring(record.id)
        agentWorkspaceRecoveryMessage = "正在核对原位置；如果 Agent 已新建同名文件，恢复会停止而不会覆盖。"
        agentWorkspaceRecoveryMessageIsWarning = false
        do {
            let result = try await agentWorkspaceRecoveryService.restore(operationID: record.id)
            await prepareAgentRecoveryRecords(force: true)
            agentWorkspaceRecoveryMessage = CNL10n.format("已恢复 %@ 个文件；压缩备份仍保留在本机恢复区。", String(describing: result.record.items.count))
            agentWorkspaceRecoveryMessageIsWarning = false
            addActivity(
                title: "恢复 Agent 文件",
                detail: "已从校验过的本机备份恢复；未覆盖 Agent 后来生成的文件。",
                outcome: .success,
                affectedItems: result.record.items.count,
                category: .other
            )
            agentWorkspaceRecoveryPhase = .idle
            await refreshCurrentAgentWorkspaceSurface()
            refreshDiskCapacity()
        } catch {
            let message = error.localizedDescription
            agentWorkspaceRecoveryPhase = .failed(message)
            agentWorkspaceRecoveryMessage = message
            agentWorkspaceRecoveryMessageIsWarning = true
            addActivity(
                title: "恢复 Agent 文件",
                detail: CNL10n.format("没有完成：%@", String(describing: message)),
                outcome: .failed,
                affectedItems: record.items.count,
                category: .other
            )
        }
    }

    func openAgentWorkspaceRecoveryFolder() {
        let url = CleanNestDataPaths.agentWorkspaceRecoveryDirectory()
        Task {
            let created = await receiptWrites.readOrdered {
                (try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)) != nil
            }
            if created { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }

    func prepareAgentRecoveryRecords(force: Bool = false) async {
        guard !demoMode, force || !hasLoadedAgentWorkspaceRecoveryRecords else { return }
        let request = UUID()
        recoveryLoadID = request
        let result = await Task.detached(priority: .utility) { [agentWorkspaceRecoveryService] in
            Result { try agentWorkspaceRecoveryService.listRecords() }
        }.value
        guard !Task.isCancelled, recoveryLoadID == request else { return }
        hasLoadedAgentWorkspaceRecoveryRecords = true
        switch result {
        case .success(let records): agentWorkspaceRecoveryRecords = records
        case .failure(let error):
            lastTechnicalDetail = CNL10n.format("Agent 恢复记录无法读取：%@", error.localizedDescription)
        }
    }

    func setNativeGitRepository(_ url: URL?) async {
        nativeGitRepository = url?.standardizedFileURL
        await refreshNativeDeveloperStorage()
    }

    func refreshNativeDeveloperStorage() async {
        guard !demoMode, !nativeDeveloperStorageIsRefreshing else { return }
        nativeDeveloperStorageIsRefreshing = true
        let repository = nativeGitRepository
        nativeDeveloperStorageSnapshot = await nativeDeveloperStorageInspector.inspect(
            gitRepository: repository
        )
        nativeDeveloperStorageIsRefreshing = false
    }

    func runNativeDeveloperStorageCleanup(_ requestedTool: NativeDeveloperStorageTool) async {
        guard !demoMode,
              nativeDeveloperStorageActionTool == nil,
              [.gitWorktree, .homebrew, .uv, .pnpm, .xcodeSimulator, .huggingFace].contains(requestedTool) else { return }
        nativeDeveloperStorageActionTool = requestedTool
        nativeDeveloperStorageMessage = "正在重新生成原生预演与安全检查，执行范围不会沿用过期预览。"
        nativeDeveloperStorageMessageIsWarning = false

        let refreshed = await nativeDeveloperStorageInspector.inspect(gitRepository: nativeGitRepository)
        nativeDeveloperStorageSnapshot = refreshed
        guard let entry = refreshed.entries.first(where: { $0.tool == requestedTool }),
              entry.state == .ready,
              entry.supportsNativeCleanup,
              let executablePath = entry.executablePath else {
            nativeDeveloperStorageActionTool = nil
            nativeDeveloperStorageMessage = "原生预演已变化或不再可用，没有执行清理。"
            nativeDeveloperStorageMessageIsWarning = true
            return
        }

        let executableURL = URL(fileURLWithPath: executablePath)
        let before = await diskFreeSpaceBytes()
        do {
            switch requestedTool {
            case .gitWorktree:
                let targets = entry.targetPaths.isEmpty ? [entry.scopePath].compactMap { $0 } : entry.targetPaths
                guard !targets.isEmpty else {
                    nativeDeveloperStorageActionTool = nil
                    nativeDeveloperStorageMessage = "Git 仓库范围已经丢失，没有执行 prune。"
                    nativeDeveloperStorageMessageIsWarning = true
                    return
                }
                for repoPath in targets {
                    let result = try await commandRunner.run(
                        executable: executableURL,
                        arguments: ["-C", repoPath, "worktree", "prune", "--verbose"],
                        timeout: 20
                    )
                    guard result.exitCode == 0 else {
                        throw CommandRunnerError.nonZeroExit(result)
                    }
                }
            case .homebrew:
                let result = try await commandRunner.run(
                    executable: executableURL,
                    arguments: ["cleanup", "-s"],
                    environment: NativeDeveloperStorageInspector.homebrewSafeEnvironment,
                    timeout: 120
                )
                guard result.exitCode == 0 else {
                    throw CommandRunnerError.nonZeroExit(result)
                }
            case .uv:
                let result = try await commandRunner.run(
                    executable: executableURL,
                    arguments: ["cache", "prune", "--no-config", "--offline"],
                    environment: NativeDeveloperStorageInspector.uvOfflineEnvironment,
                    timeout: 90
                )
                guard result.exitCode == 0 else {
                    throw CommandRunnerError.nonZeroExit(result)
                }
            case .pnpm:
                let result = try await commandRunner.run(
                    executable: executableURL,
                    arguments: ["store", "prune"],
                    environment: NativeDeveloperStorageInspector.pnpmSafeEnvironment,
                    timeout: 120
                )
                guard result.exitCode == 0 else {
                    throw CommandRunnerError.nonZeroExit(result)
                }
            case .xcodeSimulator:
                let result = try await commandRunner.run(
                    executable: executableURL,
                    arguments: ["delete", "unavailable"],
                    timeout: 120
                )
                guard result.exitCode == 0 else {
                    throw CommandRunnerError.nonZeroExit(result)
                }
            case .huggingFace:
                let result = try await commandRunner.run(
                    executable: executableURL,
                    arguments: ["cache", "prune", "--yes"],
                    environment: NativeDeveloperStorageInspector.huggingFaceOfflineEnvironment,
                    timeout: 120
                )
                guard result.exitCode == 0 else {
                    throw CommandRunnerError.nonZeroExit(result)
                }
            case .xcodeSimRuntime, .docker, .npm, .pip:
                nativeDeveloperStorageActionTool = nil
                return
            }

            let after = await diskFreeSpaceBytes()
            let delta = max(0, after - before)
            nativeDeveloperStorageMessage = CNL10n.format("%@ 原生清理已完成；APFS 可用空间实测增加 %@。", String(describing: requestedTool.displayName), String(describing: CleanNestFormatting.bytes(delta)))
            nativeDeveloperStorageMessageIsWarning = false
            addActivity(
                title: CNL10n.format("%@ 原生清理", String(describing: requestedTool.displayName)),
                detail: CNL10n.format("执行前重新通过官方预演检查；APFS 前后实测增加 %@。", String(describing: CleanNestFormatting.bytes(delta))),
                outcome: .success,
                affectedItems: 1,
                bytes: delta,
                category: .cleanup
            )
            nativeDeveloperStorageSnapshot = await nativeDeveloperStorageInspector.inspect(
                gitRepository: nativeGitRepository
            )
            refreshDiskCapacity()
        } catch {
            let message = error.localizedDescription
            nativeDeveloperStorageMessage = CNL10n.format("%@ 没有完成：%@", String(describing: requestedTool.displayName), String(describing: message))
            nativeDeveloperStorageMessageIsWarning = true
            addActivity(
                title: CNL10n.format("%@ 原生清理", String(describing: requestedTool.displayName)),
                detail: CNL10n.format("没有完成：%@", String(describing: message)),
                outcome: .failed,
                category: .cleanup
            )
        }
        nativeDeveloperStorageActionTool = nil
    }

    func startAgentWorkspaceMonitoring() {
        guard !demoMode, applicationIsActive,
              selection == .agentWorkspace,
              activeLifecyclePage == .agentWorkspace else { return }
        agentWorkspaceMonitorTask?.cancel()
        agentWorkspaceMonitorTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(300))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled,
                      self.applicationIsActive,
                      self.selection == .agentWorkspace,
                      self.activeLifecyclePage == .agentWorkspace else { return }
                await self.refreshCurrentAgentWorkspaceSurface()
            }
        }
    }

    func loadAgentWorkspaceObservation() async -> AgentWorkspaceObservation? {
        await receiptWrites.readOrdered {
            guard let data = try? Data(contentsOf: CleanNestDataPaths.agentWorkspaceObservation()) else { return nil }
            return try? JSONDecoder().decode(AgentWorkspaceObservation.self, from: data)
        }
    }

    func saveAgentWorkspaceSummary(_ summary: AgentWorkspaceSummary) {
        guard !demoMode else { return }
        agentWorkspaceSummary = summary
        receiptWrites.async { [weak self] in
            do {
                try AgentWorkspaceSummaryPersistence.save(summary, to: CleanNestDataPaths.agentWorkspaceSummary())
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.lastTechnicalDetail = CNL10n.format("Agent 聚合摘要未能保存：%@", error.localizedDescription)
                }
            }
        }
    }

    func saveAgentWorkspaceObservation(_ observation: AgentWorkspaceObservation) {
        guard !demoMode else { return }
        receiptWrites.async { [weak self] in
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(observation)
                let url = CleanNestDataPaths.agentWorkspaceObservation()
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.lastTechnicalDetail = CNL10n.format("Agent 工作区基线未能保存：%@", error.localizedDescription)
                }
            }
        }
    }
}

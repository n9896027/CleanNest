import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


@MainActor
extension AppStore {
    var localAIIsReady: Bool {
        if case .ready = localAIServiceState { return true }
        return false
    }

    var localAIModelDisplayName: String {
        if case .ready(let modelID) = localAIServiceState { return modelID }
        let preferredServiceModel = localAIServiceModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !preferredServiceModel.isEmpty { return preferredServiceModel }
        let trimmed = localAIModelPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "未选择模型" }
        return localAIModelDescriptor(path: trimmed)?.displayName
            ?? URL(fileURLWithPath: trimmed).lastPathComponent
    }

    var primaryLocalModelRuntime: LocalModelRuntimeInstance? {
        localModelRuntimeSnapshot.primaryInstance
    }

    var localModelRuntimeStatusTitle: String {
        switch localModelDiscoveryPhase {
        case .discovering:
            return "正在发现本地模型"
        case .runningHealthy:
            let count = localModelRuntimeSnapshot.healthyInstances.count
            // Services ≠ models: one oMLX service can host several loaded models (the capsule counts models).
            let modelCount = Set(localModelRuntimeSnapshot.healthyInstances.flatMap { instance in
                ([instance.defaultModelID].compactMap { $0 } + instance.modelIDs).filter { !$0.isEmpty }
            }).count
            if count == 1 && modelCount > 1 {
                return CNL10n.format("1 个模型服务运行中 · 已载入 %@ 个模型", String(describing: modelCount))
            }
            return count == 1 ? "1 个模型服务健康运行" : CNL10n.format("%@ 个模型服务健康运行", String(describing: count))
        case .runningUnverified:
            return "发现运行迹象，等待确认"
        case .failed:
            return "运行时检查没有完成"
        case .stopped:
            return "当前没有模型在运行"
        case .unknown:
            return "尚未检查本地模型"
        }
    }

    var localModelStartReadiness: LocalModelStartReadiness {
        let modelPath = localAIModelPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let executablePath = localAIExecutablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelIsComplete = !modelPath.isEmpty && localAIModelDescriptor(path: modelPath) != nil
        guard executablePath.isEmpty || FileManager.default.isExecutableFile(atPath: executablePath) else {
            return .configurationMissing("所选模型服务程序不存在或不可执行。")
        }
        return LocalModelStartPolicy.evaluate(
            modelIsComplete: modelIsComplete,
            executablePath: executablePath,
            configuredPort: (try? LocalAIEndpoint(rawValue: localAIEndpoint))?.port,
            runtimes: localModelRuntimeSnapshot.instances,
            isBusy: localAIServiceState.isBusy
        )
    }

    var configuredLocalModelCanStart: Bool {
        localModelStartReadiness.canStart
    }

    func localAIModelDescriptor(path: String) -> LocalModelDescriptor? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, (trimmed as NSString).isAbsolutePath else { return nil }
        let standardized = URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL.path
        return localAIAvailableModels.first { $0.path == standardized }
            ?? localModelCatalog.descriptor(at: URL(fileURLWithPath: standardized, isDirectory: true))
    }

    func refreshLocalModelCatalog() async {
        guard !demoMode else {
            localAIModelCatalogIsRefreshing = false
            localAIModelCatalogDiagnostic = "演示模式：1 个合成模型，不读取本机模型目录。"
            return
        }
        guard !localAIModelCatalogIsRefreshing else { return }
        localAIModelCatalogIsRefreshing = true
        localAIModelCatalogDiagnostic = "正在扫描常用模型目录…"

        let catalog = localModelCatalog
        let home = FileManager.default.homeDirectoryForCurrentUser
        let currentPath = localAIModelPath
        let recentPaths = settings.stringArray(forKey: "recentLocalAIModelPaths") ?? []
        let models = await Task.detached(priority: .utility) {
            catalog.discover(
                homeDirectory: home,
                additionalPaths: [currentPath] + recentPaths
            )
        }.value

        localAIAvailableModels = models
        localAIModelCatalogIsRefreshing = false
        localAIModelCatalogDiagnostic = models.isEmpty
            ? "未发现完整模型，可手动选择包含 config.json 与 safetensors 的目录。"
            : CNL10n.format("发现 %@ 个可用的 MLX 模型。", String(describing: models.count))
    }

    func refreshLocalModelRuntimes(force: Bool = false) async {
        guard !demoMode else { return }
        guard force || !localModelDiscoveryIsRunning else { return }
        let discoveryID = UUID()
        localModelDiscoveryID = discoveryID
        localModelDiscoveryIsRunning = true
        let isInitialCheck = localModelRuntimeSnapshot.capturedAt == .distantPast
        if force || isInitialCheck {
            localModelDiscoveryPhase = .discovering
            localModelRuntimeDiagnostic = "正在交叉检查进程、监听端口与平台 API…"
        }
        let discovery = localModelRuntimeDiscovery
        let endpoint = localAIEndpoint
        let configuredModelID = localAIServiceModelID
        let previousSnapshot = localModelRuntimeSnapshot
        let canUseFastIdleGate = !force && !isInitialCheck && selection != .models
        let snapshot = await Task.detached(priority: .utility) {
            await discovery.discover(
                configuredEndpoint: endpoint,
                configuredModelID: configuredModelID,
                allowFastIdleReturn: canUseFastIdleGate,
                retainedStoppedInstances: previousSnapshot.instances
            )
        }.value
        guard localModelDiscoveryID == discoveryID else { return }
        let verified = snapshot.markingOwned(processID: localAIRuntime.ownedProcessIdentifier)
        let previousActiveIDs = previousSnapshot.instances
            .filter { $0.phase == .runningHealthy || $0.phase == .runningUnverified }
            .flatMap(\.modelIDs)
        let nextActiveIDs = verified.instances
            .filter { $0.phase == .runningHealthy || $0.phase == .runningUnverified }
            .flatMap(\.modelIDs)
        let previousPIDs = Set(previousSnapshot.instances.compactMap { $0.process?.pid })
        let nextPIDs = Set(verified.instances.compactMap { $0.process?.pid })
        let modelIdentityChanged = previousActiveIDs != nextActiveIDs
            || previousPIDs != nextPIDs
            || previousSnapshot.phase != verified.phase
            || isInitialCheck
        let topologyChanged = previousSnapshot.instances != verified.instances
            || previousSnapshot.diagnostic != verified.diagnostic
            || isInitialCheck
        if topologyChanged || force || selection == .models {
            localModelRuntimeSnapshot = verified
        }
        if localModelDiscoveryPhase != verified.phase {
            localModelDiscoveryPhase = verified.phase
        }
        if localModelRuntimeDiagnostic != verified.diagnostic {
            localModelRuntimeDiagnostic = verified.diagnostic
        }
        localModelDiscoveryIsRunning = false
        if modelIdentityChanged && !quietMenuBar {
            await refreshUnifiedMemorySandbox(force: true)
        } else if topologyChanged && (!quietMenuBar || desktopWidgetsEnabled) {
            scheduleWidgetSnapshotSync()
        }
        let transitions = LocalModelRuntimeTransitionDetector.compare(
            previous: previousSnapshot,
            current: verified
        )
        if !transitions.isEmpty {
            localModelRuntimeTransitions.insert(contentsOf: transitions.reversed(), at: 0)
            localModelRuntimeTransitions = Array(localModelRuntimeTransitions.prefix(24))
        }
        if selection == .agentWorkspace {
            await refreshAgentDependencyGraph()
        }
        if !quietMenuBar && (selection == .models || localModelStorageLedger.capturedAt == .distantPast) {
            await refreshLocalModelStorageLedger()
        }
    }

    func clearLocalModelStorageMessage() {
        localModelStorageMessage = nil
        localModelStorageMessageIsWarning = false
    }

    func refreshLocalModelStorageLedger() async {
        guard !demoMode else { return }
        guard !localModelStorageLedgerIsRefreshing else { return }
        localModelStorageLedgerIsRefreshing = true
        let inspector = localModelStorageInspector
        let home = FileManager.default.homeDirectoryForCurrentUser
        let runtimeSnapshot = localModelRuntimeSnapshot
        let configuredPath = localAIModelPath
        let configuredModelID = localAIServiceModelID
        let recentPaths = settings.stringArray(forKey: "recentLocalAIModelPaths") ?? []
        let snapshot = await Task.detached(priority: .utility) {
            let host = CleanNestCLIRunner.LiveAdvisorHostScannerOverrides.live
            async let commands = host.modelCommands()
            async let paths = host.openFiles()
            return await inspector.inspect(
                homeDirectory: home,
                runtimeSnapshot: runtimeSnapshot,
                configuredModelPath: configuredPath,
                configuredServiceModelID: configuredModelID,
                additionalMLXPaths: [configuredPath] + recentPaths,
                processCommands: commands, openFilePaths: paths ?? []
            )
        }.value
        localModelStorageLedger = snapshot
        localModelStorageLedgerIsRefreshing = false
        if storageScanCompleted { recomputeSpaceSavingAdvisorReport() }
        await Task.detached(priority: .utility) {
            try? LocalModelLedgerPersistence.save(snapshot, to: CleanNestDataPaths.localModelLedgerSnapshot())
        }.value
    }

    func removeOllamaModelFromLedger(_ requestedEntry: LocalModelStorageEntry) async {
        guard !demoMode else {
            localModelStorageMessage = CNL10n.string("演示模式不会移除任何模型。")
            localModelStorageMessageIsWarning = true
            return
        }
        guard localModelStorageActionID == nil else { return }
        guard requestedEntry.source == .ollama,
              let tag = requestedEntry.ollamaTag,
              LocalModelStorageInspector.isValidOllamaModelTag(tag) else {
            localModelStorageMessage = CNL10n.string("模型标签未通过安全校验，没有执行移除。")
            localModelStorageMessageIsWarning = true
            return
        }
        let candidatePaths = [
            "/opt/homebrew/bin/ollama",
            "/usr/local/bin/ollama",
            "/Applications/Ollama.app/Contents/Resources/ollama"
        ]
        guard let ollamaPath = candidatePaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            localModelStorageMessage = CNL10n.string("本机未发现可执行文件 ollama，无法执行官方受控移除。")
            localModelStorageMessageIsWarning = true
            return
        }

        localModelStorageActionID = requestedEntry.id
        localModelStorageMessage = CNL10n.string("正在重新核对模型运行态、配置引用与清单摘要…")
        localModelStorageMessageIsWarning = false
        defer { localModelStorageActionID = nil }

        await refreshLocalModelRuntimes(force: true)
        await refreshLocalModelStorageLedger()

        guard let liveEntry = localModelStorageLedger.entries.first(where: { $0.id == requestedEntry.id }),
              liveEntry.manifestDigest == requestedEntry.manifestDigest,
              liveEntry.canRemoveWithOllamaCLI,
              !liveEntry.isLocked else {
            localModelStorageMessage = CNL10n.string("模型状态、清单或锁定条件已发生变化；CleanNest 已中止移除。")
            localModelStorageMessageIsWarning = true
            return
        }

        let before = await diskFreeSpaceBytes()
        do {
            let result = try await commandRunner.run(
                executable: URL(fileURLWithPath: ollamaPath),
                arguments: ["rm", tag],
                timeout: 60
            )
            guard result.exitCode == 0 else {
                throw CommandRunnerError.nonZeroExit(result)
            }
            let after = await diskFreeSpaceBytes()
            let delta = max(0, after - before)
            localModelStorageMessage = CNL10n.format(
                "已通过 ollama rm 移除 %@；APFS 可用空间实测增加 %@。",
                tag,
                CleanNestFormatting.bytes(delta)
            )
            localModelStorageMessageIsWarning = false
            addActivity(
                title: "移除闲置本地模型",
                detail: CNL10n.format("Ollama · %@ · APFS 实测增加 %@", tag, CleanNestFormatting.bytes(delta)),
                outcome: .success,
                affectedItems: 1,
                bytes: delta,
                category: .cleanup
            )
            await refreshLocalModelStorageLedger()
            refreshDiskCapacity()
        } catch {
            let reason = error.localizedDescription
            localModelStorageMessage = CNL10n.format("没有完成 %@ 的移除：%@", tag, reason)
            localModelStorageMessageIsWarning = true
            addActivity(
                title: "移除闲置本地模型",
                detail: CNL10n.format("Ollama · %@ · %@", tag, reason),
                outcome: .failed,
                category: .cleanup
            )
        }
    }

    func previewHuggingFaceModelRemoval(_ requestedEntry: LocalModelStorageEntry) async {
        guard !demoMode else {
            localModelStorageMessage = CNL10n.string("演示模式不会执行 hf 缓存预演或移除。")
            localModelStorageMessageIsWarning = true
            return
        }
        guard localModelStorageActionID == nil, !isPreviewingHuggingFaceRemoval else { return }
        guard requestedEntry.source == .huggingFace,
              let repoID = requestedEntry.huggingFaceRepoID,
              let targetArgument = LocalModelStorageInspector.huggingFaceCacheTarget(forRepoID: repoID) else {
            localModelStorageMessage = CNL10n.string("仓库标识未通过安全校验，没有运行预演。")
            localModelStorageMessageIsWarning = true
            return
        }
        guard let hfExecutable = NativeDeveloperStorageInspector.locateHuggingFaceCLI() else {
            localModelStorageMessage = CNL10n.string("本机未发现可执行文件 hf，无法执行离线缓存预演与移除。")
            localModelStorageMessageIsWarning = true
            return
        }

        localModelStorageActionID = requestedEntry.id
        isPreviewingHuggingFaceRemoval = true
        localModelStorageMessage = CNL10n.string("正在离线重新核对运行态、配置引用并运行 hf cache rm --dry-run…")
        localModelStorageMessageIsWarning = false
        defer {
            localModelStorageActionID = nil
            isPreviewingHuggingFaceRemoval = false
        }

        await refreshLocalModelRuntimes(force: true)
        await refreshLocalModelStorageLedger()

        guard let liveEntry = localModelStorageLedger.entries.first(where: { $0.id == requestedEntry.id }),
              liveEntry.huggingFaceRepoID == repoID,
              liveEntry.canRemoveWithHuggingFaceCLI,
              !liveEntry.isLocked else {
            localModelStorageMessage = CNL10n.string("模型锁定状态或仓库路径已发生变化；CleanNest 已中止预演。")
            localModelStorageMessageIsWarning = true
            return
        }

        do {
            let result = try await commandRunner.run(
                executable: hfExecutable,
                arguments: ["cache", "rm", targetArgument, "--dry-run"],
                environment: NativeDeveloperStorageInspector.huggingFaceOfflineEnvironment,
                timeout: 30
            )
            guard result.exitCode == 0 else {
                throw CommandRunnerError.nonZeroExit(result)
            }
            guard let preview = NativeDeveloperStorageInspector.parseHuggingFaceCacheRemovalDryRun(
                entryID: liveEntry.id,
                repoID: repoID,
                executablePath: hfExecutable.path,
                stdout: result.standardOutput,
                stderr: result.standardError
            ) else {
                localModelStorageMessage = CNL10n.string("无法解析 hf 离线预演输出；未开放移除。")
                localModelStorageMessageIsWarning = true
                return
            }
            pendingHuggingFaceRemovalEntry = liveEntry
            pendingHuggingFaceRemovalPreview = preview
            localModelStorageMessage = nil
            localModelStorageMessageIsWarning = false
        } catch {
            let reason = error.localizedDescription
            localModelStorageMessage = CNL10n.format("没有完成 %@ 的离线预演：%@", repoID, reason)
            localModelStorageMessageIsWarning = true
        }
    }

    func dismissHuggingFaceModelRemovalPreview() {
        pendingHuggingFaceRemovalPreview = nil
        pendingHuggingFaceRemovalEntry = nil
    }

    func executeHuggingFaceModelRemoval(
        _ requestedEntry: LocalModelStorageEntry,
        preview: HuggingFaceCacheRemovalPreview
    ) async {
        guard !demoMode else {
            localModelStorageMessage = CNL10n.string("演示模式不会移除任何模型。")
            localModelStorageMessageIsWarning = true
            return
        }
        guard localModelStorageActionID == nil else { return }
        guard requestedEntry.source == .huggingFace,
              let repoID = requestedEntry.huggingFaceRepoID,
              let targetArgument = LocalModelStorageInspector.huggingFaceCacheTarget(forRepoID: repoID),
              targetArgument == preview.targetArgument else {
            localModelStorageMessage = CNL10n.string("仓库标识或预演参数不匹配，没有执行移除。")
            localModelStorageMessageIsWarning = true
            return
        }
        guard let hfExecutable = NativeDeveloperStorageInspector.locateHuggingFaceCLI() else {
            localModelStorageMessage = CNL10n.string("本机未发现可执行文件 hf，无法执行官方受控移除。")
            localModelStorageMessageIsWarning = true
            return
        }

        localModelStorageActionID = requestedEntry.id
        localModelStorageMessage = CNL10n.string("正在离线复核模型锁定状态并执行 hf cache rm…")
        localModelStorageMessageIsWarning = false
        defer { localModelStorageActionID = nil }

        await refreshLocalModelRuntimes(force: true)
        await refreshLocalModelStorageLedger()

        guard let liveEntry = localModelStorageLedger.entries.first(where: { $0.id == requestedEntry.id }),
              liveEntry.huggingFaceRepoID == repoID,
              liveEntry.canRemoveWithHuggingFaceCLI,
              !liveEntry.isLocked else {
            localModelStorageMessage = CNL10n.string("模型锁定状态或仓库路径已发生变化；CleanNest 已中止移除。")
            localModelStorageMessageIsWarning = true
            return
        }

        let before = await diskFreeSpaceBytes()
        do {
            let result = try await commandRunner.run(
                executable: hfExecutable,
                arguments: ["cache", "rm", targetArgument, "--yes"],
                environment: NativeDeveloperStorageInspector.huggingFaceOfflineEnvironment,
                timeout: 120
            )
            guard result.exitCode == 0 else {
                throw CommandRunnerError.nonZeroExit(result)
            }
            let after = await diskFreeSpaceBytes()
            let delta = max(0, after - before)
            localModelStorageMessage = CNL10n.format(
                "已离线通过 hf cache rm 移除 %@；APFS 可用空间实测增加 %@。",
                repoID,
                CleanNestFormatting.bytes(delta)
            )
            localModelStorageMessageIsWarning = false
            addActivity(
                title: "移除闲置本地模型",
                detail: CNL10n.format("Hugging Face · %@ · APFS 实测增加 %@", repoID, CleanNestFormatting.bytes(delta)),
                outcome: .success,
                affectedItems: 1,
                bytes: delta,
                category: .cleanup
            )
            await refreshLocalModelStorageLedger()
            refreshDiskCapacity()
        } catch {
            let reason = error.localizedDescription
            localModelStorageMessage = CNL10n.format("没有完成 %@ 的移除：%@", repoID, reason)
            localModelStorageMessageIsWarning = true
            addActivity(
                title: "移除闲置本地模型",
                detail: CNL10n.format("Hugging Face · %@ · %@", repoID, reason),
                outcome: .failed,
                category: .cleanup
            )
        }
    }

    func trashOllamaPartialBlob(_ requestedBlob: LocalModelOrphanBlob) async {
        guard !demoMode else {
            localModelStorageMessage = CNL10n.string("演示模式不会移动任何文件。")
            localModelStorageMessageIsWarning = true
            return
        }
        guard localModelStorageActionID == nil else { return }

        localModelStorageActionID = "partial:\(requestedBlob.id)"
        localModelStorageMessage = CNL10n.string("正在重新核对 Ollama 引用图、文件身份与活跃占用…")
        localModelStorageMessageIsWarning = false
        defer { localModelStorageActionID = nil }

        await refreshLocalModelStorageLedger()

        guard localModelStorageLedger.ollamaGraphIsComplete,
              let liveBlob = localModelStorageLedger.orphanBlobs.first(where: { $0.id == requestedBlob.id }),
              liveBlob.fileIdentity != nil,
              liveBlob.fileIdentity == requestedBlob.fileIdentity,
              LocalModelStorageInspector.evaluatePartialBlobEligibility(
                  liveBlob,
                  ollamaGraphIsComplete: true
              ) == .eligibleForTrash,
              let rawPath = liveBlob.filePath else {
            localModelStorageMessage = CNL10n.string("中断块状态、引用图或静置时长已变化；CleanNest 已中止移动。")
            localModelStorageMessageIsWarning = true
            return
        }

        let candidate = CleanupCandidate(
            id: liveBlob.id,
            name: liveBlob.fileName,
            url: URL(fileURLWithPath: rawPath, isDirectory: false),
            kind: .appCache,
            allocatedBytes: liveBlob.allocatedBytes,
            modifiedAt: liveBlob.modifiedAt,
            isRecommended: false,
            detail: "Ollama 中断下载临时块（≥ 24 小时未修改）",
            fileIdentity: liveBlob.fileIdentity
        )
        guard let execution = await beginCleanupExecution(candidates: [candidate]) else { return }

        let outcome = await trashService.trashOllamaPartialBlob(liveBlob)
        let (completed, ledgerPersisted) = await completeCleanupExecution(execution, outcomes: [outcome])
        guard ledgerPersisted else {
            localModelStorageMessage = warnUnrecordedCleanup(completed, title: "清理 Ollama 中断下载块")
            localModelStorageMessageIsWarning = true
            await refreshLocalModelStorageLedger()
            return
        }
        let movedOK = completed.items.first?.status == .movedToTrash

        if movedOK {
            localModelStorageMessage = CNL10n.format(
                "已将中断下载块 %@（%@）移入废纸篓并记入恢复账本；清空前可一键放回。",
                liveBlob.fileName,
                CleanNestFormatting.bytes(liveBlob.allocatedBytes)
            )
            localModelStorageMessageIsWarning = false
            addActivity(
                title: "清理 Ollama 中断下载块",
                detail: CNL10n.format("%@（%@）已移入废纸篓。", liveBlob.fileName, CleanNestFormatting.bytes(liveBlob.allocatedBytes)),
                outcome: .success,
                affectedItems: 1,
                bytes: liveBlob.allocatedBytes,
                category: .cleanup,
                executionID: execution.id
            )
            await refreshLocalModelStorageLedger()
        } else {
            let reason = completed.items.first?.errorDescription ?? outcome.errorDescription ?? CNL10n.string("未通过执行前安全复核")
            localModelStorageMessage = CNL10n.format("中断下载块 %@ 保持原位：%@", liveBlob.fileName, reason)
            localModelStorageMessageIsWarning = true
            lastTechnicalDetail = outcome.technicalDescription ?? reason
            addActivity(
                title: "清理 Ollama 中断下载块",
                detail: CNL10n.format("%@ 未移动：%@", liveBlob.fileName, reason),
                outcome: .failed,
                category: .cleanup,
                executionID: execution.id
            )
        }
    }

    func setLocalModelMenuBarEnabled(_ enabled: Bool) {
        localModelMenuBarEnabled = enabled
        guard !demoMode else { return }
        settings.set(enabled, forKey: "localModelMenuBarEnabled")
        if enabled {
            startLocalModelRuntimeMonitoring()
        }
    }

    func startConfiguredLocalModelRuntime() async {
        await refreshLocalModelRuntimes(force: true)
        guard case .ready = localModelStartReadiness else {
            switch localModelStartReadiness {
            case .portOccupied(let runtime):
                localModelRuntimeDiagnostic = runtime.phase == .runningHealthy
                    ? CNL10n.format("%@ 已有健康的 %@；无需重复启动。", String(describing: runtime.primaryAddress ?? "配置端口"), String(describing: runtime.platform.displayName))
                    : CNL10n.format("%@ 已被 %@ 占用，模型 API 尚未确认。", String(describing: runtime.primaryAddress ?? "配置端口"), String(describing: runtime.process?.commandName ?? "其他进程"))
            case .configurationMissing(let detail), .unsupportedExecutable(let detail):
                localModelRuntimeDiagnostic = detail
            case .busy:
                localModelRuntimeDiagnostic = "另一项模型操作仍在进行。"
            case .ready:
                break
            }
            return
        }
        if !localAIEnabled {
            localAIEnabled = true
            if !demoMode { settings.set(true, forKey: "localAIEnabled") }
            localAIServiceState = .unchecked
        }
        await startLocalAI()
        await refreshLocalModelRuntimes()
    }

    func stopOwnedLocalModelRuntime() async {
        guard localAIRuntime.ownsRunningProcess else {
            localModelRuntimeDiagnostic = "这不是 CleanNest 启动的进程；请使用带风险确认的外部服务关闭流程。"
            return
        }
        await stopLocalAI()
        await refreshLocalModelRuntimes()
    }

    func stopExternalLocalModelRuntime(
        _ requestedRuntime: LocalModelRuntimeInstance,
        force: Bool = false
    ) async {
        guard !demoMode else {
            externalLocalModelStopMessage = "演示模式不会结束任何外部进程。"
            externalLocalModelStopMessageIsWarning = true
            return
        }
        guard stoppingExternalLocalModelRuntimeID == nil else { return }
        guard let requestedProcess = requestedRuntime.process else {
            externalLocalModelStopMessage = "外部模型服务没有可验证的进程身份。"
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            return
        }
        if let refusal = LocalModelExternalControlPolicy.refusalReason(for: requestedRuntime) {
            externalLocalModelStopMessage = refusal
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            return
        }

        stoppingExternalLocalModelRuntimeID = requestedRuntime.id
        externalLocalModelStopMessage = force
            ? "正在重新核对进程身份，准备强制结束…"
            : "正在重新核对进程身份，准备正常关闭…"
        externalLocalModelStopMessageIsWarning = false
        if !force { externalLocalModelForceCandidateID = nil }
        defer { stoppingExternalLocalModelRuntimeID = nil }

        await refreshLocalModelRuntimes(force: true)
        guard let currentRuntime = localModelRuntimeSnapshot.instances.first(where: {
            $0.process?.pid == requestedProcess.pid
                && $0.platform == requestedRuntime.platform
        }),
        let currentProcess = currentRuntime.process else {
            externalLocalModelStopMessage = "原服务已退出或身份已改变；CleanNest 没有向新进程发送信号。"
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            addActivity(
                title: "关闭外部模型服务",
                detail: CNL10n.format("%@ · PID %@ · 身份已变化", String(describing: requestedRuntime.platform.displayName), String(describing: requestedProcess.pid)),
                outcome: .failed
            )
            return
        }
        if let mismatch = LocalModelExternalControlPolicy.identityMismatchReason(
            expected: requestedProcess,
            observed: currentProcess
        ) {
            externalLocalModelStopMessage = CNL10n.format("身份复核未通过：%@ CleanNest 没有发送信号。", String(describing: mismatch))
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            addActivity(
                title: "关闭外部模型服务",
                detail: CNL10n.format("%@ · PID %@ · 身份复核失败", String(describing: requestedRuntime.platform.displayName), String(describing: requestedProcess.pid)),
                outcome: .failed
            )
            return
        }

        let inspector = processMemoryInspector
        guard let observedProcess = await Task.detached(priority: .userInitiated, operation: {
            inspector.process(pid: currentProcess.pid)
        }).value else {
            externalLocalModelStopMessage = "原服务已退出，无需再次关闭。"
            externalLocalModelStopMessageIsWarning = false
            externalLocalModelForceCandidateID = nil
            await refreshLocalModelRuntimes(force: true)
            return
        }
        if let mismatch = LocalModelExternalControlPolicy.identityMismatchReason(
            expected: currentProcess,
            observed: observedProcess
        ) {
            externalLocalModelStopMessage = CNL10n.format("系统身份复核未通过：%@ CleanNest 没有发送信号。", String(describing: mismatch))
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            addActivity(
                title: "关闭外部模型服务",
                detail: CNL10n.format("%@ · PID %@ · 系统身份复核失败", String(describing: requestedRuntime.platform.displayName), String(describing: requestedProcess.pid)),
                outcome: .failed
            )
            return
        }

        let parentOllamaCompanion: MemoryProcessSnapshot?
        if currentRuntime.supervisor == nil,
           currentRuntime.platform == .ollama,
           let ppid = currentProcess.parentPID,
           ppid > 1,
           let parent = await Task.detached(priority: .userInitiated, operation: {
               inspector.process(pid: ppid)
           }).value,
           parent.executablePath == "/Applications/Ollama.app/Contents/MacOS/Ollama",
           parent.protectionReason == nil {
            parentOllamaCompanion = parent
        } else {
            parentOllamaCompanion = nil
        }

        let result = await Task.detached(priority: .userInitiated) {
            if let parentOllamaCompanion {
                _ = inspector.terminate(parentOllamaCompanion, force: force)
            }
            return inspector.terminate(observedProcess, force: force)
        }.value
        let actionTitle = force ? "强制结束外部模型服务" : "关闭外部模型服务"
        let activityDetail = "\(currentRuntime.platform.displayName) · PID \(currentProcess.pid)"

        switch result {
        case .terminated:
            externalLocalModelStopMessage = force
                ? CNL10n.format("%@ · PID %@ 已被强制结束。模型文件和平台设置没有删除。", String(describing: currentRuntime.platform.displayName), String(describing: currentProcess.pid))
                : CNL10n.format("%@ · PID %@ 已正常退出。模型文件和平台设置没有删除。", String(describing: currentRuntime.platform.displayName), String(describing: currentProcess.pid))
            externalLocalModelStopMessageIsWarning = false
            externalLocalModelForceCandidateID = nil
            addActivity(title: actionTitle, detail: activityDetail, outcome: .success, affectedItems: 1)
            if localAIIsReady {
                invalidateCleanupAI()
                _ = invalidateDiskAI()
                localAIServiceState = .unavailable("外部模型服务已关闭")
                localAIDiagnostic = "外部模型服务已关闭"
            }

        case .stillRunning:
            externalLocalModelStopMessage = force
                ? CNL10n.format("%@ · PID %@ 仍在运行。它可能已被所属平台自动重启。", String(describing: currentRuntime.platform.displayName), String(describing: currentProcess.pid))
                : CNL10n.format("%@ · PID %@ 没有在 3 秒内退出。它可能正在保存状态；如确有需要，可再次确认后强制结束。", String(describing: currentRuntime.platform.displayName), String(describing: currentProcess.pid))
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = force ? nil : currentRuntime.id
            addActivity(title: actionTitle, detail: CNL10n.format("%@ · 仍在运行", String(describing: activityDetail)), outcome: .partial)

        case .alreadyExited:
            externalLocalModelStopMessage = "原服务已退出，无需再次关闭。"
            externalLocalModelStopMessageIsWarning = false
            externalLocalModelForceCandidateID = nil

        case .identityChanged:
            externalLocalModelStopMessage = "进程身份在关闭期间发生变化；CleanNest 没有向替换进程发送信号。"
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            addActivity(title: actionTitle, detail: CNL10n.format("%@ · 身份已变化", String(describing: activityDetail)), outcome: .failed)

        case .refused(let reason):
            externalLocalModelStopMessage = reason
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            addActivity(title: actionTitle, detail: "\(activityDetail) · \(reason)", outcome: .failed)

        case .failed(let reason):
            externalLocalModelStopMessage = CNL10n.format("没有关闭 %@：%@", String(describing: currentRuntime.platform.displayName), String(describing: reason))
            externalLocalModelStopMessageIsWarning = true
            externalLocalModelForceCandidateID = nil
            addActivity(title: actionTitle, detail: "\(activityDetail) · \(reason)", outcome: .failed)
        }

        await refreshLocalModelRuntimes(force: true)
        if case .terminated = result,
           let replacement = localModelRuntimeSnapshot.instances.first(where: {
               $0.platform == currentRuntime.platform
                   && $0.process?.pid != currentProcess.pid
                   && !$0.listeners.filter { listener in
                       currentRuntime.listeners.contains { $0.port == listener.port }
                   }.isEmpty
           }) {
            externalLocalModelStopMessage = CNL10n.format("原进程已退出，但所属平台已自动重启服务为 PID %@。", String(describing: replacement.process?.pid ?? 0))
            externalLocalModelStopMessageIsWarning = true
        }
    }

    func disableExternalLocalModelSupervisor(
        _ requestedRuntime: LocalModelRuntimeInstance
    ) async {
        guard !demoMode else {
            externalLocalModelStopMessage = "演示模式不会停用任何守护服务。"
            externalLocalModelStopMessageIsWarning = true
            return
        }
        guard stoppingExternalLocalModelRuntimeID == nil else { return }
        guard let requestedProcess = requestedRuntime.process,
              let requestedSupervisor = requestedRuntime.supervisor else {
            externalLocalModelStopMessage = "没有取得模型进程与守护服务的精确对应关系。"
            externalLocalModelStopMessageIsWarning = true
            return
        }
        if let refusal = LocalModelSupervisorControlPolicy.disableRefusalReason(
            runtime: requestedRuntime
        ) {
            externalLocalModelStopMessage = refusal
            externalLocalModelStopMessageIsWarning = true
            return
        }

        stoppingExternalLocalModelRuntimeID = requestedRuntime.id
        externalLocalModelStopMessage = "正在重新核对进程、守护标签与配置文件…"
        externalLocalModelStopMessageIsWarning = false
        externalLocalModelForceCandidateID = nil
        defer { stoppingExternalLocalModelRuntimeID = nil }

        await refreshLocalModelRuntimes(force: true)
        guard let currentRuntime = localModelRuntimeSnapshot.instances.first(where: {
            $0.process?.pid == requestedProcess.pid
                && $0.platform == requestedRuntime.platform
        }),
        let currentProcess = currentRuntime.process,
        let currentSupervisor = currentRuntime.supervisor else {
            externalLocalModelStopMessage = "模型服务或守护关系已经改变；CleanNest 没有修改 launchd。"
            externalLocalModelStopMessageIsWarning = true
            return
        }
        if let mismatch = LocalModelExternalControlPolicy.identityMismatchReason(
            expected: requestedProcess,
            observed: currentProcess
        ) ?? LocalModelSupervisorControlPolicy.identityMismatchReason(
            expected: requestedSupervisor,
            observed: currentSupervisor
        ) {
            externalLocalModelStopMessage = CNL10n.format("身份复核未通过：%@ CleanNest 没有修改 launchd。", String(describing: mismatch))
            externalLocalModelStopMessageIsWarning = true
            addActivity(
                title: "停用模型守护服务",
                detail: CNL10n.format("%@ · %@ · 身份复核失败", String(describing: requestedRuntime.platform.displayName), String(describing: requestedSupervisor.label)),
                outcome: .failed
            )
            return
        }
        if let refusal = LocalModelSupervisorControlPolicy.disableRefusalReason(
            runtime: currentRuntime
        ) {
            externalLocalModelStopMessage = refusal
            externalLocalModelStopMessageIsWarning = true
            return
        }

        do {
            let launchctl = URL(fileURLWithPath: "/bin/launchctl")
            let disableResult = try await commandRunner.run(
                executable: launchctl,
                arguments: ["disable", currentSupervisor.serviceTarget],
                timeout: 5
            )
            guard disableResult.exitCode == 0 else {
                externalLocalModelStopMessage = CNL10n.format("launchd 没有接受停用请求（退出码 %@）；当前进程未被关闭。", String(describing: disableResult.exitCode))
                externalLocalModelStopMessageIsWarning = true
                addActivity(
                    title: "停用模型守护服务",
                    detail: CNL10n.format("%@ · %@ · 停用失败", String(describing: currentRuntime.platform.displayName), String(describing: currentSupervisor.label)),
                    outcome: .failed
                )
                return
            }

            let bootoutResult = try await commandRunner.run(
                executable: launchctl,
                arguments: ["bootout", currentSupervisor.serviceTarget],
                timeout: 8
            )
            // Large local models (e.g. 70GB+ MLX weights) may take ~1-2s to
            // unmap Metal wired pages on SIGTERM before exiting.
            for _ in 0..<6 {
                if Darwin.kill(currentProcess.pid, 0) != 0 && errno == ESRCH {
                    break
                }
                try? await Task.sleep(for: .milliseconds(400))
            }
            await refreshLocalModelRuntimes(force: true)

            let stillRunning = localModelRuntimeSnapshot.instances.contains { instance in
                instance.supervisor?.label == currentSupervisor.label
                    && instance.process != nil
            }
            let disabledSupervisor = localModelRuntimeSnapshot.instances
                .compactMap(\.supervisor)
                .first { $0.id == currentSupervisor.id && $0.isDisabled }

            if !stillRunning, disabledSupervisor != nil {
                externalLocalModelStopMessage = CNL10n.format("%@ 已停用，PID %@ 已退出；launchd 不会再次自动拉起。可在本页重新启用。", String(describing: currentSupervisor.label), String(describing: currentProcess.pid))
                externalLocalModelStopMessageIsWarning = false
                addActivity(
                    title: "停用模型守护服务",
                    detail: "\(currentRuntime.platform.displayName) · \(currentSupervisor.label)",
                    outcome: .success,
                    affectedItems: 1
                )
                if localAIIsReady {
                    invalidateCleanupAI()
                    _ = invalidateDiskAI()
                    localAIServiceState = .unavailable("模型守护服务已停用")
                    localAIDiagnostic = "模型守护服务已停用"
                }
            } else {
                let bootoutDetail = bootoutResult.exitCode == 0
                    ? "launchd 尚未确认服务完全退出"
                    : CNL10n.format("bootout 返回退出码 %@", String(describing: bootoutResult.exitCode))
                externalLocalModelStopMessage = CNL10n.format("自动启动已标记为停用，但 %@。请重新发现后再决定是否关闭残留进程。", String(describing: bootoutDetail))
                externalLocalModelStopMessageIsWarning = true
                addActivity(
                    title: "停用模型守护服务",
                    detail: CNL10n.format("%@ · %@ · 部分完成", String(describing: currentRuntime.platform.displayName), String(describing: currentSupervisor.label)),
                    outcome: .partial
                )
            }
        } catch is CancellationError {
            externalLocalModelStopMessage = "停用守护服务已取消；请重新发现当前状态。"
            externalLocalModelStopMessageIsWarning = true
            await refreshLocalModelRuntimes(force: true)
        } catch {
            externalLocalModelStopMessage = CNL10n.format("没有停用守护服务：%@", String(describing: error.localizedDescription))
            externalLocalModelStopMessageIsWarning = true
            await refreshLocalModelRuntimes(force: true)
        }
    }

    func enableLocalModelSupervisor(
        _ requestedRuntime: LocalModelRuntimeInstance
    ) async {
        guard !demoMode else {
            externalLocalModelStopMessage = "演示模式不会启用任何守护服务。"
            externalLocalModelStopMessageIsWarning = true
            return
        }
        guard stoppingExternalLocalModelRuntimeID == nil else { return }
        guard let requestedSupervisor = requestedRuntime.supervisor else {
            externalLocalModelStopMessage = "没有找到可重新启用的守护服务。"
            externalLocalModelStopMessageIsWarning = true
            return
        }
        if let refusal = LocalModelSupervisorControlPolicy.enableRefusalReason(
            supervisor: requestedSupervisor
        ) {
            externalLocalModelStopMessage = refusal
            externalLocalModelStopMessageIsWarning = true
            return
        }

        stoppingExternalLocalModelRuntimeID = requestedRuntime.id
        externalLocalModelStopMessage = "正在重新核对守护配置并启用…"
        externalLocalModelStopMessageIsWarning = false
        externalLocalModelForceCandidateID = nil
        defer { stoppingExternalLocalModelRuntimeID = nil }

        await refreshLocalModelRuntimes(force: true)
        guard let currentRuntime = localModelRuntimeSnapshot.instances.first(where: {
            $0.supervisor?.id == requestedSupervisor.id
        }),
        let currentSupervisor = currentRuntime.supervisor,
        let sourcePath = currentSupervisor.sourcePath else {
            externalLocalModelStopMessage = "守护配置已经消失或改变；CleanNest 没有启用服务。"
            externalLocalModelStopMessageIsWarning = true
            return
        }
        if let mismatch = LocalModelSupervisorControlPolicy.identityMismatchReason(
            expected: requestedSupervisor,
            observed: currentSupervisor
        ) {
            externalLocalModelStopMessage = CNL10n.format("守护配置复核未通过：%@", String(describing: mismatch))
            externalLocalModelStopMessageIsWarning = true
            return
        }
        if let refusal = LocalModelSupervisorControlPolicy.enableRefusalReason(
            supervisor: currentSupervisor
        ) {
            externalLocalModelStopMessage = refusal
            externalLocalModelStopMessageIsWarning = true
            return
        }

        do {
            let launchctl = URL(fileURLWithPath: "/bin/launchctl")
            let enableResult = try await commandRunner.run(
                executable: launchctl,
                arguments: ["enable", currentSupervisor.serviceTarget],
                timeout: 5
            )
            guard enableResult.exitCode == 0 else {
                externalLocalModelStopMessage = CNL10n.format("launchd 没有接受启用请求（退出码 %@）。", String(describing: enableResult.exitCode))
                externalLocalModelStopMessageIsWarning = true
                return
            }
            let bootstrapResult = try await commandRunner.run(
                executable: launchctl,
                arguments: ["bootstrap", currentSupervisor.domain, sourcePath],
                timeout: 8
            )
            if bootstrapResult.exitCode == 0,
               !currentSupervisor.runAtLoad,
               !currentSupervisor.keepAlive {
                _ = try? await commandRunner.run(
                    executable: launchctl,
                    arguments: ["kickstart", currentSupervisor.serviceTarget],
                    timeout: 5
                )
            }
            try? await Task.sleep(for: .milliseconds(650))
            await refreshLocalModelRuntimes(force: true)
            let running = localModelRuntimeSnapshot.instances.first { instance in
                instance.supervisor?.label == currentSupervisor.label
                    && instance.process != nil
            }
            if let running {
                externalLocalModelStopMessage = CNL10n.format("%@ 已重新启用，当前 PID 为 %@。", String(describing: currentSupervisor.label), String(describing: running.process?.pid ?? 0))
                externalLocalModelStopMessageIsWarning = running.phase != .runningHealthy
                addActivity(
                    title: "启用模型守护服务",
                    detail: "\(currentRuntime.platform.displayName) · \(currentSupervisor.label)",
                    outcome: running.phase == .runningHealthy ? .success : .partial,
                    affectedItems: 1
                )
                if localAIEnabled { await probeLocalAI() }
            } else {
                externalLocalModelStopMessage = bootstrapResult.exitCode == 0
                    ? "守护服务已启用，但尚未发现运行进程；它可能仍在启动或启动失败。"
                    : CNL10n.format("启用状态已恢复，但 bootstrap 返回退出码 %@。", String(describing: bootstrapResult.exitCode))
                externalLocalModelStopMessageIsWarning = true
                addActivity(
                    title: "启用模型守护服务",
                    detail: CNL10n.format("%@ · %@ · 等待启动", String(describing: currentRuntime.platform.displayName), String(describing: currentSupervisor.label)),
                    outcome: .partial
                )
            }
        } catch is CancellationError {
            externalLocalModelStopMessage = "启用守护服务已取消；请重新发现当前状态。"
            externalLocalModelStopMessageIsWarning = true
            await refreshLocalModelRuntimes(force: true)
        } catch {
            externalLocalModelStopMessage = CNL10n.format("没有启用守护服务：%@", String(describing: error.localizedDescription))
            externalLocalModelStopMessageIsWarning = true
            await refreshLocalModelRuntimes(force: true)
        }
    }

    func clearExternalLocalModelStopMessage() {
        externalLocalModelStopMessage = nil
        externalLocalModelStopMessageIsWarning = false
        externalLocalModelForceCandidateID = nil
    }

    func startLocalModelRuntimeMonitoring() {
        localModelRuntimeMonitorTask?.cancel()
        localModelRuntimeMonitorTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshLocalModelRuntimes()
            while !Task.isCancelled {
                do {
                    try await Task.sleep(
                        for: .seconds(self.localModelRuntimePollingIntervalSeconds)
                    )
                } catch {
                    break
                }
                guard !self.quietMenuBar || (self.menuBarConfiguration.isEnabled && self.localModelMenuBarEnabled) else {
                    continue
                }
                await self.refreshLocalModelRuntimes()
            }
        }
    }

    var localModelRuntimePollingIntervalSeconds: Int {
        if quietMenuBar { return 300 }
        guard applicationIsActive else { return 60 }
        if selection == .models { return 10 }
        guard localModelMenuBarEnabled else { return 60 }
        switch localModelDiscoveryPhase {
        case .runningHealthy, .runningUnverified:
            return 15
        case .unknown, .discovering, .stopped, .failed:
            return 30
        }
    }

    func setLocalAIEnabled(_ enabled: Bool) {
        localAIEnabled = enabled
        if !demoMode { settings.set(enabled, forKey: "localAIEnabled") }
        localAIProbeID = UUID()
        invalidateCleanupAI()
        invalidateDiskAI()
        localAIBenchmarkPhase = .idle
        localAIBenchmarkResult = nil
        localAIProbeLatencyMilliseconds = nil

        if enabled {
            localAIServiceState = .unchecked
            Task { await probeLocalAI() }
        } else {
            localAIRuntime.stopOwnedProcess()
            localAIProcessOwned = false
            localAIServiceState = .disabled
            localAIDiagnostic = "本机 AI 已关闭"
        }
    }

    func applyLocalAISettings(
        endpoint: String,
        serviceModelID: String,
        modelPath: String,
        executablePath: String
    ) async -> Bool {
        let validatedEndpoint: LocalAIEndpoint
        let validatedModelURL: URL?
        let normalizedServiceModelID: String
        let normalizedExecutablePath: String
        do {
            validatedEndpoint = try LocalAIEndpoint(rawValue: endpoint)
            let trimmedModelPath = modelPath.trimmingCharacters(in: .whitespacesAndNewlines)
            validatedModelURL = trimmedModelPath.isEmpty
                ? nil
                : try Self.validatedLocalModelURL(path: trimmedModelPath)
            normalizedServiceModelID = try Self.validatedServiceModelID(serviceModelID)
            let executable = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard executable.isEmpty || (executable as NSString).isAbsolutePath else {
                throw LocalAIError.requestFailed("mlx_lm.server 必须使用完整路径")
            }
            normalizedExecutablePath = executable.isEmpty
                ? ""
                : URL(fileURLWithPath: executable).standardizedFileURL.path
        } catch {
            localAIConfigurationError = error.localizedDescription
            localAIDiagnostic = error.localizedDescription
            return false
        }

        let nextEndpoint = validatedEndpoint.baseURL.absoluteString
        let nextModelPath = validatedModelURL?.path ?? ""
        let previousConfiguration = [
            localAIEndpoint,
            localAIServiceModelID,
            localAIModelPath,
            localAIExecutablePath
        ]
        let nextConfiguration = [
            nextEndpoint,
            normalizedServiceModelID,
            nextModelPath,
            normalizedExecutablePath
        ]
        let configurationChanged = previousConfiguration != nextConfiguration
        let runtimeConfigurationChanged = localAIEndpoint != nextEndpoint || localAIModelPath != nextModelPath
        let configurationID = UUID()
        localAIProbeID = configurationID

        if runtimeConfigurationChanged, localAIRuntime.ownsRunningProcess {
            localAIServiceState = .stopping
            localAIDiagnostic = "正在停止旧的本机模型进程…"
            let stopped = await localAIRuntime.stopOwnedProcessAndWait()
            localAIProcessOwned = localAIRuntime.ownsRunningProcess
            guard localAIProbeID == configurationID else { return false }
            guard stopped else {
                let detail = "旧模型进程未能及时停止，设置尚未更改"
                localAIConfigurationError = detail
                localAIServiceState = .unavailable(detail)
                return false
            }
        }

        localAIEndpoint = nextEndpoint
        localAIServiceModelID = normalizedServiceModelID
        localAIModelPath = nextModelPath
        localAIExecutablePath = normalizedExecutablePath
        persistLocalAISettings()
        if let validatedModelURL,
           !localAIAvailableModels.contains(where: { $0.path == nextModelPath }),
           let model = localModelCatalog.descriptor(at: validatedModelURL) {
            localAIAvailableModels = (localAIAvailableModels + [model]).sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }
        localAIConfigurationError = nil
        if configurationChanged {
            invalidateCleanupAI()
            invalidateDiskAI()
            localAIBenchmarkPhase = .idle
            localAIBenchmarkResult = nil
            localAIProbeLatencyMilliseconds = nil
        }

        if localAIEnabled {
            await probeLocalAI()
        } else {
            localAIServiceState = .disabled
        }
        await refreshLocalModelRuntimes()
        return true
    }

    func stopLocalAI() async {
        defer { Task { await self.refreshLocalModelRuntimes() } }
        guard localAIRuntime.ownsRunningProcess else { return }
        let stopID = UUID()
        localAIProbeID = stopID
        invalidateCleanupAI()
        invalidateDiskAI()
        localAIServiceState = .stopping
        localAIDiagnostic = "正在停止 CleanNest 启动的模型进程…"
        let stopped = await localAIRuntime.stopOwnedProcessAndWait()
        localAIProcessOwned = localAIRuntime.ownsRunningProcess
        guard localAIEnabled, localAIProbeID == stopID else { return }
        if stopped {
            localAIServiceState = .unavailable("本机模型已停止，可随时重新启动")
            localAIDiagnostic = "本机模型已停止"
        } else {
            localAIServiceState = .unavailable("模型进程未能及时停止，请稍后重试")
            localAIDiagnostic = "模型进程仍在退出"
        }
    }

    func probeLocalAI() async {
        guard !demoMode else { return }
        guard localAIEnabled else {
            localAIServiceState = .disabled
            return
        }

        let probeID = UUID()
        localAIProbeID = probeID
        localAIServiceState = .checking
        localAIProbeLatencyMilliseconds = nil
        localAIAvailableServiceModelIDs = []
        localAIDefaultServiceModelID = nil
        let probeStartedAt = Date()
        do {
            let (modelID, result) = try await probeConfiguredLocalAI()
            guard localAIProbeID == probeID else { return }
            updateServiceModelCatalog(from: result)
            localAIProcessOwned = localAIRuntime.ownsRunningProcess
            localAIServiceState = .ready(modelID: modelID)
            localAIProbeLatencyMilliseconds = max(0, Date().timeIntervalSince(probeStartedAt) * 1_000)
            localAIDiagnostic = CNL10n.format("已连接本机回环服务；API 模型为 %@。文件内容不会发送给模型。", String(describing: modelID))
        } catch {
            guard localAIProbeID == probeID else { return }
            localAIProcessOwned = localAIRuntime.ownsRunningProcess
            localAIServiceState = .unavailable(error.localizedDescription)
            localAIDiagnostic = error.localizedDescription
        }
    }

    func runLocalAIBenchmark() async {
        guard !demoMode else { return }
        guard case .ready(let modelID) = localAIServiceState,
              !localAIBenchmarkPhase.isRunning else { return }
        localAIBenchmarkPhase = .running
        localAIBenchmarkResult = nil
        do {
            let client = try MLXOpenAIClient(endpoint: localAIEndpoint)
            let result = try await client.benchmark(modelID: modelID)
            guard case .ready(let currentModelID) = localAIServiceState,
                  currentModelID == modelID else {
                localAIBenchmarkPhase = .idle
                return
            }
            localAIBenchmarkResult = result
            localAIBenchmarkPhase = .completed
            localAIDiagnostic = CNL10n.format("最小推理测速完成：首字 %@ ms，总耗时 %@ ms。", String(describing: Int(result.firstTokenMilliseconds.rounded())), String(describing: Int(result.totalMilliseconds.rounded())))
        } catch is CancellationError {
            localAIBenchmarkPhase = .idle
        } catch {
            localAIBenchmarkPhase = .failed(error.localizedDescription)
            localAIDiagnostic = error.localizedDescription
        }
    }

    func startLocalAI() async {
        defer { Task { await self.refreshLocalModelRuntimes() } }
        guard !demoMode, localAIEnabled, !localAIServiceState.isBusy else { return }
        persistLocalAISettings()
        let startupID = UUID()
        localAIProbeID = startupID
        localAIServiceState = .starting

        do {
            let endpoint = try LocalAIEndpoint(rawValue: localAIEndpoint)

            let client = try MLXOpenAIClient(endpoint: localAIEndpoint)
            if let runningService = try? await client.probe() {
                guard localAIEnabled, localAIProbeID == startupID else { return }
                updateServiceModelCatalog(from: runningService)
                let modelID = try resolvedServiceModelID(from: runningService)
                localAIServiceState = .ready(modelID: modelID)
                localAIProcessOwned = localAIRuntime.ownsRunningProcess
                localAIDiagnostic = CNL10n.format("已复用正在运行的本机模型服务；API 模型为 %@。", String(describing: modelID))
                return
            }
            guard localAIEnabled, localAIProbeID == startupID else { return }

            let modelURL = try configuredLocalModelURL()
            let executable = URL(
                fileURLWithPath: localAIExecutablePath.trimmingCharacters(in: .whitespacesAndNewlines)
            ).standardizedFileURL
            try localAIRuntime.start(executable: executable, modelDirectory: modelURL, port: endpoint.port)
            localAIProcessOwned = true

            var lastError: Error = LocalAIError.serviceUnavailable("模型仍在载入")
            let startupDeadline = Date().addingTimeInterval(90)
            while Date() < startupDeadline {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 500_000_000)
                guard localAIEnabled, localAIProbeID == startupID else {
                    localAIRuntime.stopOwnedProcess()
                    localAIProcessOwned = false
                    return
                }
                do {
                    let result = try await client.probe()
                    guard localAIEnabled, localAIProbeID == startupID else {
                        localAIRuntime.stopOwnedProcess()
                        localAIProcessOwned = false
                        return
                    }
                    updateServiceModelCatalog(from: result)
                    let modelID = try resolvedServiceModelID(from: result)
                    localAIServiceState = .ready(modelID: modelID)
                    localAIProcessOwned = true
                    localAIDiagnostic = CNL10n.format("模型已由 CleanNest 在本机启动；API 模型为 %@。", String(describing: modelID))
                    return
                } catch {
                    lastError = error
                    if !localAIRuntime.ownsRunningProcess { break }
                }
            }

            localAIRuntime.stopOwnedProcess()
            localAIProcessOwned = false
            let log = localAIRuntime.recentLog.trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = log.isEmpty ? "" : CNL10n.format("\n\n模型日志：\n%@", String(describing: log))
            throw LocalAIError.serviceUnavailable(lastError.localizedDescription + suffix)
        } catch is CancellationError {
            localAIRuntime.stopOwnedProcess()
            localAIProcessOwned = false
            guard localAIEnabled, localAIProbeID == startupID else { return }
            localAIServiceState = .unavailable("模型启动已取消")
        } catch {
            guard localAIEnabled, localAIProbeID == startupID else { return }
            localAIProcessOwned = localAIRuntime.ownsRunningProcess
            localAIServiceState = .unavailable(error.localizedDescription)
            localAIDiagnostic = error.localizedDescription
            localModelRuntimeTransitions.insert(
                LocalModelRuntimeTransition(
                    kind: .startFailed,
                    runtimeID: "configured:\(localAIEndpoint)",
                    title: "模型启动没有完成",
                    detail: error.localizedDescription
                ),
                at: 0
            )
            localModelRuntimeTransitions = Array(localModelRuntimeTransitions.prefix(24))
        }
    }

    func analyzeCleanupWithLocalAI() async {
        guard !demoMode else {
            cleanupAIPhase = .completed
            return
        }
        guard localAIEnabled, !cleanupCandidates.isEmpty, !cleanupAIPhase.isBusy else { return }

        let requestID = UUID()
        activeAIRequestID = requestID
        let revision = cleanupRevision
        cleanupAIPhase = .analyzing
        cleanupAIAnalysis = nil

        await probeLocalAI()
        guard activeAIRequestID == requestID, cleanupRevision == revision else { return }
        guard case .ready(let readyModelID) = localAIServiceState else {
            cleanupAIPhase = .failed("本机模型尚未连接，可在设置中检测或启动。")
            return
        }

        do {
            let snapshot = try CleanupAIRequestBuilder.makeSnapshot(
                candidates: cleanupCandidates,
                diskTotalBytes: diskTotalBytes,
                diskFreeBytes: diskFreeBytes,
                homeDirectory: FileManager.default.homeDirectoryForCurrentUser
            )
            let client = try MLXOpenAIClient(endpoint: localAIEndpoint)
            let analysis = try await client.analyzeCleanup(snapshot: snapshot, modelID: readyModelID)
            guard activeAIRequestID == requestID, cleanupRevision == revision else { return }

            let currentIDs = Set(cleanupCandidates.map(\.id))
            guard analysis.advice.allSatisfy({ currentIDs.contains($0.candidateID) }) else {
                throw LocalAIError.invalidResponse("结果与当前扫描不一致")
            }
            cleanupAIAnalysis = analysis
            cleanupAIPhase = .completed
            localAIDiagnostic = CNL10n.format("已用 %@ 分析 %@ 项元数据。", String(describing: localAIModelDisplayName), String(describing: analysis.requestedCount))
        } catch is CancellationError {
            guard activeAIRequestID == requestID else { return }
            cleanupAIPhase = .idle
        } catch {
            guard activeAIRequestID == requestID, cleanupRevision == revision else { return }
            cleanupAIPhase = .failed(error.localizedDescription)
            localAIDiagnostic = error.localizedDescription
            if let localError = error as? LocalAIError,
               case .serviceUnavailable = localError {
                localAIServiceState = .unavailable(error.localizedDescription)
            }
        }
    }

    func aiAdvice(for candidate: CleanupCandidate) -> CleanupAIAdvice? {
        cleanupAIAdviceByCandidateID[candidate.id]
    }

    func persistLocalAISettings() {
        if let endpoint = try? LocalAIEndpoint(rawValue: localAIEndpoint) {
            localAIEndpoint = endpoint.baseURL.absoluteString
        } else {
            localAIEndpoint = localAIEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        localAIServiceModelID = localAIServiceModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        localAIModelPath = localAIModelPath.trimmingCharacters(in: .whitespacesAndNewlines)
        localAIExecutablePath = localAIExecutablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !demoMode else { return }
        settings.set(localAIEndpoint, forKey: "localAIEndpoint")
        settings.set(localAIServiceModelID, forKey: "localAIServiceModelID")
        settings.set(localAIModelPath, forKey: "localAIModelPath")
        settings.set(localAIExecutablePath, forKey: "localAIExecutablePath")

        if !localAIModelPath.isEmpty,
           localModelCatalog.descriptor(
               at: URL(fileURLWithPath: localAIModelPath, isDirectory: true)
           ) != nil {
            var recent = settings.stringArray(forKey: "recentLocalAIModelPaths") ?? []
            recent.removeAll { $0 == localAIModelPath }
            recent.insert(localAIModelPath, at: 0)
            settings.set(Array(recent.prefix(8)), forKey: "recentLocalAIModelPaths")
        }
    }

    func configuredLocalModelURL() throws -> URL {
        try Self.validatedLocalModelURL(path: localAIModelPath)
    }

    static func validatedLocalModelURL(path rawPath: String) throws -> URL {
        let path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, (path as NSString).isAbsolutePath else {
            throw LocalAIError.modelUnavailable("请选择本机的完整模型目录")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
            .standardizedFileURL
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        guard exists,
              isDirectory.boolValue,
              files.contains("config.json"),
              files.contains(where: { $0.hasSuffix(".safetensors") }) else {
            throw LocalAIError.modelUnavailable("模型目录不完整或不存在")
        }
        return url
    }

    static func validatedServiceModelID(_ rawModelID: String) throws -> String {
        let modelID = rawModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard modelID.count <= 512,
              !(modelID as NSString).isAbsolutePath,
              !modelID.lowercased().hasPrefix("file://"),
              modelID.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw LocalAIError.modelUnavailable("API 模型必须使用 oMLX 列出的短名，不能使用文件路径")
        }
        return modelID
    }

    func probeConfiguredLocalAI() async throws -> (String, LocalAIProbeResult) {
        let client = try MLXOpenAIClient(endpoint: localAIEndpoint)
        let result = try await client.probe()
        updateServiceModelCatalog(from: result)
        let modelID = try resolvedServiceModelID(from: result)
        return (modelID, result)
    }

    func updateServiceModelCatalog(from result: LocalAIProbeResult) {
        localAIAvailableServiceModelIDs = result.modelIDs
        localAIDefaultServiceModelID = result.defaultModelID
    }

    func resolvedServiceModelID(from result: LocalAIProbeResult) throws -> String {
        let preferred = localAIServiceModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedLocalModel = localAIModelDescriptor(path: localAIModelPath)
        if let modelID = result.resolvedModelID(
            preferredModelID: preferred,
            selectedLocalModel: selectedLocalModel
        ) {
            return modelID
        }

        if !preferred.isEmpty {
            throw LocalAIError.modelUnavailable(
                CNL10n.format("oMLX 没有列出“%@”。请从 API 模型列表重新选择；不要填写文件路径。", String(describing: preferred))
            )
        }
        guard !result.modelIDs.isEmpty else {
            throw LocalAIError.modelUnavailable("服务已响应，但没有列出可用的模型短名")
        }
        throw LocalAIError.modelUnavailable(
            "服务列出了多个模型，但无法确定要调用哪一个。请在 API 模型中选择短名。"
        )
    }

    func invalidateCleanupAI() {
        cleanupRevision &+= 1
        activeAIRequestID = UUID()
        cleanupAIAnalysis = nil
        cleanupAIFeedback = nil
        cleanupAIPhase = .idle
    }

    @discardableResult
    func invalidateDiskAI() -> Task<[String: DiskAIChildContext], Never>? {
        let collectionTask = activeDiskAICollectionTask ?? pendingDiskAICancellationTask
        diskRevision &+= 1
        activeDiskAIRequestID = UUID()
        collectionTask?.cancel()
        activeDiskAICollectionTask = nil
        pendingDiskAICancellationTask = collectionTask
        diskAIAnalysis = nil
        diskAIFeedback = nil
        diskAIChildContexts = [:]
        diskAIPhase = .idle
        return collectionTask
    }
}

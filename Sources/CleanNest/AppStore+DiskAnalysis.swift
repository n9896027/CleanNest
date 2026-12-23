import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation


struct DiskPresentation: Equatable {
    let name: String
    let requiresAccess: Bool
    let protected: Bool
}

@MainActor
extension AppStore {
    func refreshDiskPresentation() {
        let token = UUID()
        diskPresentationID = token
        diskPresentation = nil
        let startup = Self.startupDiskRoot
        Task { [diskRoot] in
            let result = await Task.detached(priority: .utility) {
                let home = FileManager.default.homeDirectoryForCurrentUser
                let name = FileManager.default.displayName(atPath: startup.path).trimmingCharacters(in: .whitespacesAndNewlines)
                return DiskPresentation(name: name.isEmpty ? "Macintosh HD" : name,
                    requiresAccess: DiskPrivacyPolicy.assessTraversal(root: diskRoot, homeDirectory: home).mayRequireFullDiskAccess,
                    protected: DiskPrivacyPolicy.isDirectlyProtectedTarget(root: diskRoot, homeDirectory: home))
            }.value
            guard token == diskPresentationID else { return }
            diskPresentation = result
        }
    }

    func analyze(_ root: URL? = nil, deepRefresh: Bool = false) async {
        guard !demoMode else { return }
        await ensureDiskManualDecisionsLoaded()
        guard !isWorking, activeDiskScanTask == nil else { return }
        let target = (root ?? diskRoot).standardizedFileURL
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performDiskAnalysis(
                target,
                mode: deepRefresh ? .bypassCache : .reuseFreshCache
            )
        }
        activeDiskScanTask = task
        await task.value
        activeDiskScanTask = nil
        diskScanProgress = nil
        diskEvidenceProgress = nil
        diskPartialReport = nil
        if case .scanning = phase { phase = .idle }
    }

    func cancelDiskAnalysis() {
        activeDiskScanTask?.cancel()
        phase = .scanning("正在取消磁盘分析…")
        lastTechnicalDetail = "本次磁盘分析已取消；已有结果保持不变。"
    }

    func diskEvidence(for entry: DiskEntry) -> DiskEvidenceEntry? {
        diskEvidenceByID[DiskEvidenceIndexer.fingerprint(for: entry.url)]
    }

    func manualDiskDecision(for entry: DiskEvidenceEntry) -> DiskManualDecision? {
        return diskManualDecisions.decision(for: entry)
    }

    func canMarkForCleanupReview(_ entry: DiskEvidenceEntry) -> Bool {
        DiskManualDecisionPolicy.canReviewForCleanup(entry)
    }

    func diskOwnerApplicationURL(for entry: DiskEvidenceEntry) async -> URL? {
        guard let identifier = entry.likelyOwner?.trimmingCharacters(in: .whitespacesAndNewlines),
              identifier.count <= 255,
              identifier.contains("."),
              !identifier.contains("/"),
              identifier.unicodeScalars.allSatisfy({
                  CharacterSet.alphanumerics.contains($0)
                      || $0 == "." || $0 == "-" || $0 == "_"
              }) else { return nil }
        return await ApplicationIconCache.shared.applicationURL(forBundleIdentifier: identifier)
    }

    func openDiskOwnerApplication(for entry: DiskEvidenceEntry) async {
        guard let url = await diskOwnerApplicationURL(for: entry) else {
            lastTechnicalDetail = "没有找到可由 Launch Services 精确确认的所属 App；当前项目继续保持只读。"
            return
        }
        NSWorkspace.shared.openApplication(
            at: url,
            configuration: NSWorkspace.OpenConfiguration()
        ) { [weak self] _, error in
            guard let error else { return }
            Task { @MainActor [weak self] in
                self?.lastTechnicalDetail = CNL10n.format("所属 App 未能打开：%@", String(describing: error.localizedDescription))
            }
        }
    }

    func setManualDiskDecision(
        _ decision: DiskManualDecision?,
        for entry: DiskEvidenceEntry
    ) {
        if !demoMode && !hasLoadedDiskManualDecisions {
            Task {
                await ensureDiskManualDecisionsLoaded()
                setManualDiskDecision(decision, for: entry)
            }
            return
        }
        do {
            var updated = diskManualDecisions
            try updated.set(decision, for: entry)
            diskManualDecisions = updated
            saveDiskManualDecisions()
            switch decision {
            case .reviewForCleanup:
                lastTechnicalDetail = CNL10n.format("已把 %@ 标记为待清理复核；不会自动勾选或删除。", String(describing: entry.name))
            case .keep:
                lastTechnicalDetail = CNL10n.format("已记住保留 %@。", String(describing: entry.name))
            case .decideLater:
                lastTechnicalDetail = CNL10n.format("已把 %@ 设为稍后处理。", String(describing: entry.name))
            case nil:
                lastTechnicalDetail = CNL10n.format("%@ 已恢复为跟随系统建议。", String(describing: entry.name))
            }
        } catch {
            lastTechnicalDetail = error.localizedDescription
        }
    }

    func performDiskAnalysis(_ target: URL, mode: DiskScanMode) async {
        let cancelledCollectionTask = invalidateDiskAI()
        let previousReport = diskReport
        let previousRoot = previousReport?.root.standardizedFileURL.path
        let previousHasScanned = diskHasScanned
        let previousCacheHitCount = diskScanCacheHitCount
        let previousScannedCount = diskScanScannedCount
        let previousElapsedSeconds = diskScanElapsedSeconds
        let previousCompletedAt = diskScanCompletedAt
        let previousVolumeSnapshot = diskVolumeSnapshot
        let previousCoverage = diskScanCoverage
        let previousComparisonReport = diskPreviousEvidenceReport
        let previousComparisonBytes = diskPreviousClassifiedBytes
        diskRoot = target
        if previousRoot != nil, previousRoot != target.path {
            diskHasScanned = false
        }
        diskPartialReport = nil
        diskScanCacheHitCount = 0
        diskScanScannedCount = 0
        diskScanElapsedSeconds = nil
        diskVolumeSnapshot = await Task.detached { DiskVolumeSnapshot.capture(for: target) }.value
        diskScanCoverage = nil

        if fullDiskAccessProbeCompletedAt == nil {
            await refreshFullDiskAccessProbe()
        }

        let homeDirectory = FileManager.default.homeDirectoryForCurrentUser
        let isDirectlyProtected = await Task.detached {
            DiskPrivacyPolicy.isDirectlyProtectedTarget(root: target, homeDirectory: homeDirectory)
        }.value
        guard !isDirectlyProtected || fullDiskAccessProbePassed else {
            diskPrivacyBlockMessage = CNL10n.format("已暂停进入受保护目录 %@：该目录本身属于 macOS 应用沙盒或隐私数据。点击右侧“开启完全磁盘访问”授权后即可分析，或切换到主目录 / 启动卷先行分析其余空间。", String(describing: target.path))
            lastTechnicalDetail = diskPrivacyBlockMessage ?? ""
            if let previousReport { diskRoot = previousReport.root }
            diskHasScanned = previousHasScanned
            diskScanCacheHitCount = previousCacheHitCount
            diskScanScannedCount = previousScannedCount
            diskScanElapsedSeconds = previousElapsedSeconds
            diskScanCompletedAt = previousCompletedAt
            diskVolumeSnapshot = previousVolumeSnapshot
            diskScanCoverage = previousCoverage
            diskPreviousEvidenceReport = previousComparisonReport
            diskPreviousClassifiedBytes = previousComparisonBytes
            phase = .idle
            if let cancelledCollectionTask {
                _ = await cancelledCollectionTask.value
                pendingDiskAICancellationTask = nil
            }
            return
        }

        diskPrivacyBlockMessage = nil
        phase = .scanning(CNL10n.format("正在分析 %@…", String(describing: target.lastPathComponent.isEmpty ? target.path : target.lastPathComponent)))
        diskScanProgress = DiskScanProgress(completed: 0, total: 0, currentName: target.lastPathComponent)
        if let cancelledCollectionTask {
            _ = await cancelledCollectionTask.value
            pendingDiskAICancellationTask = nil
        }
        guard !Task.isCancelled else {
            phase = .idle
            return
        }

        do {
            let (cacheResult, evidenceHistory) = await Task.detached(priority: .utility) {
                (Result { try DiskScanCachePersistence.load(from: CleanNestDataPaths.diskScanCache()) },
                 (try? DiskEvidenceHistoryPersistence.load(from: CleanNestDataPaths.diskEvidenceHistory())) ?? DiskEvidenceHistoryStore())
            }.value
            try Task.checkCancellation()
            let cache: DiskScanCacheStore
            switch cacheResult {
            case .success(let loaded): cache = loaded
            case .failure(let error):
                cache = DiskScanCacheStore()
                lastTechnicalDetail = CNL10n.format("磁盘增量索引无法读取，本次改为完整扫描：%@", error.localizedDescription)
            }
            let previousHistorySnapshot = evidenceHistory.latestReliable(for: target)
            let previousEvidence = previousHistorySnapshot?.evidence
            let includeProtectedLocations = fullDiskAccessProbePassed
            let request = DiskScannerRequest(
                root: target,
                homeDirectory: homeDirectory,
                cache: cache,
                mode: mode,
                previousEvidence: previousEvidence,
                includeProtectedLocations: includeProtectedLocations
            )
            let response = try await scannerServiceClient.scanDisk(
                request
            ) { [weak self] progress in
                await self?.applyScannerProgress(progress)
            }
            try Task.checkCancellation()
            guard response.requestID == request.requestID else {
                throw ScannerServiceClientError.invalidResponse
            }
            let outcome = response.outcome
            try await Task.detached(priority: .utility) {
                var evidenceHistory = evidenceHistory
                try DiskScanCachePersistence.save(outcome.updatedCache, to: CleanNestDataPaths.diskScanCache())
                try DiskEvidencePersistence.save(
                    response.evidence,
                    to: CleanNestDataPaths.diskEvidenceSnapshot()
                )
                evidenceHistory.append(
                    DiskEvidenceHistorySnapshot(
                        evidence: response.evidence,
                        coverage: outcome.coverage,
                        classifiedBytes: outcome.report.totalBytes
                    ),
                    for: target
                )
                try DiskEvidenceHistoryPersistence.save(evidenceHistory, to: CleanNestDataPaths.diskEvidenceHistory())
            }.value
            try Task.checkCancellation()
            diskReport = outcome.report
            diskEvidenceReport = response.evidence
            diskPreviousEvidenceReport = previousEvidence
            diskPreviousClassifiedBytes = previousHistorySnapshot?.classifiedBytes
            diskHasScanned = true
            diskPartialReport = nil
            diskEvidenceProgress = nil
            diskScanProgress = nil
            diskScanCacheHitCount = outcome.cacheHitCount
            diskScanScannedCount = outcome.scannedCount
            diskScanElapsedSeconds = outcome.elapsedSeconds
            diskScanCompletedAt = Date()
            diskVolumeSnapshot = outcome.volumeSnapshot
            diskScanCoverage = outcome.coverage
            let returnedBytes = await relieveAllocatorPressure()
            let scanDetail = outcome.usedCache
                ? CNL10n.format("独立磁盘扫描完成：复用 %@ 项，实扫 %@ 项，耗时 %@ 秒。缓存只在元数据签名匹配且 15 分钟内复用。", String(describing: outcome.cacheHitCount), String(describing: outcome.scannedCount), String(describing: String(format: "%.2f", outcome.elapsedSeconds)))
                : CNL10n.format("独立磁盘扫描完成：实扫 %@ 项，耗时 %@ 秒。", String(describing: outcome.scannedCount), String(describing: String(format: "%.2f", outcome.elapsedSeconds)))
            lastTechnicalDetail = scanDetail
                + CNL10n.format(" 已向系统归还约 %@ 的空闲分配页。", String(describing: CleanNestFormatting.bytes(Self.reportableByteCount(returnedBytes))))
            phase = .idle
        } catch is CancellationError {
            if let previousReport {
                diskRoot = previousReport.root
            }
            diskHasScanned = previousHasScanned
            diskScanCacheHitCount = previousCacheHitCount
            diskScanScannedCount = previousScannedCount
            diskScanElapsedSeconds = previousElapsedSeconds
            diskScanCompletedAt = previousCompletedAt
            diskVolumeSnapshot = previousVolumeSnapshot
            diskScanCoverage = previousCoverage
            diskPreviousEvidenceReport = previousComparisonReport
            diskPreviousClassifiedBytes = previousComparisonBytes
            diskPartialReport = nil
            phase = .idle
        } catch {
            if let previousReport { diskRoot = previousReport.root }
            diskHasScanned = previousHasScanned
            diskScanCacheHitCount = previousCacheHitCount
            diskScanScannedCount = previousScannedCount
            diskScanElapsedSeconds = previousElapsedSeconds
            diskScanCompletedAt = previousCompletedAt
            diskVolumeSnapshot = previousVolumeSnapshot
            diskScanCoverage = previousCoverage
            diskPreviousEvidenceReport = previousComparisonReport
            diskPreviousClassifiedBytes = previousComparisonBytes
            diskPartialReport = nil
            phase = .failed("磁盘分析没有完成")
            lastTechnicalDetail = error.localizedDescription
        }
    }

    func applyScannerProgress(_ progress: ScannerServiceProgress) {
        switch progress.stage {
        case .preparing:
            let nextPhase = OperationPhase.scanning("正在连接独立扫描服务…")
            if phase != nextPhase { phase = nextPhase }
        case .cleanupCaches:
            let nextPhase = OperationPhase.scanning("独立服务正在检查可重建缓存…")
            if phase != nextPhase { phase = nextPhase }
        case .cleanupPersonalFiles:
            let nextPhase = OperationPhase.scanning("独立服务正在检查下载、媒体与重复文件…")
            if phase != nextPhase { phase = nextPhase }
        case .cleanupWorkspaceArtifacts:
            let nextPhase = OperationPhase.scanning("独立服务正在检查已授权工作区的项目构建产物…")
            if phase != nextPhase { phase = nextPhase }
        case .diskContents:
            if diskEvidenceProgress != nil { diskEvidenceProgress = nil }
            let value = DiskScanProgress(
                completed: progress.completed,
                total: progress.total,
                currentName: progress.currentName,
                partialReport: progress.partialReport,
                cacheHitCount: progress.cacheHitCount,
                scannedCount: progress.scannedCount
            )
            if diskScanProgress != value { diskScanProgress = value }
            if diskPartialReport != value.partialReport { diskPartialReport = value.partialReport }
            if diskScanCacheHitCount != value.cacheHitCount { diskScanCacheHitCount = value.cacheHitCount }
            if diskScanScannedCount != value.scannedCount { diskScanScannedCount = value.scannedCount }
        case .diskEvidence:
            if diskScanProgress != nil { diskScanProgress = nil }
            let nextProgress = DiskEvidenceProgress(
                completed: progress.completed,
                total: progress.total,
                currentName: progress.currentName
            )
            if diskEvidenceProgress != nextProgress { diskEvidenceProgress = nextProgress }
            let nextPhase = OperationPhase.scanning("独立服务正在生成磁盘证据…")
            if phase != nextPhase { phase = nextPhase }
        case .agentWorkspaceMetadata:
            // Agent 工作区使用独立客户端和独立界面状态，
            // 不覆盖用户正在查看的清理或磁盘扫描进度。
            break
        case .systemDataInventory:
            break
        case .completed:
            break
        }
    }

    func clearDiskScanCache() async {
        guard !demoMode else {
            diskScanCacheHitCount = 0
            diskScanScannedCount = 0
            diskScanElapsedSeconds = nil
            diskScanCoverage = nil
            lastTechnicalDetail = "演示模式：只重置了当前合成界面的索引状态。"
            return
        }
        do {
            guard activeDiskScanTask == nil else { return }
            try await Task.detached(priority: .utility) {
                try DiskScanCachePersistence.save(DiskScanCacheStore(), to: CleanNestDataPaths.diskScanCache())
            }.value
            diskScanCacheHitCount = 0
            diskScanScannedCount = 0
            diskScanElapsedSeconds = nil
            diskScanCoverage = nil
            lastTechnicalDetail = "磁盘增量索引已清空；下次分析会重新读取大小。"
        } catch {
            lastTechnicalDetail = CNL10n.format("磁盘增量索引未能清空：%@", String(describing: error.localizedDescription))
        }
    }

    func analyzeDiskWithLocalAI() async {
        guard !demoMode else {
            diskAIPhase = .completed
            return
        }
        guard localAIEnabled,
              let report = diskReport,
              !report.entries.isEmpty,
              !isWorking,
              !diskAIPhase.isBusy else { return }

        let aiHomeDirectory = FileManager.default.homeDirectoryForCurrentUser
        let protected = await Task.detached {
            DiskPrivacyPolicy.isDirectlyProtectedTarget(root: report.root, homeDirectory: aiHomeDirectory)
        }.value
        guard !protected || fullDiskAccessProbePassed else {
            diskPrivacyBlockMessage = CNL10n.format("CleanNest 已在 AI 深度采样前停止：%@ 属于受 macOS 保护的应用数据目录。访问测试通过前不会读取这些条目。", String(describing: report.root.path))
            lastTechnicalDetail = diskPrivacyBlockMessage ?? ""
            diskAIPhase = .idle
            return
        }
        diskPrivacyBlockMessage = nil

        if let pendingDiskAICancellationTask {
            _ = await pendingDiskAICancellationTask.value
            self.pendingDiskAICancellationTask = nil
        }
        guard localAIEnabled,
              diskReport?.root.standardizedFileURL.path == report.root.standardizedFileURL.path,
              !isWorking,
              !diskAIPhase.isBusy else { return }

        let requestID = UUID()
        activeDiskAIRequestID = requestID
        let revision = diskRevision
        let rootID = report.root.standardizedFileURL.path
        diskAIAnalysis = nil
        diskAIChildContexts = [:]
        diskAIPhase = .collecting

        await probeLocalAI()
        guard activeDiskAIRequestID == requestID,
              diskRevision == revision,
              diskReport?.root.standardizedFileURL.path == rootID else { return }
        guard case .ready(let readyModelID) = localAIServiceState else {
            diskAIPhase = .failed("本机模型尚未连接，可在设置中检测或启动。")
            return
        }

        let collectionTask = Task { await self.collectDiskAIChildContexts(for: report) }
        activeDiskAICollectionTask = collectionTask
        let childContexts = await collectionTask.value
        guard activeDiskAIRequestID == requestID,
              diskRevision == revision,
              diskReport?.root.standardizedFileURL.path == rootID else { return }
        activeDiskAICollectionTask = nil
        diskAIChildContexts = childContexts
        diskAIPhase = .analyzing

        do {
            let snapshot = try await Task.detached {
                try DiskAIRequestBuilder.makeSnapshot(report: report, childContexts: childContexts,
                                                      homeDirectory: aiHomeDirectory)
            }.value
            guard activeDiskAIRequestID == requestID, diskRevision == revision, !Task.isCancelled else { return }
            guard snapshot.sourceRootID == rootID else {
                throw LocalAIError.invalidResponse("磁盘 AI 快照与当前目录不一致")
            }
            let client = try MLXOpenAIClient(endpoint: localAIEndpoint)
            let analysis = try await client.analyzeDisk(snapshot: snapshot, modelID: readyModelID)
            guard activeDiskAIRequestID == requestID,
                  diskRevision == revision,
                  diskReport?.root.standardizedFileURL.path == rootID else { return }

            let currentIDs = Set(diskReport?.entries.map(\.id) ?? [])
            guard analysis.advice.allSatisfy({ currentIDs.contains($0.entryID) }) else {
                throw LocalAIError.invalidResponse("磁盘 AI 结果与当前层级不一致")
            }
            diskAIAnalysis = analysis
            diskAIPhase = .completed
            localAIDiagnostic = CNL10n.format("已用 %@ 深度解读 %@ 个磁盘项目。", String(describing: localAIModelDisplayName), String(describing: analysis.requestedCount))
        } catch is CancellationError {
            guard activeDiskAIRequestID == requestID else { return }
            diskAIPhase = .idle
        } catch {
            guard activeDiskAIRequestID == requestID, diskRevision == revision else { return }
            diskAIPhase = .failed(error.localizedDescription)
            localAIDiagnostic = error.localizedDescription
            if let localError = error as? LocalAIError,
               case .serviceUnavailable = localError {
                localAIServiceState = .unavailable(error.localizedDescription)
            }
        }
    }

    func diskAIAdvice(for entry: DiskEntry) -> DiskAIAdvice? {
        diskAIAdviceByEntryID[entry.id]
    }

    func diskAIChildContext(for entry: DiskEntry) -> DiskAIChildContext? {
        diskAIChildContexts[entry.id]
    }

    func collectDiskAIChildContexts(
        for report: DiskReport
    ) async -> [String: DiskAIChildContext] {
        guard !Task.isCancelled else { return [:] }
        let root = report.root
        let mayReadProtectedAppData = fullDiskAccessProbePassed
        let (homeDirectory, targets) = await Task.detached(priority: .utility) {
            let homeDirectory = FileManager.default.homeDirectoryForCurrentUser
            let targets = Array(
                report.entries
                    .filter {
                        $0.isDirectory
                            && $0.bytes > 0
                            && Self.isAuthorizedDirectDiskChild($0.url, of: root)
                            && (mayReadProtectedAppData
                                || !DiskPrivacyPolicy.assessTraversal(
                                    root: $0.url,
                                    homeDirectory: homeDirectory
                                ).mayRequireFullDiskAccess)
                    }
                    .sorted { $0.bytes > $1.bytes }
                    .prefix(DiskAIRequestBuilder.maximumDeepEntries)
            )
            return (homeDirectory, targets)
        }.value
        guard !Task.isCancelled else { return [:] }
        guard !targets.isEmpty else { return [:] }

        let scan: @Sendable (DiskEntry) async -> (String, DiskAIChildContext?) = { entry in
            guard !Task.isCancelled else { return (entry.id, nil) }
            do {
                // Each concurrent scan owns its connection; sharing a client would
                // invalidate the other task's XPC connection.
                let client = ScannerServiceClient()
                let response = try await client.scanDisk(
                    DiskScannerRequest(
                        root: entry.url,
                        homeDirectory: homeDirectory,
                        cache: DiskScanCacheStore(),
                        mode: .reuseFreshCache,
                        previousEvidence: nil
                    )
                )
                guard !Task.isCancelled else { return (entry.id, nil) }
                let nestedReport = response.outcome.report
                let safeEntries = nestedReport.entries.filter {
                    Self.isAuthorizedDirectDiskChild($0.url, of: entry.url) && $0.bytes >= 0
                }
                guard !safeEntries.isEmpty else { return (entry.id, nil) }
                let sorted = safeEntries.sorted {
                    if $0.bytes == $1.bytes { return $0.name < $1.name }
                    return $0.bytes > $1.bytes
                }
                return (
                    entry.id,
                    DiskAIChildContext(
                        entries: Array(sorted.prefix(DiskAIRequestBuilder.maximumChildSamples)),
                        totalEntryCount: safeEntries.count,
                        totalBytes: safeEntries.reduce(0) { $0 + $1.bytes }
                    )
                )
            } catch {
                return (entry.id, nil)
            }
        }

        return await withTaskGroup(of: (String, DiskAIChildContext?).self) { group in
            var iterator = targets.makeIterator()
            for _ in 0..<min(2, targets.count) {
                if let entry = iterator.next() {
                    group.addTask { await scan(entry) }
                }
            }

            var contexts: [String: DiskAIChildContext] = [:]
            while let (entryID, context) = await group.next() {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    return [:]
                }
                if let context { contexts[entryID] = context }
                if let entry = iterator.next() {
                    group.addTask { await scan(entry) }
                }
            }
            return contexts
        }
    }

    nonisolated static func isAuthorizedDirectDiskChild(_ child: URL, of parent: URL) -> Bool {
        let lexicalChild = child.standardizedFileURL
        let lexicalParent = parent.standardizedFileURL
        guard lexicalChild.deletingLastPathComponent().path == lexicalParent.path else { return false }

        let resolvedParent = lexicalParent.resolvingSymlinksInPath().path
        let resolvedChild = lexicalChild.resolvingSymlinksInPath().path
        return resolvedChild != resolvedParent && resolvedChild.hasPrefix(resolvedParent + "/")
    }

    func ensureDiskManualDecisionsLoaded() async {
        guard !demoMode, !hasLoadedDiskManualDecisions else { return }
        let result = await Task.detached(priority: .utility) {
            Result { try DiskManualDecisionPersistence.load(from: CleanNestDataPaths.diskManualDecisions()) }
        }.value
        guard !hasLoadedDiskManualDecisions else { return }
        hasLoadedDiskManualDecisions = true
        switch result {
        case .success(let records): diskManualDecisions = records
        case .failure(let error):
            lastTechnicalDetail = CNL10n.format("手动清理决策无法读取，已使用空白记录：%@", error.localizedDescription)
        }
    }

    func saveDiskManualDecisions() {
        guard !demoMode else { return }
        receiptWrites.async { [weak self, diskManualDecisions] in
            do {
                try DiskManualDecisionPersistence.save(diskManualDecisions, to: CleanNestDataPaths.diskManualDecisions())
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.lastTechnicalDetail = CNL10n.format("手动清理决策无法保存：%@", error.localizedDescription)
                }
            }
        }
    }
}

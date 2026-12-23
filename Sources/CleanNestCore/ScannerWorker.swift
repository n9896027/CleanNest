import Foundation

/// Pure scanner orchestration shared by the XPC executable and unit tests.
/// The GUI target does not call this worker directly: production scans must
/// cross the process boundary so a failed worker cannot take down the UI.
public struct ScannerWorker: Sendable {
    private let diskAnalyzer: NativeDiskAnalyzer
    private let diskEvidenceIndexer: DiskEvidenceIndexer
    private let agentWorkspaceScanner: AgentWorkspaceScanner

    public init(
        diskAnalyzer: NativeDiskAnalyzer = NativeDiskAnalyzer(),
        diskEvidenceIndexer: DiskEvidenceIndexer = DiskEvidenceIndexer(),
        agentWorkspaceScanner: AgentWorkspaceScanner = AgentWorkspaceScanner()
    ) {
        self.diskAnalyzer = diskAnalyzer
        self.diskEvidenceIndexer = diskEvidenceIndexer
        self.agentWorkspaceScanner = agentWorkspaceScanner
    }

    public func scanCleanup(
        _ request: CleanupScannerRequest,
        progress: (@Sendable (ScannerServiceProgress) -> Void)? = nil
    ) async throws -> CleanupScannerResponse {
        let sessionStartedAt = Date()
        let startedAt = DispatchTime.now().uptimeNanoseconds
        try Task.checkCancellation()
        progress?(
            ScannerServiceProgress(
                requestID: request.requestID,
                operation: .cleanup,
                stage: .cleanupCaches,
                currentName: "Caches"
            )
        )

        let standard = await CleanupScanner(homeDirectory: request.homeDirectory).scanWithEvidence(
            includeApplicationCaches: request.includeApplicationCaches
        )
        try Task.checkCancellation()

        progress?(
            ScannerServiceProgress(
                requestID: request.requestID,
                operation: .cleanup,
                stage: .cleanupPersonalFiles,
                currentName: "Downloads",
                scannedCount: standard.insights.examinedFileCount
            )
        )
        let personal = await DownloadMediaScanner(homeDirectory: request.homeDirectory).scan(
            includeMediaAndDuplicates: request.includeMediaAndDuplicates
        )
        try Task.checkCancellation()

        let workspaceArtifacts: CleanupRuleScanResult
        if !request.workspaceRoots.isEmpty {
            progress?(
                ScannerServiceProgress(
                    requestID: request.requestID,
                    operation: .cleanup,
                    stage: .cleanupWorkspaceArtifacts,
                    currentName: request.workspaceRoots.first?.lastPathComponent ?? "Workspace",
                    scannedCount: standard.insights.examinedFileCount + personal.insights.examinedFileCount
                )
            )
            workspaceArtifacts = await ProjectArtifactScanner(
                homeDirectory: request.homeDirectory,
                workspaceRoots: request.workspaceRoots,
                configuration: ProjectArtifactScanConfiguration(
                    minimumInactiveDays: request.projectArtifactMinimumInactiveDays,
                    dormantThresholdDays: request.projectArtifactDormantThresholdDays
                )
            ).scanWithEvidence()
            try Task.checkCancellation()
        } else {
            workspaceArtifacts = CleanupRuleScanResult(candidates: [], insights: .empty, roots: [], issues: [])
        }

        let agentCacheAndLogPaths = Self.agentManagedCacheAndLogPaths(homeDirectory: request.homeDirectory)
        let deduplicatedStandard = standard.candidates.filter { candidate in
            guard candidate.kind == .logs || candidate.kind == .appCache else { return true }
            let standardized = candidate.url.standardizedFileURL.path
            return !agentCacheAndLogPaths.contains { managed in
                standardized == managed || standardized.hasPrefix(managed + "/")
            }
        }
        let visibleStandard = request.developerMode
            ? deduplicatedStandard
            : deduplicatedStandard.filter { $0.kind != .developer && $0.kind != .xcodeArchive && $0.kind != .packageManager }
        // 重叠规则可能对同一路径产出多个候选；路径去重本来就是这里的目的。
        var candidatesByPath = Dictionary(
            visibleStandard.map { ($0.url.standardizedFileURL.path, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for candidate in personal.candidates {
            candidatesByPath[candidate.url.standardizedFileURL.path] = candidate
        }
        for candidate in workspaceArtifacts.candidates {
            candidatesByPath[candidate.url.standardizedFileURL.path] = candidate
        }
        let candidates = candidatesByPath.values.sorted {
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            if $0.allocatedBytes != $1.allocatedBytes { return $0.allocatedBytes > $1.allocatedBytes }
            return $0.url.path < $1.url.path
        }
        let endedAt = DispatchTime.now().uptimeNanoseconds
        let elapsedSeconds = Double(endedAt - startedAt) / 1_000_000_000
        let insights = standard.insights
            .mergingTraversalEvidence(personal.insights)
            .mergingTraversalEvidence(workspaceArtifacts.insights)
            .updatingCandidateCounts(from: candidates)
        var seenRoots = Set<String>()
        let roots = (standard.roots + personal.roots + workspaceArtifacts.roots).filter {
            seenRoots.insert($0.id).inserted
        }
        var seenIssues = Set<String>()
        let issues = (standard.issues + personal.issues + workspaceArtifacts.issues)
            .filter { seenIssues.insert($0.id).inserted }
            .prefix(CleanupScanIssue.maximumPerScanner * 3)
        let completedAt = Date()
        let session = CleanupScanSession(
            requestID: request.requestID,
            startedAt: sessionStartedAt,
            completedAt: completedAt,
            elapsedSeconds: elapsedSeconds,
            roots: roots,
            insights: insights,
            candidates: candidates,
            issues: Array(issues),
            protectedHotArtifacts: workspaceArtifacts.protectedHotArtifacts
        )
        let response = CleanupScannerResponse(
            requestID: request.requestID,
            candidates: candidates,
            insights: insights,
            session: session,
            elapsedSeconds: elapsedSeconds,
            protectedHotArtifacts: workspaceArtifacts.protectedHotArtifacts
        )
        progress?(
            ScannerServiceProgress(
                requestID: request.requestID,
                operation: .cleanup,
                stage: .completed,
                completed: candidates.count,
                total: candidates.count
            )
        )
        return response
    }

    public func scanDisk(
        _ request: DiskScannerRequest,
        progress: (@Sendable (ScannerServiceProgress) -> Void)? = nil
    ) async throws -> DiskScannerResponse {
        try Task.checkCancellation()
        progress?(
            ScannerServiceProgress(
                requestID: request.requestID,
                operation: .disk,
                stage: .preparing,
                currentName: request.root.lastPathComponent
            )
        )

        let outcome = try await diskAnalyzer.analyze(
            root: request.root,
            cache: request.cache,
            mode: request.mode,
            homeDirectory: request.homeDirectory,
            includeProtectedLocations: request.includeProtectedLocations
        ) { scanProgress in
            progress?(
                ScannerServiceProgress(
                    requestID: request.requestID,
                    operation: .disk,
                    stage: .diskContents,
                    completed: scanProgress.completed,
                    total: scanProgress.total,
                    currentName: scanProgress.currentName,
                    partialReport: scanProgress.partialReport,
                    cacheHitCount: scanProgress.cacheHitCount,
                    scannedCount: scanProgress.scannedCount
                )
            )
        }
        try Task.checkCancellation()

        let evidence = try await diskEvidenceIndexer.build(
            report: outcome.report,
            previous: request.previousEvidence,
            homeDirectory: request.homeDirectory,
            includeProtectedLocations: request.includeProtectedLocations
        ) { evidenceProgress in
            progress?(
                ScannerServiceProgress(
                    requestID: request.requestID,
                    operation: .disk,
                    stage: .diskEvidence,
                    completed: evidenceProgress.completed,
                    total: evidenceProgress.total,
                    currentName: evidenceProgress.currentName,
                    cacheHitCount: outcome.cacheHitCount,
                    scannedCount: outcome.scannedCount
                )
            )
        }
        try Task.checkCancellation()
        progress?(
            ScannerServiceProgress(
                requestID: request.requestID,
                operation: .disk,
                stage: .completed,
                completed: evidence.entries.count,
                total: evidence.entries.count,
                cacheHitCount: outcome.cacheHitCount,
                scannedCount: outcome.scannedCount
            )
        )
        return DiskScannerResponse(
            requestID: request.requestID,
            outcome: outcome,
            evidence: evidence
        )
    }

    public func scanSystemData(
        _ request: SystemDataScannerRequest,
        progress: (@Sendable (ScannerServiceProgress) -> Void)? = nil
    ) async throws -> SystemDataScannerResponse {
        let report = try await SystemDataScanner().scan(
            homeDirectory: request.homeDirectory,
            protectedAccessConfirmed: request.protectedAccessConfirmed
        ) { completed, total, name in
            progress?(ScannerServiceProgress(
                requestID: request.requestID, operation: .systemData, stage: .systemDataInventory,
                completed: completed, total: total, currentName: name
            ))
        }
        try Task.checkCancellation()
        return SystemDataScannerResponse(requestID: request.requestID, report: report)
    }

    public func scanAgentWorkspace(
        _ request: AgentWorkspaceScannerRequest,
        progress: (@Sendable (ScannerServiceProgress) -> Void)? = nil
    ) async throws -> AgentWorkspaceScannerResponse {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        try Task.checkCancellation()
        progress?(
            ScannerServiceProgress(
                requestID: request.requestID,
                operation: .agentWorkspace,
                stage: .agentWorkspaceMetadata,
                currentName: CoreText.format("%@ 个 Agent 适配器", "\(request.ruleCatalog.providers.count)")
            )
        )
        let result = try await agentWorkspaceScanner.scan(
            homeDirectory: request.homeDirectory,
            previous: request.previousObservation,
            catalog: request.ruleCatalog,
            providers: request.providers,
            actionCandidateProviders: request.detailProvider.map { Set([$0]) } ?? []
        )
        try Task.checkCancellation()
        let endedAt = DispatchTime.now().uptimeNanoseconds
        progress?(
            ScannerServiceProgress(
                requestID: request.requestID,
                operation: .agentWorkspace,
                stage: .completed,
                completed: result.snapshot.detectedAgents.count,
                total: request.providers?.count ?? AgentWorkspaceProvider.allCases.count
            )
        )
        return AgentWorkspaceScannerResponse(
            requestID: request.requestID,
            result: result,
            elapsedSeconds: Double(endedAt - startedAt) / 1_000_000_000
        )
    }

    private static func agentManagedCacheAndLogPaths(homeDirectory: URL) -> Set<String> {
        let catalog = AgentRuleCatalog.builtIn
        var paths = Set<String>()
        for provider in catalog.providers {
            for root in provider.roots where root.base == .caches || root.base == .logs {
                paths.insert(root.resolve(homeDirectory: homeDirectory).standardizedFileURL.path)
            }
        }
        return paths
    }
}

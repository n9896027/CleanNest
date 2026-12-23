import Foundation

public enum CleanupActivityError: LocalizedError, Equatable, Sendable {
    case activeFile(path: String, processName: String, processID: Int32)
    case probeUnavailable(diagnostic: String)

    public var errorDescription: String? {
        switch self {
        case let .activeFile(path, processName, processID):
            return CoreText.format("检测到 %@（PID %@）正在使用 %@。为避免清理活跃文件，该项目未移动；请关闭相关文件后重试。", "\(processName)", "\(processID)", "\(path)")
        case let .probeUnavailable(diagnostic):
            return CoreText.format("无法确认当前打开文件状态，已停止清理，所选文件未移动。%@", "\(diagnostic)")
        }
    }
}

public enum ProjectArtifactPreflightError: LocalizedError, Equatable, Sendable {
    case missingProjectArtifactEvidence
    case gitStatusChangedToDirty(projectRoot: URL)
    case gitStatusChanged(scanned: ProjectGitWorktreeStatus, current: ProjectGitWorktreeStatus)
    case gitActivityChanged(
        projectRoot: URL,
        scannedLastCommitAt: Date?,
        currentActivity: ProjectGitActivity
    )
    case dormantPreconditionNoLongerMet(
        currentTier: ProjectArtifactActivityTier,
        reasons: [ProjectArtifactTierReason]
    )
    case hotArtifactProtected(reasons: [ProjectArtifactTierReason])

    public var errorDescription: String? {
        switch self {
        case .missingProjectArtifactEvidence:
            return "缺少项目构建产物证据，已拒绝清理，请重新扫描后再试。"
        case let .gitStatusChangedToDirty(projectRoot):
            return CoreText.format("检测到项目 %@ 在扫描后出现未提交的 Git 更改，已拒绝清理，请重新扫描。", "\(projectRoot.lastPathComponent)")
        case let .gitStatusChanged(scanned, current):
            return CoreText.format("检测到项目 Git 状态已变化（扫描时：%@，当前：%@），已拒绝清理，请重新扫描。", "\(scanned.rawValue)", "\(current.rawValue)")
        case let .gitActivityChanged(projectRoot, _, _):
            return CoreText.format("检测到项目 %@ 在扫描后出现新的 Git 提交或活动变化，已拒绝清理，请重新扫描。", "\(projectRoot.lastPathComponent)")
        case let .dormantPreconditionNoLongerMet(currentTier, _):
            return CoreText.format("检测到该休眠缓存候选在执行前已不再满足休眠条件（当前分层：%@），已拒绝清理，请重新扫描。", "\(currentTier.rawValue)")
        case let .hotArtifactProtected(reasons):
            let reasonCodes = reasons.map(\.rawValue).joined(separator: ", ")
            if reasonCodes.isEmpty {
                return "检测到该项目构建产物处于热保护状态，已拒绝清理，请重新扫描。"
            }
            return CoreText.format("检测到该项目构建产物处于热保护状态（原因：%@），已拒绝清理，请重新扫描。", "\(reasonCodes)")
        }
    }
}

public enum ProjectArtifactSkipReason: Equatable, Sendable {
    case activity(CleanupActivityError)
    case preflight(ProjectArtifactPreflightError)

    public var localizedDescription: String {
        switch self {
        case let .activity(error):
            return error.localizedDescription
        case let .preflight(error):
            return error.localizedDescription
        }
    }
}

public struct SkippedProjectArtifact: Equatable, Sendable {
    public let candidate: CleanupCandidate
    public let reason: ProjectArtifactSkipReason
    public let message: String

    public init(
        candidate: CleanupCandidate,
        reason: ProjectArtifactSkipReason,
        message: String? = nil
    ) {
        self.candidate = candidate
        self.reason = reason
        self.message = message ?? reason.localizedDescription
    }
}

public struct ProjectArtifactExecutionPartition: Equatable, Sendable {
    public let eligibleCandidates: [CleanupCandidate]
    public let skippedProjectArtifacts: [SkippedProjectArtifact]

    public init(
        eligibleCandidates: [CleanupCandidate],
        skippedProjectArtifacts: [SkippedProjectArtifact]
    ) {
        self.eligibleCandidates = eligibleCandidates
        self.skippedProjectArtifacts = skippedProjectArtifacts
    }
}

/// Execution-time protection shared by every general cleanup entry point.
/// A successful snapshot is evidence only about the current user's open-file
/// table at that instant; an unavailable snapshot is never treated as empty.
public enum CleanupActivityPreflight {
    public typealias OpenFileSnapshot = AgentWorkspaceOpenFileProbe.Result

    public struct Index: Sendable {
        fileprivate struct Entry: Sendable {
            let normalizedPath: String
            let record: AgentWorkspaceOpenFile
        }

        fileprivate let succeeded: Bool
        fileprivate let diagnostic: String
        fileprivate let entries: [Entry]

        public init(snapshot: AgentWorkspaceOpenFileProbe.Result) {
            self.succeeded = snapshot.succeeded
            self.diagnostic = snapshot.diagnostic
            guard snapshot.succeeded, !snapshot.records.isEmpty else {
                self.entries = []
                return
            }
            var mapped: [Entry] = []
            mapped.reserveCapacity(snapshot.records.count)
            for record in snapshot.records {
                mapped.append(Entry(
                    normalizedPath: CleanNestPath.fastNormalized(record.path),
                    record: record
                ))
            }
            mapped.sort {
                if $0.normalizedPath != $1.normalizedPath {
                    return $0.normalizedPath < $1.normalizedPath
                }
                if $0.record.path != $1.record.path {
                    return $0.record.path < $1.record.path
                }
                return $0.record.processID < $1.record.processID
            }
            self.entries = mapped
        }

        public func validate(target: URL) throws {
            guard succeeded else {
                throw CleanupActivityError.probeUnavailable(diagnostic: diagnostic)
            }
            guard !entries.isEmpty else { return }

            let targetPath = CleanupActivityPreflight.normalizedPath(target)
            var bestMatch: Entry?
            let consider: (Entry) -> Void = { candidate in
                guard let current = bestMatch else {
                    bestMatch = candidate
                    return
                }
                if candidate.record.path != current.record.path {
                    if candidate.record.path < current.record.path {
                        bestMatch = candidate
                    }
                } else if candidate.record.processID < current.record.processID {
                    bestMatch = candidate
                }
            }

            if targetPath == "/" {
                for entry in entries where entry.normalizedPath.hasPrefix("/") {
                    consider(entry)
                }
            } else {
                let exactStart = lowerBound(for: targetPath)
                var cursor = exactStart
                while cursor < entries.count, entries[cursor].normalizedPath == targetPath {
                    consider(entries[cursor])
                    cursor += 1
                }

                let childPrefix = targetPath + "/"
                let childUpperBound = targetPath + "0" // ASCII '/' (47) + 1 == '0' (48)
                var childCursor = lowerBound(for: childPrefix)
                while childCursor < entries.count, entries[childCursor].normalizedPath < childUpperBound {
                    consider(entries[childCursor])
                    childCursor += 1
                }
            }

            guard let match = bestMatch else { return }
            throw CleanupActivityError.activeFile(
                path: match.normalizedPath,
                processName: match.record.commandName,
                processID: match.record.processID
            )
        }

        private func lowerBound(for key: String) -> Int {
            var low = 0
            var high = entries.count
            while low < high {
                let mid = low + (high - low) / 2
                if entries[mid].normalizedPath < key {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return low
        }
    }

    public static func validate(
        targets: [URL],
        snapshot: AgentWorkspaceOpenFileProbe.Result
    ) throws {
        let index = Index(snapshot: snapshot)
        guard index.succeeded else {
            throw CleanupActivityError.probeUnavailable(diagnostic: index.diagnostic)
        }
        for target in targets {
            try index.validate(target: target)
        }
    }

    public static func validate(
        target: URL,
        snapshot: AgentWorkspaceOpenFileProbe.Result
    ) throws {
        guard snapshot.succeeded else {
            throw CleanupActivityError.probeUnavailable(diagnostic: snapshot.diagnostic)
        }
        let targetPath = normalizedPath(target)
        var bestMatch: (normalizedPath: String, record: AgentWorkspaceOpenFile)?
        for record in snapshot.records {
            let openPath = CleanNestPath.fastNormalized(record.path)
            guard openPath == targetPath || openPath.hasPrefix(targetPath + "/") else { continue }
            if let current = bestMatch {
                if record.path < current.record.path
                    || (record.path == current.record.path && record.processID < current.record.processID) {
                    bestMatch = (openPath, record)
                }
            } else {
                bestMatch = (openPath, record)
            }
        }
        guard let match = bestMatch else { return }
        throw CleanupActivityError.activeFile(
            path: match.normalizedPath,
            processName: match.record.commandName,
            processID: match.record.processID
        )
    }

    /// Execution-time preflight for a single cleanup candidate.
    /// Always checks the live open-file table (including canonical path), and for
    /// `.projectArtifact` candidates additionally re-runs both the read-only Git status probe
    /// and the read-only Git activity probe (plus dormant-tier re-classification) using real
    /// `/usr/bin/git` defaults before any mutation is allowed.
    public static func validate(
        candidate: CleanupCandidate,
        openFileSnapshot: OpenFileSnapshot? = nil,
        gitStatusProbe: ProjectArtifactScanner.GitStatusProbe = { repoRoot in
            await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repoRoot)
        },
        gitActivityProbe: ProjectArtifactScanner.GitActivityProbe = { repoRoot in
            await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(repoRoot)
        },
        dormantThresholdDays: Int = ProjectArtifactScanConfiguration.defaultDormantThresholdDays,
        now: Date = Date()
    ) async throws {
        let resolvedSnapshot: OpenFileSnapshot
        if let openFileSnapshot {
            resolvedSnapshot = openFileSnapshot
        } else {
            resolvedSnapshot = await AgentWorkspaceOpenFileProbe().capture()
        }
        let openFileIndex = Index(snapshot: resolvedSnapshot)
        var statusCache: [String: ProjectGitWorktreeStatus] = [:]
        var activityCache: [String: ProjectGitActivity] = [:]
        try await validateCandidate(
            candidate,
            openFileIndex: openFileIndex,
            gitStatusProbe: gitStatusProbe,
            gitActivityProbe: gitActivityProbe,
            statusCache: &statusCache,
            activityCache: &activityCache,
            dormantThresholdDays: dormantThresholdDays,
            now: now
        )
    }

    /// Partitions a batch of cleanup candidates immediately before execution.
    ///
    /// - Architecture boundary (CleanNest v0.15.1 Wave 3A):
    ///   Per Wave 3A's strict boundary constraints, this method is NOT yet wired into
    ///   `TrashService.trashCleanupCandidates` (`SafeFileOperations.swift`).
    ///   Wave 3B UI execution entry points (`AppStore+Cleanup.swift`: `trashSelectedCleanup`
    ///   and `retryCleanupReview`) should call `CleanupActivityPreflight.partitionForExecution(candidates:)`
    ///   before invoking `TrashService.trashCleanupCandidates`, removing `skippedProjectArtifacts`
    ///   from the mutation batch and informing the user ("这个项目刚刚有了新活动，已跳过" + rescan prompt,
    ///   matching Dev Guide §4.6 L1416 and §4.8 L1439).
    ///
    /// - Batch efficiency:
    ///   - Non-`.projectArtifact` candidates pass directly into `eligibleCandidates` (their existing
    ///     open-file and identity checks continue to run inside `TrashService.trashCleanupCandidates`).
    ///   - If at least one `.projectArtifact` candidate is present and `openFileSnapshot == nil`,
    ///     `AgentWorkspaceOpenFileProbe().capture()` runs once and is reused across the batch.
    ///   - `gitStatusProbe` and `gitActivityProbe` results are cached per canonical repository root
    ///     within the batch so multiple artifact directories in the same repository never spawn
    ///     duplicate `/usr/bin/git` subprocesses.
    public static func partitionForExecution(
        candidates: [CleanupCandidate],
        openFileSnapshot: OpenFileSnapshot? = nil,
        gitStatusProbe: ProjectArtifactScanner.GitStatusProbe = { repoRoot in
            await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repoRoot)
        },
        gitActivityProbe: ProjectArtifactScanner.GitActivityProbe = { repoRoot in
            await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(repoRoot)
        },
        dormantThresholdDays: Int = ProjectArtifactScanConfiguration.defaultDormantThresholdDays,
        now: Date = Date()
    ) async -> ProjectArtifactExecutionPartition {
        guard candidates.contains(where: { $0.kind == .projectArtifact }) else {
            return ProjectArtifactExecutionPartition(
                eligibleCandidates: candidates,
                skippedProjectArtifacts: []
            )
        }

        let resolvedSnapshot: OpenFileSnapshot
        if let openFileSnapshot {
            resolvedSnapshot = openFileSnapshot
        } else {
            resolvedSnapshot = await AgentWorkspaceOpenFileProbe().capture()
        }
        let openFileIndex = Index(snapshot: resolvedSnapshot)

        var eligible: [CleanupCandidate] = []
        eligible.reserveCapacity(candidates.count)
        var skipped: [SkippedProjectArtifact] = []
        var statusCache: [String: ProjectGitWorktreeStatus] = [:]
        var activityCache: [String: ProjectGitActivity] = [:]

        for candidate in candidates {
            guard candidate.kind == .projectArtifact else {
                eligible.append(candidate)
                continue
            }
            do {
                try await validateCandidate(
                    candidate,
                    openFileIndex: openFileIndex,
                    gitStatusProbe: gitStatusProbe,
                    gitActivityProbe: gitActivityProbe,
                    statusCache: &statusCache,
                    activityCache: &activityCache,
                    dormantThresholdDays: dormantThresholdDays,
                    now: now
                )
                eligible.append(candidate)
            } catch let activityError as CleanupActivityError {
                skipped.append(
                    SkippedProjectArtifact(
                        candidate: candidate,
                        reason: .activity(activityError)
                    )
                )
            } catch let preflightError as ProjectArtifactPreflightError {
                skipped.append(
                    SkippedProjectArtifact(
                        candidate: candidate,
                        reason: .preflight(preflightError)
                    )
                )
            } catch {
                // Fail closed: unreachable for current throws, but never allow an
                // unexpected error to leak a project artifact into execution.
                skipped.append(
                    SkippedProjectArtifact(
                        candidate: candidate,
                        reason: .preflight(.missingProjectArtifactEvidence),
                        message: error.localizedDescription
                    )
                )
            }
        }

        return ProjectArtifactExecutionPartition(
            eligibleCandidates: eligible,
            skippedProjectArtifacts: skipped
        )
    }

    private static func validateCandidate(
        _ candidate: CleanupCandidate,
        openFileIndex: Index,
        gitStatusProbe: ProjectArtifactScanner.GitStatusProbe,
        gitActivityProbe: ProjectArtifactScanner.GitActivityProbe,
        statusCache: inout [String: ProjectGitWorktreeStatus],
        activityCache: inout [String: ProjectGitActivity],
        dormantThresholdDays: Int,
        now: Date
    ) async throws {
        try openFileIndex.validate(target: candidate.url)
        let canonicalTarget = candidate.url.resolvingSymlinksInPath().standardizedFileURL
        if normalizedPath(canonicalTarget) != normalizedPath(candidate.url) {
            try openFileIndex.validate(target: canonicalTarget)
        }

        guard candidate.kind == .projectArtifact else {
            return
        }

        guard let evidence = candidate.projectArtifactEvidence else {
            throw ProjectArtifactPreflightError.missingProjectArtifactEvidence
        }

        if evidence.activityTier == .hot {
            throw ProjectArtifactPreflightError.hotArtifactProtected(reasons: evidence.tierReasons ?? [])
        }

        let gitInfo = ProjectArtifactScanner.locateGitRepository(
            for: evidence.projectRoot,
            boundedBy: evidence.workspaceRoot
        )
        let liveStatus: ProjectGitWorktreeStatus
        if let repoRoot = gitInfo.repoRoot {
            let repoKey = repoRoot.standardizedFileURL.path
            if let cached = statusCache[repoKey] {
                liveStatus = cached
            } else {
                let probed = await gitStatusProbe(repoRoot)
                statusCache[repoKey] = probed
                liveStatus = probed
            }
        } else {
            liveStatus = .notGitRepository
        }

        if liveStatus == .dirty {
            throw ProjectArtifactPreflightError.gitStatusChangedToDirty(projectRoot: evidence.projectRoot)
        }
        if liveStatus != evidence.gitStatus {
            throw ProjectArtifactPreflightError.gitStatusChanged(
                scanned: evidence.gitStatus,
                current: liveStatus
            )
        }

        var liveActivity: ProjectGitActivity?
        if let repoRoot = gitInfo.repoRoot,
           (liveStatus == .clean || evidence.activityTier == .dormant || evidence.lastCommitAt != nil) {
            let repoKey = repoRoot.standardizedFileURL.path
            let probedActivity: ProjectGitActivity
            if let cached = activityCache[repoKey] {
                probedActivity = cached
            } else {
                let fresh = await gitActivityProbe(repoRoot)
                activityCache[repoKey] = fresh
                probedActivity = fresh
            }
            liveActivity = probedActivity

            if let scannedCommitAt = evidence.lastCommitAt {
                guard probedActivity.state == .available,
                      let liveCommitAt = probedActivity.lastCommitAt,
                      liveCommitAt == scannedCommitAt else {
                    throw ProjectArtifactPreflightError.gitActivityChanged(
                        projectRoot: evidence.projectRoot,
                        scannedLastCommitAt: scannedCommitAt,
                        currentActivity: probedActivity
                    )
                }
            } else if probedActivity.state == .available {
                throw ProjectArtifactPreflightError.gitActivityChanged(
                    projectRoot: evidence.projectRoot,
                    scannedLastCommitAt: nil,
                    currentActivity: probedActivity
                )
            }
        }

        let liveSourceModifiedAt = ProjectArtifactScanner.newestSourceModificationDate(
            in: evidence.projectRoot
        )
        let effectiveSourceModifiedAt: Date?
        if let liveSourceModifiedAt {
            if let scannedSource = evidence.newestSourceModifiedAt {
                effectiveSourceModifiedAt = max(liveSourceModifiedAt, scannedSource)
            } else {
                effectiveSourceModifiedAt = liveSourceModifiedAt
            }
        } else if evidence.activityTier == .dormant {
            effectiveSourceModifiedAt = nil
        } else {
            effectiveSourceModifiedAt = evidence.newestSourceModifiedAt
        }

        let rechecked = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: effectiveSourceModifiedAt,
            gitStatus: liveStatus,
            activity: liveActivity,
            dormantThresholdDays: dormantThresholdDays
        )
        if evidence.activityTier == .dormant {
            if rechecked.tier != .dormant {
                throw ProjectArtifactPreflightError.dormantPreconditionNoLongerMet(
                    currentTier: rechecked.tier,
                    reasons: rechecked.reasons
                )
            }
        } else if rechecked.tier == .hot {
            throw ProjectArtifactPreflightError.hotArtifactProtected(
                reasons: rechecked.reasons
            )
        }
    }

    private static func normalizedPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }
}

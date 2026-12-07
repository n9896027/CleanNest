import Foundation

public enum CleanupActivityError: LocalizedError, Equatable, Sendable {
    case activeFile(path: String, processName: String, processID: Int32)
    case probeUnavailable(diagnostic: String)

    public var errorDescription: String? {
        switch self {
        case let .activeFile(path, processName, processID):
            return "检测到 \(processName)（PID \(processID)）正在使用 \(path)。为避免清理活跃文件，该项目未移动；请关闭相关文件后重试。"
        case let .probeUnavailable(diagnostic):
            return "无法确认当前打开文件状态，已停止清理，所选文件未移动。\(diagnostic)"
        }
    }
}

public enum ProjectArtifactPreflightError: LocalizedError, Equatable, Sendable {
    case missingProjectArtifactEvidence
    case gitStatusChangedToDirty(projectRoot: URL)
    case gitStatusChanged(scanned: ProjectGitWorktreeStatus, current: ProjectGitWorktreeStatus)
    case dormantPreconditionNoLongerMet(
        currentTier: ProjectArtifactActivityTier,
        reasons: [ProjectArtifactTierReason]
    )

    public var errorDescription: String? {
        switch self {
        case .missingProjectArtifactEvidence:
            return "缺少项目构建产物证据，已拒绝清理，请重新扫描后再试。"
        case let .gitStatusChangedToDirty(projectRoot):
            return "检测到项目 \(projectRoot.lastPathComponent) 在扫描后出现未提交的 Git 更改，已拒绝清理，请重新扫描。"
        case let .gitStatusChanged(scanned, current):
            return "检测到项目 Git 状态已变化（扫描时：\(scanned.rawValue)，当前：\(current.rawValue)），已拒绝清理，请重新扫描。"
        case let .dormantPreconditionNoLongerMet(currentTier, _):
            return "检测到该休眠缓存候选在执行前已不再满足休眠条件（当前分层：\(currentTier.rawValue)），已拒绝清理，请重新扫描。"
        }
    }
}

/// Execution-time protection shared by every general cleanup entry point.
/// A successful snapshot is evidence only about the current user's open-file
/// table at that instant; an unavailable snapshot is never treated as empty.
public enum CleanupActivityPreflight {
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

    /// Execution-time preflight for a cleanup candidate.
    /// Always checks the live open-file table (including canonical path), and for
    /// `.projectArtifact` candidates additionally re-runs the read-only Git status probe
    /// (and optional dormant-tier verification) before any mutation is allowed.
    public static func validate(
        candidate: CleanupCandidate,
        openFileSnapshot: AgentWorkspaceOpenFileProbe.Result,
        gitStatusProbe: ProjectArtifactScanner.GitStatusProbe = {
            await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe($0)
        },
        gitActivityProbe: ProjectArtifactScanner.GitActivityProbe? = nil,
        dormantThresholdDays: Int = ProjectArtifactScanConfiguration.defaultDormantThresholdDays,
        now: Date = Date()
    ) async throws {
        try validate(target: candidate.url, snapshot: openFileSnapshot)
        let canonicalTarget = candidate.url.resolvingSymlinksInPath().standardizedFileURL
        if normalizedPath(canonicalTarget) != normalizedPath(candidate.url) {
            try validate(target: canonicalTarget, snapshot: openFileSnapshot)
        }

        guard candidate.kind == .projectArtifact else {
            return
        }

        guard let evidence = candidate.projectArtifactEvidence else {
            throw ProjectArtifactPreflightError.missingProjectArtifactEvidence
        }

        let gitInfo = ProjectArtifactScanner.locateGitRepository(
            for: evidence.projectRoot,
            boundedBy: evidence.workspaceRoot
        )
        let currentGitStatus: ProjectGitWorktreeStatus
        if let repoRoot = gitInfo.repoRoot {
            currentGitStatus = await gitStatusProbe(repoRoot)
        } else {
            currentGitStatus = .notGitRepository
        }

        if currentGitStatus == .dirty {
            throw ProjectArtifactPreflightError.gitStatusChangedToDirty(projectRoot: evidence.projectRoot)
        }
        if currentGitStatus != evidence.gitStatus {
            throw ProjectArtifactPreflightError.gitStatusChanged(
                scanned: evidence.gitStatus,
                current: currentGitStatus
            )
        }

        if evidence.activityTier == .dormant {
            let currentSourceModifiedAt = ProjectArtifactScanner.newestSourceModificationDate(
                in: evidence.projectRoot
            )
            let currentActivity: ProjectGitActivity?
            if let gitActivityProbe, let repoRoot = gitInfo.repoRoot {
                currentActivity = await gitActivityProbe(repoRoot)
            } else if let lastCommitAt = evidence.lastCommitAt {
                currentActivity = ProjectGitActivity(state: .available, lastCommitAt: lastCommitAt)
            } else {
                currentActivity = nil
            }

            let rechecked = ProjectArtifactTierClassifier.classify(
                now: now,
                newestSourceModifiedAt: currentSourceModifiedAt,
                gitStatus: currentGitStatus,
                activity: currentActivity,
                dormantThresholdDays: dormantThresholdDays
            )
            if rechecked.tier != .dormant {
                throw ProjectArtifactPreflightError.dormantPreconditionNoLongerMet(
                    currentTier: rechecked.tier,
                    reasons: rechecked.reasons
                )
            }
        }
    }

    private static func normalizedPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }
}

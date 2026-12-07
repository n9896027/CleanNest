import Darwin
import Foundation

// MARK: - Public DTOs

public enum CIWorkflowFindingKind: String, Codable, Hashable, Sendable {
    case missingPathFilter
    case missingConcurrencyCancel
}

public enum CIWorkflowCostClass: String, Codable, Hashable, Sendable {
    case macOSRunner
    case standardRunner
    case unknown
}

public struct CIWorkflowFinding: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let workflowFileName: String
    public let kind: CIWorkflowFindingKind
    public let costClass: CIWorkflowCostClass
    public let triggers: [String]
    public let evidence: AuditEvidenceLevel

    public init(
        id: String,
        workflowFileName: String,
        kind: CIWorkflowFindingKind,
        costClass: CIWorkflowCostClass,
        triggers: [String],
        evidence: AuditEvidenceLevel
    ) {
        self.id = id
        self.workflowFileName = workflowFileName
        self.kind = kind
        self.costClass = costClass
        self.triggers = triggers
        self.evidence = evidence
    }
}

public struct CIRepositoryAudit: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let repositoryPath: String
    public let workflowCount: Int
    public let findings: [CIWorkflowFinding]

    public init(
        id: String,
        repositoryPath: String,
        workflowCount: Int,
        findings: [CIWorkflowFinding]
    ) {
        self.id = id
        self.repositoryPath = repositoryPath
        self.workflowCount = max(0, workflowCount)
        self.findings = findings
    }
}

public enum CIWorkflowAuditStatus: String, Codable, Hashable, Sendable {
    case complete
    case partial
    case noAuthorizedWorkspace
}

public struct CIWorkflowAuditReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let status: CIWorkflowAuditStatus
    public let repositories: [CIRepositoryAudit]
    public let scannedRepositoryCount: Int
    public let scannedWorkflowCount: Int

    public var findingCount: Int {
        repositories.reduce(0) { $0 + $1.findings.count }
    }

    public init(
        capturedAt: Date = Date(),
        status: CIWorkflowAuditStatus,
        repositories: [CIRepositoryAudit],
        scannedRepositoryCount: Int,
        scannedWorkflowCount: Int
    ) {
        self.capturedAt = capturedAt
        self.status = status
        self.repositories = repositories
        self.scannedRepositoryCount = max(0, scannedRepositoryCount)
        self.scannedWorkflowCount = max(0, scannedWorkflowCount)
    }
}

// MARK: - Auditor

/// Strictly read-only local GitHub Actions workflow auditor.
///
/// Only traverses explicitly user-authorized workspace roots with strict depth,
/// directory, repository, workflow, and file-size bounds; never follows symlinks;
/// enforces `PrivacyPathDenylist`; zeroes temporary read buffers with `memset_s`;
/// and skips `env:` / scans `run:` directly on UTF-8 bytes without materializing
/// their payloads into Swift `String` or `[Character]`.
public struct CIWorkflowAuditor: Sendable {
    public static let maximumDepth = 4
    public static let maximumVisitedDirectories = 2_000
    public static let maximumRepositories = 200
    public static let maximumWorkflowsPerRepository = 50
    public static let maximumWorkflowBytes: Int64 = 262_144

    private static let skippedTraversalDirectoryNames: Set<String> = [
        ".git", ".hg", ".svn", ".Trash", ".Spotlight-V100",
        ".fseventsd", ".TemporaryItems", ".DocumentRevisions-V100",
        "node_modules", ".build"
    ]

    private static let relevantTriggerNames: Set<String> = [
        "push",
        "pull_request",
        "pull_request_target"
    ]

    private static let gitDiffBytes: [UInt8] = Array("git diff".utf8)
    private static let nameOnlyBytes: [UInt8] = Array("--name-only".utf8)
    private static let dornyFilterBytes: [UInt8] = Array("dorny/paths-filter".utf8)
    private static let tjChangedFilesBytes: [UInt8] = Array("tj-actions/changed-files".utf8)

    public let workspaceRoots: [URL]
    private let now: @Sendable () -> Date

    public init(
        workspaceRoots: [URL],
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.workspaceRoots = workspaceRoots.map(\.standardizedFileURL)
        self.now = now
    }

    public func audit() async -> CIWorkflowAuditReport {
        guard !workspaceRoots.isEmpty else {
            return CIWorkflowAuditReport(
                capturedAt: now(),
                status: .noAuthorizedWorkspace,
                repositories: [],
                scannedRepositoryCount: 0,
                scannedWorkflowCount: 0
            )
        }

        if Task.isCancelled {
            return CIWorkflowAuditReport(
                capturedAt: now(),
                status: .partial,
                repositories: [],
                scannedRepositoryCount: 0,
                scannedWorkflowCount: 0
            )
        }

        let discovery = discoverGitRepositories()
        var isPartial = discovery.isPartial
        var repoAudits: [CIRepositoryAudit] = []
        var totalWorkflows = 0

        for repoPath in discovery.repositoryPaths {
            if Task.isCancelled {
                isPartial = true
                break
            }
            let (auditResult, repoPartial) = auditRepository(atPath: repoPath)
            if repoPartial {
                isPartial = true
            }
            totalWorkflows += auditResult.workflowCount
            repoAudits.append(auditResult)
        }

        repoAudits.sort { lhs, rhs in
            let lhsHasFindings = !lhs.findings.isEmpty
            let rhsHasFindings = !rhs.findings.isEmpty
            if lhsHasFindings != rhsHasFindings {
                return lhsHasFindings
            }
            return lhs.repositoryPath < rhs.repositoryPath
        }

        return CIWorkflowAuditReport(
            capturedAt: now(),
            status: isPartial ? .partial : .complete,
            repositories: repoAudits,
            scannedRepositoryCount: repoAudits.count,
            scannedWorkflowCount: totalWorkflows
        )
    }

    // MARK: - Bounded Git Repository Discovery

    private struct DirectoryIdentity: Hashable {
        let dev: dev_t
        let ino: ino_t
    }

    private struct DiscoveryResult {
        let repositoryPaths: [String]
        let isPartial: Bool
    }

    private enum DirectoryListResult {
        case entries([String])
        case absent
        case unreadable(Int32)
    }

    private enum RealDirectoryCheckResult {
        case directory
        case absent
        case notDirectoryOrDenied
        case unreadable(Int32)
    }

    private enum WorkflowFileScanOutcome {
        case scanned(WorkflowStructuralSummary)
        case skipped
        case unreadable(Int32)
    }

    private func discoverGitRepositories() -> DiscoveryResult {
        var uniqueRootPaths: [String] = []
        var seenRoots = Set<String>()
        for root in workspaceRoots {
            let normalized = Self.stripTrailingSlash(root.standardizedFileURL.path)
            if seenRoots.insert(normalized).inserted {
                uniqueRootPaths.append(normalized)
            }
        }

        var queue: [(path: String, depth: Int)] = []
        var seenIdentities = Set<DirectoryIdentity>()
        var isPartial = false

        for rootPath in uniqueRootPaths {
            let rootURL = URL(fileURLWithPath: rootPath)
            guard !PrivacyPathDenylist.isDenied(rootURL) else {
                continue
            }
            var st = stat()
            if rootPath.withCString({ Darwin.lstat($0, &st) }) != 0 {
                let err = errno
                if err != ENOENT && err != ENOTDIR {
                    isPartial = true
                }
                continue
            }
            guard (st.st_mode & S_IFMT) == S_IFDIR else {
                continue
            }
            let identity = DirectoryIdentity(dev: st.st_dev, ino: st.st_ino)
            if seenIdentities.insert(identity).inserted {
                queue.append((path: rootPath, depth: 0))
            }
        }

        var repositoryPaths: [String] = []
        var visitedDirectories = 0
        var queueIndex = 0

        while queueIndex < queue.count {
            if Task.isCancelled {
                isPartial = true
                break
            }
            if visitedDirectories >= Self.maximumVisitedDirectories {
                isPartial = true
                break
            }

            let current = queue[queueIndex]
            queueIndex += 1
            visitedDirectories += 1

            let childNames: [String]
            switch Self.listDirectChildren(atPath: current.path) {
            case .entries(let names):
                childNames = names
            case .absent:
                continue
            case .unreadable:
                isPartial = true
                continue
            }

            var hasGitMarker = false
            var nextSubdirs: [String] = []

            for name in childNames {
                if name == ".git" {
                    let gitMarkerPath = current.path == "/" ? "/.git" : "\(current.path)/.git"
                    var gitStat = stat()
                    if gitMarkerPath.withCString({ Darwin.lstat($0, &gitStat) }) == 0 {
                        let fileType = gitStat.st_mode & S_IFMT
                        // Support both standard `.git` directory (`S_IFDIR`) and linked worktree
                        // `.git` regular file (`S_IFREG`), while still rejecting symlinks (`S_IFLNK`).
                        if fileType == S_IFDIR || fileType == S_IFREG {
                            hasGitMarker = true
                        }
                    } else {
                        let err = errno
                        if err != ENOENT && err != ENOTDIR {
                            isPartial = true
                        }
                    }
                    continue
                }

                if Self.skippedTraversalDirectoryNames.contains(name) {
                    continue
                }

                let childPath = current.path == "/" ? "/\(name)" : "\(current.path)/\(name)"
                if PrivacyPathDenylist.isDenied(URL(fileURLWithPath: childPath)) {
                    continue
                }

                var childStat = stat()
                if childPath.withCString({ Darwin.lstat($0, &childStat) }) != 0 {
                    let err = errno
                    if err != ENOENT && err != ENOTDIR {
                        isPartial = true
                    }
                    continue
                }
                guard (childStat.st_mode & S_IFMT) == S_IFDIR else {
                    continue
                }

                if current.depth >= Self.maximumDepth {
                    // Explicit truncation at depth limit marks the audit as partial.
                    isPartial = true
                    continue
                }

                let childID = DirectoryIdentity(dev: childStat.st_dev, ino: childStat.st_ino)
                if seenIdentities.insert(childID).inserted {
                    nextSubdirs.append(childPath)
                }
            }

            if hasGitMarker {
                if repositoryPaths.count >= Self.maximumRepositories {
                    isPartial = true
                    break
                }
                repositoryPaths.append(current.path)
            }

            nextSubdirs.sort()
            for subdir in nextSubdirs {
                queue.append((path: subdir, depth: current.depth + 1))
            }
        }

        return DiscoveryResult(repositoryPaths: repositoryPaths, isPartial: isPartial)
    }

    // MARK: - Repository Workflow Audit

    private func auditRepository(atPath repoPath: String) -> (CIRepositoryAudit, Bool) {
        let githubDirPath = repoPath == "/" ? "/.github" : "\(repoPath)/.github"
        switch Self.checkSafeRealDirectory(atPath: githubDirPath) {
        case .directory:
            break
        case .absent, .notDirectoryOrDenied:
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                false
            )
        case .unreadable:
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                true
            )
        }

        let workflowsDirPath = "\(githubDirPath)/workflows"
        switch Self.checkSafeRealDirectory(atPath: workflowsDirPath) {
        case .directory:
            break
        case .absent, .notDirectoryOrDenied:
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                false
            )
        case .unreadable:
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                true
            )
        }

        let rawChildren: [String]
        switch Self.listDirectChildren(atPath: workflowsDirPath) {
        case .entries(let names):
            rawChildren = names
        case .absent:
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                false
            )
        case .unreadable:
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                true
            )
        }

        var isPartial = false
        var candidateFiles: [(name: String, path: String)] = []
        for name in rawChildren {
            if name.hasPrefix(".") {
                continue
            }
            let lower = name.lowercased()
            guard lower.hasSuffix(".yml") || lower.hasSuffix(".yaml") else {
                continue
            }
            let filePath = "\(workflowsDirPath)/\(name)"
            guard !PrivacyPathDenylist.isDenied(URL(fileURLWithPath: filePath)) else {
                continue
            }
            // Reject symlinks and non-regular files strictly via `lstat`.
            var st = stat()
            if filePath.withCString({ Darwin.lstat($0, &st) }) != 0 {
                let err = errno
                if err != ENOENT && err != ENOTDIR {
                    isPartial = true
                }
                continue
            }
            guard (st.st_mode & S_IFMT) == S_IFREG else {
                continue
            }
            candidateFiles.append((name: name, path: filePath))
        }

        candidateFiles.sort { $0.name < $1.name }

        if candidateFiles.count > Self.maximumWorkflowsPerRepository {
            isPartial = true
            candidateFiles = Array(candidateFiles.prefix(Self.maximumWorkflowsPerRepository))
        }

        var findings: [CIWorkflowFinding] = []
        var scannedWorkflows = 0

        for file in candidateFiles {
            if Task.isCancelled {
                isPartial = true
                break
            }
            switch Self.scanWorkflowFile(atPath: file.path) {
            case .scanned(let summary):
                scannedWorkflows += 1
                let fileFindings = Self.buildFindings(
                    repoPath: repoPath,
                    workflowFileName: Self.sanitizeWorkflowFileName(file.name),
                    summary: summary
                )
                findings.append(contentsOf: fileFindings)

            case .skipped:
                continue

            case .unreadable:
                isPartial = true
                continue
            }
        }

        findings.sort { lhs, rhs in
            if lhs.workflowFileName != rhs.workflowFileName {
                return lhs.workflowFileName < rhs.workflowFileName
            }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }

        let audit = CIRepositoryAudit(
            id: repoPath,
            repositoryPath: repoPath,
            workflowCount: scannedWorkflows,
            findings: findings
        )
        return (audit, isPartial)
    }

    // MARK: - Bounded Workflow File Reader + Structural Line Scanner

    private enum ConcurrencyCancelState {
        case none
        case cancelTrue
        case cancelFalse
        case dynamicOrUncertain
    }

    private struct WorkflowStructuralSummary {
        var relevantTriggers: Set<String> = []
        var otherTriggers: Set<String> = []
        var triggersWithPathFilter: Set<String> = []
        var topLevelConcurrency: ConcurrencyCancelState = .none
        var jobCount = 0
        var jobsWithCancelTrue = 0
        var jobsWithDynamicConcurrency = 0
        var jobsMissingCancel = 0
        var hasInternalPathGate = false
        var usesMacOSRunner = false
        var hasDynamicRunsOn = false
        var hasUnknownRunsOn = false
        var sawRunsOn = false
        var isUncertain = false
        var onTriggerAmbiguous = false
    }

    /// Reads at most `maximumWorkflowBytes` bytes via `O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC`
    /// with `fstat` inode verification, parses structurally without materializing `env:` or `run:`
    /// into Swift strings, and zeroes all temporary read buffers with `memset_s` before freeing.
    private static func scanWorkflowFile(atPath path: String) -> WorkflowFileScanOutcome {
        guard !PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)) else {
            return .skipped
        }

        var lst = stat()
        if path.withCString({ Darwin.lstat($0, &lst) }) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .skipped
            }
            return .unreadable(err)
        }
        guard (lst.st_mode & S_IFMT) == S_IFREG else {
            return .skipped
        }

        let fd = path.withCString { cPath in
            Darwin.open(cPath, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        }
        if fd < 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR || err == ELOOP {
                return .skipped
            }
            return .unreadable(err)
        }
        defer { Darwin.close(fd) }

        var fst = stat()
        if Darwin.fstat(fd, &fst) != 0 {
            return .unreadable(errno)
        }
        guard (fst.st_mode & S_IFMT) == S_IFREG,
              fst.st_dev == lst.st_dev,
              fst.st_ino == lst.st_ino else {
            return .skipped
        }

        let maxBytes = Int(maximumWorkflowBytes)
        let fileSize = max(0, Int64(fst.st_size))
        let oversizedByStat = fileSize > maximumWorkflowBytes
        let capacity = max(1, min(maxBytes, Int(min(fileSize, maximumWorkflowBytes))))

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 1)
        defer {
            _ = Darwin.memset_s(buffer, capacity, 0, capacity)
            buffer.deallocate()
        }

        var totalRead = 0
        var oversizedByRead = false

        while totalRead < capacity {
            let n = Darwin.read(fd, buffer + totalRead, capacity - totalRead)
            if n > 0 {
                totalRead += Int(n)
            } else if n == 0 {
                break
            } else {
                let err = errno
                if err == EINTR {
                    continue
                }
                return .unreadable(err)
            }
        }

        // Probe one extra byte if we hit `maxBytes` to detect live file growth beyond the cap,
        // retrying on `EINTR` and wiping the stack byte via `memset_s` on exit.
        if totalRead == maxBytes && !oversizedByStat {
            var probeByte: UInt8 = 0
            defer {
                withUnsafeMutableBytes(of: &probeByte) { ptr in
                    if let base = ptr.baseAddress {
                        _ = Darwin.memset_s(base, ptr.count, 0, ptr.count)
                    }
                }
            }
            while true {
                let extra = withUnsafeMutableBytes(of: &probeByte) { ptr -> ssize_t in
                    guard let base = ptr.baseAddress else { return 0 }
                    return Darwin.read(fd, base, 1)
                }
                if extra > 0 {
                    oversizedByRead = true
                    break
                } else if extra == 0 {
                    break
                } else {
                    let err = errno
                    if err == EINTR {
                        continue
                    }
                    return .unreadable(err)
                }
            }
        }

        let view = UnsafeRawBufferPointer(start: buffer, count: totalRead)
        var summary = analyzeWorkflowBytes(view)
        if oversizedByStat || oversizedByRead {
            summary.isUncertain = true
            summary.onTriggerAmbiguous = true
        }
        return .scanned(summary)
    }

    private enum ByteKeyHeaderMatch {
        case env(valueStart: Int, keyColumnOffset: Int)
        case run(valueStart: Int, keyColumnOffset: Int)
        case other
    }

    private static func analyzeWorkflowBytes(_ rawBuffer: UnsafeRawBufferPointer) -> WorkflowStructuralSummary {
        let bytes = rawBuffer.bindMemory(to: UInt8.self)
        let count = bytes.count
        var summary = WorkflowStructuralSummary()

        // Skip optional UTF-8 BOM.
        var index = 0
        if count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            index = 3
        }

        var blockScalarParentIndent: Int?
        var inRunBlockScalar = false

        var inEnvSection = false
        var envIndent = 0

        var inOnSection = false
        var onIndent = 0
        var currentOnEvent: String?
        var currentOnEventIndent = 0

        var inJobsSection = false
        var jobsIndent = 0
        var jobEntryIndent: Int?
        var inJob = false
        var currentJobConcurrency: ConcurrencyCancelState = .none

        var inConcurrencySection = false
        var concurrencyIndent = 0
        var concurrencyIsTopLevel = false

        var inMatrixSection = false
        var matrixIndent = 0

        var inRunsOnSection = false
        var runsOnIndent = 0
        var currentRunsOnFoundKnownLabel = false
        var currentRunsOnSawUnknown = false
        var currentRunsOnSawMacOS = false

        func finalizeCurrentRunsOn() {
            guard inRunsOnSection else { return }
            if currentRunsOnSawUnknown || (!currentRunsOnFoundKnownLabel && !currentRunsOnSawMacOS) {
                summary.hasUnknownRunsOn = true
            }
            inRunsOnSection = false
            currentRunsOnFoundKnownLabel = false
            currentRunsOnSawUnknown = false
            currentRunsOnSawMacOS = false
        }

        func finalizeCurrentJob() {
            guard inJob else { return }
            switch currentJobConcurrency {
            case .cancelTrue:
                summary.jobsWithCancelTrue += 1
            case .dynamicOrUncertain:
                summary.jobsWithDynamicConcurrency += 1
            case .none, .cancelFalse:
                summary.jobsMissingCancel += 1
            }
            inJob = false
            currentJobConcurrency = .none
        }

        func closeDedentedSections(forIndent indent: Int) {
            if inOnSection && indent <= onIndent {
                inOnSection = false
                currentOnEvent = nil
            }
            if inOnSection, currentOnEvent != nil, indent <= currentOnEventIndent {
                currentOnEvent = nil
            }
            if inConcurrencySection && indent <= concurrencyIndent {
                inConcurrencySection = false
            }
            if inMatrixSection && indent <= matrixIndent {
                inMatrixSection = false
            }
            if inRunsOnSection && indent <= runsOnIndent {
                finalizeCurrentRunsOn()
            }
            if inJobsSection && indent <= jobsIndent {
                finalizeCurrentJob()
                inJobsSection = false
                jobEntryIndent = nil
            }
        }

        while index < count {
            let lineStart = index
            var lineEnd = lineStart
            while lineEnd < count, bytes[lineEnd] != 0x0A {
                lineEnd += 1
            }
            let nextIndex = (lineEnd < count) ? (lineEnd + 1) : count
            var contentEnd = lineEnd
            if contentEnd > lineStart, bytes[contentEnd - 1] == 0x0D {
                contentEnd -= 1
            }
            index = nextIndex

            // Inspect leading whitespace for indent and Tab detection on raw bytes.
            var pos = lineStart
            var indent = 0
            var sawTabInIndent = false
            while pos < contentEnd {
                let b = bytes[pos]
                if b == 0x20 {
                    indent += 1
                    pos += 1
                } else if b == 0x09 {
                    sawTabInIndent = true
                    indent += 1
                    pos += 1
                } else {
                    break
                }
            }

            // Empty line or pure comment line (zero String materialization).
            if pos >= contentEnd || bytes[pos] == 0x23 {
                continue
            }

            // Handle active YAML block scalar (`run: |`, `run: >`, etc.) directly on raw UTF-8 bytes.
            if let parentIndent = blockScalarParentIndent {
                if indent > parentIndent {
                    if inRunBlockScalar {
                        let range = pos..<contentEnd
                        if bytesContainsASCII(bytes, range: range, needle: gitDiffBytes)
                            && bytesContainsASCII(bytes, range: range, needle: nameOnlyBytes) {
                            summary.hasInternalPathGate = true
                        }
                    }
                    continue
                } else {
                    blockScalarParentIndent = nil
                    inRunBlockScalar = false
                }
            }

            // Handle active `env:` section directly on raw bytes without decoding values into Swift String.
            if inEnvSection {
                if indent > envIndent {
                    if sawTabInIndent {
                        summary.isUncertain = true
                    }
                    continue
                } else {
                    inEnvSection = false
                }
            }

            if sawTabInIndent {
                summary.isUncertain = true
                if inOnSection {
                    summary.onTriggerAmbiguous = true
                }
            }

            // Byte-level fast path for `env:` and `run:` keys so their values never enter String / [Character].
            switch matchByteKeyHeader(bytes, start: pos, end: contentEnd) {
            case .env(let valueStart, let keyColumnOffset):
                closeDedentedSections(forIndent: indent)
                let effectiveKeyIndent = indent + keyColumnOffset
                if isByteBlockScalarHeader(bytes, start: valueStart, end: contentEnd) {
                    blockScalarParentIndent = effectiveKeyIndent
                    inRunBlockScalar = false
                } else if isByteRestEmptyOrComment(bytes, start: valueStart, end: contentEnd) {
                    inEnvSection = true
                    envIndent = effectiveKeyIndent
                }
                continue

            case .run(let valueStart, let keyColumnOffset):
                closeDedentedSections(forIndent: indent)
                let effectiveKeyIndent = indent + keyColumnOffset
                if isByteBlockScalarHeader(bytes, start: valueStart, end: contentEnd) {
                    blockScalarParentIndent = effectiveKeyIndent
                    inRunBlockScalar = true
                } else {
                    let valRange = valueStart..<contentEnd
                    if bytesContainsASCII(bytes, range: valRange, needle: gitDiffBytes)
                        && bytesContainsASCII(bytes, range: valRange, needle: nameOnlyBytes) {
                        summary.hasInternalPathGate = true
                    }
                }
                continue

            case .other:
                break
            }

            // Close open indented sections when indentation dedents.
            closeDedentedSections(forIndent: indent)

            let rawLineSlice = UnsafeBufferPointer(rebasing: bytes[pos..<contentEnd])
            let trimmedLine = String(decoding: rawLineSlice, as: UTF8.self)
            let codeLine = stripTrailingYAMLComment(trimmedLine)
            guard !codeLine.isEmpty else {
                continue
            }

            // Strip optional YAML sequence item prefix `- ` to inspect nested keys.
            let isSequenceItem: Bool
            let effectiveLine: String
            if codeLine.hasPrefix("- ") {
                isSequenceItem = true
                effectiveLine = String(codeLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            } else if codeLine == "-" {
                isSequenceItem = true
                effectiveLine = ""
            } else {
                isSequenceItem = false
                effectiveLine = codeLine
            }

            let parsedKeyValue = splitKeyValue(effectiveLine)
            let normalizedLineKey = parsedKeyValue.map { unquoteScalar($0.0).lowercased() }

            // Detect real YAML anchors/aliases/merge keys outside quotes, comments, and expressions.
            let hasAnchorOrAlias = containsYAMLAnchorOrAlias(codeLine)
            let isMergeKey = (normalizedLineKey == "<<")
            if hasAnchorOrAlias || isMergeKey {
                summary.isUncertain = true
                if inOnSection || (indent == 0 && normalizedLineKey == "on") {
                    summary.onTriggerAmbiguous = true
                }
            }

            // Detect well-known internal path-gating actions (byte match already covered `run:`).
            if bytesContainsASCII(bytes, range: pos..<contentEnd, needle: dornyFilterBytes)
                || bytesContainsASCII(bytes, range: pos..<contentEnd, needle: tjChangedFilesBytes) {
                summary.hasInternalPathGate = true
            }

            // Check matrix lines for `macos` runner references.
            if inMatrixSection && codeLine.lowercased().contains("macos") {
                summary.usesMacOSRunner = true
            }

            // Multi-line `runs-on:` tracking (sequence `- <label>` or `group:` / `labels:`).
            if inRunsOnSection && indent > runsOnIndent {
                if isSequenceItem {
                    if !effectiveLine.isEmpty {
                        classifyRunsOnLabel(
                            unquoteScalar(effectiveLine),
                            into: &summary,
                            foundKnown: &currentRunsOnFoundKnownLabel,
                            sawUnknown: &currentRunsOnSawUnknown,
                            sawMacOS: &currentRunsOnSawMacOS
                        )
                    }
                    continue
                }
                if let (rawKey, rawRest) = parsedKeyValue {
                    let subKey = unquoteScalar(rawKey).lowercased()
                    let subRest = rawRest.trimmingCharacters(in: .whitespaces)
                    if subKey == "labels" {
                        if !subRest.isEmpty {
                            classifyRunsOnInlineValue(
                                subRest,
                                into: &summary,
                                foundKnown: &currentRunsOnFoundKnownLabel,
                                sawUnknown: &currentRunsOnSawUnknown,
                                sawMacOS: &currentRunsOnSawMacOS
                            )
                        }
                        // If `labels:` has empty rest, subsequent indented `- <label>` lines remain in `inRunsOnSection`.
                        continue
                    }
                    if subKey == "group" {
                        // A `group:` alone cannot prove a standard runner; keep waiting for `labels:`.
                        continue
                    }
                }
                continue
            }

            // Handle list-form events directly under `on:` (e.g., `- push`).
            if inOnSection && currentOnEvent == nil && isSequenceItem && !effectiveLine.contains(":") {
                if !hasAnchorOrAlias {
                    let eventName = unquoteScalar(effectiveLine)
                    recordTriggerName(eventName, into: &summary)
                }
                continue
            }

            guard let (rawKey, rawRest) = parsedKeyValue else {
                continue
            }

            let key = unquoteScalar(rawKey)
            let rest = rawRest.trimmingCharacters(in: .whitespaces)
            let lowerKey = key.lowercased()

            // Detect YAML block scalar opener (`|`, `|-`, `|+`, `>`, `>-`, `>+`, etc.) for non-run keys.
            if isBlockScalarHeader(rest) {
                blockScalarParentIndent = indent
                inRunBlockScalar = false
            }

            // Top-level `on:` (including `"on":` and `'on':`).
            if indent == 0 && lowerKey == "on" {
                if sawTabInIndent || hasAnchorOrAlias {
                    summary.isUncertain = true
                    summary.onTriggerAmbiguous = true
                }
                if rest.isEmpty {
                    inOnSection = true
                    onIndent = indent
                    currentOnEvent = nil
                } else if rest.hasPrefix("{") {
                    summary.isUncertain = true
                    summary.onTriggerAmbiguous = true
                    extractFlowMappingEventNames(rest, into: &summary)
                } else if rest.hasPrefix("[") {
                    extractFlowSequenceEventNames(rest, into: &summary)
                } else if rest.hasPrefix("*") || rest.hasPrefix("&") {
                    summary.isUncertain = true
                    summary.onTriggerAmbiguous = true
                } else {
                    let eventName = unquoteScalar(rest)
                    recordTriggerName(eventName, into: &summary)
                }
                continue
            }

            // Inside `on:` mapping section.
            if inOnSection {
                if key == "<<" || hasAnchorOrAlias || sawTabInIndent {
                    summary.isUncertain = true
                    summary.onTriggerAmbiguous = true
                    continue
                }
                if currentOnEvent == nil || indent <= currentOnEventIndent {
                    let eventName = key
                    recordTriggerName(eventName, into: &summary)
                    currentOnEvent = eventName
                    currentOnEventIndent = indent
                    if rest.hasPrefix("{") {
                        summary.isUncertain = true
                        summary.onTriggerAmbiguous = true
                    }
                } else if let activeEvent = currentOnEvent, indent > currentOnEventIndent {
                    if lowerKey == "paths" || lowerKey == "paths-ignore" {
                        summary.triggersWithPathFilter.insert(activeEvent)
                    }
                }
                continue
            }

            // Top-level `jobs:` section tracking for per-job concurrency completeness.
            if indent == 0 && lowerKey == "jobs" {
                finalizeCurrentJob()
                inJobsSection = true
                jobsIndent = indent
                jobEntryIndent = nil
                continue
            }

            if inJobsSection && !isSequenceItem {
                if jobEntryIndent == nil && indent > jobsIndent {
                    jobEntryIndent = indent
                }
                if let expectedJobIndent = jobEntryIndent, indent == expectedJobIndent {
                    finalizeCurrentJob()
                    if key != "<<" {
                        summary.jobCount += 1
                        inJob = true
                        currentJobConcurrency = .none
                    }
                    continue
                }
            }

            // `concurrency:` at top level (`indent == 0`) or job level (`inJob`).
            if lowerKey == "concurrency" {
                let isTopLevel = (indent == 0)
                let isJobLevel = inJob && (jobEntryIndent.map { indent > $0 } ?? false)
                guard isTopLevel || isJobLevel else {
                    continue
                }

                func assignConcurrency(_ state: ConcurrencyCancelState) {
                    if isTopLevel {
                        summary.topLevelConcurrency = state
                    } else {
                        currentJobConcurrency = state
                    }
                }

                if rest.isEmpty {
                    inConcurrencySection = true
                    concurrencyIndent = indent
                    concurrencyIsTopLevel = isTopLevel
                    assignConcurrency(.cancelFalse)
                } else if rest.hasPrefix("{") {
                    assignConcurrency(parseFlowMappingCancelInProgress(rest))
                } else if rest.contains("${{") {
                    assignConcurrency(.dynamicOrUncertain)
                } else {
                    // Shorthand `concurrency: my-group` defaults `cancel-in-progress` to false.
                    assignConcurrency(.cancelFalse)
                }
                continue
            }

            if inConcurrencySection && indent > concurrencyIndent && lowerKey == "cancel-in-progress" {
                let state = classifyCancelInProgressScalar(rest)
                if concurrencyIsTopLevel {
                    summary.topLevelConcurrency = state
                } else if inJob {
                    currentJobConcurrency = state
                }
                continue
            }

            // `matrix:` section tracking for runner detection.
            if lowerKey == "matrix" && rest.isEmpty {
                inMatrixSection = true
                matrixIndent = indent
                continue
            }

            // `runs-on:` runner cost classification (single-line or multi-line).
            if lowerKey == "runs-on" {
                summary.sawRunsOn = true
                if rest.isEmpty {
                    inRunsOnSection = true
                    runsOnIndent = indent
                    currentRunsOnFoundKnownLabel = false
                    currentRunsOnSawUnknown = false
                    currentRunsOnSawMacOS = false
                } else {
                    var foundKnown = false
                    var sawUnknown = false
                    var sawMacOS = false
                    classifyRunsOnInlineValue(
                        rest,
                        into: &summary,
                        foundKnown: &foundKnown,
                        sawUnknown: &sawUnknown,
                        sawMacOS: &sawMacOS
                    )
                    if sawUnknown || (!foundKnown && !sawMacOS) {
                        summary.hasUnknownRunsOn = true
                    }
                }
                continue
            }
        }

        // Flush any open sections at EOF.
        finalizeCurrentRunsOn()
        finalizeCurrentJob()

        return summary
    }

    private static func buildFindings(
        repoPath: String,
        workflowFileName: String,
        summary: WorkflowStructuralSummary
    ) -> [CIWorkflowFinding] {
        let costClass: CIWorkflowCostClass
        if summary.usesMacOSRunner {
            costClass = .macOSRunner
        } else if summary.hasDynamicRunsOn || summary.hasUnknownRunsOn || !summary.sawRunsOn {
            costClass = .unknown
        } else {
            costClass = .standardRunner
        }

        // Workflows strictly proven to be non-PR/push triggered with no ambiguity emit zero findings.
        let provenNonPRPushOnly = !summary.isUncertain && summary.relevantTriggers.isEmpty
        if provenNonPRPushOnly {
            return []
        }

        // Suppress findings ONLY when `on:` itself was unambiguously non-PR/push.
        if summary.relevantTriggers.isEmpty && !summary.otherTriggers.isEmpty && !summary.onTriggerAmbiguous {
            return []
        }

        // Evaluate concurrency cancellation coverage across top-level and all jobs.
        let hasEffectiveConcurrencyCancel: Bool
        let concurrencyIsUncertain: Bool
        if summary.topLevelConcurrency == .cancelTrue {
            hasEffectiveConcurrencyCancel = true
            concurrencyIsUncertain = false
        } else if summary.jobCount > 0 && summary.jobsWithCancelTrue == summary.jobCount {
            // Every job in the workflow explicitly sets `cancel-in-progress: true`.
            hasEffectiveConcurrencyCancel = true
            concurrencyIsUncertain = false
        } else if summary.topLevelConcurrency == .dynamicOrUncertain {
            // Dynamic expression at top-level cannot be proven verified missing -> must be `.uncertain`.
            hasEffectiveConcurrencyCancel = false
            concurrencyIsUncertain = true
        } else if summary.jobCount > 0 && summary.jobsMissingCancel == 0 && summary.jobsWithDynamicConcurrency > 0 {
            // No job is definitively missing concurrency, but at least one relies on a dynamic expression.
            hasEffectiveConcurrencyCancel = false
            concurrencyIsUncertain = true
        } else {
            hasEffectiveConcurrencyCancel = false
            concurrencyIsUncertain = false
        }

        let sortedRelevant = summary.relevantTriggers.sorted()
        let baseEvidence: AuditEvidenceLevel = summary.isUncertain ? .uncertain : .verified
        let concurrencyEvidence: AuditEvidenceLevel = (summary.isUncertain || concurrencyIsUncertain)
            ? .uncertain
            : .verified
        var findings: [CIWorkflowFinding] = []

        if !sortedRelevant.isEmpty {
            let missingFilterTriggers = sortedRelevant.filter { !summary.triggersWithPathFilter.contains($0) }
            if !missingFilterTriggers.isEmpty && !summary.hasInternalPathGate {
                findings.append(
                    CIWorkflowFinding(
                        id: "\(repoPath)#\(workflowFileName)#\(CIWorkflowFindingKind.missingPathFilter.rawValue)",
                        workflowFileName: workflowFileName,
                        kind: .missingPathFilter,
                        costClass: costClass,
                        triggers: missingFilterTriggers,
                        evidence: baseEvidence
                    )
                )
            }
            if !hasEffectiveConcurrencyCancel {
                findings.append(
                    CIWorkflowFinding(
                        id: "\(repoPath)#\(workflowFileName)#\(CIWorkflowFindingKind.missingConcurrencyCancel.rawValue)",
                        workflowFileName: workflowFileName,
                        kind: .missingConcurrencyCancel,
                        costClass: costClass,
                        triggers: sortedRelevant,
                        evidence: concurrencyEvidence
                    )
                )
            }
        } else if summary.isUncertain {
            // Could not prove non-PR/push triggers (e.g., oversized file, Tab/alias/merge key in `on:`, or flow `on:`).
            if !summary.hasInternalPathGate {
                findings.append(
                    CIWorkflowFinding(
                        id: "\(repoPath)#\(workflowFileName)#\(CIWorkflowFindingKind.missingPathFilter.rawValue)",
                        workflowFileName: workflowFileName,
                        kind: .missingPathFilter,
                        costClass: costClass,
                        triggers: [],
                        evidence: .uncertain
                    )
                )
            }
            if !hasEffectiveConcurrencyCancel {
                findings.append(
                    CIWorkflowFinding(
                        id: "\(repoPath)#\(workflowFileName)#\(CIWorkflowFindingKind.missingConcurrencyCancel.rawValue)",
                        workflowFileName: workflowFileName,
                        kind: .missingConcurrencyCancel,
                        costClass: costClass,
                        triggers: [],
                        evidence: .uncertain
                    )
                )
            }
        }

        return findings
    }

    // MARK: - Byte-Level Line Helpers (`env:` / `run:` Zero String Materialization)

    private static func matchByteKeyHeader(
        _ bytes: UnsafeBufferPointer<UInt8>,
        start: Int,
        end: Int
    ) -> ByteKeyHeaderMatch {
        var i = start
        // Strip optional sequence item prefix `- ` / `-\t` and record key column offset.
        if i + 1 < end, bytes[i] == 0x2D, (bytes[i + 1] == 0x20 || bytes[i + 1] == 0x09) {
            i += 2
            while i < end, bytes[i] == 0x20 || bytes[i] == 0x09 {
                i += 1
            }
        }
        guard i < end else { return .other }
        let keyColumnOffset = i - start

        let keyStart: Int
        let keyEnd: Int
        var afterKey: Int

        if bytes[i] == 0x22 || bytes[i] == 0x27 {
            let quote = bytes[i]
            keyStart = i + 1
            var j = keyStart
            while j < end, bytes[j] != quote {
                j += 1
            }
            guard j < end else { return .other }
            keyEnd = j
            afterKey = j + 1
            while afterKey < end, bytes[afterKey] == 0x20 || bytes[afterKey] == 0x09 {
                afterKey += 1
            }
        } else {
            keyStart = i
            var j = i
            while j < end, bytes[j] != 0x3A { // ':'
                j += 1
            }
            guard j < end else { return .other }
            var trimmedKeyEnd = j
            while trimmedKeyEnd > keyStart,
                  bytes[trimmedKeyEnd - 1] == 0x20 || bytes[trimmedKeyEnd - 1] == 0x09 {
                trimmedKeyEnd -= 1
            }
            keyEnd = trimmedKeyEnd
            afterKey = j
        }

        guard afterKey < end, bytes[afterKey] == 0x3A else { return .other }
        let afterColon = afterKey + 1
        guard afterColon == end || bytes[afterColon] == 0x20 || bytes[afterColon] == 0x09 else {
            return .other
        }

        let keyLen = keyEnd - keyStart
        guard keyLen == 3 else { return .other }
        let b0 = asciiLower(bytes[keyStart])
        let b1 = asciiLower(bytes[keyStart + 1])
        let b2 = asciiLower(bytes[keyStart + 2])

        if b0 == 0x65 && b1 == 0x6E && b2 == 0x76 { // "env"
            return .env(valueStart: afterColon, keyColumnOffset: keyColumnOffset)
        }
        if b0 == 0x72 && b1 == 0x75 && b2 == 0x6E { // "run"
            return .run(valueStart: afterColon, keyColumnOffset: keyColumnOffset)
        }
        return .other
    }

    private static func asciiLower(_ b: UInt8) -> UInt8 {
        (b >= 0x41 && b <= 0x5A) ? (b + 32) : b
    }

    private static func isByteRestEmptyOrComment(
        _ bytes: UnsafeBufferPointer<UInt8>,
        start: Int,
        end: Int
    ) -> Bool {
        var i = start
        while i < end, bytes[i] == 0x20 || bytes[i] == 0x09 {
            i += 1
        }
        return i >= end || bytes[i] == 0x23 // '#'
    }

    private static func isByteBlockScalarHeader(
        _ bytes: UnsafeBufferPointer<UInt8>,
        start: Int,
        end: Int
    ) -> Bool {
        var i = start
        while i < end, bytes[i] == 0x20 || bytes[i] == 0x09 {
            i += 1
        }
        guard i < end, bytes[i] == 0x7C || bytes[i] == 0x3E else { // '|' or '>'
            return false
        }
        i += 1
        var indicatorCount = 0
        while i < end {
            let b = bytes[i]
            if b == 0x20 || b == 0x09 {
                // Only trailing whitespace or a `#` comment may follow a block scalar header.
                while i < end, bytes[i] == 0x20 || bytes[i] == 0x09 {
                    i += 1
                }
                return i >= end || bytes[i] == 0x23
            }
            if b == 0x23 {
                return false
            }
            indicatorCount += 1
            if indicatorCount > 2 {
                return false
            }
            if b != 0x2D && b != 0x2B && !(b >= 0x31 && b <= 0x39) {
                return false
            }
            i += 1
        }
        return true
    }

    private static func bytesContainsASCII(
        _ bytes: UnsafeBufferPointer<UInt8>,
        range: Range<Int>,
        needle: [UInt8]
    ) -> Bool {
        let needleCount = needle.count
        guard needleCount > 0, range.count >= needleCount else {
            return false
        }
        let lastStart = range.upperBound - needleCount
        var i = range.lowerBound
        while i <= lastStart {
            if bytes[i] == needle[0] {
                var matched = true
                for j in 1..<needleCount {
                    if bytes[i + j] != needle[j] {
                        matched = false
                        break
                    }
                }
                if matched {
                    return true
                }
            }
            i += 1
        }
        return false
    }

    // MARK: - Line Parsing Helpers

    private static func classifyCancelInProgressScalar(_ raw: String) -> ConcurrencyCancelState {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .dynamicOrUncertain }
        if trimmed.contains("${{") {
            return .dynamicOrUncertain
        }
        let normalized = unquoteScalar(trimmed).lowercased()
        if normalized == "true" {
            return .cancelTrue
        }
        if normalized == "false" {
            return .cancelFalse
        }
        return .dynamicOrUncertain
    }

    private static func parseFlowMappingCancelInProgress(_ text: String) -> ConcurrencyCancelState {
        let lower = text.lowercased()
        guard let keyRange = lower.range(of: "cancel-in-progress") else {
            return .cancelFalse
        }
        let afterKey = lower[keyRange.upperBound...]
        guard let colonIdx = afterKey.firstIndex(of: ":") else {
            return .dynamicOrUncertain
        }
        var valueSlice = afterKey[afterKey.index(after: colonIdx)...]
        if let endIdx = valueSlice.firstIndex(where: { $0 == "}" || $0 == "," }) {
            valueSlice = valueSlice[..<endIdx]
        }
        return classifyCancelInProgressScalar(String(valueSlice))
    }

    private static func classifyRunsOnLabel(
        _ rawLabel: String,
        into summary: inout WorkflowStructuralSummary,
        foundKnown: inout Bool,
        sawUnknown: inout Bool,
        sawMacOS: inout Bool
    ) {
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            sawUnknown = true
            return
        }
        if trimmed.contains("${{") {
            summary.hasDynamicRunsOn = true
            sawUnknown = true
            return
        }
        let lower = trimmed.lowercased()
        if lower.contains("macos") {
            summary.usesMacOSRunner = true
            sawMacOS = true
            foundKnown = true
            return
        }
        if lower.contains("self-hosted") {
            sawUnknown = true
            return
        }
        foundKnown = true
    }

    private static func classifyRunsOnInlineValue(
        _ rest: String,
        into summary: inout WorkflowStructuralSummary,
        foundKnown: inout Bool,
        sawUnknown: inout Bool,
        sawMacOS: inout Bool
    ) {
        let trimmed = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            sawUnknown = true
            return
        }
        if trimmed.contains("${{") {
            summary.hasDynamicRunsOn = true
            sawUnknown = true
            if trimmed.lowercased().contains("macos") {
                // Keep dynamic classification unless statically guaranteed; note fast-lane
                // expression `'ubuntu-latest' || 'macos-15'` is dynamic.
            }
            return
        }
        if trimmed.hasPrefix("[") {
            guard let open = trimmed.firstIndex(of: "["),
                  let close = trimmed.lastIndex(of: "]"),
                  open < close else {
                sawUnknown = true
                return
            }
            let inner = trimmed[trimmed.index(after: open)..<close]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !inner.isEmpty else {
                sawUnknown = true
                return
            }
            for part in inner.split(separator: ",") {
                let token = unquoteScalar(String(part))
                classifyRunsOnLabel(
                    token,
                    into: &summary,
                    foundKnown: &foundKnown,
                    sawUnknown: &sawUnknown,
                    sawMacOS: &sawMacOS
                )
            }
            return
        }
        if trimmed.hasPrefix("{") {
            let lower = trimmed.lowercased()
            if lower.contains("macos") {
                summary.usesMacOSRunner = true
                sawMacOS = true
                foundKnown = true
            } else {
                sawUnknown = true
            }
            return
        }
        classifyRunsOnLabel(
            unquoteScalar(trimmed),
            into: &summary,
            foundKnown: &foundKnown,
            sawUnknown: &sawUnknown,
            sawMacOS: &sawMacOS
        )
    }

    private static func recordTriggerName(_ raw: String, into summary: inout WorkflowStructuralSummary) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if relevantTriggerNames.contains(name) {
            summary.relevantTriggers.insert(name)
        } else {
            summary.otherTriggers.insert(name)
        }
    }

    private static func extractFlowSequenceEventNames(
        _ rest: String,
        into summary: inout WorkflowStructuralSummary
    ) {
        guard let open = rest.firstIndex(of: "["),
              let close = rest.lastIndex(of: "]"),
              open < close else {
            summary.isUncertain = true
            summary.onTriggerAmbiguous = true
            return
        }
        let inner = rest[rest.index(after: open)..<close]
        for part in inner.split(separator: ",") {
            let token = unquoteScalar(String(part).trimmingCharacters(in: .whitespaces))
            recordTriggerName(token, into: &summary)
        }
    }

    private static func extractFlowMappingEventNames(
        _ rest: String,
        into summary: inout WorkflowStructuralSummary
    ) {
        for trigger in relevantTriggerNames {
            if containsWordToken(trigger, in: rest) {
                summary.relevantTriggers.insert(trigger)
            }
        }
        for other in ["workflow_dispatch", "schedule", "release", "workflow_call", "repository_dispatch"] {
            if containsWordToken(other, in: rest) {
                summary.otherTriggers.insert(other)
            }
        }
    }

    private static func containsWordToken(_ word: String, in text: String) -> Bool {
        var searchRange = text.startIndex..<text.endIndex
        while let range = text.range(of: word, range: searchRange) {
            let beforeOK: Bool
            if range.lowerBound == text.startIndex {
                beforeOK = true
            } else {
                let prev = text[text.index(before: range.lowerBound)]
                beforeOK = !(prev.isLetter || prev.isNumber || prev == "_" || prev == "-")
            }
            let afterOK: Bool
            if range.upperBound == text.endIndex {
                afterOK = true
            } else {
                let next = text[range.upperBound]
                afterOK = !(next.isLetter || next.isNumber || next == "_" || next == "-")
            }
            if beforeOK && afterOK {
                return true
            }
            searchRange = range.upperBound..<text.endIndex
        }
        return false
    }

    /// Strips `# ...` comments outside single/double quotes and `${{ ... }}` expressions.
    private static func stripTrailingYAMLComment(_ line: String) -> String {
        let chars = Array(line)
        var inSingle = false
        var inDouble = false
        var exprDepth = 0
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inSingle {
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        i += 2
                        continue
                    }
                    inSingle = false
                }
                i += 1
                continue
            }
            if inDouble {
                if ch == "\\" && i + 1 < chars.count {
                    i += 2
                    continue
                }
                if ch == "\"" {
                    inDouble = false
                }
                i += 1
                continue
            }
            if exprDepth > 0 {
                if ch == "}" && i + 1 < chars.count && chars[i + 1] == "}" {
                    exprDepth -= 1
                    i += 2
                    continue
                }
                i += 1
                continue
            }

            if ch == "$" && i + 2 < chars.count && chars[i + 1] == "{" && chars[i + 2] == "{" {
                exprDepth += 1
                i += 3
                continue
            }
            if ch == "'" {
                inSingle = true
                i += 1
                continue
            }
            if ch == "\"" {
                inDouble = true
                i += 1
                continue
            }
            if ch == "#" {
                if i == 0 || chars[i - 1] == " " || chars[i - 1] == "\t" {
                    return String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
                }
            }
            i += 1
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    /// Detects real YAML anchors (`&name`) and aliases (`*name`) in node-prefix positions
    /// while ignoring quoted strings, `${{ ... }}` expressions, `&&`, and glob wildcards like `Sources/**`.
    internal static func containsYAMLAnchorOrAlias(_ line: String) -> Bool {
        let chars = Array(line)
        var inSingle = false
        var inDouble = false
        var exprDepth = 0
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inSingle {
                if ch == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" {
                        i += 2
                        continue
                    }
                    inSingle = false
                }
                i += 1
                continue
            }
            if inDouble {
                if ch == "\\" && i + 1 < chars.count {
                    i += 2
                    continue
                }
                if ch == "\"" {
                    inDouble = false
                }
                i += 1
                continue
            }
            if exprDepth > 0 {
                if ch == "}" && i + 1 < chars.count && chars[i + 1] == "}" {
                    exprDepth -= 1
                    i += 2
                    continue
                }
                i += 1
                continue
            }

            if ch == "$" && i + 2 < chars.count && chars[i + 1] == "{" && chars[i + 2] == "{" {
                exprDepth += 1
                i += 3
                continue
            }
            if ch == "'" {
                inSingle = true
                i += 1
                continue
            }
            if ch == "\"" {
                inDouble = true
                i += 1
                continue
            }

            if ch == "&" || ch == "*" {
                let prevIsNodePrefix: Bool
                if i == 0 {
                    prevIsNodePrefix = true
                } else {
                    let prev = chars[i - 1]
                    prevIsNodePrefix = (prev == " " || prev == "\t" || prev == ":" || prev == "[" || prev == "," || prev == "{")
                }

                let nextIsAnchorNameStart: Bool
                if i + 1 < chars.count {
                    let next = chars[i + 1]
                    nextIsAnchorNameStart = isYAMLAnchorNameStart(next)
                } else {
                    nextIsAnchorNameStart = false
                }

                if prevIsNodePrefix && nextIsAnchorNameStart {
                    return true
                }
            }

            i += 1
        }
        return false
    }

    private static func isYAMLAnchorNameStart(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else {
            return false
        }
        let v = scalar.value
        return (v >= 0x41 && v <= 0x5A)
            || (v >= 0x61 && v <= 0x7A)
            || (v >= 0x30 && v <= 0x39)
            || v == 0x5F
            || v == 0x2D
    }

    private static func splitKeyValue(_ line: String) -> (String, String)? {
        guard !line.isEmpty else { return nil }
        let chars = Array(line)
        var inSingle = false
        var inDouble = false
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inSingle {
                if ch == "'" { inSingle = false }
                i += 1
                continue
            }
            if inDouble {
                if ch == "\\" && i + 1 < chars.count {
                    i += 2
                    continue
                }
                if ch == "\"" { inDouble = false }
                i += 1
                continue
            }
            if ch == "'" && i == 0 {
                inSingle = true
                i += 1
                continue
            }
            if ch == "\"" && i == 0 {
                inDouble = true
                i += 1
                continue
            }
            if ch == ":" {
                let atEnd = (i + 1 == chars.count)
                let followedBySpace = (!atEnd && (chars[i + 1] == " " || chars[i + 1] == "\t"))
                if atEnd || followedBySpace {
                    let key = String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
                    let value = atEnd ? "" : String(chars[(i + 1)...])
                    guard !key.isEmpty else { return nil }
                    return (key, value)
                }
            }
            i += 1
        }
        return nil
    }

    private static func isBlockScalarHeader(_ trimmedRest: String) -> Bool {
        guard let first = trimmedRest.first, first == "|" || first == ">" else {
            return false
        }
        let tail = trimmedRest.dropFirst()
        if tail.isEmpty {
            return true
        }
        // Valid YAML block chomping/indentation indicators: optional `+`/`-` and single digit `1`...`9`.
        guard tail.count <= 2 else { return false }
        for ch in tail {
            if ch != "-" && ch != "+" && !(ch >= "1" && ch <= "9") {
                return false
            }
        }
        return true
    }

    private static func unquoteScalar(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return trimmed }
        if (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\""))
            || (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")) {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    // MARK: - Filesystem Helpers

    private static func checkSafeRealDirectory(atPath path: String) -> RealDirectoryCheckResult {
        guard !PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)) else {
            return .notDirectoryOrDenied
        }
        var st = stat()
        if path.withCString({ Darwin.lstat($0, &st) }) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .absent
            }
            return .unreadable(err)
        }
        return (st.st_mode & S_IFMT) == S_IFDIR ? .directory : .notDirectoryOrDenied
    }

    private static func listDirectChildren(atPath dirPath: String) -> DirectoryListResult {
        guard let dir = dirPath.withCString({ Darwin.opendir($0) }) else {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .absent
            }
            return .unreadable(err)
        }
        defer { Darwin.closedir(dir) }

        var names: [String] = []
        while let direntPtr = Darwin.readdir(dir) {
            let nameLength = Int(direntPtr.pointee.d_namlen)
            let name: String = withUnsafeBytes(of: direntPtr.pointee.d_name) { rawBuffer in
                let bounded = min(max(0, nameLength), rawBuffer.count)
                return String(decoding: rawBuffer.prefix(bounded), as: UTF8.self)
            }
            if name.isEmpty || name == "." || name == ".." {
                continue
            }
            names.append(name)
        }
        return .entries(names)
    }

    private static func stripTrailingSlash(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private static func sanitizeWorkflowFileName(_ raw: String) -> String {
        var cleaned = String()
        cleaned.reserveCapacity(min(raw.count, 120))
        for scalar in raw.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                continue
            }
            if CharacterSet.controlCharacters.contains(scalar) {
                continue
            }
            cleaned.unicodeScalars.append(scalar)
        }
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 120 {
            return trimmed
        }
        return String(trimmed.prefix(120))
    }
}

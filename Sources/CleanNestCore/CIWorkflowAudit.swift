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
/// and never retains `env:` or `run:` scalar content in any DTO.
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

        for rootPath in uniqueRootPaths {
            let rootURL = URL(fileURLWithPath: rootPath)
            guard !PrivacyPathDenylist.isDenied(rootURL) else {
                continue
            }
            var st = stat()
            guard rootPath.withCString({ Darwin.lstat($0, &st) }) == 0,
                  (st.st_mode & S_IFMT) == S_IFDIR else {
                continue
            }
            let identity = DirectoryIdentity(dev: st.st_dev, ino: st.st_ino)
            if seenIdentities.insert(identity).inserted {
                queue.append((path: rootPath, depth: 0))
            }
        }

        var repositoryPaths: [String] = []
        var visitedDirectories = 0
        var isPartial = false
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

            guard let childNames = Self.listDirectChildren(atPath: current.path) else {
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
                        if fileType == S_IFDIR || fileType == S_IFREG {
                            hasGitMarker = true
                        }
                    }
                    continue
                }

                guard current.depth < Self.maximumDepth else {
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
                guard childPath.withCString({ Darwin.lstat($0, &childStat) }) == 0,
                      (childStat.st_mode & S_IFMT) == S_IFDIR else {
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
        guard Self.isSafeRealDirectory(atPath: githubDirPath) else {
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                false
            )
        }

        let workflowsDirPath = "\(githubDirPath)/workflows"
        guard Self.isSafeRealDirectory(atPath: workflowsDirPath) else {
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                false
            )
        }

        guard let rawChildren = Self.listDirectChildren(atPath: workflowsDirPath) else {
            return (
                CIRepositoryAudit(
                    id: repoPath,
                    repositoryPath: repoPath,
                    workflowCount: 0,
                    findings: []
                ),
                false
            )
        }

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
            guard filePath.withCString({ Darwin.lstat($0, &st) }) == 0,
                  (st.st_mode & S_IFMT) == S_IFREG else {
                continue
            }
            candidateFiles.append((name: name, path: filePath))
        }

        candidateFiles.sort { $0.name < $1.name }

        var isPartial = false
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
            guard let summary = Self.scanWorkflowFile(atPath: file.path) else {
                continue
            }
            scannedWorkflows += 1
            let fileFindings = Self.buildFindings(
                repoPath: repoPath,
                workflowFileName: Self.sanitizeWorkflowFileName(file.name),
                summary: summary
            )
            findings.append(contentsOf: fileFindings)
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

    private struct WorkflowStructuralSummary {
        var relevantTriggers: Set<String> = []
        var otherTriggers: Set<String> = []
        var triggersWithPathFilter: Set<String> = []
        var hasConcurrencyCancelTrue = false
        var hasInternalPathGate = false
        var usesMacOSRunner = false
        var hasDynamicRunsOn = false
        var sawRunsOn = false
        var isUncertain = false
        var onTriggerAmbiguous = false
    }

    /// Reads at most `maximumWorkflowBytes` bytes via `O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC`
    /// with `fstat` inode verification, parses structurally without retaining any scalar text,
    /// and zeroes the temporary buffer with `memset_s` before freeing.
    private static func scanWorkflowFile(atPath path: String) -> WorkflowStructuralSummary? {
        guard !PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)) else {
            return nil
        }

        var lst = stat()
        guard path.withCString({ Darwin.lstat($0, &lst) }) == 0,
              (lst.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }

        let fd = path.withCString { cPath in
            Darwin.open(cPath, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        }
        guard fd >= 0 else {
            return nil
        }
        defer { Darwin.close(fd) }

        var fst = stat()
        guard Darwin.fstat(fd, &fst) == 0,
              (fst.st_mode & S_IFMT) == S_IFREG,
              fst.st_dev == lst.st_dev,
              fst.st_ino == lst.st_ino else {
            return nil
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
                if errno == EINTR {
                    continue
                }
                return nil
            }
        }

        // Probe one extra byte if we hit `maxBytes` to detect live file growth beyond the cap.
        if totalRead == maxBytes && !oversizedByStat {
            var probeByte: UInt8 = 0
            let extra = withUnsafeMutableBytes(of: &probeByte) { ptr -> ssize_t in
                guard let base = ptr.baseAddress else { return 0 }
                return Darwin.read(fd, base, 1)
            }
            if extra > 0 {
                oversizedByRead = true
            }
        }

        let view = UnsafeRawBufferPointer(start: buffer, count: totalRead)
        var summary = analyzeWorkflowBytes(view)
        if oversizedByStat || oversizedByRead {
            summary.isUncertain = true
            summary.onTriggerAmbiguous = true
        }
        return summary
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

        var inOnSection = false
        var onIndent = 0
        var currentOnEvent: String?
        var currentOnEventIndent = 0

        var inConcurrencySection = false
        var concurrencyIndent = 0

        var inMatrixSection = false
        var matrixIndent = 0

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

            // Inspect leading whitespace for indent and Tab detection.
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

            // Empty line or pure comment line.
            if pos >= contentEnd || bytes[pos] == 0x23 {
                continue
            }

            // Handle active YAML block scalar (`run: |`, `run: >`, etc.).
            if let parentIndent = blockScalarParentIndent {
                if indent > parentIndent {
                    if inRunBlockScalar {
                        let slice = UnsafeBufferPointer(rebasing: bytes[pos..<contentEnd])
                        let scriptLine = String(decoding: slice, as: UTF8.self)
                        if scriptLine.contains("git diff") && scriptLine.contains("--name-only") {
                            summary.hasInternalPathGate = true
                        }
                    }
                    continue
                } else {
                    blockScalarParentIndent = nil
                    inRunBlockScalar = false
                }
            }

            if sawTabInIndent {
                summary.isUncertain = true
            }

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

            // Detect real YAML anchors/aliases outside quotes, comments, expressions,
            // block scalars, and inline shell `run:` values.
            if normalizedLineKey != "run" && containsYAMLAnchorOrAlias(codeLine) {
                summary.isUncertain = true
            }

            // Detect well-known internal path-gating actions.
            if codeLine.contains("dorny/paths-filter") || codeLine.contains("tj-actions/changed-files") {
                summary.hasInternalPathGate = true
            }

            // Close open indented sections when indentation dedents.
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

            // Check matrix lines for `macos` runner references.
            if inMatrixSection && codeLine.lowercased().contains("macos") {
                summary.usesMacOSRunner = true
            }

            // Handle list-form events directly under `on:` (e.g., `- push`).
            if inOnSection && currentOnEvent == nil && isSequenceItem && !effectiveLine.contains(":") {
                let eventName = unquoteScalar(effectiveLine)
                recordTriggerName(eventName, into: &summary)
                continue
            }

            guard let (rawKey, rawRest) = parsedKeyValue else {
                continue
            }

            let key = unquoteScalar(rawKey)
            let rest = rawRest.trimmingCharacters(in: .whitespaces)
            let lowerKey = key.lowercased()

            // Detect YAML block scalar opener (`|`, `|-`, `|+`, `>`, `>-`, `>+`, etc.).
            if isBlockScalarHeader(rest) {
                blockScalarParentIndent = indent
                inRunBlockScalar = (lowerKey == "run")
            } else if lowerKey == "run" {
                if rest.contains("git diff") && rest.contains("--name-only") {
                    summary.hasInternalPathGate = true
                }
            }

            // Top-level `on:` (including `"on":` and `'on':`).
            if indent == 0 && lowerKey == "on" {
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
                if currentOnEvent == nil || indent <= currentOnEventIndent {
                    let eventName = key
                    recordTriggerName(eventName, into: &summary)
                    currentOnEvent = eventName
                    currentOnEventIndent = indent
                    if rest.hasPrefix("{") {
                        summary.isUncertain = true
                    }
                } else if let activeEvent = currentOnEvent, indent > currentOnEventIndent {
                    if lowerKey == "paths" || lowerKey == "paths-ignore" {
                        summary.triggersWithPathFilter.insert(activeEvent)
                    }
                }
                continue
            }

            // `concurrency:` at top level or job level.
            if lowerKey == "concurrency" {
                if rest.isEmpty {
                    inConcurrencySection = true
                    concurrencyIndent = indent
                } else if rest.hasPrefix("{") {
                    if flowMappingHasLiteralCancelInProgressTrue(rest) {
                        summary.hasConcurrencyCancelTrue = true
                    }
                }
                continue
            }

            if inConcurrencySection && indent > concurrencyIndent && lowerKey == "cancel-in-progress" {
                let normalizedVal = unquoteScalar(rest).lowercased()
                if normalizedVal == "true" {
                    summary.hasConcurrencyCancelTrue = true
                }
                continue
            }

            // `matrix:` section tracking for runner detection.
            if lowerKey == "matrix" && rest.isEmpty {
                inMatrixSection = true
                matrixIndent = indent
                continue
            }

            // `runs-on:` runner cost classification.
            if lowerKey == "runs-on" {
                summary.sawRunsOn = true
                let lowerRest = rest.lowercased()
                if lowerRest.contains("macos") {
                    summary.usesMacOSRunner = true
                } else if lowerRest.contains("${{") {
                    summary.hasDynamicRunsOn = true
                }
                continue
            }
        }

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
        } else if summary.hasDynamicRunsOn || !summary.sawRunsOn {
            costClass = .unknown
        } else {
            costClass = .standardRunner
        }

        // Workflows strictly proven to be non-PR/push triggered with no ambiguity emit zero findings.
        let provenNonPRPushOnly = !summary.isUncertain && summary.relevantTriggers.isEmpty
        if provenNonPRPushOnly {
            return []
        }

        // If `isUncertain` is set (e.g. YAML anchors, Tab indent, flow `on:`, or oversized >256 KiB)
        // and we have non-PR/push triggers ONLY with NO ambiguity on `on:` itself, still suppress findings
        // only if `on` was unambiguously non-PR/push.
        if summary.relevantTriggers.isEmpty && !summary.otherTriggers.isEmpty && !summary.onTriggerAmbiguous {
            return []
        }

        let sortedRelevant = summary.relevantTriggers.sorted()
        let evidence: AuditEvidenceLevel = summary.isUncertain ? .uncertain : .verified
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
                        evidence: evidence
                    )
                )
            }
            if !summary.hasConcurrencyCancelTrue {
                findings.append(
                    CIWorkflowFinding(
                        id: "\(repoPath)#\(workflowFileName)#\(CIWorkflowFindingKind.missingConcurrencyCancel.rawValue)",
                        workflowFileName: workflowFileName,
                        kind: .missingConcurrencyCancel,
                        costClass: costClass,
                        triggers: sortedRelevant,
                        evidence: evidence
                    )
                )
            }
        } else if summary.isUncertain {
            // Could not prove non-PR/push triggers (e.g., oversized file or aliased/flow `on:`).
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
            if !summary.hasConcurrencyCancelTrue {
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

    // MARK: - Line Parsing Helpers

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

    private static func flowMappingHasLiteralCancelInProgressTrue(_ text: String) -> Bool {
        let lower = text.lowercased()
        guard let keyRange = lower.range(of: "cancel-in-progress") else {
            return false
        }
        let afterKey = lower[keyRange.upperBound...]
        guard let colonIdx = afterKey.firstIndex(of: ":") else {
            return false
        }
        let afterColon = afterKey[afterKey.index(after: colonIdx)...]
            .trimmingCharacters(in: .whitespaces)
        return afterColon.hasPrefix("true")
            && (afterColon.count == 4
                || {
                    let ch = afterColon[afterColon.index(afterColon.startIndex, offsetBy: 4)]
                    return ch == "}" || ch == "," || ch == " " || ch == "\t"
                }())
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
    /// while ignoring quoted strings, `${{ ... }}` expressions, `&&`, and glob wildcards like `Sources/*`.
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

    private static func isSafeRealDirectory(atPath path: String) -> Bool {
        guard !PrivacyPathDenylist.isDenied(URL(fileURLWithPath: path)) else {
            return false
        }
        var st = stat()
        guard path.withCString({ Darwin.lstat($0, &st) }) == 0 else {
            return false
        }
        return (st.st_mode & S_IFMT) == S_IFDIR
    }

    private static func listDirectChildren(atPath dirPath: String) -> [String]? {
        guard let dir = dirPath.withCString({ Darwin.opendir($0) }) else {
            return nil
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
        return names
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

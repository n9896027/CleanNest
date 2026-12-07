import Darwin
import Foundation
import os

/// Evidence tier for read-only audit findings (Invariant I5: no cross-tier promotion).
public enum AuditEvidenceLevel: String, Codable, Hashable, Sendable {
    /// Every fact required for the conclusion was directly observed.
    case verified
    /// At least one required fact was missing, unreadable, or ambiguous.
    case uncertain
}

/// Classification for deep read-only LaunchAgent audit findings.
public enum LaunchAgentDeepFindingKind: String, Codable, Hashable, Sendable {
    case runtimeGhostExit127
    case danglingScheduledJob
    case rootResidueFile
    case disabledSupervisorColdWeights
}

/// Machine-readable reason codes for `LaunchAgentDeepFinding` (zero user-facing prose).
public enum LaunchAgentDeepReason: String, Codable, Hashable, Sendable {
    // 127 runtime ghost
    case exit127WithMissingTarget
    case exit127TargetPresent
    case plistNotFoundInScannedDirectories
    // Dangling scheduled job
    case programMissing
    case scriptMissing
    case pathNotAbsolute
    case pathOnDetachableVolume
    case parentUnreadable
    // Root residue file
    case backupSuffix
    case soakNamedNotLoaded
    case symlinkNotFollowed
    // Disabled supervisor cold weights
    case argumentPathUnderModelRoot
    case platformOnlyMatch
    case weightsLocked
    case supervisorStillLoaded
}

/// Read-only link between a disabled/unloaded model supervisor and ledgered cold weights.
public struct DisabledSupervisorColdWeightLink: Codable, Hashable, Sendable {
    public let supervisorLabel: String
    public let platform: LocalModelPlatform
    public let isDisabled: Bool
    public let isLoaded: Bool
    public let modelEntryIDs: [String]
    public let exclusiveBytes: Int64
    public let weightsLocked: Bool

    public init(
        supervisorLabel: String,
        platform: LocalModelPlatform,
        isDisabled: Bool,
        isLoaded: Bool,
        modelEntryIDs: [String],
        exclusiveBytes: Int64,
        weightsLocked: Bool
    ) {
        self.supervisorLabel = supervisorLabel
        self.platform = platform
        self.isDisabled = isDisabled
        self.isLoaded = isLoaded
        self.modelEntryIDs = modelEntryIDs
        self.exclusiveBytes = max(0, exclusiveBytes)
        self.weightsLocked = weightsLocked
    }
}

/// Single read-only finding emitted by `LaunchAgentDeepAuditor`.
/// Never carries deletion or Trash eligibility.
public struct LaunchAgentDeepFinding: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let kind: LaunchAgentDeepFindingKind
    public let label: String?
    public let plistPath: String?
    public let relatedEntryID: String?
    public let lastExit: LaunchdLastExit?
    public let startInterval: Int?
    public let targetPath: String?
    public let fileBytes: Int64?
    public let modifiedAt: Date?
    public let coldWeights: DisabledSupervisorColdWeightLink?
    public let evidence: AuditEvidenceLevel
    public let reasons: [LaunchAgentDeepReason]

    public init(
        id: String,
        kind: LaunchAgentDeepFindingKind,
        label: String? = nil,
        plistPath: String? = nil,
        relatedEntryID: String? = nil,
        lastExit: LaunchdLastExit? = nil,
        startInterval: Int? = nil,
        targetPath: String? = nil,
        fileBytes: Int64? = nil,
        modifiedAt: Date? = nil,
        coldWeights: DisabledSupervisorColdWeightLink? = nil,
        evidence: AuditEvidenceLevel,
        reasons: [LaunchAgentDeepReason]
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.plistPath = plistPath
        self.relatedEntryID = relatedEntryID
        self.lastExit = lastExit
        self.startInterval = startInterval
        self.targetPath = targetPath
        self.fileBytes = fileBytes
        self.modifiedAt = modifiedAt
        self.coldWeights = coldWeights
        self.evidence = evidence
        self.reasons = reasons
    }
}

/// Aggregate result of a read-only deep LaunchAgent audit.
public struct LaunchAgentDeepAuditReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let findings: [LaunchAgentDeepFinding]
    public let launchctlAvailable: Bool
    public let isPartial: Bool

    public init(
        capturedAt: Date = Date(),
        findings: [LaunchAgentDeepFinding],
        launchctlAvailable: Bool,
        isPartial: Bool = false
    ) {
        self.capturedAt = capturedAt
        self.findings = findings
        self.launchctlAvailable = launchctlAvailable
        self.isPartial = isPartial
    }
}

/// Strictly read-only deep auditor for LaunchAgents.
///
/// Enforces Invariants I1–I5:
/// - Never creates, modifies, moves, or trashes any file.
/// - Reads plist files only via `PrivacyPathDenylist` + `LaunchdPlistAllowlistReader`.
/// - Inspects `~/Library/LaunchAgents` direct children strictly with `lstat` (no open, no symlink follow).
/// - The only default subprocess is fixed `/bin/launchctl list` with a 3-second timeout and 1 MiB stdout cap.
public struct LaunchAgentDeepAuditor: Sendable {
    public typealias ServiceRowsProvider = @Sendable () async -> [LaunchdServiceRow]?

    public static let launchctlExecutableURL = URL(fileURLWithPath: "/bin/launchctl")
    public static let launchctlArguments: [String] = ["list"]
    public static let defaultLaunchctlTimeout: TimeInterval = 3.0
    public static let maximumLaunchctlStdoutBytes: Int = 1_048_576
    public static let maximumPlistBytes: Int64 = 524_288

    private static let interpreterPaths: Set<String> = [
        "/bin/sh",
        "/bin/bash",
        "/bin/zsh",
        "/usr/bin/env",
        "/usr/bin/python3",
        "/usr/bin/osascript",
        "/usr/bin/ruby",
        "/usr/bin/perl"
    ]

    private static let backupFileSuffixes: [String] = [
        ".bak",
        ".backup",
        ".old",
        ".orig",
        ".disabled",
        "~"
    ]

    public let homeDirectory: URL
    public let userLaunchAgentsDirectory: URL
    private let serviceRowsProvider: ServiceRowsProvider

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        userLaunchAgentsDirectory: URL? = nil,
        serviceRowsProvider: ServiceRowsProvider? = nil
    ) {
        let standardizedHome = homeDirectory.standardizedFileURL
        self.homeDirectory = standardizedHome
        self.userLaunchAgentsDirectory = (
            userLaunchAgentsDirectory ?? standardizedHome.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        ).standardizedFileURL
        self.serviceRowsProvider = serviceRowsProvider ?? {
            await Self.defaultServiceRowsProvider()
        }
    }

    /// Executes the four read-only deep audit rules without mutating any input entry or filesystem state.
    public func audit(
        entries: [LaunchAgentAuditEntry],
        supervisors: LocalModelSupervisorInventory? = nil,
        modelLedger: LocalModelStorageLedgerSnapshot? = nil
    ) async -> LaunchAgentDeepAuditReport {
        if Task.isCancelled {
            return LaunchAgentDeepAuditReport(
                capturedAt: Date(),
                findings: [],
                launchctlAvailable: false,
                isPartial: true
            )
        }

        let serviceRows = await serviceRowsProvider()
        let launchctlAvailable = (serviceRows != nil)

        if Task.isCancelled {
            return LaunchAgentDeepAuditReport(
                capturedAt: Date(),
                findings: [],
                launchctlAvailable: launchctlAvailable,
                isPartial: true
            )
        }

        var findings: [LaunchAgentDeepFinding] = []
        var isPartial = false

        // Rule 1: Runtime ghost exit 127
        if let rows = serviceRows {
            let (rule1Findings, cancelled) = auditRuntimeGhostExit127(
                serviceRows: rows,
                entries: entries
            )
            findings.append(contentsOf: rule1Findings)
            if cancelled {
                isPartial = true
            }
        }

        // Rule 2: Dangling scheduled jobs
        if !isPartial {
            let (rule2Findings, cancelled) = auditDanglingScheduledJobs(entries: entries)
            findings.append(contentsOf: rule2Findings)
            if cancelled {
                isPartial = true
            }
        }

        // Rule 3: User LaunchAgents root residue files
        if !isPartial {
            let loadedLabels = Set((serviceRows ?? []).map(\.label))
            let (rule3Findings, cancelled) = auditRootResidueFiles(
                entries: entries,
                launchctlAvailable: launchctlAvailable,
                loadedLabels: loadedLabels
            )
            findings.append(contentsOf: rule3Findings)
            if cancelled {
                isPartial = true
            }
        }

        // Rule 4: Disabled supervisor cold weights (zero new model disk walks)
        if !isPartial,
           let supervisors,
           let modelLedger {
            let (rule4Findings, cancelled) = auditDisabledSupervisorColdWeights(
                entries: entries,
                supervisors: supervisors,
                modelLedger: modelLedger
            )
            findings.append(contentsOf: rule4Findings)
            if cancelled {
                isPartial = true
            }
        }

        let sortedFindings = Self.sortFindings(findings)
        return LaunchAgentDeepAuditReport(
            capturedAt: Date(),
            findings: sortedFindings,
            launchctlAvailable: launchctlAvailable,
            isPartial: isPartial
        )
    }

    // MARK: - Rule 1: Runtime Ghost Exit 127

    private func auditRuntimeGhostExit127(
        serviceRows: [LaunchdServiceRow],
        entries: [LaunchAgentAuditEntry]
    ) -> ([LaunchAgentDeepFinding], Bool) {
        let entriesByLabel = Self.indexEntriesByLabel(entries)
        var findings: [LaunchAgentDeepFinding] = []

        for row in serviceRows {
            if Task.isCancelled {
                return (findings, true)
            }

            guard row.processID == nil,
                  row.lastExit == .exited(code: 127),
                  !row.label.hasPrefix("com.apple."),
                  !row.label.hasPrefix("application.") else {
                continue
            }

            guard let entry = entriesByLabel[row.label] else {
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "runtimeGhostExit127|\(row.label)",
                        kind: .runtimeGhostExit127,
                        label: row.label,
                        plistPath: nil,
                        relatedEntryID: nil,
                        lastExit: row.lastExit,
                        evidence: .uncertain,
                        reasons: [.plistNotFoundInScannedDirectories]
                    )
                )
                continue
            }

            if entry.status == .orphanedBrokenPlist || !entry.programExists {
                let (evidence, reasons) = Self.classifyExit127MissingTarget(entry: entry)
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "runtimeGhostExit127|\(row.label)",
                        kind: .runtimeGhostExit127,
                        label: row.label,
                        plistPath: entry.plistPath,
                        relatedEntryID: entry.id,
                        lastExit: row.lastExit,
                        targetPath: entry.programPath,
                        evidence: evidence,
                        reasons: reasons
                    )
                )
            } else {
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "runtimeGhostExit127|\(row.label)",
                        kind: .runtimeGhostExit127,
                        label: row.label,
                        plistPath: entry.plistPath,
                        relatedEntryID: entry.id,
                        lastExit: row.lastExit,
                        targetPath: entry.programPath,
                        evidence: .uncertain,
                        reasons: [.exit127TargetPresent]
                    )
                )
            }
        }

        return (findings, false)
    }

    private static func classifyExit127MissingTarget(
        entry: LaunchAgentAuditEntry
    ) -> (AuditEvidenceLevel, [LaunchAgentDeepReason]) {
        guard let rawTarget = nonEmptyTrimmed(entry.programPath) else {
            return (.uncertain, [.exit127WithMissingTarget])
        }
        switch checkTargetExistence(rawTarget) {
        case .exists:
            return (.uncertain, [.exit127TargetPresent])
        case .missingVerified:
            return (.verified, [.exit127WithMissingTarget])
        case .uncertain(let reason):
            return (.uncertain, [.exit127WithMissingTarget, reason])
        }
    }

    // MARK: - Rule 2: Dangling Scheduled Job

    private func auditDanglingScheduledJobs(
        entries: [LaunchAgentAuditEntry]
    ) -> ([LaunchAgentDeepFinding], Bool) {
        var findings: [LaunchAgentDeepFinding] = []

        for entry in entries {
            if Task.isCancelled {
                return (findings, true)
            }

            let plistURL = URL(fileURLWithPath: entry.plistPath)
            guard !PrivacyPathDenylist.isDenied(plistURL) else {
                continue
            }

            // Stage 1: Use `.executableAndScriptPath` first so non-interpreter plists
            // never materialize non-path argv[1] or argv[2...].
            guard case .success(let fields) = LaunchdPlistAllowlistReader.read(
                at: plistURL,
                maximumFileBytes: Self.maximumPlistBytes,
                argumentPolicy: .executableAndScriptPath
            ) else {
                continue
            }

            guard fields.startInterval != nil || fields.hasStartCalendarInterval || fields.runAtLoad else {
                continue
            }

            let rawPrimary = Self.nonEmptyTrimmed(fields.program)
                ?? Self.nonEmptyTrimmed(fields.programArguments.first)

            guard let rawPrimary else {
                continue
            }

            switch Self.checkTargetExistence(rawPrimary) {
            case .missingVerified:
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "danglingScheduledJob|\(entry.plistPath)|\(rawPrimary)",
                        kind: .danglingScheduledJob,
                        label: entry.label,
                        plistPath: entry.plistPath,
                        relatedEntryID: entry.id,
                        startInterval: fields.startInterval,
                        targetPath: rawPrimary,
                        evidence: .verified,
                        reasons: [.programMissing]
                    )
                )
                continue

            case .uncertain(let reason):
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "danglingScheduledJob|\(entry.plistPath)|\(rawPrimary)",
                        kind: .danglingScheduledJob,
                        label: entry.label,
                        plistPath: entry.plistPath,
                        relatedEntryID: entry.id,
                        startInterval: fields.startInterval,
                        targetPath: rawPrimary,
                        evidence: .uncertain,
                        reasons: [reason]
                    )
                )
                continue

            case .exists:
                break
            }

            // Primary executable exists; if it is a known interpreter, inspect argv[1].
            guard Self.interpreterPaths.contains(rawPrimary),
                  fields.programArgumentCount >= 2 else {
                continue
            }

            let rawScriptCandidate: String?
            if fields.programArguments.count >= 2 {
                rawScriptCandidate = Self.nonEmptyTrimmed(fields.programArguments[1])
            } else {
                // Stage 2 (interpreter only): read at most argv[0..1], still never decoding argv[2...].
                guard !PrivacyPathDenylist.isDenied(plistURL),
                      case .success(let arg2Fields) = LaunchdPlistAllowlistReader.read(
                        at: plistURL,
                        maximumFileBytes: Self.maximumPlistBytes,
                        argumentPolicy: .all(maximumCount: 2, maximumBytesEach: 4_096)
                      ),
                      arg2Fields.programArguments.count >= 2 else {
                    continue
                }
                rawScriptCandidate = Self.nonEmptyTrimmed(arg2Fields.programArguments[1])
            }

            guard let rawScript = rawScriptCandidate else {
                continue
            }

            // Ignore flags (e.g. `/bin/sh -c`) and bare command names (e.g. `/usr/bin/env node`).
            if rawScript.hasPrefix("-") {
                continue
            }

            if rawScript.hasPrefix("/") {
                switch Self.checkTargetExistence(rawScript) {
                case .exists:
                    continue
                case .missingVerified:
                    findings.append(
                        LaunchAgentDeepFinding(
                            id: "danglingScheduledJob|\(entry.plistPath)|\(rawScript)",
                            kind: .danglingScheduledJob,
                            label: entry.label,
                            plistPath: entry.plistPath,
                            relatedEntryID: entry.id,
                            startInterval: fields.startInterval,
                            targetPath: rawScript,
                            evidence: .verified,
                            reasons: [.scriptMissing]
                        )
                    )
                case .uncertain(let reason):
                    findings.append(
                        LaunchAgentDeepFinding(
                            id: "danglingScheduledJob|\(entry.plistPath)|\(rawScript)",
                            kind: .danglingScheduledJob,
                            label: entry.label,
                            plistPath: entry.plistPath,
                            relatedEntryID: entry.id,
                            startInterval: fields.startInterval,
                            targetPath: rawScript,
                            evidence: .uncertain,
                            reasons: [reason]
                        )
                    )
                }
            } else if rawScript.hasPrefix("~/")
                || rawScript.hasPrefix("./")
                || rawScript.hasPrefix("../")
                || rawScript.contains("/")
                || rawScript.contains("$") {
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "danglingScheduledJob|\(entry.plistPath)|\(rawScript)",
                        kind: .danglingScheduledJob,
                        label: entry.label,
                        plistPath: entry.plistPath,
                        relatedEntryID: entry.id,
                        startInterval: fields.startInterval,
                        targetPath: rawScript,
                        evidence: .uncertain,
                        reasons: [.pathNotAbsolute]
                    )
                )
            }
        }

        return (findings, false)
    }

    // MARK: - Rule 3: User LaunchAgents Root Residue Files

    private func auditRootResidueFiles(
        entries: [LaunchAgentAuditEntry],
        launchctlAvailable: Bool,
        loadedLabels: Set<String>
    ) -> ([LaunchAgentDeepFinding], Bool) {
        let dirPath = userLaunchAgentsDirectory.path
        guard let dir = dirPath.withCString({ Darwin.opendir($0) }) else {
            return ([], false)
        }
        defer { Darwin.closedir(dir) }

        var entriesByPath: [String: LaunchAgentAuditEntry] = [:]
        entriesByPath.reserveCapacity(entries.count)
        for entry in entries {
            let normalized = URL(fileURLWithPath: entry.plistPath).standardizedFileURL.path
            entriesByPath[normalized] = entry
        }

        var findings: [LaunchAgentDeepFinding] = []
        let normalizedDir = Self.stripTrailingSlash(dirPath)

        while let direntPtr = Darwin.readdir(dir) {
            if Task.isCancelled {
                return (findings, true)
            }

            let nameLength = Int(direntPtr.pointee.d_namlen)
            let name: String = withUnsafeBytes(of: direntPtr.pointee.d_name) { rawBuffer in
                let boundedCount = min(max(0, nameLength), rawBuffer.count)
                return String(decoding: rawBuffer.prefix(boundedCount), as: UTF8.self)
            }

            if name == "." || name == ".." || name == ".DS_Store" {
                continue
            }

            let childPath = normalizedDir == "/" ? "/\(name)" : "\(normalizedDir)/\(name)"

            // Strictly `lstat` only: never open file contents and never follow symlinks.
            var st = stat()
            guard childPath.withCString({ Darwin.lstat($0, &st) }) == 0 else {
                continue
            }

            let fileType = st.st_mode & S_IFMT
            guard fileType == S_IFREG || fileType == S_IFLNK else {
                continue
            }

            let isSymlink = (fileType == S_IFLNK)
            let fileBytes = max(0, Int64(st.st_size))
            let modifiedAt = Date(
                timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)
                    + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
            )

            if Self.isBackupResidueFileName(name) {
                var reasons: [LaunchAgentDeepReason] = [.backupSuffix]
                if isSymlink {
                    reasons.append(.symlinkNotFollowed)
                }
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "rootResidueFile|\(childPath)",
                        kind: .rootResidueFile,
                        label: nil,
                        plistPath: childPath,
                        relatedEntryID: nil,
                        fileBytes: fileBytes,
                        modifiedAt: modifiedAt,
                        evidence: .uncertain,
                        reasons: reasons
                    )
                )
                continue
            }

            if launchctlAvailable,
               let stem = Self.soakPlistStem(from: name) {
                let matchingEntry = entriesByPath[childPath]
                var candidateLabels = Set<String>([stem])
                if let entryLabel = matchingEntry?.label, !entryLabel.isEmpty {
                    candidateLabels.insert(entryLabel)
                }

                let isLoaded = candidateLabels.contains(where: { loadedLabels.contains($0) })
                if !isLoaded {
                    var reasons: [LaunchAgentDeepReason] = [.soakNamedNotLoaded]
                    if isSymlink {
                        reasons.append(.symlinkNotFollowed)
                    }
                    findings.append(
                        LaunchAgentDeepFinding(
                            id: "rootResidueFile|\(childPath)",
                            kind: .rootResidueFile,
                            label: matchingEntry?.label ?? stem,
                            plistPath: childPath,
                            relatedEntryID: matchingEntry?.id,
                            fileBytes: fileBytes,
                            modifiedAt: modifiedAt,
                            evidence: .uncertain,
                            reasons: reasons
                        )
                    )
                }
            }
        }

        return (findings, false)
    }

    private static func isBackupResidueFileName(_ name: String) -> Bool {
        let lower = name.lowercased()
        for suffix in backupFileSuffixes where lower.hasSuffix(suffix) {
            return true
        }
        // Match `*.plist.<non-empty-suffix>`
        if let range = lower.range(of: ".plist."),
           range.lowerBound > lower.startIndex,
           range.upperBound < lower.endIndex {
            return true
        }
        return false
    }

    private static func soakPlistStem(from name: String) -> String? {
        let lower = name.lowercased()
        guard lower.hasSuffix(".plist"), name.count > 6 else {
            return nil
        }
        let stem = String(name.dropLast(6))
        let tokens = stem.lowercased().split { $0 == "." || $0 == "-" || $0 == "_" }
        guard tokens.contains("soak") else {
            return nil
        }
        return stem
    }

    // MARK: - Rule 4: Disabled Supervisor Cold Weights

    private func auditDisabledSupervisorColdWeights(
        entries: [LaunchAgentAuditEntry],
        supervisors: LocalModelSupervisorInventory,
        modelLedger: LocalModelStorageLedgerSnapshot
    ) -> ([LaunchAgentDeepFinding], Bool) {
        guard !supervisors.supervisors.isEmpty, !modelLedger.entries.isEmpty else {
            return ([], false)
        }

        var entriesByPath: [String: LaunchAgentAuditEntry] = [:]
        var entriesByLabel: [String: LaunchAgentAuditEntry] = [:]
        for entry in entries {
            let normalized = URL(fileURLWithPath: entry.plistPath).standardizedFileURL.path
            entriesByPath[normalized] = entry
            if entriesByLabel[entry.label] == nil || entry.scope == .userAgent {
                entriesByLabel[entry.label] = entry
            }
        }

        var findings: [LaunchAgentDeepFinding] = []

        for supervisor in supervisors.supervisors {
            if Task.isCancelled {
                return (findings, true)
            }

            // Active or loaded-with-PID supervisors are never reported.
            guard (supervisor.isDisabled || !supervisor.isLoaded),
                  supervisor.processID == nil,
                  supervisor.managedProcessID == nil else {
                continue
            }

            let candidatePaths = Self.extractSupervisorAbsolutePaths(for: supervisor)
            let pathMatchedEntries = Self.matchModelEntriesByPath(
                candidatePaths: candidatePaths,
                ledgerEntries: modelLedger.entries
            )

            let relatedEntry: LaunchAgentAuditEntry? = {
                if let sourcePath = supervisor.sourcePath {
                    let normalized = URL(fileURLWithPath: sourcePath).standardizedFileURL.path
                    if let byPath = entriesByPath[normalized] {
                        return byPath
                    }
                }
                return entriesByLabel[supervisor.label]
            }()

            if !pathMatchedEntries.isEmpty {
                let weightsLocked = pathMatchedEntries.contains(where: \.isLocked)
                let exclusiveBytes = pathMatchedEntries.reduce(Int64(0)) { $0 + max(0, $1.exclusiveBytes) }
                let evidence: AuditEvidenceLevel = (weightsLocked || supervisor.isLoaded) ? .uncertain : .verified
                var reasons: [LaunchAgentDeepReason] = [.argumentPathUnderModelRoot]
                if weightsLocked {
                    reasons.append(.weightsLocked)
                }
                if supervisor.isLoaded {
                    reasons.append(.supervisorStillLoaded)
                }

                let link = DisabledSupervisorColdWeightLink(
                    supervisorLabel: supervisor.label,
                    platform: supervisor.platform,
                    isDisabled: supervisor.isDisabled,
                    isLoaded: supervisor.isLoaded,
                    modelEntryIDs: pathMatchedEntries.map(\.id),
                    exclusiveBytes: exclusiveBytes,
                    weightsLocked: weightsLocked
                )
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "disabledSupervisorColdWeights|\(supervisor.domain)/\(supervisor.label)",
                        kind: .disabledSupervisorColdWeights,
                        label: supervisor.label,
                        plistPath: supervisor.sourcePath,
                        relatedEntryID: relatedEntry?.id,
                        coldWeights: link,
                        evidence: evidence,
                        reasons: reasons
                    )
                )
                continue
            }

            let platformMatchedEntries = Self.matchModelEntriesByPlatform(
                platform: supervisor.platform,
                ledgerEntries: modelLedger.entries
            )
            if !platformMatchedEntries.isEmpty {
                let weightsLocked = platformMatchedEntries.contains(where: \.isLocked)
                let exclusiveBytes = platformMatchedEntries.reduce(Int64(0)) { $0 + max(0, $1.exclusiveBytes) }
                var reasons: [LaunchAgentDeepReason] = [.platformOnlyMatch]
                if weightsLocked {
                    reasons.append(.weightsLocked)
                }
                if supervisor.isLoaded {
                    reasons.append(.supervisorStillLoaded)
                }

                let link = DisabledSupervisorColdWeightLink(
                    supervisorLabel: supervisor.label,
                    platform: supervisor.platform,
                    isDisabled: supervisor.isDisabled,
                    isLoaded: supervisor.isLoaded,
                    modelEntryIDs: platformMatchedEntries.map(\.id),
                    exclusiveBytes: exclusiveBytes,
                    weightsLocked: weightsLocked
                )
                findings.append(
                    LaunchAgentDeepFinding(
                        id: "disabledSupervisorColdWeights|\(supervisor.domain)/\(supervisor.label)",
                        kind: .disabledSupervisorColdWeights,
                        label: supervisor.label,
                        plistPath: supervisor.sourcePath,
                        relatedEntryID: relatedEntry?.id,
                        coldWeights: link,
                        evidence: .uncertain,
                        reasons: reasons
                    )
                )
            }
        }

        return (findings, false)
    }

    private static func extractSupervisorAbsolutePaths(
        for supervisor: LocalModelSupervisorSnapshot
    ) -> [String] {
        guard let sourcePath = nonEmptyTrimmed(supervisor.sourcePath) else {
            return []
        }
        let plistURL = URL(fileURLWithPath: sourcePath)
        guard !PrivacyPathDenylist.isDenied(plistURL),
              case .success(let fields) = LaunchdPlistAllowlistReader.read(
                at: plistURL,
                maximumFileBytes: maximumPlistBytes,
                argumentPolicy: .all(maximumCount: 64, maximumBytesEach: 4_096)
              ) else {
            return []
        }

        var rawTokens: [String] = []
        if let program = fields.program {
            rawTokens.append(program)
        }
        rawTokens.append(contentsOf: fields.programArguments)
        if let workingDirectory = fields.workingDirectory {
            rawTokens.append(workingDirectory)
        }

        var results: [String] = []
        var seen = Set<String>()
        for token in rawTokens {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let candidate: String?
            if trimmed.hasPrefix("/") {
                candidate = trimmed
            } else if let eqIndex = trimmed.firstIndex(of: "=") {
                let value = String(trimmed[trimmed.index(after: eqIndex)...])
                candidate = value.hasPrefix("/") ? value : nil
            } else {
                candidate = nil
            }

            if let candidate {
                let normalized = normalizeAbsolutePath(candidate)
                if seen.insert(normalized).inserted {
                    results.append(normalized)
                }
            }
        }
        return results
    }

    private static func matchModelEntriesByPath(
        candidatePaths: [String],
        ledgerEntries: [LocalModelStorageEntry]
    ) -> [LocalModelStorageEntry] {
        guard !candidatePaths.isEmpty else { return [] }

        var matchedByID: [String: LocalModelStorageEntry] = [:]
        for entry in ledgerEntries {
            guard let rawLocation = nonEmptyTrimmed(entry.locationPath),
                  rawLocation.hasPrefix("/") else {
                continue
            }
            let entryPath = normalizeAbsolutePath(rawLocation)
            guard !entryPath.isEmpty, entryPath != "/" else { continue }

            let isUnderEntry = candidatePaths.contains { candidate in
                candidate == entryPath || candidate.hasPrefix(entryPath + "/")
            }
            if isUnderEntry {
                matchedByID[entry.id] = entry
            }
        }

        return matchedByID.values.sorted { $0.id < $1.id }
    }

    private static func matchModelEntriesByPlatform(
        platform: LocalModelPlatform,
        ledgerEntries: [LocalModelStorageEntry]
    ) -> [LocalModelStorageEntry] {
        var matchedByID: [String: LocalModelStorageEntry] = [:]
        for entry in ledgerEntries {
            let matches: Bool
            switch platform {
            case .ollama:
                matches = (entry.source == .ollama)
            case .lmStudio:
                matches = (entry.source == .lmStudio)
            case .omlx, .mlxLM, .mlxServe:
                matches = (entry.source == .mlxDirectory)
                    || (entry.source == .huggingFace && entry.format == .safetensors)
            case .llamaCPP:
                matches = (entry.format == .gguf)
            case .openAICompatible:
                matches = false
            }
            if matches {
                matchedByID[entry.id] = entry
            }
        }
        return matchedByID.values.sorted { $0.id < $1.id }
    }

    // MARK: - Path Existence Verification (I5 Compliant)

    private static let maximumSymlinkResolutionHops = 16

    internal enum TargetPathCheckResult: Equatable, Sendable {
        case exists
        case missingVerified
        case uncertain(LaunchAgentDeepReason)
    }

    internal static func checkTargetExistence(_ rawPath: String) -> TargetPathCheckResult {
        if rawPath.contains("$") || !rawPath.hasPrefix("/") {
            return .uncertain(.pathNotAbsolute)
        }
        // Fail closed on any `..` traversal component before collapsing slashes/dots.
        if rawPath.split(separator: "/", omittingEmptySubsequences: false).contains("..") {
            return .uncertain(.pathNotAbsolute)
        }

        let normalizedPath = collapseSlashesAndDots(rawPath)

        var st = stat()
        if normalizedPath.withCString({ Darwin.lstat($0, &st) }) == 0 {
            if (st.st_mode & S_IFMT) == S_IFLNK {
                return resolveTargetSymlink(at: normalizedPath, rawPath: rawPath)
            }
            return .exists
        }

        let initialErrno = errno

        if isOnDetachableVolume(rawPath) || isOnDetachableVolume(normalizedPath) {
            return .uncertain(.pathOnDetachableVolume)
        }

        if initialErrno == EACCES || initialErrno == EPERM {
            return .uncertain(.parentUnreadable)
        }

        guard initialErrno == ENOENT || initialErrno == ENOTDIR else {
            return .uncertain(.parentUnreadable)
        }

        // Walk up to the nearest existing ancestor and verify its type and readability.
        var current = normalizedPath
        while current != "/" {
            let parent = parentDirectoryPath(of: current)
            var parentStat = stat()
            if parent.withCString({ Darwin.lstat($0, &parentStat) }) == 0 {
                let fileType = parentStat.st_mode & S_IFMT
                if fileType == S_IFDIR {
                    if prefixSymlinkTouchesDetachableVolume(parent) {
                        return .uncertain(.pathOnDetachableVolume)
                    }
                    let accessible = parent.withCString { Darwin.access($0, R_OK | X_OK) == 0 }
                    return accessible ? .missingVerified : .uncertain(.parentUnreadable)
                }
                if fileType == S_IFLNK {
                    return resolveSymlinkDirectoryAncestor(at: parent)
                }
                // An existing non-directory, non-symlink ancestor (e.g. regular file `S_IFREG`)
                // proves the child path cannot exist.
                return .missingVerified
            }

            let parentErrno = errno
            if parentErrno == EACCES || parentErrno == EPERM {
                return .uncertain(.parentUnreadable)
            }
            if parentErrno != ENOENT && parentErrno != ENOTDIR {
                return .uncertain(.parentUnreadable)
            }

            if parent == current {
                break
            }
            current = parent
        }

        return .missingVerified
    }

    /// Resolves a primary target that is itself a symlink with a bounded hop count.
    /// Returns `.exists` only if the symlink chain resolves to an existing non-symlink target;
    /// dangling, cyclic, or unreadable target symlinks fail closed to `.uncertain` (never `.missingVerified`).
    private static func resolveTargetSymlink(at symlinkPath: String, rawPath: String) -> TargetPathCheckResult {
        var current = symlinkPath
        var touchedDetachableVolume = isOnDetachableVolume(rawPath)
            || isOnDetachableVolume(symlinkPath)
            || prefixSymlinkTouchesDetachableVolume(parentDirectoryPath(of: symlinkPath))

        for _ in 0..<maximumSymlinkResolutionHops {
            guard let linkTarget = readSymbolicLinkTarget(atPath: current) else {
                return touchedDetachableVolume
                    ? .uncertain(.pathOnDetachableVolume)
                    : .uncertain(.symlinkNotFollowed)
            }

            if isOnDetachableVolume(linkTarget) {
                touchedDetachableVolume = true
            }

            let nextPath = resolveRelativeSymlinkTarget(linkTarget, relativeToSymlinkPath: current)
            if isOnDetachableVolume(nextPath) || prefixSymlinkTouchesDetachableVolume(nextPath) {
                touchedDetachableVolume = true
            }

            var nextStat = stat()
            if nextPath.withCString({ Darwin.lstat($0, &nextStat) }) == 0 {
                if (nextStat.st_mode & S_IFMT) == S_IFLNK {
                    current = nextPath
                    continue
                }
                return .exists
            }

            let err = errno
            if touchedDetachableVolume {
                return .uncertain(.pathOnDetachableVolume)
            }
            if err == EACCES || err == EPERM {
                return .uncertain(.parentUnreadable)
            }
            // Dangling symlink target: strictly fail closed as `.uncertain(.symlinkNotFollowed)`.
            return .uncertain(.symlinkNotFollowed)
        }

        // Cycle or hop-limit exhaustion: strictly fail closed.
        return touchedDetachableVolume
            ? .uncertain(.pathOnDetachableVolume)
            : .uncertain(.symlinkNotFollowed)
    }

    /// Resolves a symlink ancestor during missing-target verification with a bounded hop count.
    /// Returns `.missingVerified` only if the full chain stays off `/Volumes` and terminates
    /// at a real `S_IFDIR` that is readable and searchable (`R_OK | X_OK`).
    private static func resolveSymlinkDirectoryAncestor(at symlinkPath: String) -> TargetPathCheckResult {
        if isOnDetachableVolume(symlinkPath)
            || prefixSymlinkTouchesDetachableVolume(parentDirectoryPath(of: symlinkPath)) {
            return .uncertain(.pathOnDetachableVolume)
        }

        var current = symlinkPath
        for _ in 0..<maximumSymlinkResolutionHops {
            guard let linkTarget = readSymbolicLinkTarget(atPath: current) else {
                return .uncertain(.parentUnreadable)
            }

            if isOnDetachableVolume(linkTarget) {
                return .uncertain(.pathOnDetachableVolume)
            }

            let nextPath = resolveRelativeSymlinkTarget(linkTarget, relativeToSymlinkPath: current)
            if isOnDetachableVolume(nextPath) {
                return .uncertain(.pathOnDetachableVolume)
            }

            var nextStat = stat()
            if nextPath.withCString({ Darwin.lstat($0, &nextStat) }) != 0 {
                if prefixSymlinkTouchesDetachableVolume(nextPath) {
                    return .uncertain(.pathOnDetachableVolume)
                }
                // Dangling symlink, permission denied, or unresolvable target -> fail closed.
                return .uncertain(.parentUnreadable)
            }

            let nextType = nextStat.st_mode & S_IFMT
            if nextType == S_IFLNK {
                current = nextPath
                continue
            }

            if nextType == S_IFDIR {
                if prefixSymlinkTouchesDetachableVolume(nextPath) {
                    return .uncertain(.pathOnDetachableVolume)
                }
                let accessible = nextPath.withCString { Darwin.access($0, R_OK | X_OK) == 0 }
                return accessible ? .missingVerified : .uncertain(.parentUnreadable)
            }

            // Symlink resolved to a non-directory (e.g. regular file) -> fail closed per I5.
            return .uncertain(.parentUnreadable)
        }

        // Hop limit exceeded (cycle / ELOOP) -> fail closed.
        return .uncertain(.parentUnreadable)
    }

    private static func prefixSymlinkTouchesDetachableVolume(_ path: String) -> Bool {
        let normalized = collapseSlashesAndDots(path)
        if isOnDetachableVolume(normalized) {
            return true
        }
        let components = normalized.split(separator: "/").map(String.init)
        var prefix = ""
        for component in components {
            prefix += "/\(component)"
            var st = stat()
            guard prefix.withCString({ Darwin.lstat($0, &st) }) == 0 else {
                break
            }
            if (st.st_mode & S_IFMT) == S_IFLNK {
                var current = prefix
                for _ in 0..<maximumSymlinkResolutionHops {
                    guard let target = readSymbolicLinkTarget(atPath: current) else {
                        break
                    }
                    if isOnDetachableVolume(target) {
                        return true
                    }
                    let resolved = resolveRelativeSymlinkTarget(target, relativeToSymlinkPath: current)
                    if isOnDetachableVolume(resolved) {
                        return true
                    }
                    var targetStat = stat()
                    guard resolved.withCString({ Darwin.lstat($0, &targetStat) }) == 0,
                          (targetStat.st_mode & S_IFMT) == S_IFLNK else {
                        break
                    }
                    current = resolved
                }
            }
        }
        return false
    }

    private static func readSymbolicLinkTarget(atPath path: String) -> String? {
        let bufferSize = Int(PATH_MAX) + 1
        var buffer = [CChar](repeating: 0, count: bufferSize)
        let length = path.withCString { cPath in
            buffer.withUnsafeMutableBufferPointer { ptr -> ssize_t in
                guard let base = ptr.baseAddress else { return -1 }
                return Darwin.readlink(cPath, base, bufferSize - 1)
            }
        }
        guard length >= 0, length < bufferSize else {
            return nil
        }
        buffer[length] = 0
        return String(cString: buffer)
    }

    internal static func resolveRelativeSymlinkTarget(
        _ linkTarget: String,
        relativeToSymlinkPath symlinkPath: String
    ) -> String {
        let combined: String
        if linkTarget.hasPrefix("/") {
            combined = linkTarget
        } else {
            let normalizedSymlink = collapseSlashesAndDots(symlinkPath)
            let baseDir = normalizedSymlink == "/"
                ? "/"
                : collapseSlashesAndDots(parentDirectoryPath(of: normalizedSymlink))
            if linkTarget.isEmpty {
                combined = baseDir
            } else {
                combined = baseDir == "/" ? "/\(linkTarget)" : "\(baseDir)/\(linkTarget)"
            }
        }
        var resolved: [String] = []
        for part in combined.split(separator: "/") {
            if part.isEmpty || part == "." {
                continue
            }
            if part == ".." {
                if !resolved.isEmpty {
                    resolved.removeLast()
                }
                continue
            }
            resolved.append(String(part))
        }
        return resolved.isEmpty ? "/" : "/" + resolved.joined(separator: "/")
    }

    private static func collapseSlashesAndDots(_ path: String) -> String {
        let components = path.split(separator: "/").filter { !$0.isEmpty && $0 != "." }
        if components.isEmpty {
            return "/"
        }
        return "/" + components.joined(separator: "/")
    }

    internal static func isOnDetachableVolume(_ path: String) -> Bool {
        if path == "/Volumes" || path.hasPrefix("/Volumes/") {
            return true
        }
        guard path.hasPrefix("/") else {
            return false
        }
        let collapsed = collapseSlashesAndDots(path)
        return collapsed == "/Volumes" || collapsed.hasPrefix("/Volumes/")
    }

    private static func parentDirectoryPath(of path: String) -> String {
        let stripped = stripTrailingSlash(path)
        guard let lastSlash = stripped.lastIndex(of: "/") else {
            return "/"
        }
        if lastSlash == stripped.startIndex {
            return "/"
        }
        return String(stripped[..<lastSlash])
    }

    private static func normalizeAbsolutePath(_ path: String) -> String {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return stripTrailingSlash(standardized)
    }

    private static func stripTrailingSlash(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private static func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func indexEntriesByLabel(_ entries: [LaunchAgentAuditEntry]) -> [String: LaunchAgentAuditEntry] {
        var map: [String: LaunchAgentAuditEntry] = [:]
        map.reserveCapacity(entries.count)
        for entry in entries {
            if let existing = map[entry.label] {
                // Prefer user-domain entry deterministically, then lexicographical plistPath.
                let preferNew = (entry.scope == .userAgent && existing.scope != .userAgent)
                    || (entry.scope == existing.scope && entry.plistPath < existing.plistPath)
                if preferNew {
                    map[entry.label] = entry
                }
            } else {
                map[entry.label] = entry
            }
        }
        return map
    }

    private static func sortFindings(_ findings: [LaunchAgentDeepFinding]) -> [LaunchAgentDeepFinding] {
        findings.sorted { lhs, rhs in
            let lhsRank = kindSortRank(lhs.kind)
            let rhsRank = kindSortRank(rhs.kind)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            if lhs.evidence != rhs.evidence {
                return lhs.evidence == .verified
            }
            return lhs.id < rhs.id
        }
    }

    private static func kindSortRank(_ kind: LaunchAgentDeepFindingKind) -> Int {
        switch kind {
        case .runtimeGhostExit127: return 0
        case .danglingScheduledJob: return 1
        case .rootResidueFile: return 2
        case .disabledSupervisorColdWeights: return 3
        }
    }

    // MARK: - Default Bounded Subprocess Provider (/bin/launchctl list ONLY)

    private struct ChildProcessIdentity: Equatable, Sendable {
        let pid: pid_t
        let startSeconds: UInt64
        let startMicroseconds: UInt64
        let parentPID: pid_t
    }

    private struct BoundedSubprocessState: Sendable {
        var pid: pid_t?
        var identity: ChildProcessIdentity?
        var reaped: Bool = false
        var exitStatus: Int32 = 0
        var timedOut: Bool = false
        var cancelled: Bool = false
        var exceededOutputLimit: Bool = false
        var terminationRequested: Bool = false
    }

    internal enum BoundedReadResult: Equatable, Sendable {
        case ok(Data)
        case exceededLimit
        case readError
    }

    internal enum BoundedSubprocessOutcome: Equatable, Sendable {
        case succeeded(Data)
        case nonZeroExit(Int32)
        case signaled(Int32)
        case timedOut
        case cancelled
        case exceededOutputLimit
        case unavailable
        case readError
    }

    /// Reads at most `maximumBytes` from `fd`. Fails closed with `.exceededLimit`
    /// as soon as a single byte beyond `maximumBytes` is observed.
    internal static func readBoundedBytes(
        fromFileDescriptor fd: Int32,
        maximumBytes: Int
    ) -> BoundedReadResult {
        guard maximumBytes >= 0 else {
            return .exceededLimit
        }

        var collected = Data()
        collected.reserveCapacity(min(maximumBytes, 65_536))
        let chunkSize = 16_384
        var chunk = [UInt8](repeating: 0, count: chunkSize)

        while true {
            let bytesRead: ssize_t = chunk.withUnsafeMutableBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return -1 }
                return Darwin.read(fd, base, chunkSize)
            }
            if bytesRead > 0 {
                let count = Int(bytesRead)
                if collected.count + count > maximumBytes {
                    return .exceededLimit
                }
                collected.append(contentsOf: chunk[0..<count])
            } else if bytesRead == 0 {
                return .ok(collected)
            } else {
                if errno == EINTR {
                    continue
                }
                return .readError
            }
        }
    }

    private static func childProcessIdentity(of pid: pid_t) -> ChildProcessIdentity? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let expectedSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let copied = withUnsafeMutablePointer(to: &info) { pointer in
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, pointer, expectedSize)
        }
        guard copied == expectedSize, info.pbi_pid == UInt32(pid) else {
            return nil
        }
        return ChildProcessIdentity(
            pid: pid,
            startSeconds: info.pbi_start_tvsec,
            startMicroseconds: info.pbi_start_tvusec,
            parentPID: pid_t(info.pbi_ppid)
        )
    }

    /// Non-blocking reap helper. Caller MUST hold `stateLock`.
    /// Because all `waitpid` and `Darwin.kill` calls serialize under the same lock,
    /// the kernel cannot recycle `pid` until `state.reaped` atomically flips to `true`.
    private static func reapIfExitedLocked(_ state: inout BoundedSubprocessState) -> Bool {
        if state.reaped {
            return true
        }
        guard let pid = state.pid, pid > 0 else {
            return true
        }

        while true {
            var status: Int32 = 0
            let result = Darwin.waitpid(pid, &status, WNOHANG)
            if result == pid {
                state.reaped = true
                state.exitStatus = status
                return true
            }
            if result == 0 {
                return false
            }
            if errno == EINTR {
                continue
            }
            if errno == ECHILD {
                state.reaped = true
                return true
            }
            return false
        }
    }

    /// Sends a signal to the spawned child process group & leader ONLY while:
    /// 1. `stateLock` is held,
    /// 2. `waitpid(..., WNOHANG)` confirms the child has NOT been reaped yet, and
    /// 3. `proc_pidinfo(PROC_PIDTBSDINFO)` matches both `(pbi_start_tvsec, pbi_start_tvusec)`
    ///    and `pbi_ppid == getpid()`.
    private static func sendSignalLocked(
        _ signalNumber: Int32,
        state: inout BoundedSubprocessState
    ) -> Bool {
        if reapIfExitedLocked(&state) {
            return false
        }
        guard let pid = state.pid,
              pid > 0,
              let expectedIdentity = state.identity,
              let currentIdentity = childProcessIdentity(of: pid),
              currentIdentity == expectedIdentity,
              currentIdentity.parentPID == Darwin.getpid() else {
            return false
        }

        // The child was spawned into its own process group (`pgid == pid`).
        // Signal the process group first (cleaning up any descendant holding stdout),
        // and signal the leader directly as a fallback.
        _ = Darwin.kill(-pid, signalNumber)
        _ = Darwin.kill(pid, signalNumber)
        return true
    }

    private static func terminateProcessSafely(
        stateLock: OSAllocatedUnfairLock<BoundedSubprocessState>
    ) {
        let shouldScheduleEscalation: Bool = stateLock.withLock { state in
            guard !state.reaped, state.pid != nil else {
                return false
            }
            let isFirstRequest = !state.terminationRequested
            state.terminationRequested = true
            _ = sendSignalLocked(SIGTERM, state: &state)
            return isFirstRequest && !state.reaped
        }

        guard shouldScheduleEscalation else { return }

        // Escalate to SIGKILL only while the child remains unreaped and identity-verified
        // under the same `stateLock` that serializes `waitpid`.
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(100))
            stateLock.withLock { state in
                _ = sendSignalLocked(SIGKILL, state: &state)
            }
        }
    }

    private static func waitForChildReap(
        stateLock: OSAllocatedUnfairLock<BoundedSubprocessState>
    ) {
        var pollMicroseconds: useconds_t = 1_000
        while true {
            let reaped = stateLock.withLock { state in
                reapIfExitedLocked(&state)
            }
            if reaped {
                return
            }
            Darwin.usleep(pollMicroseconds)
            if pollMicroseconds < 10_000 {
                pollMicroseconds = min(10_000, pollMicroseconds * 2)
            }
        }
    }

    /// Executes a fixed executable via `posix_spawn` with self-managed `waitpid`,
    /// `POSIX_SPAWN_CLOEXEC_DEFAULT`, dedicated process group (`POSIX_SPAWN_SETPGROUP`),
    /// strict timeout (`SIGTERM -> SIGKILL`), and bounded stdout cap.
    ///
    /// All `Darwin.kill` and `waitpid` calls serialize under one `OSAllocatedUnfairLock`
    /// with `proc_pidinfo` start-time and parent-PID verification, eliminating Foundation
    /// `Process` auto-reap PID recycling races.
    internal static func runBoundedSubprocess(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumStdoutBytes: Int
    ) async -> BoundedSubprocessOutcome {
        if Task.isCancelled {
            return .cancelled
        }
        guard timeout > 0 else {
            return .timedOut
        }
        guard maximumStdoutBytes >= 0 else {
            return .exceededOutputLimit
        }
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            return .unavailable
        }

        let stateLock = OSAllocatedUnfairLock(initialState: BoundedSubprocessState())

        let worker = Task.detached(priority: .utility) { () -> BoundedSubprocessOutcome in
            // Pre-check cancellation / timeout under the lock before spawning any child.
            let abortedBeforeSpawn: BoundedSubprocessOutcome? = stateLock.withLock { state in
                if state.cancelled { return .cancelled }
                if state.timedOut { return .timedOut }
                return nil
            }
            if let abortedBeforeSpawn {
                return abortedBeforeSpawn
            }

            var pipeFDs: [Int32] = [-1, -1]
            guard Darwin.pipe(&pipeFDs) == 0 else {
                return .unavailable
            }
            let readFD = pipeFDs[0]
            let writeFD = pipeFDs[1]
            _ = Darwin.fcntl(readFD, F_SETFD, FD_CLOEXEC)
            _ = Darwin.fcntl(writeFD, F_SETFD, FD_CLOEXEC)

            var fileActions: posix_spawn_file_actions_t?
            guard Darwin.posix_spawn_file_actions_init(&fileActions) == 0 else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .unavailable
            }
            defer { Darwin.posix_spawn_file_actions_destroy(&fileActions) }

            let actionsConfigured =
                Darwin.posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0
                && Darwin.posix_spawn_file_actions_adddup2(&fileActions, writeFD, STDOUT_FILENO) == 0
                && Darwin.posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0
                && (readFD <= STDERR_FILENO || Darwin.posix_spawn_file_actions_addclose(&fileActions, readFD) == 0)
                && (writeFD == STDOUT_FILENO || Darwin.posix_spawn_file_actions_addclose(&fileActions, writeFD) == 0)

            guard actionsConfigured else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .unavailable
            }

            var spawnAttr: posix_spawnattr_t?
            guard Darwin.posix_spawnattr_init(&spawnAttr) == 0 else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .unavailable
            }
            defer { Darwin.posix_spawnattr_destroy(&spawnAttr) }

            let spawnFlags = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP)
            guard Darwin.posix_spawnattr_setflags(&spawnAttr, spawnFlags) == 0,
                  Darwin.posix_spawnattr_setpgroup(&spawnAttr, 0) == 0 else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .unavailable
            }

            let argvStrings = [executablePath] + arguments
            var cArgv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
            defer {
                for ptr in cArgv {
                    if let ptr { free(ptr) }
                }
            }
            guard !cArgv.contains(where: { $0 == nil }) else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .unavailable
            }
            cArgv.append(nil)

            let envStrings = [
                "PATH=/usr/bin:/bin:/usr/sbin:/sbin",
                "LC_ALL=C"
            ]
            var cEnvp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) }
            defer {
                for ptr in cEnvp {
                    if let ptr { free(ptr) }
                }
            }
            guard !cEnvp.contains(where: { $0 == nil }) else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .unavailable
            }
            cEnvp.append(nil)

            // Final lock check immediately before `posix_spawn`.
            let abortedRightBeforeSpawn: BoundedSubprocessOutcome? = stateLock.withLock { state in
                if state.cancelled { return .cancelled }
                if state.timedOut { return .timedOut }
                return nil
            }
            if let abortedRightBeforeSpawn {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return abortedRightBeforeSpawn
            }

            var spawnedPID: pid_t = 0
            let spawnResult: Int32 = executablePath.withCString { cPath in
                cArgv.withUnsafeMutableBufferPointer { argvBuf in
                    cEnvp.withUnsafeMutableBufferPointer { envpBuf in
                        Darwin.posix_spawn(
                            &spawnedPID,
                            cPath,
                            &fileActions,
                            &spawnAttr,
                            argvBuf.baseAddress,
                            envpBuf.baseAddress
                        )
                    }
                }
            }

            // Close parent's write end immediately so EOF is observed as soon as child exits.
            Darwin.close(writeFD)

            guard spawnResult == 0, spawnedPID > 0 else {
                Darwin.close(readFD)
                return .unavailable
            }

            let childPID = spawnedPID
            let spawnedIdentity = childProcessIdentity(of: childPID)
            let shouldKillImmediately: Bool = stateLock.withLock { state in
                state.pid = childPID
                state.identity = spawnedIdentity
                return state.timedOut || state.cancelled
            }
            if shouldKillImmediately {
                terminateProcessSafely(stateLock: stateLock)
            }

            let readResult = readBoundedBytes(
                fromFileDescriptor: readFD,
                maximumBytes: maximumStdoutBytes
            )
            Darwin.close(readFD)

            switch readResult {
            case .ok:
                break
            case .exceededLimit:
                stateLock.withLock { state in
                    state.exceededOutputLimit = true
                }
                terminateProcessSafely(stateLock: stateLock)
            case .readError:
                terminateProcessSafely(stateLock: stateLock)
            }

            waitForChildReap(stateLock: stateLock)

            let finalState = stateLock.withLock { $0 }

            if finalState.cancelled {
                return .cancelled
            }
            if finalState.timedOut {
                return .timedOut
            }
            if finalState.exceededOutputLimit {
                return .exceededOutputLimit
            }

            guard case .ok(let data) = readResult else {
                return .readError
            }

            let waitStatus = finalState.exitStatus
            let terminationSignal = waitStatus & 0x7f
            if terminationSignal == 0 {
                let exitCode = (waitStatus >> 8) & 0xff
                return exitCode == 0 ? .succeeded(data) : .nonZeroExit(exitCode)
            }
            return .signaled(terminationSignal)
        }

        let timeoutTask = Task.detached(priority: .utility) {
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            let shouldKill: Bool = stateLock.withLock { state in
                guard !state.reaped else { return false }
                state.timedOut = true
                return state.pid != nil
            }
            if shouldKill {
                terminateProcessSafely(stateLock: stateLock)
            }
        }
        defer { timeoutTask.cancel() }

        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            timeoutTask.cancel()
            let shouldKill: Bool = stateLock.withLock { state in
                guard !state.reaped else { return false }
                state.cancelled = true
                return state.pid != nil
            }
            if shouldKill {
                terminateProcessSafely(stateLock: stateLock)
            }
        }
    }

    /// Fixed-path, bounded `/bin/launchctl list` runner:
    /// - Fixed executable `/bin/launchctl` and arguments `["list"]`
    /// - 3-second hard timeout with SIGTERM -> SIGKILL cleanup
    /// - 1 MiB stdout hard cap (fail-closed to `nil` on overflow, timeout, non-zero exit, or missing binary)
    private static func defaultServiceRowsProvider() async -> [LaunchdServiceRow]? {
        let outcome = await runBoundedSubprocess(
            executablePath: launchctlExecutableURL.path,
            arguments: launchctlArguments,
            timeout: defaultLaunchctlTimeout,
            maximumStdoutBytes: maximumLaunchctlStdoutBytes
        )
        guard case .succeeded(let data) = outcome else {
            return nil
        }
        let output = String(decoding: data, as: UTF8.self)
        return LaunchdServiceListParser.parse(output)
    }
}

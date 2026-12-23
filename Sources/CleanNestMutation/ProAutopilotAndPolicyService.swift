import CleanNestCore
import Foundation

// MARK: - Autopilot & Export Contracts

public struct ProAutopilotPassInput: Sendable {
    public let mode: ProAutopilotMode
    public let diskFreePercent: Double
    public let diskFreeBytesBefore: Int64
    public let policy: ProTeamPolicyPack
    public let coldBuildCacheCandidates: [CleanupCandidate]
    public let orphanCandidates: [AgentProcessNode]
    /// When true, forces a zero-mutation preview regardless of `mode` or disk threshold.
    public let previewOnly: Bool
    /// Explicit confirmation for unattended orphan process exit. Fail-closed: defaults to `nil`
    /// (treated as `false`), never inferred from disk threshold or single toggle alone.
    public let orphanExitExplicitlyConfirmed: Bool?

    public init(
        mode: ProAutopilotMode,
        diskFreePercent: Double,
        diskFreeBytesBefore: Int64,
        policy: ProTeamPolicyPack,
        coldBuildCacheCandidates: [CleanupCandidate] = [],
        orphanCandidates: [AgentProcessNode] = [],
        previewOnly: Bool = false,
        orphanExitExplicitlyConfirmed: Bool? = nil
    ) {
        self.mode = mode
        self.diskFreePercent = diskFreePercent.isFinite ? min(100, max(0, diskFreePercent)) : 0
        self.diskFreeBytesBefore = max(0, diskFreeBytesBefore)
        self.policy = policy
        self.coldBuildCacheCandidates = coldBuildCacheCandidates
        self.orphanCandidates = orphanCandidates
        self.previewOnly = previewOnly
        self.orphanExitExplicitlyConfirmed = orphanExitExplicitlyConfirmed
    }
}

public struct ProAutopilotPassResult: Equatable, Sendable {
    public let ranAt: Date
    public let mode: ProAutopilotMode
    public let triggeredByDiskThreshold: Bool
    public let evaluatedColdCacheCount: Int
    public let evaluatedOrphanCount: Int
    public let trashedColdCacheCount: Int
    public let trashedBytes: Int64
    public let reapedOrphanCount: Int
    public let executionRecord: CleanupExecutionRecord?
    public let ledgerRecordPersisted: Bool
    public let ledgerWriteFailed: Bool
    public let summary: String

    public init(
        ranAt: Date,
        mode: ProAutopilotMode,
        triggeredByDiskThreshold: Bool,
        evaluatedColdCacheCount: Int,
        evaluatedOrphanCount: Int = 0,
        trashedColdCacheCount: Int,
        trashedBytes: Int64,
        reapedOrphanCount: Int,
        executionRecord: CleanupExecutionRecord?,
        ledgerRecordPersisted: Bool,
        ledgerWriteFailed: Bool = false,
        summary: String
    ) {
        self.ranAt = ranAt
        self.mode = mode
        self.triggeredByDiskThreshold = triggeredByDiskThreshold
        self.evaluatedColdCacheCount = max(0, evaluatedColdCacheCount)
        self.evaluatedOrphanCount = max(0, evaluatedOrphanCount)
        self.trashedColdCacheCount = max(0, trashedColdCacheCount)
        self.trashedBytes = max(0, trashedBytes)
        self.reapedOrphanCount = max(0, reapedOrphanCount)
        self.executionRecord = executionRecord
        self.ledgerRecordPersisted = ledgerRecordPersisted
        self.ledgerWriteFailed = ledgerWriteFailed
        self.summary = summary
    }
}

public struct ProWeeklyReportExportResult: Equatable, Sendable {
    public let markdownURL: URL
    public let jsonURL: URL
    public let output: ProWeeklyReportOutput

    public init(markdownURL: URL, jsonURL: URL, output: ProWeeklyReportOutput) {
        self.markdownURL = markdownURL
        self.jsonURL = jsonURL
        self.output = output
    }
}

// MARK: - Autopilot, Report Export & Team Policy Service

public struct ProAutopilotAndPolicyService: Sendable {
    private let licenseGate: ProLicenseGate
    private let trashService: TrashService
    private let orphanReaper: OrphanProcessReaper
    private let valueLedgerStore: ProValueLedgerStore
    private let cleanupLedgerURL: URL
    private let trashDirectory: URL
    private let teamPolicyConfigURL: URL
    private let now: @Sendable () -> Date

    public init(
        licenseGate: ProLicenseGate = ProLicenseGate(),
        trashService: TrashService = TrashService(applicationRecycler: { _ in nil }),
        orphanReaper: OrphanProcessReaper = OrphanProcessReaper(),
        valueLedgerStore: ProValueLedgerStore = ProValueLedgerStore(),
        cleanupLedgerURL: URL = CleanNestDataPaths.cleanupExecutionLedger(),
        trashDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".Trash", isDirectory: true),
        teamPolicyConfigURL: URL = CleanNestDataPaths.proTeamPolicyConfig(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.licenseGate = licenseGate
        self.trashService = trashService
        self.orphanReaper = orphanReaper
        self.valueLedgerStore = valueLedgerStore
        self.cleanupLedgerURL = cleanupLedgerURL.standardizedFileURL
        self.trashDirectory = trashDirectory.standardizedFileURL
        self.teamPolicyConfigURL = teamPolicyConfigURL.standardizedFileURL
        self.now = now
    }

    // MARK: 1. Unattended Autopilot Pass

    /// Executes one bounded, low-frequency Autopilot pass after verifying a Pro license.
    ///
    /// SAFETY INVARIANT:
    /// - Never directly `unlink`s user files. Eligible cold build caches are recycled
    ///   exclusively through `TrashService` and logged to `CleanupExecutionLedger`.
    /// - Holds no large scan cache in memory after returning.
    public func runAutopilotPass(_ input: ProAutopilotPassInput) async throws -> ProAutopilotPassResult {
        try licenseGate.requireProLicense()
        try input.policy.validate()

        let timestamp = now()
        let minimumAgeSeconds = TimeInterval(input.policy.coldBuildCacheRetentionDays) * 86_400

        // Only allow strictly whitelisted cold build-cache candidate kinds past retention threshold.
        let eligibleColdCaches = input.coldBuildCacheCandidates.filter { candidate in
            guard Self.isAllowedColdBuildCacheKind(candidate.kind) else { return false }
            guard let modifiedAt = candidate.modifiedAt else { return false }
            return timestamp.timeIntervalSince(modifiedAt) >= minimumAgeSeconds
        }

        let eligibleOrphans = input.orphanCandidates.filter {
            $0.disposition == .orphanedCandidate && $0.role != .agentHost
        }

        let diskPolicy = DiskCleanupAutomationPolicy(
            enabled: true,
            mode: input.mode,
            diskFreeThresholdPercent: input.policy.diskFreeThresholdPercent,
            coldBuildCacheRetentionDays: input.policy.coldBuildCacheRetentionDays
        )
        let processPolicy = BackgroundProcessAutomationPolicy(
            gentleOrphanExitAuthorized: input.policy.orphanAgentAutoReapEnabled,
            userExplicitlyConfirmedAutoExit: input.orphanExitExplicitlyConfirmed ?? false
        )
        let decision = AutopilotDecisionMatrix.evaluate(
            diskFreePercent: input.diskFreePercent,
            diskPolicy: diskPolicy,
            processPolicy: processPolicy,
            eligibleColdCacheCount: eligibleColdCaches.count,
            eligibleOrphanCount: eligibleOrphans.count,
            previewOnly: input.previewOnly
        )
        let triggered = decision.diskPolicyTriggered

        if decision.isPreviewOnly {
            let potentialBytes = eligibleColdCaches.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
            let summary = triggered
                ? "自动巡航告警：当前磁盘可用率 \(String(format: "%.1f", input.diskFreePercent))% 低于策略阈值 \(input.policy.diskFreeThresholdPercent)%，发现 \(eligibleColdCaches.count) 处超期冷构建缓存（约 \(CleanNestFormatting.bytes(potentialBytes))）与 \(eligibleOrphans.count) 个孤儿进程候选（仅预演提醒，未改动文件或进程）。"
                : "自动巡航正常：磁盘可用率 \(String(format: "%.1f", input.diskFreePercent))% 高于策略阈值 \(input.policy.diskFreeThresholdPercent)%，发现 \(eligibleOrphans.count) 个孤儿进程候选（仅预演提醒，未改动文件或进程）。"

            let runSummary = ProAutopilotRunSummary(
                ranAt: timestamp,
                mode: input.previewOnly ? ProAutopilotMode.dryRunAlert.rawValue : input.mode.rawValue,
                diskFreePercent: input.diskFreePercent,
                trashedItemCount: 0,
                trashedBytes: 0,
                reapedOrphanCount: 0,
                summary: summary
            )
            _ = try? valueLedgerStore.recordAutopilotPass(
                summary: runSummary,
                trashedBytes: 0,
                reapedOrphans: 0,
                now: timestamp
            )

            return ProAutopilotPassResult(
                ranAt: timestamp,
                mode: input.previewOnly ? .dryRunAlert : input.mode,
                triggeredByDiskThreshold: triggered,
                evaluatedColdCacheCount: eligibleColdCaches.count,
                evaluatedOrphanCount: eligibleOrphans.count,
                trashedColdCacheCount: 0,
                trashedBytes: 0,
                reapedOrphanCount: 0,
                executionRecord: nil,
                ledgerRecordPersisted: false,
                summary: summary
            )
        }

        // Execution mode: move strictly allowlisted cold build caches via TrashService (reversible)
        // and persist a full CleanupExecutionRecord to the execution ledger.
        var executionRecord: CleanupExecutionRecord?
        var ledgerPersisted = false
        var preflightFailed = false
        var trashedCount = 0
        var trashedBytes: Int64 = 0

        if decision.willTrashColdCaches {
            let pendingRecord = CleanupExecutionRecord(
                candidates: eligibleColdCaches,
                freeBytesBefore: input.diskFreeBytesBefore,
                now: timestamp
            )
            let transactions = CleanupLedgerTransactions.shared
            if transactions.transact(.begin(pendingRecord), at: cleanupLedgerURL).saved {
                let outcomes = await trashService.trashCleanupCandidates(eligibleColdCaches)
                let freeAfter = Self.currentFreeBytes(at: trashDirectory) ?? input.diskFreeBytesBefore
                let finalRecord = pendingRecord.applying(
                    outcomes: outcomes,
                    trashDirectory: trashDirectory,
                    freeBytesAfter: freeAfter,
                    now: now()
                )
                executionRecord = finalRecord

                let movedItems = finalRecord.items.filter { $0.status == .movedToTrash }
                trashedCount = movedItems.count
                trashedBytes = movedItems.reduce(Int64(0)) { $0 + $1.candidateAllocatedBytes }
                ledgerPersisted = transactions.transact(.update(finalRecord, replacing: pendingRecord), at: cleanupLedgerURL).saved
            } else {
                preflightFailed = true
            }
        }

        // Optional gentle orphan reaping when process policy independently authorizes it.
        var reapedOrphans = 0
        if !preflightFailed && decision.willExitOrphanProcesses {
            let batch = orphanReaper.reap(
                nodes: eligibleOrphans,
                allowForceKill: decision.allowForceKill,
                now: now
            )
            reapedOrphans = batch.terminatedCount
        }

        let summary: String
        if preflightFailed {
            summary = "恢复账本写入失败，未移动任何文件，也未退出后台进程。"
        } else if trashedCount == 0 && reapedOrphans == 0 {
            if !triggered {
                summary = "自动巡航完成：磁盘可用率 \(String(format: "%.1f", input.diskFreePercent))% 高于策略阈值 \(input.policy.diskFreeThresholdPercent)%，未触发自动移入废纸篓，未退出后台进程。"
            } else {
                summary = "自动巡航完成：磁盘可用率 \(String(format: "%.1f", input.diskFreePercent))% 已达策略阈值，但没有符合条件的可移动缓存，也未退出后台进程。"
            }
        } else if trashedCount > 0 {
            let ledgerNote = ledgerPersisted
                ? "并已记入可恢复账本"
                : "（注意：恢复账本写入失败，无法承诺一键原地还原，请直接前往废纸篓核对）"
            summary = "自动巡航完成：已将 \(trashedCount) 处超期冷构建缓存（约 \(CleanNestFormatting.bytes(trashedBytes))）安全移入废纸篓\(ledgerNote)，温和收割孤儿进程 \(reapedOrphans) 个。"
        } else {
            summary = "自动巡航完成：未移动任何缓存文件，温和收割孤儿进程 \(reapedOrphans) 个。"
        }

        let runSummary = ProAutopilotRunSummary(
            ranAt: timestamp,
            mode: input.mode.rawValue,
            diskFreePercent: input.diskFreePercent,
            trashedItemCount: trashedCount,
            trashedBytes: trashedBytes,
            reapedOrphanCount: reapedOrphans,
            summary: summary,
            executionRecordID: (trashedCount > 0 && ledgerPersisted) ? executionRecord?.id : nil
        )
        _ = try? valueLedgerStore.recordAutopilotPass(
            summary: runSummary,
            trashedBytes: trashedBytes,
            reapedOrphans: reapedOrphans,
            now: timestamp
        )

        return ProAutopilotPassResult(
            ranAt: timestamp,
            mode: input.mode,
            triggeredByDiskThreshold: triggered,
            evaluatedColdCacheCount: eligibleColdCaches.count,
            evaluatedOrphanCount: eligibleOrphans.count,
            trashedColdCacheCount: trashedCount,
            trashedBytes: trashedBytes,
            reapedOrphanCount: reapedOrphans,
            executionRecord: executionRecord,
            ledgerRecordPersisted: ledgerPersisted,
            ledgerWriteFailed: preflightFailed || (executionRecord != nil && !ledgerPersisted),
            summary: summary
        )
    }

    // MARK: 2. Privacy-Redacted Weekly Report Export

    /// Builds a privacy-redacted weekly report (Markdown + JSON) and atomically exports
    /// both files with `O_NOFOLLOW` + `0600` permissions.
    public func exportWeeklyReport(
        input: ProWeeklyReportInput,
        language: ProReportLanguage = .zhHans,
        destinationDirectory: URL,
        baseFileName: String = "cleannest-pro-weekly-report",
        redactionContext: ProRedactionContext = .currentHost()
    ) throws -> ProWeeklyReportExportResult {
        try licenseGate.requireProLicense()

        let safeBase = Self.sanitizedFileName(baseFileName, fallback: "cleannest-pro-weekly-report")
        let output = ProWeeklyReportBuilder.build(
            input: input,
            language: language,
            redactionContext: redactionContext
        )

        let directory = destinationDirectory.standardizedFileURL
        let mdURL = directory.appendingPathComponent("\(safeBase).md", isDirectory: false)
        let jsonURL = directory.appendingPathComponent("\(safeBase).json", isDirectory: false)

        try ProSecureFileIO.atomicWrite0600(data: Data(output.markdown.utf8), to: mdURL)
        try ProSecureFileIO.atomicWrite0600(data: output.jsonData, to: jsonURL)

        return ProWeeklyReportExportResult(
            markdownURL: mdURL,
            jsonURL: jsonURL,
            output: output
        )
    }

    // MARK: 3. Team Policy Pack Export & Team-Pack-Gated Batch Apply

    /// Exports a validated `ProTeamPolicyPack` JSON file (`founding_pro` and `team_pack` allowed).
    public func exportTeamPolicyPack(_ policy: ProTeamPolicyPack, to destinationURL: URL) throws {
        try licenseGate.requireProLicense()
        let data = try policy.encodeCanonicalJSON()
        try ProSecureFileIO.atomicWrite0600(data: data, to: destinationURL)
    }

    /// Validates and applies a `ProTeamPolicyPack` to local machine configuration.
    /// Exclusively unlocked for `.teamPack` licenses; `.foundingPro` receives `.teamPackRequired`.
    @discardableResult
    public func applyTeamPolicyPack(from data: Data) throws -> ProTeamPolicyPack {
        try licenseGate.requireTeamPackLicense()
        let validated = try ProTeamPolicyPack.decodeAndValidate(from: data)
        let canonical = try validated.encodeCanonicalJSON()
        try ProSecureFileIO.atomicWrite0600(data: canonical, to: teamPolicyConfigURL)
        return validated
    }

    @discardableResult
    public func applyTeamPolicyPack(fromFileURL fileURL: URL) throws -> ProTeamPolicyPack {
        try licenseGate.requireTeamPackLicense()
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: fileURL, maxBytes: 262_144) else {
            throw ProTeamPolicyValidationError.invalidJSON
        }
        return try applyTeamPolicyPack(from: data)
    }

    public func loadAppliedTeamPolicyPack() -> ProTeamPolicyPack? {
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: teamPolicyConfigURL, maxBytes: 262_144) else {
            return nil
        }
        return try? ProTeamPolicyPack.decodeAndValidate(from: data)
    }

    // MARK: - Private Helpers

    private static func isAllowedColdBuildCacheKind(_ kind: CleanupKind) -> Bool {
        kind.isWorkspaceProjectArtifact || kind == .developer || kind == .packageManager
    }

    private static func sanitizedFileName(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = trimmed.filter { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == ".")
        }
        let collapsed = allowed.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return collapsed.isEmpty ? fallback : collapsed
    }

    private static func currentFreeBytes(at directory: URL) -> Int64? {
        let target = FileManager.default.fileExists(atPath: directory.path)
            ? directory
            : directory.deletingLastPathComponent()
        let values = try? target.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

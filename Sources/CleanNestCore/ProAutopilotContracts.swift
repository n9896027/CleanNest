import Foundation

public enum ProAutopilotMode: String, Codable, Equatable, Sendable {
    case dryRunAlert = "dry_run_alert"
    case trashColdBuildCaches = "trash_cold_build_caches"
}

/// Independent disk cleanup automation policy, explicitly separated from background process exit.
public struct DiskCleanupAutomationPolicy: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var mode: ProAutopilotMode
    public var diskFreeThresholdPercent: Int
    public var coldBuildCacheRetentionDays: Int

    public init(
        enabled: Bool = false,
        mode: ProAutopilotMode = .dryRunAlert,
        diskFreeThresholdPercent: Int = 15,
        coldBuildCacheRetentionDays: Int = 14
    ) {
        self.enabled = enabled
        self.mode = mode
        self.diskFreeThresholdPercent = min(
            ProTeamPolicyPack.diskThresholdRange.upperBound,
            max(ProTeamPolicyPack.diskThresholdRange.lowerBound, diskFreeThresholdPercent)
        )
        self.coldBuildCacheRetentionDays = min(
            ProTeamPolicyPack.retentionDaysRange.upperBound,
            max(ProTeamPolicyPack.retentionDaysRange.lowerBound, coldBuildCacheRetentionDays)
        )
    }
}

/// Independent background process automation policy.
/// Invariant: disk free thresholds never imply process termination authorization,
/// and automated passes never force-kill (`allowForceKill == false`).
public struct BackgroundProcessAutomationPolicy: Codable, Equatable, Sendable {
    public var gentleOrphanExitAuthorized: Bool
    public var userExplicitlyConfirmedAutoExit: Bool
    public let allowForceKill: Bool

    public var isExecutionAuthorized: Bool {
        gentleOrphanExitAuthorized && userExplicitlyConfirmedAutoExit
    }

    public init(
        gentleOrphanExitAuthorized: Bool = false,
        userExplicitlyConfirmedAutoExit: Bool = false
    ) {
        self.gentleOrphanExitAuthorized = gentleOrphanExitAuthorized
        self.userExplicitlyConfirmedAutoExit = userExplicitlyConfirmedAutoExit
        self.allowForceKill = false
    }
}

public enum DiskThresholdRelation: String, Codable, Equatable, Sendable {
    case aboveThreshold
    case atThreshold
    case belowThreshold
}

/// Deterministic decision matrix for an automation check or preview pass.
public struct AutopilotPassDecision: Equatable, Sendable {
    public let isPreviewOnly: Bool
    public let diskThresholdRelation: DiskThresholdRelation
    public let diskPolicyTriggered: Bool
    public let willTrashColdCaches: Bool
    public let plannedColdCacheCount: Int
    public let processPolicyIndependentlyAuthorized: Bool
    public let willExitOrphanProcesses: Bool
    public let plannedOrphanExitCount: Int
    public let allowForceKill: Bool

    public var willMutateAnything: Bool {
        willTrashColdCaches || willExitOrphanProcesses
    }
}

public enum AutopilotDecisionMatrix {
    /// Evaluates disk cleanup and background process exit independently across all
    /// combinations of disk free threshold (above / equal / below), mode (preview vs execute),
    /// and process auto-exit authorization.
    public static func evaluate(
        diskFreePercent: Double,
        diskPolicy: DiskCleanupAutomationPolicy,
        processPolicy: BackgroundProcessAutomationPolicy,
        eligibleColdCacheCount: Int,
        eligibleOrphanCount: Int,
        previewOnly: Bool
    ) -> AutopilotPassDecision {
        let threshold = Double(diskPolicy.diskFreeThresholdPercent)
        let relation: DiskThresholdRelation
        if diskFreePercent > threshold {
            relation = .aboveThreshold
        } else if diskFreePercent == threshold {
            relation = .atThreshold
        } else {
            relation = .belowThreshold
        }

        let effectivePreviewOnly = previewOnly || diskPolicy.mode == .dryRunAlert
        let diskTriggered = relation != .aboveThreshold
        let processAuthorized = processPolicy.isExecutionAuthorized

        let willTrash = !effectivePreviewOnly && diskTriggered && eligibleColdCacheCount > 0
        let willExitOrphans = !effectivePreviewOnly && processAuthorized && eligibleOrphanCount > 0

        return AutopilotPassDecision(
            isPreviewOnly: effectivePreviewOnly,
            diskThresholdRelation: relation,
            diskPolicyTriggered: diskTriggered,
            willTrashColdCaches: willTrash,
            plannedColdCacheCount: willTrash ? max(0, eligibleColdCacheCount) : 0,
            processPolicyIndependentlyAuthorized: processAuthorized,
            willExitOrphanProcesses: willExitOrphans,
            plannedOrphanExitCount: willExitOrphans ? max(0, eligibleOrphanCount) : 0,
            allowForceKill: false
        )
    }
}

public struct AutomationPolicySnapshot: Codable, Equatable, Sendable {
    public var diskPolicy: DiskCleanupAutomationPolicy
    public var processPolicy: BackgroundProcessAutomationPolicy
    public var defaultThermalPreset: ProThermalPreset
    public var adeRuleDriftTolerance: Int

    public init(
        diskPolicy: DiskCleanupAutomationPolicy = DiskCleanupAutomationPolicy(),
        processPolicy: BackgroundProcessAutomationPolicy = BackgroundProcessAutomationPolicy(),
        defaultThermalPreset: ProThermalPreset = .strong,
        adeRuleDriftTolerance: Int = 5
    ) {
        self.diskPolicy = diskPolicy
        self.processPolicy = processPolicy
        self.defaultThermalPreset = defaultThermalPreset
        self.adeRuleDriftTolerance = min(
            ProTeamPolicyPack.adeDriftToleranceRange.upperBound,
            max(ProTeamPolicyPack.adeDriftToleranceRange.lowerBound, adeRuleDriftTolerance)
        )
    }
}

public struct PolicyFieldChange: Identifiable, Equatable, Sendable {
    public let id: String
    public let fieldName: String
    public let currentValue: String
    public let proposedValue: String

    public init(id: String, fieldName: String, currentValue: String, proposedValue: String) {
        self.id = id
        self.fieldName = fieldName
        self.currentValue = currentValue
        self.proposedValue = proposedValue
    }
}

public struct StagedTeamPolicyImport: Equatable, Sendable {
    public let pack: ProTeamPolicyPack
    public let proposedSnapshot: AutomationPolicySnapshot
    public let changes: [PolicyFieldChange]

    public init(
        pack: ProTeamPolicyPack,
        proposedSnapshot: AutomationPolicySnapshot,
        changes: [PolicyFieldChange]
    ) {
        self.pack = pack
        self.proposedSnapshot = proposedSnapshot
        self.changes = changes
    }
}

public enum AutomationDraftError: Error, LocalizedError, Equatable, Sendable {
    case proLicenseRequired
    case teamLicenseRequired(currentTier: ProLicenseTier)
    case noStagedTeamImport
    case staleLicenseRevokedPreview

    public var errorDescription: String? {
        switch self {
        case .proLicenseRequired:
            return "需要有效的 Pro 许可才能启用并保存自动化策略，当前更改仅停留在草稿预览。"
        case .teamLicenseRequired(let tier):
            return CoreText.format("当前许可等级（%@）不允许批量应用团队策略包，需要团队席位版。", "\(tier.rawValue)")
        case .noStagedTeamImport:
            return "没有已校验待确认的团队策略包。"
        case .staleLicenseRevokedPreview:
            return "许可状态已变化，已清空先前的预演动作，请重新核对后确认。"
        }
    }
}

/// Strictly isolates preview drafts, persisted effective policies, and staged team imports.
public struct AutomationPolicyDraftController: Equatable, Sendable {
    public private(set) var effective: AutomationPolicySnapshot
    public private(set) var draft: AutomationPolicySnapshot
    public private(set) var stagedTeamImport: StagedTeamPolicyImport?
    public private(set) var pendingPreviewActionCount: Int
    public private(set) var isProUnlocked: Bool
    public private(set) var licenseTier: ProLicenseTier

    public init(
        effective: AutomationPolicySnapshot = AutomationPolicySnapshot(),
        isProUnlocked: Bool = false,
        licenseTier: ProLicenseTier = .unlicensed
    ) {
        self.effective = effective
        self.draft = effective
        self.stagedTeamImport = nil
        self.pendingPreviewActionCount = 0
        self.isProUnlocked = isProUnlocked
        self.licenseTier = licenseTier
    }

    public var hasUnappliedDraftChanges: Bool {
        draft != effective
    }

    public var draftDiffs: [PolicyFieldChange] {
        Self.computeDiffs(current: effective, proposed: draft)
    }

    /// Updates only the temporary draft. Never mutates `effective` until explicitly confirmed.
    public mutating func updateDraft(_ transform: (inout AutomationPolicySnapshot) -> Void) {
        transform(&draft)
    }

    public mutating func recordPreviewActions(count: Int) {
        pendingPreviewActionCount = max(0, count)
    }

    /// Exits preview mode without changing the persisted effective configuration.
    public mutating func discardDraft() {
        draft = effective
        pendingPreviewActionCount = 0
    }

    /// Applies the current draft to `effective` only when a valid Pro license is active.
    public mutating func confirmApplyDraft() throws -> AutomationPolicySnapshot {
        guard isProUnlocked else {
            throw AutomationDraftError.proLicenseRequired
        }
        effective = draft
        pendingPreviewActionCount = 0
        return effective
    }

    /// Validates and stages a team policy pack for explicit diff review without mutating `effective`.
    /// Rejects non-team licenses (such as personal Pro or free tier) fail-closed.
    public mutating func stageTeamPolicyImport(_ pack: ProTeamPolicyPack) throws -> StagedTeamPolicyImport {
        guard isProUnlocked, licenseTier == .teamPack else {
            throw AutomationDraftError.teamLicenseRequired(currentTier: licenseTier)
        }
        try pack.validate()
        var proposed = effective
        proposed.diskPolicy.diskFreeThresholdPercent = pack.diskFreeThresholdPercent
        proposed.diskPolicy.coldBuildCacheRetentionDays = pack.coldBuildCacheRetentionDays
        proposed.processPolicy.gentleOrphanExitAuthorized = pack.orphanAgentAutoReapEnabled
        proposed.defaultThermalPreset = pack.defaultThermalPreset
        proposed.adeRuleDriftTolerance = pack.adeRuleDriftTolerance

        let diffs = Self.computeDiffs(current: effective, proposed: proposed)
        let staged = StagedTeamPolicyImport(pack: pack, proposedSnapshot: proposed, changes: diffs)
        self.stagedTeamImport = staged
        return staged
    }

    public mutating func cancelTeamPolicyImport() {
        stagedTeamImport = nil
    }

    public mutating func confirmStagedTeamImport() throws -> AutomationPolicySnapshot {
        guard isProUnlocked, licenseTier == .teamPack else {
            stagedTeamImport = nil
            throw AutomationDraftError.teamLicenseRequired(currentTier: licenseTier)
        }
        guard let staged = stagedTeamImport else {
            throw AutomationDraftError.noStagedTeamImport
        }
        effective = staged.proposedSnapshot
        draft = staged.proposedSnapshot
        stagedTeamImport = nil
        pendingPreviewActionCount = 0
        return effective
    }

    /// Reacts to any license transition by invalidating staged preview actions and disabling
    /// unattended execution when Pro entitlement is lost.
    public mutating func handleLicenseTransition(isProUnlocked newUnlocked: Bool, tier newTier: ProLicenseTier) {
        let changed = (newUnlocked != isProUnlocked) || (newTier != licenseTier)
        isProUnlocked = newUnlocked
        licenseTier = newTier
        if changed {
            pendingPreviewActionCount = 0
            if newTier != .teamPack {
                stagedTeamImport = nil
            }
            if !newUnlocked {
                effective.diskPolicy.enabled = false
                draft.diskPolicy.enabled = false
            }
        }
    }

    public static func computeDiffs(
        current: AutomationPolicySnapshot,
        proposed: AutomationPolicySnapshot
    ) -> [PolicyFieldChange] {
        var diffs: [PolicyFieldChange] = []
        if current.diskPolicy.enabled != proposed.diskPolicy.enabled {
            diffs.append(.init(
                id: "disk.enabled",
                fieldName: "自动巡航开关",
                currentValue: current.diskPolicy.enabled ? "已开启" : "已关闭",
                proposedValue: proposed.diskPolicy.enabled ? "已开启" : "已关闭"
            ))
        }
        if current.diskPolicy.mode != proposed.diskPolicy.mode {
            diffs.append(.init(
                id: "disk.mode",
                fieldName: "执行模式",
                currentValue: current.diskPolicy.mode.rawValue,
                proposedValue: proposed.diskPolicy.mode.rawValue
            ))
        }
        if current.diskPolicy.diskFreeThresholdPercent != proposed.diskPolicy.diskFreeThresholdPercent {
            diffs.append(.init(
                id: "disk.threshold",
                fieldName: "磁盘可用水位阈值",
                currentValue: "\(current.diskPolicy.diskFreeThresholdPercent)%",
                proposedValue: "\(proposed.diskPolicy.diskFreeThresholdPercent)%"
            ))
        }
        if current.diskPolicy.coldBuildCacheRetentionDays != proposed.diskPolicy.coldBuildCacheRetentionDays {
            diffs.append(.init(
                id: "disk.retention",
                fieldName: "冷构建缓存保留期",
                currentValue: CoreText.format("%@ 天", "\(current.diskPolicy.coldBuildCacheRetentionDays)"),
                proposedValue: CoreText.format("%@ 天", "\(proposed.diskPolicy.coldBuildCacheRetentionDays)")
            ))
        }
        if current.processPolicy.gentleOrphanExitAuthorized != proposed.processPolicy.gentleOrphanExitAuthorized {
            diffs.append(.init(
                id: "process.orphanExit",
                fieldName: "孤儿进程自动温和退出",
                currentValue: current.processPolicy.gentleOrphanExitAuthorized ? "已开启" : "已关闭",
                proposedValue: proposed.processPolicy.gentleOrphanExitAuthorized ? "已开启" : "已关闭"
            ))
        }
        if current.defaultThermalPreset != proposed.defaultThermalPreset {
            diffs.append(.init(
                id: "thermal.preset",
                fieldName: "默认温控预设",
                currentValue: current.defaultThermalPreset.rawValue,
                proposedValue: proposed.defaultThermalPreset.rawValue
            ))
        }
        if current.adeRuleDriftTolerance != proposed.adeRuleDriftTolerance {
            diffs.append(.init(
                id: "ade.drift",
                fieldName: "规则漂移容忍阈值",
                currentValue: "\(current.adeRuleDriftTolerance)",
                proposedValue: "\(proposed.adeRuleDriftTolerance)"
            ))
        }
        return diffs
    }
}

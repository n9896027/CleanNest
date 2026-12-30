import Darwin
import Foundation

// MARK: - Domains, Tiers & Execution Modes

public enum ProAutopilotDomain: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    // Tier 0 (silent safe domains when explicitly pre-authorized)
    case regenerableCache = "regenerable_cache"
    case deadMLXKVCache = "dead_mlx_kv_cache"
    case orphanModelBlob = "orphan_model_blob"
    case packageStoreOrphan = "package_store_orphan"
    case codeSignClone = "code_sign_clone"
    case orphanProcessTree = "orphan_process_tree"

    // Tier 1 (always requires native GUI confirmation)
    case dormantModelWeight = "dormant_model_weight"
    case containerVirtualDisk = "container_virtual_disk"
    case simulatorRuntime = "simulator_runtime"
    case orphanedAppSupport = "orphaned_app_support"
    case staleWorktree = "stale_worktree"
    case coldAgentSession = "cold_agent_session"
    case largeApplication = "large_application"
    case backgroundAppTurbo = "background_app_turbo"

    public var id: String { rawValue }

    public var defaultTier: ProAutopilotTier {
        switch self {
        case .regenerableCache, .deadMLXKVCache, .orphanModelBlob,
             .packageStoreOrphan, .codeSignClone, .orphanProcessTree:
            return .tier0Auto
        case .dormantModelWeight, .containerVirtualDisk, .simulatorRuntime,
             .orphanedAppSupport, .staleWorktree, .coldAgentSession,
             .largeApplication, .backgroundAppTurbo:
            return .tier1Confirm
        }
    }

    public var isTier0Eligible: Bool {
        defaultTier == .tier0Auto
    }

    public var defaultConsequence: ExecutionConsequenceKind {
        switch self {
        case .orphanProcessTree, .backgroundAppTurbo:
            return .sessionInterruption
        case .simulatorRuntime:
            return .reDownloadRequired
        default:
            return .moveToTrash
        }
    }

    public var displayName: String {
        switch self {
        case .regenerableCache: return "可再生系统与开发缓存"
        case .deadMLXKVCache: return "无主 MLX KV 缓存"
        case .orphanModelBlob: return "脱链孤儿模型分片"
        case .packageStoreOrphan: return "包管理器孤立死缓存"
        case .codeSignClone: return "系统签名临时克隆副本"
        case .orphanProcessTree: return "孤儿无头浏览器与僵尸 MCP 进程树"
        case .dormantModelWeight: return "休眠本地大模型权重"
        case .containerVirtualDisk: return "容器虚拟磁盘"
        case .simulatorRuntime: return "Xcode 模拟器运行时"
        case .orphanedAppSupport: return "已卸载应用残留数据包"
        case .staleWorktree: return "已结项 Git Worktree 构建缓存"
        case .coldAgentSession: return "AI 助手历史冷会话"
        case .largeApplication: return "大型应用程序"
        case .backgroundAppTurbo: return "闲置后台应用暂退"
        }
    }
}

public enum ProAutopilotTier: String, Codable, Equatable, Sendable {
    case tier0Auto = "tier0_auto"
    case tier1Confirm = "tier1_confirm"
}

public enum ProCandidateExecutionMode: String, Codable, Equatable, Sendable {
    case now
    case deferUntilUnlocked = "defer_until_unlocked"
}

public enum ProAutopilotCandidateTokenValidator {
    private static let pattern = #"^cand_[a-z0-9_]+_[0-9a-f]{24}$"#
    private static let regex = try! NSRegularExpression(pattern: pattern, options: [])

    public static func isValid(_ token: String) -> Bool {
        guard token.count >= 30, token.count <= 96 else { return false }
        let range = NSRange(token.startIndex..<token.endIndex, in: token)
        return regex.firstMatch(in: token, options: [], range: range) != nil
    }

    public static func sanitizeRationale(_ raw: String) -> String? {
        let stripped = CleanNestText.stripControlCharacters(raw[...], keepingNewlines: false)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard stripped.count >= 10, stripped.count <= 280 else {
            return nil
        }
        return stripped
    }

    public static func sanitizeGoalSummary(_ raw: String) -> String? {
        let stripped = CleanNestText.stripControlCharacters(raw[...], keepingNewlines: false)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard stripped.count >= 4, stripped.count <= 200 else {
            return nil
        }
        return stripped
    }
}

// MARK: - Candidate Discovery & Plan Contracts

public struct ProCandidateActiveLock: Codable, Equatable, Hashable, Sendable {
    public let processName: String
    public let processID: Int32?
    public let bundleIdentifier: String?
    public let openHandleCount: Int

    public init(
        processName: String,
        processID: Int32? = nil,
        bundleIdentifier: String? = nil,
        openHandleCount: Int = 1
    ) {
        self.processName = processName
        self.processID = processID
        self.bundleIdentifier = bundleIdentifier
        self.openHandleCount = max(1, openHandleCount)
    }
}

public struct ProDiscoveredCandidate: Codable, Equatable, Identifiable, Sendable {
    public let candidateToken: String
    public let domain: ProAutopilotDomain
    public let tier: ProAutopilotTier
    public let consequence: ExecutionConsequenceKind
    public let displayName: String
    public let displayLocation: String
    public let estimatedBytes: Int64
    public let activeLocks: [ProCandidateActiveLock]
    public let idleDays: Int?
    public let associatedProject: String?
    public let associatedModel: String?
    public let rebuildCost: String

    public var id: String { candidateToken }

    public init(
        candidateToken: String,
        domain: ProAutopilotDomain,
        tier: ProAutopilotTier,
        consequence: ExecutionConsequenceKind,
        displayName: String,
        displayLocation: String,
        estimatedBytes: Int64,
        activeLocks: [ProCandidateActiveLock] = [],
        idleDays: Int? = nil,
        associatedProject: String? = nil,
        associatedModel: String? = nil,
        rebuildCost: String
    ) {
        self.candidateToken = candidateToken
        self.domain = domain
        self.tier = tier
        self.consequence = consequence
        self.displayName = displayName
        self.displayLocation = displayLocation
        self.estimatedBytes = max(0, estimatedBytes)
        self.activeLocks = activeLocks
        self.idleDays = idleDays
        self.associatedProject = associatedProject
        self.associatedModel = associatedModel
        self.rebuildCost = rebuildCost
    }
}

public struct ProOptimizationActionInput: Codable, Equatable, Sendable {
    public let candidateToken: String
    public let executionMode: ProCandidateExecutionMode
    public let rationale: String

    public init(
        candidateToken: String,
        executionMode: ProCandidateExecutionMode = .now,
        rationale: String
    ) {
        self.candidateToken = candidateToken
        self.executionMode = executionMode
        self.rationale = rationale
    }
}

public struct APFSReconciliationReceipt: Codable, Equatable, Sendable {
    public let trashedAllocatedBytes: Int64
    public let immediateAPFSFreeDeltaBytes: Int64
    public let apfsPurgeableAndSnapshotsNote: String

    public init(
        trashedAllocatedBytes: Int64,
        immediateAPFSFreeDeltaBytes: Int64,
        apfsPurgeableAndSnapshotsNote: String
    ) {
        self.trashedAllocatedBytes = max(0, trashedAllocatedBytes)
        self.immediateAPFSFreeDeltaBytes = immediateAPFSFreeDeltaBytes
        self.apfsPurgeableAndSnapshotsNote = apfsPurgeableAndSnapshotsNote
    }
}

public enum ProActionExecutionStatus: String, Codable, Equatable, Sendable {
    case executedNow = "executed_now"
    case queuedUntilExit = "queued_until_exit"
    case pendingUserConfirmation = "pending_user_confirmation"
    case skippedLocked = "skipped_locked"
    case skippedProbeUnavailable = "skipped_probe_unavailable"
    case rejectedProtected = "rejected_protected"
    case rejectedStaleIdentity = "rejected_stale_identity"
    case rejectedInvalidToken = "rejected_invalid_token"
    case failed = "failed"
}

public struct ProActionExecutionOutcome: Codable, Equatable, Sendable {
    public let candidateToken: String
    public let domain: ProAutopilotDomain?
    public let displayName: String
    public let status: ProActionExecutionStatus
    public let bytesAffected: Int64
    public let deferredItemID: String?
    public let detail: String

    public init(
        candidateToken: String,
        domain: ProAutopilotDomain? = nil,
        displayName: String,
        status: ProActionExecutionStatus,
        bytesAffected: Int64 = 0,
        deferredItemID: String? = nil,
        detail: String
    ) {
        self.candidateToken = candidateToken
        self.domain = domain
        self.displayName = displayName
        self.status = status
        self.bytesAffected = max(0, bytesAffected)
        self.deferredItemID = deferredItemID
        self.detail = detail
    }
}

// MARK: - Pending GUI Approval Plan Contracts

public enum PendingAgentOptimizationPlanStatus: String, Codable, Equatable, Sendable {
    case pendingUserConfirmation = "pending_user_confirmation"
    case approved = "approved"
    case partiallyApproved = "partially_approved"
    case rejected = "rejected"
    case completed = "completed"
    case failed = "failed"
}

public struct PendingAgentOptimizationItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let candidateToken: String
    public let domain: ProAutopilotDomain
    public let consequence: ExecutionConsequenceKind
    public let displayName: String
    public let displayLocation: String
    public let targetPath: String?
    public let modelFamilyKey: String?
    public let associatedProject: String?
    public let containerEngineRawValue: String?
    public let estimatedBytes: Int64
    public let executionMode: ProCandidateExecutionMode
    public let rationale: String
    public let expectedDeviceID: UInt64?
    public let expectedInode: UInt64?
    public let expectedMtimeSeconds: Int64?
    public let expectedMtimeNanoseconds: Int64?
    public let activeLocks: [ProCandidateActiveLock]

    public init(
        id: String = UUID().uuidString,
        candidateToken: String,
        domain: ProAutopilotDomain,
        consequence: ExecutionConsequenceKind,
        displayName: String,
        displayLocation: String,
        targetPath: String?,
        modelFamilyKey: String? = nil,
        associatedProject: String? = nil,
        containerEngineRawValue: String? = nil,
        estimatedBytes: Int64,
        executionMode: ProCandidateExecutionMode,
        rationale: String,
        expectedDeviceID: UInt64? = nil,
        expectedInode: UInt64? = nil,
        expectedMtimeSeconds: Int64? = nil,
        expectedMtimeNanoseconds: Int64? = nil,
        activeLocks: [ProCandidateActiveLock] = []
    ) {
        self.id = id
        self.candidateToken = candidateToken
        self.domain = domain
        self.consequence = consequence
        self.displayName = displayName
        self.displayLocation = displayLocation
        self.targetPath = targetPath
        self.modelFamilyKey = modelFamilyKey
        self.associatedProject = associatedProject
        self.containerEngineRawValue = containerEngineRawValue
        self.estimatedBytes = max(0, estimatedBytes)
        self.executionMode = executionMode
        self.rationale = rationale
        self.expectedDeviceID = expectedDeviceID
        self.expectedInode = expectedInode
        self.expectedMtimeSeconds = expectedMtimeSeconds
        self.expectedMtimeNanoseconds = expectedMtimeNanoseconds
        self.activeLocks = activeLocks
    }
}

public struct PendingAgentOptimizationPlan: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let snapshotID: String
    public let goalSummary: String
    public let createdAt: Date
    public var updatedAt: Date
    public var status: PendingAgentOptimizationPlanStatus
    public var items: [PendingAgentOptimizationItem]
    public var executedOutcomes: [ProActionExecutionOutcome]
    public var transactionID: String?
    public var reconciliation: APFSReconciliationReceipt?
    public var deferredItemIDs: [String]
    public var diagnostic: String?

    public init(
        id: String = "plan_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))",
        snapshotID: String,
        goalSummary: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        status: PendingAgentOptimizationPlanStatus = .pendingUserConfirmation,
        items: [PendingAgentOptimizationItem],
        executedOutcomes: [ProActionExecutionOutcome] = [],
        transactionID: String? = nil,
        reconciliation: APFSReconciliationReceipt? = nil,
        deferredItemIDs: [String] = [],
        diagnostic: String? = nil
    ) {
        self.id = id
        self.snapshotID = snapshotID
        self.goalSummary = goalSummary
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.status = status
        self.items = items
        self.executedOutcomes = executedOutcomes
        self.transactionID = transactionID
        self.reconciliation = reconciliation
        self.deferredItemIDs = deferredItemIDs
        self.diagnostic = diagnostic
    }

    public var totalEstimatedBytes: Int64 {
        items.reduce(0) { $0 + max(0, $1.estimatedBytes) }
    }
}

// MARK: - Deferred Cleanup Queue Contracts

public enum DeferredCleanupItemStatus: String, Codable, Equatable, Sendable {
    case queued
    case completed
    case expired
    case staleIdentity = "stale_identity"
    case cancelled
    case failed
}

public struct DeferredCleanupQueueItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let transactionID: String
    public let planID: String?
    public let domain: ProAutopilotDomain
    public let path: String
    public let displayName: String
    public let modelFamilyKey: String?
    public let associatedProject: String?
    public let containerEngineRawValue: String?
    public let allocatedBytes: Int64
    public let expectedDeviceID: UInt64
    public let expectedInode: UInt64
    public let expectedMtimeSeconds: Int64
    public let expectedMtimeNanoseconds: Int64
    public let blockingProcessName: String?
    public var blockingPID: Int32?
    public let blockingBundleIdentifier: String?
    public let createdAt: Date
    public let expiresAt: Date
    public var status: DeferredCleanupItemStatus
    public var updatedAt: Date
    public var ledgerRecordID: String?
    public var errorDescription: String?

    public init(
        id: String = "defer_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))",
        transactionID: String,
        planID: String? = nil,
        domain: ProAutopilotDomain,
        path: String,
        displayName: String,
        modelFamilyKey: String? = nil,
        associatedProject: String? = nil,
        containerEngineRawValue: String? = nil,
        allocatedBytes: Int64,
        expectedDeviceID: UInt64,
        expectedInode: UInt64,
        expectedMtimeSeconds: Int64,
        expectedMtimeNanoseconds: Int64,
        blockingProcessName: String? = nil,
        blockingPID: Int32? = nil,
        blockingBundleIdentifier: String? = nil,
        createdAt: Date = Date(),
        ttlSeconds: TimeInterval = 7 * 86_400,
        status: DeferredCleanupItemStatus = .queued,
        updatedAt: Date = Date(),
        ledgerRecordID: String? = nil,
        errorDescription: String? = nil
    ) {
        self.id = id
        self.transactionID = transactionID
        self.planID = planID
        self.domain = domain
        self.path = URL(fileURLWithPath: path).standardizedFileURL.path
        self.displayName = displayName
        self.modelFamilyKey = modelFamilyKey
        self.associatedProject = associatedProject
        self.containerEngineRawValue = containerEngineRawValue
        self.allocatedBytes = max(0, allocatedBytes)
        self.expectedDeviceID = expectedDeviceID
        self.expectedInode = expectedInode
        self.expectedMtimeSeconds = expectedMtimeSeconds
        self.expectedMtimeNanoseconds = expectedMtimeNanoseconds
        self.blockingProcessName = blockingProcessName
        self.blockingPID = blockingPID
        self.blockingBundleIdentifier = blockingBundleIdentifier
        self.createdAt = createdAt
        self.expiresAt = createdAt.addingTimeInterval(max(60, ttlSeconds))
        self.status = status
        self.updatedAt = updatedAt
        self.ledgerRecordID = ledgerRecordID
        self.errorDescription = errorDescription
    }
}

public struct DeferredCleanupQueueSnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public var updatedAt: Date
    public var items: [DeferredCleanupQueueItem]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        updatedAt: Date = Date(),
        items: [DeferredCleanupQueueItem] = []
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.items = items
    }
}

// MARK: - Cross-AI Shared Local Protection & Preference Ledger

public struct ProPreferenceLedger: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public var updatedAt: Date
    public var protectedPathPrefixes: [String]
    public var protectedModelFamilies: [String]
    public var protectedGitRepoRoots: [String]
    public var retentionDaysByDomain: [String: Int]
    public var authorizedTier0Domains: [ProAutopilotDomain]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        updatedAt: Date = Date(),
        protectedPathPrefixes: [String] = [],
        protectedModelFamilies: [String] = [],
        protectedGitRepoRoots: [String] = [],
        retentionDaysByDomain: [String: Int] = [:],
        authorizedTier0Domains: [ProAutopilotDomain] = []
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.protectedPathPrefixes = Array(Set(protectedPathPrefixes.map { Self.canonicalPath($0) })).sorted()
        self.protectedModelFamilies = Array(Set(protectedModelFamilies.map { $0.lowercased() }.filter { !$0.isEmpty })).sorted()
        self.protectedGitRepoRoots = Array(Set(protectedGitRepoRoots.map { Self.canonicalPath($0) })).sorted()
        self.retentionDaysByDomain = retentionDaysByDomain
        self.authorizedTier0Domains = Array(Set(authorizedTier0Domains.filter(\.isTier0Eligible)))
            .sorted { $0.rawValue < $1.rawValue }
    }

    /// Lexical canonicalization with macOS `/private` system alias normalization.
    public static func lexicalCanonicalPath(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        let standardized = URL(fileURLWithPath: raw).standardizedFileURL.path
        return IdleStorageProbe.systemPath(standardized)
    }

    /// Resolves symlinks along the path (or along the longest existing ancestor when the leaf
    /// has already been deleted) and normalizes `/var`, `/tmp`, `/etc` to `/private/...`.
    public static func resolvedCanonicalPath(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        let standardizedURL = URL(fileURLWithPath: raw).standardizedFileURL
        var statBuf = stat()
        if standardizedURL.path.withCString({ Darwin.lstat($0, &statBuf) }) == 0 {
            let resolved = standardizedURL.resolvingSymlinksInPath().standardizedFileURL.path
            return IdleStorageProbe.systemPath(resolved)
        }
        // Fallback for non-existent/deleted leaf: walk up to the longest existing ancestor,
        // resolve its symlinks, then re-append the remaining relative components.
        var tailComponents: [String] = []
        var cursor = standardizedURL
        while cursor.path != "/" {
            let name = cursor.lastPathComponent
            let parent = cursor.deletingLastPathComponent().standardizedFileURL
            if parent.path == cursor.path { break }
            tailComponents.append(name)
            cursor = parent
            if cursor.path.withCString({ Darwin.lstat($0, &statBuf) }) == 0 {
                var rebuilt = cursor.resolvingSymlinksInPath().standardizedFileURL
                for component in tailComponents.reversed() {
                    rebuilt.appendPathComponent(component, isDirectory: false)
                }
                return IdleStorageProbe.systemPath(rebuilt.standardizedFileURL.path)
            }
        }
        return IdleStorageProbe.systemPath(standardizedURL.path)
    }

    /// Returns all normalized canonical path representations (lexical + symlink-resolved)
    /// so symlink aliases and `/var` <-> `/private/var` forms always compare equal.
    public static func equivalentCanonicalPaths(_ raw: String) -> Set<String> {
        guard !raw.isEmpty else { return [] }
        let lexical = lexicalCanonicalPath(raw)
        let resolved = resolvedCanonicalPath(raw)
        return Set([lexical, resolved].filter { !$0.isEmpty })
    }

    public static func canonicalPath(_ raw: String) -> String {
        resolvedCanonicalPath(raw)
    }

    public func isPathProtected(_ rawPath: String) -> Bool {
        let targetVariants = Self.equivalentCanonicalPaths(rawPath)
        guard !targetVariants.isEmpty else { return false }
        let allPrefixes = protectedPathPrefixes + protectedGitRepoRoots
        return allPrefixes.contains { prefix in
            let prefixVariants = Self.equivalentCanonicalPaths(prefix)
            for target in targetVariants {
                for p in prefixVariants where !p.isEmpty && p != "/" {
                    if target == p || target.hasPrefix(p + "/") {
                        return true
                    }
                }
            }
            return false
        }
    }

    public func isModelFamilyProtected(_ familyKey: String) -> Bool {
        let normalized = familyKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return protectedModelFamilies.contains(normalized)
    }

    public func isTier0DomainAuthorized(_ domain: ProAutopilotDomain) -> Bool {
        domain.isTier0Eligible && authorizedTier0Domains.contains(domain)
    }

    public func retentionDays(for domain: ProAutopilotDomain, defaultDays: Int) -> Int {
        max(defaultDays, retentionDaysByDomain[domain.rawValue] ?? defaultDays)
    }

    /// Monotonic-only preference tightening used by MCP `pro_manage_preferences`.
    public mutating func addPathShield(_ rawPath: String, now: Date = Date()) {
        let canonical = Self.canonicalPath(rawPath)
        guard !canonical.isEmpty, canonical != "/" else { return }
        if !protectedPathPrefixes.contains(canonical) {
            protectedPathPrefixes.append(canonical)
            protectedPathPrefixes.sort()
            updatedAt = now
        }
    }

    public mutating func addModelFamilyShield(_ familyKey: String, now: Date = Date()) {
        let normalized = familyKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        if !protectedModelFamilies.contains(normalized) {
            protectedModelFamilies.append(normalized)
            protectedModelFamilies.sort()
            updatedAt = now
        }
    }

    public mutating func addGitRepoShield(_ rawPath: String, now: Date = Date()) {
        let canonical = Self.canonicalPath(rawPath)
        guard !canonical.isEmpty, canonical != "/" else { return }
        if !protectedGitRepoRoots.contains(canonical) {
            protectedGitRepoRoots.append(canonical)
            protectedGitRepoRoots.sort()
            updatedAt = now
        }
    }

    /// Strictly monotonic: only raises retention days, never lowers an existing protection floor.
    @discardableResult
    public mutating func raiseRetentionDays(for domain: ProAutopilotDomain, to days: Int, now: Date = Date()) -> Bool {
        let clamped = min(365, max(1, days))
        let current = retentionDaysByDomain[domain.rawValue] ?? 0
        guard clamped > current else { return false }
        retentionDaysByDomain[domain.rawValue] = clamped
        updatedAt = now
        return true
    }

    /// Merges explicit `preferKeep` signals from `EvolutionMemory` in read-only memory view.
    public func mergingExplicitKeepSignals(from evolutionMemory: EvolutionMemory?) -> ProPreferenceLedger {
        guard let evolutionMemory else { return self }
        var copy = self
        for signal in evolutionMemory.cleanupSignals.values where signal.effectivePreference == .preferKeep {
            let trimmed = signal.id.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("/") {
                copy.addPathShield(trimmed, now: copy.updatedAt)
            }
        }
        return copy
    }
}

// MARK: - IPC Wire Protocol Contracts (Max Frame: 256 KiB)

public enum ProAutopilotIPCConstants {
    public static let maximumFrameBytes = 256 * 1_024
    public static let mcpBundleIdentifier = "com.zone.cleannest.mcp"
    public static let appBundleIdentifier = "com.zone.cleannest"
    public static let expectedTeamID = "NC33STD88A"
    public static let tokenTTLSeconds: TimeInterval = 15 * 60
}

public struct ProAutopilotIPCRequest: Codable, Equatable, Sendable {
    public let method: String
    public let arguments: [String: JSONValue]

    public init(method: String, arguments: [String: JSONValue] = [:]) {
        self.method = method
        self.arguments = arguments
    }
}

public struct ProAutopilotIPCResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let payload: JSONValue?
    public let errorCode: String?
    public let errorMessage: String?

    public init(
        ok: Bool,
        payload: JSONValue? = nil,
        errorCode: String? = nil,
        errorMessage: String? = nil
    ) {
        self.ok = ok
        self.payload = payload
        self.errorCode = errorCode
        self.errorMessage = errorMessage
    }

    public static func success(_ payload: JSONValue) -> Self {
        Self(ok: true, payload: payload)
    }

    public static func failure(code: String, message: String) -> Self {
        Self(ok: false, payload: nil, errorCode: code, errorMessage: message)
    }
}

public extension Notification.Name {
    static let cleanNestPendingOptimizationPlanDidChange = Notification.Name(
        "com.zone.cleannest.pendingOptimizationPlanDidChange"
    )
    static let cleanNestDeferredCleanupQueueDidChange = Notification.Name(
        "com.zone.cleannest.deferredCleanupQueueDidChange"
    )
    static let cleanNestProPreferenceLedgerDidChange = Notification.Name(
        "com.zone.cleannest.proPreferenceLedgerDidChange"
    )
}

import Foundation

/// Lifecycle phases separating read-only discovery, preview, confirmed plans,
/// protected exclusions, and per-item execution receipts.
public enum ExecutionLifecyclePhase: String, Codable, Equatable, Sendable {
    case scan
    case preview
    case confirmedPlan
    case protectedExclusion
    case receipt
}

/// Distinct operational consequences presented to users prior to execution.
public enum ExecutionConsequenceKind: String, CaseIterable, Codable, Hashable, Sendable {
    /// Files moved into Trash and restorable until Trash is emptied.
    case moveToTrash
    /// Files archived under an explicit assistant recovery point.
    case recoveryPointArchive
    /// Removed assets (e.g., simulator runtimes, container layers, model tags) that require re-download.
    case reDownloadRequired
    /// External CLI or irreversible command that cannot be undone automatically.
    case irreversibleNativeCommand
    /// Process termination, app quit/reopen, or session restart (never counted as reclaimed disk space).
    case sessionInterruption
    /// Local client config or symlink update performed inside the desktop app.
    case localConfigurationChange

    public var isAutomaticallyRestorable: Bool {
        switch self {
        case .moveToTrash, .recoveryPointArchive:
            return true
        case .reDownloadRequired, .irreversibleNativeCommand, .sessionInterruption, .localConfigurationChange:
            return false
        }
    }

    public var countsTowardReclaimedDiskSpace: Bool {
        switch self {
        case .sessionInterruption, .localConfigurationChange:
            return false
        case .moveToTrash, .recoveryPointArchive, .reDownloadRequired, .irreversibleNativeCommand:
            return true
        }
    }
}

public enum ExecutionProtectionReason: String, Codable, Hashable, Sendable {
    case activeLock
    case managedService
    case sharedDependency
    case systemProtected
    case outsideConfirmedSnapshot
    case licenseInsufficient
    case policyDisallowed
    case staleIdentity
    case externalToolFailed
}

public struct ExecutionTargetDescriptor: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let sourceDomain: String
    public let path: String?
    public let consequence: ExecutionConsequenceKind
    public let estimatedBytes: Int64
    public let recoveryPromise: String
    public let orderingPriority: Int

    public init(
        id: String,
        displayName: String,
        sourceDomain: String,
        path: String? = nil,
        consequence: ExecutionConsequenceKind,
        estimatedBytes: Int64 = 0,
        recoveryPromise: String,
        orderingPriority: Int = 0
    ) {
        self.id = id
        self.displayName = displayName
        self.sourceDomain = sourceDomain
        self.path = path
        self.consequence = consequence
        self.estimatedBytes = consequence.countsTowardReclaimedDiskSpace ? max(0, estimatedBytes) : 0
        self.recoveryPromise = recoveryPromise
        self.orderingPriority = orderingPriority
    }
}

public struct ProtectedExecutionExclusion: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let reason: ExecutionProtectionReason
    public let detail: String

    public init(id: String, displayName: String, reason: ExecutionProtectionReason, detail: String) {
        self.id = id
        self.displayName = displayName
        self.reason = reason
        self.detail = detail
    }
}

public struct ExecutionConsequenceSummary: Equatable, Sendable {
    public let consequence: ExecutionConsequenceKind
    public let itemCount: Int
    public let estimatedBytes: Int64
    public let isAutomaticallyRestorable: Bool

    public init(
        consequence: ExecutionConsequenceKind,
        itemCount: Int,
        estimatedBytes: Int64,
        isAutomaticallyRestorable: Bool
    ) {
        self.consequence = consequence
        self.itemCount = max(0, itemCount)
        self.estimatedBytes = max(0, estimatedBytes)
        self.isAutomaticallyRestorable = isAutomaticallyRestorable
    }
}

public enum ExecutionPlanGuardError: Error, LocalizedError, Equatable, Sendable {
    case emptyConfirmedRequest
    case planExpired
    case targetOutsideConfirmedSnapshot(String)
    case protectedTargetRejected(id: String, reason: ExecutionProtectionReason)
    case mixedRecoveryPromisesInSingleConfirmation([ExecutionConsequenceKind])
    case uninstallOrderingViolated

    public var errorDescription: String? {
        switch self {
        case .emptyConfirmedRequest:
            return "未选择任何可执行目标，本次未执行任何更改。"
        case .planExpired:
            return "该确认计划已过期，请重新扫描并复核后再执行。"
        case .targetOutsideConfirmedSnapshot(let id):
            return CoreText.format("目标 %@ 不在已确认快照内，已中止执行。", "\(id)")
        case .protectedTargetRejected(let id, let reason):
            return CoreText.format("受保护目标 %@（%@）不允许进入执行层，已中止执行。", "\(id)", "\(reason.rawValue)")
        case .mixedRecoveryPromisesInSingleConfirmation:
            return "单次确认仅允许包含单一恢复承诺，请分步复核不同后果的操作。"
        case .uninstallOrderingViolated:
            return "应用卸载必须先处理应用本体再处理关联文件，已中止执行。"
        }
    }
}

/// Immutable snapshot of targets approved by the user for execution.
/// Fail-closed invariant: any target outside `targets` or inside `protectedExclusions`
/// aborts the execution request immediately.
public struct ConfirmedExecutionPlan: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let confirmedSnapshotID: String
    public let createdAt: Date
    public let expiresAt: Date?
    public let targets: [ExecutionTargetDescriptor]
    public let protectedExclusions: [ProtectedExecutionExclusion]
    public let allowsMixedConsequences: Bool

    public init(
        id: String = UUID().uuidString,
        confirmedSnapshotID: String,
        createdAt: Date = Date(),
        expiresAt: Date? = nil,
        targets: [ExecutionTargetDescriptor],
        protectedExclusions: [ProtectedExecutionExclusion] = [],
        allowsMixedConsequences: Bool = true
    ) {
        self.id = id
        self.confirmedSnapshotID = confirmedSnapshotID
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.targets = targets
        self.protectedExclusions = protectedExclusions
        self.allowsMixedConsequences = allowsMixedConsequences
    }

    public var totalEstimatedReclaimBytes: Int64 {
        targets.reduce(Int64(0)) { partial, item in
            partial + (item.consequence.countsTowardReclaimedDiskSpace ? item.estimatedBytes : 0)
        }
    }

    public var distinctConsequences: [ExecutionConsequenceKind] {
        var ordered: [ExecutionConsequenceKind] = []
        for target in targets where !ordered.contains(target.consequence) {
            ordered.append(target.consequence)
        }
        return ordered
    }

    public var canClaimAllItemsRestorable: Bool {
        !targets.isEmpty && targets.allSatisfy { $0.consequence.isAutomaticallyRestorable }
    }

    public var consequenceSummaries: [ExecutionConsequenceSummary] {
        distinctConsequences.map { kind in
            let subset = targets.filter { $0.consequence == kind }
            let bytes = subset.reduce(Int64(0)) { $0 + $1.estimatedBytes }
            return ExecutionConsequenceSummary(
                consequence: kind,
                itemCount: subset.count,
                estimatedBytes: bytes,
                isAutomaticallyRestorable: kind.isAutomaticallyRestorable
            )
        }
    }

    /// Validates an execution request against the frozen confirmed plan.
    /// Returns an empty list on cancellation (`confirmed == false`) without erroring.
    public func authorizeExecution(
        requestedTargetIDs: [String],
        confirmed: Bool,
        now: Date = Date()
    ) throws -> [ExecutionTargetDescriptor] {
        guard confirmed else {
            return []
        }
        guard !requestedTargetIDs.isEmpty else {
            throw ExecutionPlanGuardError.emptyConfirmedRequest
        }
        if let expiresAt, now > expiresAt {
            throw ExecutionPlanGuardError.planExpired
        }

        let protectedByID = Dictionary(uniqueKeysWithValues: protectedExclusions.map { ($0.id, $0) })
        let targetsByID = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0) })

        var resolved: [ExecutionTargetDescriptor] = []
        var seen = Set<String>()
        for id in requestedTargetIDs {
            if let protected = protectedByID[id] {
                throw ExecutionPlanGuardError.protectedTargetRejected(id: id, reason: protected.reason)
            }
            guard let target = targetsByID[id] else {
                throw ExecutionPlanGuardError.targetOutsideConfirmedSnapshot(id)
            }
            if seen.insert(id).inserted {
                resolved.append(target)
            }
        }

        if !allowsMixedConsequences {
            let kinds = Set(resolved.map(\.consequence))
            if kinds.count > 1 {
                throw ExecutionPlanGuardError.mixedRecoveryPromisesInSingleConfirmation(Array(kinds))
            }
        }

        return resolved
    }
}

/// Enforces that application uninstall plans always trash the application bundle
/// before private related files, while excluding shared/system-protected items.
public enum AppUninstallOrderingGuard {
    public enum TargetRole: String, Codable, Equatable, Sendable {
        case applicationBundle
        case privateRelatedFile
        case sharedDependency
        case systemProtected
    }

    public struct UninstallCandidate: Identifiable, Equatable, Sendable {
        public let id: String
        public let displayName: String
        public let path: String
        public let role: TargetRole
        public let allocatedBytes: Int64

        public init(
            id: String,
            displayName: String,
            path: String,
            role: TargetRole,
            allocatedBytes: Int64
        ) {
            self.id = id
            self.displayName = displayName
            self.path = path
            self.role = role
            self.allocatedBytes = max(0, allocatedBytes)
        }
    }

    public static func buildOrderedPlan(
        confirmedSnapshotID: String,
        candidates: [UninstallCandidate],
        now: Date = Date()
    ) throws -> ConfirmedExecutionPlan {
        var bundles: [ExecutionTargetDescriptor] = []
        var relatedFiles: [ExecutionTargetDescriptor] = []
        var protected: [ProtectedExecutionExclusion] = []

        for item in candidates {
            switch item.role {
            case .applicationBundle:
                bundles.append(
                    ExecutionTargetDescriptor(
                        id: item.id,
                        displayName: item.displayName,
                        sourceDomain: "applications",
                        path: item.path,
                        consequence: .moveToTrash,
                        estimatedBytes: item.allocatedBytes,
                        recoveryPromise: "移入废纸篓，清空前可原位放回",
                        orderingPriority: 0
                    )
                )
            case .privateRelatedFile:
                relatedFiles.append(
                    ExecutionTargetDescriptor(
                        id: item.id,
                        displayName: item.displayName,
                        sourceDomain: "applications",
                        path: item.path,
                        consequence: .moveToTrash,
                        estimatedBytes: item.allocatedBytes,
                        recoveryPromise: "移入废纸篓，清空前可原位放回",
                        orderingPriority: 1
                    )
                )
            case .sharedDependency:
                protected.append(
                    ProtectedExecutionExclusion(
                        id: item.id,
                        displayName: item.displayName,
                        reason: .sharedDependency,
                        detail: "由多个应用共享，默认保留不随卸载删除。"
                    )
                )
            case .systemProtected:
                protected.append(
                    ProtectedExecutionExclusion(
                        id: item.id,
                        displayName: item.displayName,
                        reason: .systemProtected,
                        detail: "受系统保护，禁止自动移除。"
                    )
                )
            }
        }

        guard !bundles.isEmpty || relatedFiles.isEmpty else {
            throw ExecutionPlanGuardError.uninstallOrderingViolated
        }

        return ConfirmedExecutionPlan(
            confirmedSnapshotID: confirmedSnapshotID,
            createdAt: now,
            targets: bundles + relatedFiles,
            protectedExclusions: protected,
            allowsMixedConsequences: false
        )
    }

    public static func validateBundleFirstOrder(_ targets: [ExecutionTargetDescriptor]) -> Bool {
        var sawRelated = false
        for target in targets {
            if target.orderingPriority > 0 {
                sawRelated = true
            } else if sawRelated {
                return false
            }
        }
        return true
    }
}

/// Unified outcome classification shared across list rows, status banners, notifications,
/// and persisted history ledgers.
public enum ExecutionBatchStatus: String, Codable, Equatable, Sendable {
    case completed
    case partial
    case notExecuted
    case failed
    case needsVerification
}

public enum ExecutionItemState: String, Codable, Equatable, Sendable {
    case succeeded
    case skipped
    case failed
    case indeterminate
    case cancelled
}

public struct ExecutionItemReceipt: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let targetID: String
    public let displayName: String
    public let consequence: ExecutionConsequenceKind
    public let state: ExecutionItemState
    public let processedBytes: Int64
    public let reason: String?
    public let externalToolFailure: Bool

    public init(
        id: String = UUID().uuidString,
        targetID: String,
        displayName: String,
        consequence: ExecutionConsequenceKind,
        state: ExecutionItemState,
        processedBytes: Int64 = 0,
        reason: String? = nil,
        externalToolFailure: Bool = false
    ) {
        self.id = id
        self.targetID = targetID
        self.displayName = displayName
        self.consequence = consequence
        self.state = state
        self.processedBytes = consequence.countsTowardReclaimedDiskSpace ? max(0, processedBytes) : 0
        self.reason = reason
        self.externalToolFailure = externalToolFailure
    }
}

public struct ExecutionRetryPlan: Equatable, Sendable {
    public let retryableTargetIDs: [String]
    public let indeterminateTargetIDs: [String]
    public let requiresVerificationBeforeRetry: Bool

    public var canRetryImmediately: Bool {
        !requiresVerificationBeforeRetry && !retryableTargetIDs.isEmpty
    }

    public init(
        retryableTargetIDs: [String],
        indeterminateTargetIDs: [String],
        requiresVerificationBeforeRetry: Bool
    ) {
        self.retryableTargetIDs = retryableTargetIDs
        self.indeterminateTargetIDs = indeterminateTargetIDs
        self.requiresVerificationBeforeRetry = requiresVerificationBeforeRetry
    }
}

/// Canonical per-item execution receipt guaranteeing a single denominator and status
/// across UI lists, banners/notifications, and persisted audit ledgers.
public struct ExecutionBatchReceipt: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let operationID: String
    public let planID: String?
    public let recordedAt: Date
    public let items: [ExecutionItemReceipt]
    public let ledgerPersisted: Bool

    public init(
        id: String = UUID().uuidString,
        operationID: String = UUID().uuidString,
        planID: String? = nil,
        recordedAt: Date = Date(),
        items: [ExecutionItemReceipt],
        ledgerPersisted: Bool = true
    ) {
        self.id = id
        self.operationID = operationID
        self.planID = planID
        self.recordedAt = recordedAt
        self.items = items
        self.ledgerPersisted = ledgerPersisted
    }

    public var totalPlannedCount: Int { items.count }
    public var succeededCount: Int { items.filter { $0.state == .succeeded }.count }
    public var skippedCount: Int { items.filter { $0.state == .skipped }.count }
    public var failedCount: Int { items.filter { $0.state == .failed }.count }
    public var indeterminateCount: Int { items.filter { $0.state == .indeterminate }.count }
    public var cancelledCount: Int { items.filter { $0.state == .cancelled }.count }

    public var externalToolFailures: [ExecutionItemReceipt] {
        items.filter { $0.externalToolFailure && $0.state != .succeeded }
    }

    public var status: ExecutionBatchStatus {
        guard !items.isEmpty else { return .notExecuted }
        if cancelledCount == items.count || (succeededCount == 0 && failedCount == 0 && indeterminateCount == 0) {
            return .notExecuted
        }
        if indeterminateCount > 0 && succeededCount == 0 && failedCount == 0 {
            return .needsVerification
        }
        if succeededCount == items.count {
            return .completed
        }
        if succeededCount > 0 {
            return .partial
        }
        if indeterminateCount > 0 {
            return .needsVerification
        }
        return .failed
    }

    public var activityOutcome: ActivityEntry.Outcome {
        switch status {
        case .completed: return .success
        case .partial, .needsVerification: return .partial
        case .notExecuted, .failed: return .failed
        }
    }

    /// Computes a safe retry subset: never reruns succeeded items, blocks blind reruns
    /// when indeterminate items exist, and intersects failures with freshly revalidated IDs.
    public func retryPlan(revalidatedEligibleIDs: Set<String>) -> ExecutionRetryPlan {
        let indeterminate = items.filter { $0.state == .indeterminate }.map(\.targetID)
        let failedStillEligible = items
            .filter { $0.state == .failed && revalidatedEligibleIDs.contains($0.targetID) }
            .map(\.targetID)
        return ExecutionRetryPlan(
            retryableTargetIDs: failedStillEligible,
            indeterminateTargetIDs: indeterminate,
            requiresVerificationBeforeRetry: !indeterminate.isEmpty
        )
    }

    /// Read-only backward-compatible projection from legacy `CleanupExecutionRecord`.
    public init(from legacyRecord: CleanupExecutionRecord, ledgerPersisted: Bool = true) {
        let mappedItems = legacyRecord.items.map { item -> ExecutionItemReceipt in
            let state: ExecutionItemState
            switch item.status {
            case .movedToTrash, .restored:
                state = .succeeded
            case .failed, .restoreFailed:
                state = .failed
            case .indeterminate, .pending:
                state = .indeterminate
            }
            return ExecutionItemReceipt(
                id: item.id,
                targetID: item.candidateID,
                displayName: item.name,
                consequence: .moveToTrash,
                state: state,
                processedBytes: state == .succeeded ? item.candidateAllocatedBytes : 0,
                reason: item.errorDescription
            )
        }
        self.init(
            id: legacyRecord.id,
            operationID: legacyRecord.id,
            planID: nil,
            recordedAt: legacyRecord.completedAt ?? legacyRecord.startedAt,
            items: mappedItems,
            ledgerPersisted: ledgerPersisted
        )
    }
}

/// Strictly separates system suggestions from explicit user selection.
/// Invariant: once a user clears their selection, subsequent refreshes keep the selection empty.
public struct SelectionDraftController<ID: Hashable & Sendable>: Equatable, Sendable {
    public private(set) var suggestedIDs: Set<ID> = []
    public private(set) var selectedIDs: Set<ID> = []
    public private(set) var userExplicitlyCleared: Bool = false

    public init(
        suggestedIDs: Set<ID> = [],
        selectedIDs: Set<ID> = [],
        userExplicitlyCleared: Bool = false
    ) {
        self.suggestedIDs = suggestedIDs
        self.selectedIDs = selectedIDs
        self.userExplicitlyCleared = userExplicitlyCleared
    }

    /// Updates available and suggested IDs after a refresh without ever auto-selecting
    /// on behalf of the user or overriding an explicit clear.
    public mutating func reconcileRefresh(validIDs: Set<ID>, suggestedIDs newSuggestions: Set<ID>) {
        suggestedIDs = newSuggestions.intersection(validIDs)
        selectedIDs = selectedIDs.intersection(validIDs)
    }

    public mutating func setSelected(_ id: ID, isSelected: Bool, validIDs: Set<ID>) {
        guard validIDs.contains(id) else { return }
        if isSelected {
            selectedIDs.insert(id)
            userExplicitlyCleared = false
        } else {
            selectedIDs.remove(id)
            if selectedIDs.isEmpty {
                userExplicitlyCleared = true
            }
        }
    }

    public mutating func applySuggestions() {
        selectedIDs = suggestedIDs
        userExplicitlyCleared = false
    }

    public mutating func clearSelection() {
        selectedIDs.removeAll()
        userExplicitlyCleared = true
    }
}

/// Explicit replay boundary for session-acceleration restores:
/// only eligible quit apps can be reopened, never open documents or running processes,
/// and one-click restore is prohibited whenever journal persistence failed.
public struct SessionReplayBoundary: Equatable, Sendable {
    public let reopensEligibleApplicationsOnly: Bool
    public let restoresOpenDocuments: Bool
    public let restoresTerminatedProcesses: Bool
    public let journalPersisted: Bool
    public let recordedApplicationBundleIDs: [String]

    public var canPromiseOneClickRestore: Bool {
        journalPersisted && !recordedApplicationBundleIDs.isEmpty
    }

    public init(
        journalPersisted: Bool,
        recordedApplicationBundleIDs: [String]
    ) {
        self.reopensEligibleApplicationsOnly = true
        self.restoresOpenDocuments = false
        self.restoresTerminatedProcesses = false
        self.journalPersisted = journalPersisted
        self.recordedApplicationBundleIDs = recordedApplicationBundleIDs
    }
}

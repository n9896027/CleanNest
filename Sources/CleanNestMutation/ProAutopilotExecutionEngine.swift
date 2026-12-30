import CleanNestCore
import CryptoKit
import Darwin
import Foundation
import Security

// MARK: - Internal Token-Bound Candidate Descriptor (Broker-Private)

public struct ProProcessBindingIdentity: Equatable, Sendable {
    public let pid: Int32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let uid: UInt32
    public let executableSHA256: String

    public init(
        pid: Int32,
        startSeconds: UInt64,
        startMicroseconds: UInt64,
        uid: UInt32,
        executableSHA256: String
    ) {
        self.pid = pid
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.uid = uid
        self.executableSHA256 = executableSHA256
    }
}

public struct ProInternalCandidateRecord: Sendable {
    public let domain: ProAutopilotDomain
    public let tier: ProAutopilotTier
    public let consequence: ExecutionConsequenceKind
    public let displayName: String
    public let displayLocation: String
    public let targetPath: String?
    public let modelFamilyKey: String?
    public let estimatedBytes: Int64
    public let activeLocks: [ProCandidateActiveLock]
    public let idleDays: Int?
    public let associatedProject: String?
    public let associatedModel: String?
    public let rebuildCost: String
    public let fileIdentity: CleanupExecutionIdentity?
    public let processIdentity: ProProcessBindingIdentity?

    public init(
        domain: ProAutopilotDomain,
        tier: ProAutopilotTier? = nil,
        consequence: ExecutionConsequenceKind? = nil,
        displayName: String,
        displayLocation: String,
        targetPath: String? = nil,
        modelFamilyKey: String? = nil,
        estimatedBytes: Int64,
        activeLocks: [ProCandidateActiveLock] = [],
        idleDays: Int? = nil,
        associatedProject: String? = nil,
        associatedModel: String? = nil,
        rebuildCost: String,
        fileIdentity: CleanupExecutionIdentity? = nil,
        processIdentity: ProProcessBindingIdentity? = nil
    ) {
        self.domain = domain
        self.tier = tier ?? domain.defaultTier
        self.consequence = consequence ?? domain.defaultConsequence
        self.displayName = displayName
        self.displayLocation = displayLocation
        self.targetPath = targetPath.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        self.modelFamilyKey = modelFamilyKey
        self.estimatedBytes = max(0, estimatedBytes)
        self.activeLocks = activeLocks
        self.idleDays = idleDays
        self.associatedProject = associatedProject
        self.associatedModel = associatedModel
        self.rebuildCost = rebuildCost
        self.fileIdentity = fileIdentity
        self.processIdentity = processIdentity
    }
}

// MARK: - Pending Optimization Plan Store (0600 O_NOFOLLOW)

public final class PendingAgentOptimizationPlanStore: @unchecked Sendable {
    public let storageURL: URL
    private let lock = NSLock()
    private var plans: [PendingAgentOptimizationPlan]

    public init(storageURL: URL = CleanNestDataPaths.pendingAgentOptimizationPlans()) {
        self.storageURL = storageURL.standardizedFileURL
        self.plans = Self.loadFromDisk(at: storageURL.standardizedFileURL)
    }

    public func allPlans() -> [PendingAgentOptimizationPlan] {
        lock.lock()
        defer { lock.unlock() }
        return plans
    }

    public func pendingPlans() -> [PendingAgentOptimizationPlan] {
        lock.lock()
        defer { lock.unlock() }
        return plans.filter { $0.status == .pendingUserConfirmation }
    }

    public func plan(id: String) -> PendingAgentOptimizationPlan? {
        lock.lock()
        defer { lock.unlock() }
        return plans.first { $0.id == id }
    }

    public func plan(transactionID: String) -> PendingAgentOptimizationPlan? {
        lock.lock()
        defer { lock.unlock() }
        return plans.first { $0.transactionID == transactionID }
    }

    public func upsert(_ plan: PendingAgentOptimizationPlan) {
        lock.lock()
        if let idx = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[idx] = plan
        } else {
            plans.insert(plan, at: 0)
            if plans.count > 100 {
                plans = Array(plans.prefix(100))
            }
        }
        let snapshot = plans
        lock.unlock()
        Self.saveToDisk(snapshot, at: storageURL)
        NotificationCenter.default.post(name: .cleanNestPendingOptimizationPlanDidChange, object: nil)
    }

    private static func loadFromDisk(at url: URL) -> [PendingAgentOptimizationPlan] {
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: url, maxBytes: 1_048_576) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([PendingAgentOptimizationPlan].self, from: data)) ?? []
    }

    private static func saveToDisk(_ plans: [PendingAgentOptimizationPlan], at url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(plans) else { return }
        try? ProSecureFileIO.atomicWrite0600(data: data, to: url)
    }
}

// MARK: - Two-Stage Tokenized Pro Autopilot Execution Engine

/// Single-process mutation engine hosted exclusively inside `CleanNest.app`.
/// Issues ephemeral HMAC-SHA256 `candidate_token`s (15 min TTL, one-time replay protection)
/// and enforces the 5 fail-closed safety gates before any mutation leaves its path.
public final class ProAutopilotExecutionEngine: @unchecked Sendable {
    public typealias CandidateDiscoveryProvider = @Sendable (_ domains: Set<ProAutopilotDomain>?, _ fresh: Bool) async -> [ProInternalCandidateRecord]
    public typealias OpenFilesProvider = @Sendable () async -> [String]
    public typealias TrashExecutor = @Sendable (URL) async -> TrashOutcome
    public typealias GentleProcessTerminator = @Sendable (ProProcessBindingIdentity) -> Bool
    public typealias LiveProcessIdentityProbe = @Sendable (Int32) -> ProProcessBindingIdentity?
    public typealias FreeDiskBytesProvider = @Sendable () -> Int64
    public typealias ClockProvider = @Sendable () -> Date

    private struct IssuedTokenRecord {
        let token: String
        let snapshotID: String
        let issuedAt: Date
        let expiresAt: Date
        let candidate: ProInternalCandidateRecord
    }

    public let homeDirectory: URL
    public let ledgerURL: URL
    public let licenseGate: ProLicenseGate
    public let preferenceStore: ProPreferenceLedgerStore
    public let deferredQueue: DeferredCleanupQueueService
    public let planStore: PendingAgentOptimizationPlanStore
    public let turboCoordinator: LLMTurboCoordinator

    private let signingKey: SymmetricKey
    private let discoveryProvider: CandidateDiscoveryProvider
    private let openFilesProvider: OpenFilesProvider
    private let trashExecutor: TrashExecutor
    private let gentleTerminator: GentleProcessTerminator
    private let liveProcessProbe: LiveProcessIdentityProbe
    private let freeDiskBytesProvider: FreeDiskBytesProvider
    private let clock: ClockProvider
    private let lock = NSLock()
    private var tokensByValue: [String: IssuedTokenRecord] = [:]
    private var consumedTokens: Set<String> = []
    private var latestSnapshotID: String?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        ledgerURL: URL = CleanNestDataPaths.cleanupExecutionLedger(),
        licenseGate: ProLicenseGate = ProLicenseGate(),
        preferenceStore: ProPreferenceLedgerStore = ProPreferenceLedgerStore(),
        deferredQueue: DeferredCleanupQueueService? = nil,
        planStore: PendingAgentOptimizationPlanStore = PendingAgentOptimizationPlanStore(),
        turboCoordinator: LLMTurboCoordinator = LLMTurboCoordinator(),
        discoveryProvider: CandidateDiscoveryProvider? = nil,
        openFilesProvider: OpenFilesProvider? = nil,
        trashExecutor: TrashExecutor? = nil,
        gentleTerminator: GentleProcessTerminator? = nil,
        liveProcessProbe: LiveProcessIdentityProbe? = nil,
        freeDiskBytesProvider: FreeDiskBytesProvider? = nil,
        clock: @escaping ClockProvider = { Date() }
    ) {
        let stdHome = homeDirectory.standardizedFileURL
        self.homeDirectory = stdHome
        self.ledgerURL = ledgerURL.standardizedFileURL
        self.licenseGate = licenseGate
        self.preferenceStore = preferenceStore
        self.planStore = planStore
        self.turboCoordinator = turboCoordinator
        self.openFilesProvider = openFilesProvider ?? {
            await IdleStorageProbe.openPaths() ?? []
        }
        self.trashExecutor = trashExecutor ?? { url in
            let service = TrashService(
                policy: SafePathPolicy(homeDirectory: stdHome),
                applicationRecycler: { _ in nil }
            )
            if let outcome = await service.trashCleanupTargets([url]).first {
                return outcome
            }
            return TrashOutcome(source: url, trashedURL: nil, errorDescription: "未能移动目标至废纸篓。")
        }
        self.deferredQueue = deferredQueue ?? DeferredCleanupQueueService(
            ledgerURL: ledgerURL,
            homeDirectory: stdHome,
            openFilesProvider: self.openFilesProvider,
            trashExecutor: self.trashExecutor
        )
        self.gentleTerminator = gentleTerminator ?? { identity in
            // Strictly SIGTERM only (`allowForceKill == false`).
            guard identity.pid > 1, identity.uid == getuid() else { return false }
            return Darwin.kill(identity.pid, SIGTERM) == 0
        }
        self.liveProcessProbe = liveProcessProbe ?? { pid in
            Self.defaultLiveProcessIdentity(pid: pid)
        }
        self.freeDiskBytesProvider = freeDiskBytesProvider ?? {
            DiskVolumeSnapshot.capture(for: URL(fileURLWithPath: "/", isDirectory: true))?.availableBytes ?? 0
        }
        self.clock = clock
        self.signingKey = Self.generateRandomSigningKey()
        self.discoveryProvider = discoveryProvider ?? { domains, _ in
            await Self.defaultDiscoverCandidates(homeDirectory: stdHome, domains: domains)
        }
    }

    // MARK: - IPC Request Dispatch

    public func handle(_ request: ProAutopilotIPCRequest) async -> ProAutopilotIPCResponse {
        switch request.method {
        case "cleannest.pro_discover_candidates":
            return await handleDiscoverCandidates(request.arguments)
        case "cleannest.pro_submit_plan":
            return await handleSubmitPlan(request.arguments)
        case "cleannest.pro_plan_status":
            return handlePlanStatus(request.arguments)
        case "cleannest.pro_undo_transaction":
            return await handleUndoTransaction(request.arguments)
        case "cleannest.pro_manage_preferences":
            return handleManagePreferences(request.arguments)
        default:
            return .failure(code: "unknown_method", message: "Unsupported Pro IPC method")
        }
    }

    // MARK: - 1. cleannest.pro_discover_candidates

    private func handleDiscoverCandidates(_ arguments: [String: JSONValue]) async -> ProAutopilotIPCResponse {
        let now = clock()
        let fresh = arguments["fresh"]?.boolValue ?? false
        let limit = arguments["limit"]?.numberValue.flatMap(Int.init(exactly:)) ?? 50
        let requestedDomains: Set<ProAutopilotDomain>?
        if case .array(let arr) = arguments["domains"] {
            requestedDomains = Set(arr.compactMap { $0.stringValue.flatMap(ProAutopilotDomain.init(rawValue:)) })
        } else {
            requestedDomains = nil
        }

        let ledger = preferenceStore.load(mergingEvolutionMemory: true)
        let rawCandidates = await discoveryProvider(requestedDomains, fresh)
        let filtered = rawCandidates.filter { candidate in
            if let requestedDomains, !requestedDomains.contains(candidate.domain) {
                return false
            }
            if let path = candidate.targetPath, ledger.isPathProtected(path) {
                return false
            }
            if let family = candidate.modelFamilyKey, ledger.isModelFamilyProtected(family) {
                return false
            }
            return true
        }

        let snapshotID = "snap_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))"
        let expiresAt = now.addingTimeInterval(ProAutopilotIPCConstants.tokenTTLSeconds)

        var issued: [ProDiscoveredCandidate] = []
        var newRecords: [IssuedTokenRecord] = []

        for candidate in filtered.prefix(max(1, min(100, limit))) {
            let token = makeHMACToken(snapshotID: snapshotID, candidate: candidate)
            let record = IssuedTokenRecord(
                token: token,
                snapshotID: snapshotID,
                issuedAt: now,
                expiresAt: expiresAt,
                candidate: candidate
            )
            newRecords.append(record)
            issued.append(
                ProDiscoveredCandidate(
                    candidateToken: token,
                    domain: candidate.domain,
                    tier: candidate.tier,
                    consequence: candidate.consequence,
                    displayName: candidate.displayName,
                    displayLocation: candidate.displayLocation,
                    estimatedBytes: candidate.estimatedBytes,
                    activeLocks: candidate.activeLocks,
                    idleDays: candidate.idleDays,
                    associatedProject: candidate.associatedProject,
                    associatedModel: candidate.associatedModel,
                    rebuildCost: candidate.rebuildCost
                )
            )
        }

        storeIssuedTokens(newRecords, snapshotID: snapshotID, now: now)

        let payload: JSONValue = .object([
            "snapshot_id": .string(snapshotID),
            "captured_at": .string(Self.iso8601(now)),
            "expires_at": .string(Self.iso8601(expiresAt)),
            "candidate_count": .number(Double(issued.count)),
            "authorized_tier0_domains": .array(ledger.authorizedTier0Domains.map { .string($0.rawValue) }),
            "candidates": .array(issued.map(Self.encodeCandidate))
        ])
        return .success(payload)
    }

    // MARK: - 2. cleannest.pro_submit_plan (5 Fail-Closed Gates)

    private func handleSubmitPlan(_ arguments: [String: JSONValue]) async -> ProAutopilotIPCResponse {
        // Gate 1: Offline CN1 Pro license signature check
        do {
            _ = try licenseGate.requireProLicense()
        } catch {
            return .failure(code: "pro_license_required", message: error.localizedDescription)
        }

        guard let snapshotID = arguments["snapshot_id"]?.stringValue,
              let rawGoal = arguments["goal_summary"]?.stringValue,
              case .array(let actionValues) = arguments["actions"],
              !actionValues.isEmpty else {
            return .failure(code: "invalid_plan", message: "Invalid optimization plan payload")
        }

        guard let goalSummary = ProAutopilotCandidateTokenValidator.sanitizeGoalSummary(rawGoal) else {
            return .failure(code: "invalid_goal", message: "goal_summary must be 4-200 characters")
        }

        var parsedActions: [ProOptimizationActionInput] = []
        for entry in actionValues {
            guard let obj = entry.objectValue,
                  let token = obj["candidate_token"]?.stringValue,
                  ProAutopilotCandidateTokenValidator.isValid(token),
                  let rawRationale = obj["rationale"]?.stringValue,
                  let cleanRationale = ProAutopilotCandidateTokenValidator.sanitizeRationale(rawRationale) else {
                return .failure(code: "invalid_action", message: "Invalid candidate_token or rationale (10-280 chars required)")
            }
            let modeRaw = obj["execution_mode"]?.stringValue ?? "now"
            guard let mode = ProCandidateExecutionMode(rawValue: modeRaw) else {
                return .failure(code: "invalid_mode", message: "Invalid execution_mode")
            }
            parsedActions.append(ProOptimizationActionInput(
                candidateToken: token,
                executionMode: mode,
                rationale: cleanRationale
            ))
        }

        let now = clock()
        let ledger = preferenceStore.load(mergingEvolutionMemory: true)
        let openPaths = await openFilesProvider()
        let normalizedOpen = openPaths.map { CleanNestPath.fastNormalized($0) }
        let planID = "plan_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))"
        let transactionID = "tx_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))"

        let freeBefore = freeDiskBytesProvider()
        var outcomes: [ProActionExecutionOutcome] = []
        var pendingTier1Items: [PendingAgentOptimizationItem] = []
        var deferredIDs: [String] = []
        var executedCleanupCandidates: [(CleanupCandidate, ProInternalCandidateRecord, String)] = []
        var trashedAllocatedBytes: Int64 = 0
        var seenTokensInBatch = Set<String>()

        for action in parsedActions {
            guard seenTokensInBatch.insert(action.candidateToken).inserted else {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    displayName: action.candidateToken,
                    status: .rejectedInvalidToken,
                    detail: "Duplicate candidate_token in the same plan"
                ))
                continue
            }

            // Gate 2: HMAC token verification + 15m TTL + snapshot match + one-time replay guard
            guard let record = consumeToken(action.candidateToken, expectedSnapshotID: snapshotID, now: now) else {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    displayName: action.candidateToken,
                    status: .rejectedInvalidToken,
                    detail: "Candidate token is unknown, expired, replayed, or bound to a different snapshot"
                ))
                continue
            }

            let candidate = record.candidate

            // Gate 3: Cross-AI shared protection shield check
            if let path = candidate.targetPath, ledger.isPathProtected(path) {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .rejectedProtected,
                    detail: "Target path is protected by the local preference shield ledger"
                ))
                continue
            }
            if let family = candidate.modelFamilyKey, ledger.isModelFamilyProtected(family) {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .rejectedProtected,
                    detail: "Target model family is protected by the local preference shield ledger"
                ))
                continue
            }

            // Gate 4: Live identity verification (st_dev/st_ino/mtime_ns or process 5-tuple)
            if let expectedFileID = candidate.fileIdentity, let path = candidate.targetPath {
                let url = URL(fileURLWithPath: path).standardizedFileURL
                guard let liveID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false),
                      liveID.deviceID == expectedFileID.deviceID,
                      liveID.fileID == expectedFileID.fileID,
                      liveID.modificationSeconds == expectedFileID.modificationSeconds,
                      liveID.modificationNanoseconds == expectedFileID.modificationNanoseconds else {
                    outcomes.append(ProActionExecutionOutcome(
                        candidateToken: action.candidateToken,
                        domain: candidate.domain,
                        displayName: candidate.displayName,
                        status: .rejectedStaleIdentity,
                        detail: "File identity changed since discovery (staleIdentity fail-closed)"
                    ))
                    continue
                }
            }
            if let expectedProc = candidate.processIdentity {
                guard let liveProc = liveProcessProbe(expectedProc.pid),
                      liveProc == expectedProc else {
                    outcomes.append(ProActionExecutionOutcome(
                        candidateToken: action.candidateToken,
                        domain: candidate.domain,
                        displayName: candidate.displayName,
                        status: .rejectedStaleIdentity,
                        detail: "Process 5-tuple changed since discovery (staleIdentity fail-closed)"
                    ))
                    continue
                }
            }

            // Route Tier 1 OR un-authorized Tier 0 to native GUI confirmation card.
            let canAutoExecuteTier0 = candidate.tier == .tier0Auto && ledger.isTier0DomainAuthorized(candidate.domain)
            if !canAutoExecuteTier0 {
                let item = PendingAgentOptimizationItem(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    consequence: candidate.consequence,
                    displayName: candidate.displayName,
                    displayLocation: candidate.displayLocation,
                    targetPath: candidate.targetPath,
                    modelFamilyKey: candidate.modelFamilyKey,
                    estimatedBytes: candidate.estimatedBytes,
                    executionMode: action.executionMode,
                    rationale: action.rationale,
                    expectedDeviceID: candidate.fileIdentity?.deviceID,
                    expectedInode: candidate.fileIdentity?.fileID,
                    expectedMtimeSeconds: candidate.fileIdentity?.modificationSeconds,
                    expectedMtimeNanoseconds: candidate.fileIdentity?.modificationNanoseconds,
                    activeLocks: candidate.activeLocks
                )
                pendingTier1Items.append(item)
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .pendingUserConfirmation,
                    bytesAffected: candidate.estimatedBytes,
                    detail: "Awaiting user confirmation in CleanNest native approval card"
                ))
                continue
            }

            // Gate 5 (Tier 0 execution): Live lsof / activity check
            if candidate.domain == .orphanProcessTree, let proc = candidate.processIdentity {
                let ok = gentleTerminator(proc)
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: ok ? .executedNow : .failed,
                    bytesAffected: ok ? candidate.estimatedBytes : 0,
                    detail: ok ? "Sent graceful SIGTERM to orphan process tree" : "SIGTERM failed or process already exited"
                ))
                continue
            }

            guard let targetPath = candidate.targetPath else {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .failed,
                    detail: "Candidate missing target path binding"
                ))
                continue
            }

            let normTarget = CleanNestPath.fastNormalized(targetPath)
            let isLockedByOpenFiles = normalizedOpen.contains { openPath in
                openPath == normTarget || openPath.hasPrefix(normTarget + "/")
            } || !candidate.activeLocks.isEmpty

            if isLockedByOpenFiles {
                if action.executionMode == .deferUntilUnlocked, let identity = candidate.fileIdentity {
                    let blocker = candidate.activeLocks.first
                    let deferred = DeferredCleanupQueueItem(
                        transactionID: transactionID,
                        planID: planID,
                        domain: candidate.domain,
                        path: targetPath,
                        displayName: candidate.displayName,
                        allocatedBytes: candidate.estimatedBytes,
                        expectedDeviceID: identity.deviceID,
                        expectedInode: identity.fileID,
                        expectedMtimeSeconds: identity.modificationSeconds,
                        expectedMtimeNanoseconds: identity.modificationNanoseconds,
                        blockingProcessName: blocker?.processName,
                        blockingPID: blocker?.processID,
                        blockingBundleIdentifier: blocker?.bundleIdentifier,
                        createdAt: now
                    )
                    do {
                        _ = try deferredQueue.enqueue(deferred)
                        deferredIDs.append(deferred.id)
                        outcomes.append(ProActionExecutionOutcome(
                            candidateToken: action.candidateToken,
                            domain: candidate.domain,
                            displayName: candidate.displayName,
                            status: .queuedUntilExit,
                            bytesAffected: candidate.estimatedBytes,
                            deferredItemID: deferred.id,
                            detail: "Target has active file locks; queued for zero-polling exit-triggered cleanup"
                        ))
                    } catch {
                        outcomes.append(ProActionExecutionOutcome(
                            candidateToken: action.candidateToken,
                            domain: candidate.domain,
                            displayName: candidate.displayName,
                            status: .failed,
                            detail: "Failed to persist deferred cleanup queue item"
                        ))
                    }
                } else {
                    outcomes.append(ProActionExecutionOutcome(
                        candidateToken: action.candidateToken,
                        domain: candidate.domain,
                        displayName: candidate.displayName,
                        status: .skippedLocked,
                        detail: "Target is currently locked by an open file handle; re-submit with defer_until_unlocked"
                    ))
                }
                continue
            }

            // Execute Tier 0 file trash + ledger entry (capture source identity BEFORE trashing)
            let targetURL = URL(fileURLWithPath: targetPath).standardizedFileURL
            let cleanupCandidate = CleanupCandidate(
                id: "pro:\(action.candidateToken)",
                name: candidate.displayName,
                url: targetURL,
                kind: .developer,
                allocatedBytes: candidate.estimatedBytes,
                modifiedAt: candidate.fileIdentity.map { Date(timeIntervalSince1970: TimeInterval($0.modificationSeconds)) },
                isRecommended: true,
                detail: action.rationale
            )
            executedCleanupCandidates.append((cleanupCandidate, candidate, action.candidateToken))
        }

        let trashDir = homeDirectory.appendingPathComponent(".Trash", isDirectory: true).standardizedFileURL
        var initialLedgerRecord: CleanupExecutionRecord?
        if !executedCleanupCandidates.isEmpty {
            let record = CleanupExecutionRecord(
                id: transactionID,
                candidates: executedCleanupCandidates.map(\.0),
                freeBytesBefore: freeBefore,
                now: now
            )
            _ = CleanupLedgerTransactions.shared.transact(.begin(record), at: ledgerURL)
            initialLedgerRecord = record
        }

        var executedTrashOutcomes: [TrashOutcome] = []
        for (cleanupCandidate, candidate, token) in executedCleanupCandidates {
            let trashOutcome = await trashExecutor(cleanupCandidate.url)
            executedTrashOutcomes.append(trashOutcome)
            if trashOutcome.succeeded {
                trashedAllocatedBytes += candidate.estimatedBytes
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: token,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .executedNow,
                    bytesAffected: candidate.estimatedBytes,
                    detail: "Moved to Trash with transaction receipt (restorable via pro_undo_transaction)"
                ))
            } else {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: token,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .failed,
                    detail: trashOutcome.errorDescription ?? "Failed to move item to Trash"
                ))
            }
        }

        let freeAfter = freeDiskBytesProvider()

        if let initialLedgerRecord {
            let completedRecord = initialLedgerRecord.applying(
                outcomes: executedTrashOutcomes,
                trashDirectory: trashDir,
                freeBytesAfter: freeAfter,
                now: now
            )
            _ = CleanupLedgerTransactions.shared.transact(.update(completedRecord, replacing: initialLedgerRecord), at: ledgerURL)
        }
        let reconciliation = APFSReconciliationReceipt(
            trashedAllocatedBytes: trashedAllocatedBytes,
            immediateAPFSFreeDeltaBytes: max(0, freeAfter - freeBefore),
            apfsPurgeableAndSnapshotsNote: trashedAllocatedBytes > 0
                ? "文件已移入废纸篓（保留原位回滚能力）；在清空废纸篓或系统释放 APFS 本地快照前，物理可用空间增量可能小于废纸篓分配口径。"
                : "本次无立即移入废纸篓的字节。"
        )

        let planStatus: PendingAgentOptimizationPlanStatus
        if !pendingTier1Items.isEmpty {
            planStatus = .pendingUserConfirmation
        } else if outcomes.contains(where: { $0.status == .executedNow || $0.status == .queuedUntilExit }) {
            planStatus = .completed
        } else {
            planStatus = .failed
        }

        let storedPlan = PendingAgentOptimizationPlan(
            id: planID,
            snapshotID: snapshotID,
            goalSummary: goalSummary,
            createdAt: now,
            updatedAt: now,
            status: planStatus,
            items: pendingTier1Items,
            executedOutcomes: outcomes,
            transactionID: transactionID,
            reconciliation: reconciliation,
            deferredItemIDs: deferredIDs
        )
        planStore.upsert(storedPlan)

        return .success(Self.encodePlanResponse(storedPlan, deferredQueue: deferredQueue))
    }

    // MARK: - 3. cleannest.pro_plan_status

    private func handlePlanStatus(_ arguments: [String: JSONValue]) -> ProAutopilotIPCResponse {
        if let planID = arguments["plan_id"]?.stringValue {
            guard let plan = planStore.plan(id: planID) else {
                return .failure(code: "plan_not_found", message: "No optimization plan found for plan_id")
            }
            return .success(Self.encodePlanResponse(plan, deferredQueue: deferredQueue))
        }
        if let txID = arguments["transaction_id"]?.stringValue {
            if let plan = planStore.plan(transactionID: txID) {
                return .success(Self.encodePlanResponse(plan, deferredQueue: deferredQueue))
            }
            let ledgerResult = CleanupLedgerTransactions.shared.transact(.read, at: ledgerURL)
            if let record = ledgerResult.snapshot.records.first(where: { $0.id == txID }) {
                return .success(.object([
                    "transaction_id": .string(record.id),
                    "status": .string("recorded"),
                    "item_count": .number(Double(record.items.count)),
                    "restored_count": .number(Double(record.items.filter { $0.status == .restored }.count)),
                    "trashed_allocated_bytes": .number(Double(record.items.reduce(0) { $0 + $1.candidateAllocatedBytes }))
                ]))
            }
            return .failure(code: "transaction_not_found", message: "No transaction found for transaction_id")
        }

        let recentPlans = planStore.allPlans().prefix(10)
        return .success(.object([
            "pending_plan_count": .number(Double(planStore.pendingPlans().count)),
            "queued_deferred_count": .number(Double(deferredQueue.queuedItems().count)),
            "recent_plans": .array(recentPlans.map { Self.encodePlanResponse($0, deferredQueue: deferredQueue) })
        ]))
    }

    // MARK: - 4. cleannest.pro_undo_transaction (PERMANENTLY EXEMPT FROM LICENSE CHECK)

    private func handleUndoTransaction(_ arguments: [String: JSONValue]) async -> ProAutopilotIPCResponse {
        // Security invariant: undo/restore is permanently exempt from CN1 license checks.
        guard let txID = arguments["transaction_id"]?.stringValue else {
            return .failure(code: "missing_transaction_id", message: "transaction_id is required")
        }

        if txID == "last_turbo_session" {
            do {
                let outcome = try await turboCoordinator.restoreLastTurboSession()
                return .success(.object([
                    "transaction_id": .string(txID),
                    "mode": .string("llm_turbo_restore"),
                    "license_exempt": .bool(true),
                    "restored_count": .number(Double(outcome.restoredBundleIDs.count)),
                    "failed_count": .number(Double(outcome.failedBundleIDs.count)),
                    "had_journal": .bool(outcome.hadJournal),
                    "journal_cleared": .bool(outcome.journalCleared)
                ]))
            } catch {
                return .failure(code: "turbo_restore_failed", message: error.localizedDescription)
            }
        }

        let requestedItemIDs: Set<String>?
        if case .array(let arr) = arguments["item_ids"] {
            requestedItemIDs = Set(arr.compactMap(\.stringValue))
        } else {
            requestedItemIDs = nil
        }

        let readResult = CleanupLedgerTransactions.shared.transact(.read, at: ledgerURL)
        guard var record = readResult.snapshot.records.first(where: { $0.id == txID }) else {
            return .failure(code: "transaction_not_found", message: "Transaction not found in local execution ledger")
        }
        let priorRecord = record
        let restoreService = CleanupRestoreService(homeDirectory: homeDirectory)
        let now = clock()

        var restoredCount = 0
        var failedCount = 0
        var resultsJSON: [JSONValue] = []

        for item in record.items {
            if let requestedItemIDs, !requestedItemIDs.contains(item.id) {
                continue
            }
            let updated = restoreService.restore(item, now: now)
            record = record.updatingItem(updated)
            if updated.status == .restored {
                restoredCount += 1
            } else {
                failedCount += 1
            }
            resultsJSON.append(.object([
                "item_id": .string(updated.id),
                "name": .string(updated.name),
                "status": .string(updated.status.rawValue),
                "error": updated.errorDescription.map(JSONValue.string) ?? .null
            ]))
        }

        _ = CleanupLedgerTransactions.shared.transact(.update(record, replacing: priorRecord), at: ledgerURL)

        return .success(.object([
            "transaction_id": .string(txID),
            "license_exempt": .bool(true),
            "restored_count": .number(Double(restoredCount)),
            "failed_count": .number(Double(failedCount)),
            "items": .array(resultsJSON)
        ]))
    }

    // MARK: - 5. cleannest.pro_manage_preferences (Strictly Monotonic)

    private func handleManagePreferences(_ arguments: [String: JSONValue]) -> ProAutopilotIPCResponse {
        guard let action = arguments["action"]?.stringValue else {
            return .failure(code: "invalid_action", message: "Missing action")
        }

        switch action {
        case "list":
            let ledger = preferenceStore.load(mergingEvolutionMemory: true)
            return .success(Self.encodePreferenceLedger(ledger, homeDirectory: homeDirectory))

        case "add_protect_shield":
            guard let token = arguments["target_token"]?.stringValue,
                  ProAutopilotCandidateTokenValidator.isValid(token) else {
                return .failure(code: "invalid_token", message: "target_token must be a valid candidate token")
            }
            guard let issued = peekToken(token, now: clock()) else {
                return .failure(code: "unknown_token", message: "target_token is unknown or expired")
            }
            do {
                let updated = try preferenceStore.addShieldFromMCP(
                    pathPrefix: issued.candidate.targetPath,
                    modelFamilyKey: issued.candidate.modelFamilyKey,
                    gitRepoRoot: issued.candidate.domain == .staleWorktree ? issued.candidate.targetPath : nil,
                    now: clock()
                )
                return .success(.object([
                    "action": .string("add_protect_shield"),
                    "monotonic_tightened": .bool(true),
                    "ledger": Self.encodePreferenceLedger(updated, homeDirectory: homeDirectory)
                ]))
            } catch {
                return .failure(code: "persistence_failed", message: error.localizedDescription)
            }

        case "raise_retention_days":
            guard let domainRaw = arguments["domain"]?.stringValue,
                  let domain = ProAutopilotDomain(rawValue: domainRaw),
                  let daysNum = arguments["days"]?.numberValue,
                  let days = Int(exactly: daysNum) else {
                return .failure(code: "invalid_arguments", message: "Valid domain and integer days required")
            }
            do {
                let updated = try preferenceStore.raiseRetentionDaysFromMCP(for: domain, to: days, now: clock())
                return .success(.object([
                    "action": .string("raise_retention_days"),
                    "monotonic_tightened": .bool(true),
                    "domain": .string(domain.rawValue),
                    "days": .number(Double(days)),
                    "ledger": Self.encodePreferenceLedger(updated, homeDirectory: homeDirectory)
                ]))
            } catch {
                return .failure(code: "non_monotonic_forbidden", message: error.localizedDescription)
            }

        default:
            return .failure(code: "non_monotonic_forbidden", message: "MCP preference management is strictly monotonic (add/tighten only)")
        }
    }

    // MARK: - Native GUI Approval Callbacks

    /// Executes approved items from a pending Tier 1 plan inside CleanNest.app after user confirmation.
    public func approvePlan(
        planID: String,
        excludedItemIDs: Set<String> = []
    ) async throws -> PendingAgentOptimizationPlan {
        _ = try licenseGate.requireProLicense()
        guard var plan = planStore.plan(id: planID) else {
            throw ProAutopilotIPCError.protocolViolation("Plan not found: \(planID)")
        }
        let now = clock()
        let ledger = preferenceStore.load(mergingEvolutionMemory: true)
        let openPaths = await openFilesProvider()
        let normalizedOpen = openPaths.map { CleanNestPath.fastNormalized($0) }
        let txID = plan.transactionID ?? "tx_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))"
        let freeBefore = freeDiskBytesProvider()

        var newOutcomes = plan.executedOutcomes.filter { $0.status != .pendingUserConfirmation }
        var approvedCandidates: [(CleanupCandidate, PendingAgentOptimizationItem)] = []
        var trashedBytes: Int64 = plan.reconciliation?.trashedAllocatedBytes ?? 0

        for item in plan.items {
            if excludedItemIDs.contains(item.id) {
                newOutcomes.append(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .rejectedProtected,
                    detail: "Excluded by user during confirmation"
                ))
                continue
            }
            if let path = item.targetPath, ledger.isPathProtected(path) {
                newOutcomes.append(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .rejectedProtected,
                    detail: "Protected by preference shield"
                ))
                continue
            }
            guard let targetPath = item.targetPath else { continue }
            let url = URL(fileURLWithPath: targetPath).standardizedFileURL
            if let dev = item.expectedDeviceID, let ino = item.expectedInode,
               let sec = item.expectedMtimeSeconds, let nsec = item.expectedMtimeNanoseconds {
                guard let liveID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false),
                      liveID.deviceID == dev, liveID.fileID == ino,
                      liveID.modificationSeconds == sec, liveID.modificationNanoseconds == nsec else {
                    newOutcomes.append(ProActionExecutionOutcome(
                        candidateToken: item.candidateToken,
                        domain: item.domain,
                        displayName: item.displayName,
                        status: .rejectedStaleIdentity,
                        detail: "File identity changed before approval"
                    ))
                    continue
                }
            }
            let normTarget = CleanNestPath.fastNormalized(targetPath)
            let isLocked = normalizedOpen.contains { $0 == normTarget || $0.hasPrefix(normTarget + "/") }
            if isLocked && item.executionMode == .deferUntilUnlocked,
               let dev = item.expectedDeviceID, let ino = item.expectedInode,
               let sec = item.expectedMtimeSeconds, let nsec = item.expectedMtimeNanoseconds {
                let deferred = DeferredCleanupQueueItem(
                    transactionID: txID,
                    planID: plan.id,
                    domain: item.domain,
                    path: targetPath,
                    displayName: item.displayName,
                    allocatedBytes: item.estimatedBytes,
                    expectedDeviceID: dev,
                    expectedInode: ino,
                    expectedMtimeSeconds: sec,
                    expectedMtimeNanoseconds: nsec,
                    blockingProcessName: item.activeLocks.first?.processName,
                    blockingPID: item.activeLocks.first?.processID,
                    blockingBundleIdentifier: item.activeLocks.first?.bundleIdentifier,
                    createdAt: now
                )
                if (try? deferredQueue.enqueue(deferred)) != nil {
                    plan.deferredItemIDs.append(deferred.id)
                    newOutcomes.append(ProActionExecutionOutcome(
                        candidateToken: item.candidateToken,
                        domain: item.domain,
                        displayName: item.displayName,
                        status: .queuedUntilExit,
                        bytesAffected: item.estimatedBytes,
                        deferredItemID: deferred.id,
                        detail: "Queued for exit-triggered cleanup after approval"
                    ))
                }
                continue
            }

            let candidate = CleanupCandidate(
                id: "pro-gui:\(item.id)",
                name: item.displayName,
                url: url,
                kind: .developer,
                allocatedBytes: item.estimatedBytes,
                modifiedAt: item.expectedMtimeSeconds.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                isRecommended: false,
                detail: item.rationale
            )
            approvedCandidates.append((candidate, item))
        }

        let trashDir = homeDirectory.appendingPathComponent(".Trash", isDirectory: true).standardizedFileURL
        var initialRecord: CleanupExecutionRecord?
        if !approvedCandidates.isEmpty {
            let record = CleanupExecutionRecord(
                id: txID,
                candidates: approvedCandidates.map(\.0),
                freeBytesBefore: freeBefore,
                now: now
            )
            _ = CleanupLedgerTransactions.shared.transact(.begin(record), at: ledgerURL)
            initialRecord = record
        }

        var approvedTrashOutcomes: [TrashOutcome] = []
        for (candidate, item) in approvedCandidates {
            let outcome = await trashExecutor(candidate.url)
            approvedTrashOutcomes.append(outcome)
            if outcome.succeeded {
                trashedBytes += item.estimatedBytes
                newOutcomes.append(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .executedNow,
                    bytesAffected: item.estimatedBytes,
                    detail: "Approved by user and moved to Trash"
                ))
            } else {
                newOutcomes.append(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .failed,
                    detail: outcome.errorDescription ?? "Failed to move item to Trash"
                ))
            }
        }

        let freeAfter = freeDiskBytesProvider()

        if let initialRecord {
            let completedRecord = initialRecord.applying(
                outcomes: approvedTrashOutcomes,
                trashDirectory: trashDir,
                freeBytesAfter: freeAfter,
                now: now
            )
            _ = CleanupLedgerTransactions.shared.transact(.update(completedRecord, replacing: initialRecord), at: ledgerURL)
        }
        plan.transactionID = txID
        plan.executedOutcomes = newOutcomes
        plan.reconciliation = APFSReconciliationReceipt(
            trashedAllocatedBytes: trashedBytes,
            immediateAPFSFreeDeltaBytes: max(0, freeAfter - freeBefore),
            apfsPurgeableAndSnapshotsNote: "已按用户确认执行并记录事务 \(txID)，清空废纸篓前随时可原位还原。"
        )
        plan.status = excludedItemIDs.isEmpty ? .approved : .partiallyApproved
        plan.updatedAt = now
        planStore.upsert(plan)
        return plan
    }

    /// Rejects a single item from a pending plan and permanently records a shield for it in the shared ledger.
    @discardableResult
    public func rejectAndProtectItem(planID: String, itemID: String) throws -> ProPreferenceLedger {
        guard var plan = planStore.plan(id: planID),
              let item = plan.items.first(where: { $0.id == itemID }) else {
            throw ProAutopilotIPCError.protocolViolation("Pending plan item not found")
        }
        let updatedLedger = try preferenceStore.mutateGUI { ledger in
            if let path = item.targetPath {
                ledger.addPathShield(path)
            }
            if let family = item.modelFamilyKey {
                ledger.addModelFamilyShield(family)
            }
        }
        plan.updatedAt = clock()
        planStore.upsert(plan)
        return updatedLedger
    }

    public func rejectPlan(planID: String) {
        guard var plan = planStore.plan(id: planID) else { return }
        plan.status = .rejected
        plan.updatedAt = clock()
        planStore.upsert(plan)
    }

    // MARK: - Token Signing & Replay Helpers

    private static func generateRandomSigningKey() -> SymmetricKey {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return SymmetricKey(data: Data(bytes))
    }

    private func makeHMACToken(snapshotID: String, candidate: ProInternalCandidateRecord) -> String {
        var payload = "\(snapshotID)|\(candidate.domain.rawValue)|\(candidate.estimatedBytes)|"
        if let file = candidate.fileIdentity {
            payload += "f:\(file.deviceID):\(file.fileID):\(file.modificationSeconds):\(file.modificationNanoseconds)"
        } else if let proc = candidate.processIdentity {
            payload += "p:\(proc.pid):\(proc.startSeconds):\(proc.startMicroseconds):\(proc.uid):\(proc.executableSHA256)"
        } else {
            payload += "l:\(candidate.targetPath ?? candidate.displayLocation)"
        }
        let mac = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: signingKey)
        let hex24 = mac.prefix(12).map { String(format: "%02x", $0) }.joined()
        return "cand_\(candidate.domain.rawValue)_\(hex24)"
    }

    private func storeIssuedTokens(_ records: [IssuedTokenRecord], snapshotID: String, now: Date) {
        lock.lock()
        defer { lock.unlock() }
        tokensByValue = tokensByValue.filter { $0.value.expiresAt > now }
        for rec in records {
            tokensByValue[rec.token] = rec
        }
        latestSnapshotID = snapshotID
    }

    private func peekToken(_ token: String, now: Date) -> IssuedTokenRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard let rec = tokensByValue[token], rec.expiresAt > now else { return nil }
        return rec
    }

    private func consumeToken(
        _ token: String,
        expectedSnapshotID: String,
        now: Date
    ) -> IssuedTokenRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard !consumedTokens.contains(token),
              let rec = tokensByValue[token],
              rec.snapshotID == expectedSnapshotID,
              rec.expiresAt > now else {
            return nil
        }
        let expectedToken = makeHMACToken(snapshotID: rec.snapshotID, candidate: rec.candidate)
        guard expectedToken == token else { return nil }
        consumedTokens.insert(token)
        tokensByValue.removeValue(forKey: token)
        return rec
    }

    // MARK: - Default Live Discovery & Process Identity Probe

    private static func defaultDiscoverCandidates(
        homeDirectory: URL,
        domains: Set<ProAutopilotDomain>?
    ) async -> [ProInternalCandidateRecord] {
        var results: [ProInternalCandidateRecord] = []
        let wants: (ProAutopilotDomain) -> Bool = { domain in
            domains == nil || domains!.contains(domain)
        }
        let openPaths = await IdleStorageProbe.openPaths() ?? []

        if wants(.regenerableCache) {
            let candidates = await CleanupScanner(homeDirectory: homeDirectory).scan(includeApplicationCaches: false)
            for item in candidates where item.isRecommended && item.allocatedBytes > 0 {
                let path = item.url.standardizedFileURL.path
                let fileID = try? CleanupExecutionIdentity.capture(at: item.url, allowSymbolicLink: false)
                let idle = item.modifiedAt.map { max(0, Int(Date().timeIntervalSince($0) / 86_400)) }
                results.append(ProInternalCandidateRecord(
                    domain: .regenerableCache,
                    displayName: item.name,
                    displayLocation: redactPath(path, homeDirectory: homeDirectory),
                    targetPath: path,
                    estimatedBytes: item.allocatedBytes,
                    idleDays: idle,
                    rebuildCost: "可自动重建",
                    fileIdentity: fileID
                ))
            }
        }

        if wants(.codeSignClone) {
            let traps = HiddenSpaceTrapScanner(
                configuration: HiddenSpaceTrapScanner.Configuration(homeDirectory: homeDirectory)
            ).scan(openFilePaths: openPaths)
            for group in traps.codeSignCloneGroups {
                for path in group.staleClonePaths {
                    let url = URL(fileURLWithPath: path)
                    let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false)
                    results.append(ProInternalCandidateRecord(
                        domain: .codeSignClone,
                        displayName: "\(group.appDisplayName) 临时签名克隆副本",
                        displayLocation: redactPath(path, homeDirectory: homeDirectory),
                        targetPath: path,
                        estimatedBytes: max(1, group.reclaimableBytes / Int64(max(1, group.staleCloneCount))),
                        rebuildCost: "macOS 按需重建",
                        fileIdentity: fileID
                    ))
                }
                for locked in group.activeLockedClones {
                    let url = URL(fileURLWithPath: locked.path)
                    let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false)
                    results.append(ProInternalCandidateRecord(
                        domain: .codeSignClone,
                        displayName: "\(group.appDisplayName) 占用中临时克隆副本",
                        displayLocation: redactPath(locked.path, homeDirectory: homeDirectory),
                        targetPath: locked.path,
                        estimatedBytes: locked.allocatedBytes,
                        activeLocks: [ProCandidateActiveLock(
                            processName: locked.processName ?? group.appDisplayName,
                            processID: locked.processID,
                            bundleIdentifier: group.bundleIdentifier,
                            openHandleCount: locked.openHandleCount
                        )],
                        rebuildCost: "目标退出后可自动移入废纸篓",
                        fileIdentity: fileID
                    ))
                }
            }
        }

        if wants(.dormantModelWeight) || wants(.deadMLXKVCache) || wants(.orphanModelBlob) {
            let runtime = await LocalModelRuntimeDiscovery().discover()
            let ledger = LocalModelStorageInspector().inspect(
                homeDirectory: homeDirectory,
                runtimeSnapshot: runtime,
                openFilePaths: openPaths
            )
            if wants(.dormantModelWeight) {
                for entry in ledger.entries where !entry.isLocked && entry.exclusiveBytes >= 200_000_000 {
                    guard let loc = entry.locationPath else { continue }
                    let fileID = try? CleanupExecutionIdentity.capture(at: URL(fileURLWithPath: loc), allowSymbolicLink: false)
                    let idle = entry.modifiedAt.map { max(0, Int(Date().timeIntervalSince($0) / 86_400)) }
                    results.append(ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: entry.displayName,
                        displayLocation: entry.displayLocation,
                        targetPath: loc,
                        modelFamilyKey: entry.familyKey,
                        estimatedBytes: entry.exclusiveBytes,
                        idleDays: idle,
                        associatedModel: entry.displayName,
                        rebuildCost: "需重新下载大模型权重",
                        fileIdentity: fileID
                    ))
                }
            }
            if wants(.deadMLXKVCache), let review = ledger.cacheReview {
                let kvRoot = homeDirectory.appendingPathComponent(".mlx-serve", isDirectory: true)
                for item in review.retiredKVDirectories where item.allocatedBytes > 0 {
                    let fullURL = kvRoot.appendingPathComponent(item.displayLocation)
                    let fileID = try? CleanupExecutionIdentity.capture(at: fullURL, allowSymbolicLink: false)
                    results.append(ProInternalCandidateRecord(
                        domain: .deadMLXKVCache,
                        displayName: item.displayLocation,
                        displayLocation: "~/.mlx-serve/\(item.displayLocation)",
                        targetPath: fullURL.path,
                        estimatedBytes: item.allocatedBytes,
                        rebuildCost: "推理时自动重建 KV 缓存",
                        fileIdentity: fileID
                    ))
                }
            }
        }

        if wants(.orphanProcessTree) {
            let topology = await AgentProcessTopologyScanner(homeDirectory: homeDirectory.path).scan()
            for node in topology.orphanedCandidates {
                guard let fp = node.executablePathFingerprint else { continue }
                let procID = ProProcessBindingIdentity(
                    pid: node.pid,
                    startSeconds: node.startSeconds,
                    startMicroseconds: node.startMicroseconds,
                    uid: node.ownerUserID,
                    executableSHA256: fp
                )
                results.append(ProInternalCandidateRecord(
                    domain: .orphanProcessTree,
                    displayName: node.displayName,
                    displayLocation: node.redactedCommandSummary,
                    estimatedBytes: node.physicalFootprintBytes,
                    idleDays: Int(node.ageSeconds / 86_400),
                    rebuildCost: "无损结束孤儿进程",
                    processIdentity: procID
                ))
            }
        }

        return results.sorted { $0.estimatedBytes > $1.estimatedBytes }
    }

    private static func defaultLiveProcessIdentity(pid: Int32) -> ProProcessBindingIdentity? {
        guard pid > 1 else { return nil }
        var bsd = proc_bsdinfo()
        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else {
            return nil
        }
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        guard pathLen > 0 else { return nil }
        let execPath = String(cString: pathBuffer)
        return ProProcessBindingIdentity(
            pid: pid,
            startSeconds: bsd.pbi_start_tvsec,
            startMicroseconds: bsd.pbi_start_tvusec,
            uid: bsd.pbi_uid,
            executableSHA256: AgentProcessPathFingerprint.sha256(execPath)
        )
    }

    // MARK: - JSON Encoders

    private static func redactPath(_ rawPath: String, homeDirectory: URL) -> String {
        let home = homeDirectory.standardizedFileURL.path
        if rawPath == home { return "~" }
        if rawPath.hasPrefix(home + "/") {
            return "~" + String(rawPath.dropFirst(home.count))
        }
        return rawPath
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func encodeCandidate(_ c: ProDiscoveredCandidate) -> JSONValue {
        .object([
            "candidate_token": .string(c.candidateToken),
            "domain": .string(c.domain.rawValue),
            "tier": .string(c.tier.rawValue),
            "consequence": .string(c.consequence.rawValue),
            "display_name": .string(c.displayName),
            "display_location": .string(c.displayLocation),
            "estimated_bytes": .number(Double(c.estimatedBytes)),
            "active_locks": .array(c.activeLocks.map { lock in
                .object([
                    "process_name": .string(lock.processName),
                    "open_handle_count": .number(Double(lock.openHandleCount))
                ])
            }),
            "idle_days": c.idleDays.map { .number(Double($0)) } ?? .null,
            "associated_project": c.associatedProject.map(JSONValue.string) ?? .null,
            "associated_model": c.associatedModel.map(JSONValue.string) ?? .null,
            "rebuild_cost": .string(c.rebuildCost)
        ])
    }

    private static func encodePlanResponse(
        _ plan: PendingAgentOptimizationPlan,
        deferredQueue: DeferredCleanupQueueService
    ) -> JSONValue {
        let deferredItems = deferredQueue.allItems().filter { plan.deferredItemIDs.contains($0.id) }
        let reconVal: JSONValue
        if let r = plan.reconciliation {
            reconVal = .object([
                "trashed_allocated_bytes": .number(Double(r.trashedAllocatedBytes)),
                "immediate_apfs_free_delta_bytes": .number(Double(r.immediateAPFSFreeDeltaBytes)),
                "apfs_purgeable_and_snapshots_note": .string(r.apfsPurgeableAndSnapshotsNote)
            ])
        } else {
            reconVal = .null
        }
        return .object([
            "plan_id": .string(plan.id),
            "snapshot_id": .string(plan.snapshotID),
            "transaction_id": plan.transactionID.map(JSONValue.string) ?? .null,
            "status": .string(plan.status.rawValue),
            "goal_summary": .string(plan.goalSummary),
            "pending_confirmation_count": .number(Double(plan.status == .pendingUserConfirmation ? plan.items.count : 0)),
            "deferred_items": .array(deferredItems.map { item in
                .object([
                    "id": .string(item.id),
                    "display_name": .string(item.displayName),
                    "status": .string(item.status.rawValue),
                    "allocated_bytes": .number(Double(item.allocatedBytes)),
                    "blocking_process": item.blockingProcessName.map(JSONValue.string) ?? .null
                ])
            }),
            "outcomes": .array(plan.executedOutcomes.map { o in
                .object([
                    "candidate_token": .string(o.candidateToken),
                    "domain": o.domain.map { .string($0.rawValue) } ?? .null,
                    "display_name": .string(o.displayName),
                    "status": .string(o.status.rawValue),
                    "bytes_affected": .number(Double(o.bytesAffected)),
                    "deferred_item_id": o.deferredItemID.map(JSONValue.string) ?? .null,
                    "detail": .string(o.detail)
                ])
            }),
            "apfs_reconciliation": reconVal
        ])
    }

    private static func encodePreferenceLedger(_ ledger: ProPreferenceLedger, homeDirectory: URL) -> JSONValue {
        .object([
            "protected_path_prefixes": .array(ledger.protectedPathPrefixes.map {
                .string(redactPath($0, homeDirectory: homeDirectory))
            }),
            "protected_model_families": .array(ledger.protectedModelFamilies.map(JSONValue.string)),
            "protected_git_repo_roots": .array(ledger.protectedGitRepoRoots.map {
                .string(redactPath($0, homeDirectory: homeDirectory))
            }),
            "retention_days_by_domain": .object(ledger.retentionDaysByDomain.mapValues { .number(Double($0)) }),
            "authorized_tier0_domains": .array(ledger.authorizedTier0Domains.map { .string($0.rawValue) })
        ])
    }
}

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
    public let containerEngine: ContainerEngineKind?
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
        containerEngine: ContainerEngineKind? = nil,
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
        self.containerEngine = containerEngine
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
    public typealias OpenFilesProvider = @Sendable () async -> [String]?
    public typealias TrashExecutor = @Sendable (URL) async -> TrashOutcome
    public typealias DomainTrashExecutor = @Sendable (URL, ProAutopilotDomain) async -> TrashOutcome
    public typealias GitStatusProvider = @Sendable (URL) async -> ProjectGitWorktreeStatus
    public typealias RunningContainerEnginesProvider = @Sendable () -> Set<ContainerEngineKind>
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

    public var authorizedWorkspaceRoots: [URL] {
        workspaceRootsBox.roots
    }

    private let customDarwinUserRoot: URL?
    private let workspaceRootsBox: AuthorizedWorkspaceRootsBox
    private let isolatedTrashDirectory: URL?
    private let signingKey: SymmetricKey
    private let discoveryProvider: CandidateDiscoveryProvider
    private let openFilesProvider: OpenFilesProvider
    private let domainTrashExecutor: DomainTrashExecutor
    private let gitStatusProvider: GitStatusProvider
    private let runningContainerEnginesProvider: RunningContainerEnginesProvider
    private let gentleTerminator: GentleProcessTerminator
    private let liveProcessProbe: LiveProcessIdentityProbe
    private let freeDiskBytesProvider: FreeDiskBytesProvider
    private let clock: ClockProvider
    private let lock = NSLock()
    private var tokensByValue: [String: IssuedTokenRecord] = [:]
    private var consumedTokens: Set<String> = []
    private var inFlightApprovalPlanIDs: Set<String> = []
    private var latestSnapshotID: String?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        ledgerURL: URL = CleanNestDataPaths.cleanupExecutionLedger(),
        licenseGate: ProLicenseGate = ProLicenseGate(),
        preferenceStore: ProPreferenceLedgerStore = ProPreferenceLedgerStore(),
        deferredQueue: DeferredCleanupQueueService? = nil,
        planStore: PendingAgentOptimizationPlanStore = PendingAgentOptimizationPlanStore(),
        turboCoordinator: LLMTurboCoordinator = LLMTurboCoordinator(),
        customDarwinUserRoot: URL? = nil,
        authorizedWorkspaceRoots: [URL] = [],
        isolatedTrashDirectory: URL? = nil,
        discoveryProvider: CandidateDiscoveryProvider? = nil,
        openFilesProvider: OpenFilesProvider? = nil,
        trashExecutor: TrashExecutor? = nil,
        domainTrashExecutor: DomainTrashExecutor? = nil,
        gitStatusProvider: GitStatusProvider? = nil,
        runningContainerEnginesProvider: RunningContainerEnginesProvider? = nil,
        gentleTerminator: GentleProcessTerminator? = nil,
        liveProcessProbe: LiveProcessIdentityProbe? = nil,
        freeDiskBytesProvider: FreeDiskBytesProvider? = nil,
        dormantModelMinimumBytes: Int64 = 200_000_000,
        clock: @escaping ClockProvider = { Date() }
    ) {
        let stdHome = homeDirectory.standardizedFileURL
        let stdDarwinRoot = customDarwinUserRoot?.standardizedFileURL
        let rootsBox = AuthorizedWorkspaceRootsBox(authorizedWorkspaceRoots)
        let stdWorkspaces = rootsBox.roots
        let stdIsolatedTrash = isolatedTrashDirectory?.standardizedFileURL

        self.homeDirectory = stdHome
        self.ledgerURL = ledgerURL.standardizedFileURL
        self.licenseGate = licenseGate
        self.preferenceStore = preferenceStore
        self.planStore = planStore
        self.turboCoordinator = turboCoordinator
        self.customDarwinUserRoot = stdDarwinRoot
        self.workspaceRootsBox = rootsBox
        self.isolatedTrashDirectory = stdIsolatedTrash

        let resolvedOpenFilesProvider: OpenFilesProvider = openFilesProvider ?? {
            await IdleStorageProbe.openPaths()
        }
        self.openFilesProvider = resolvedOpenFilesProvider

        let resolvedGitStatusProvider: GitStatusProvider = gitStatusProvider ?? { repoRoot in
            await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repoRoot)
        }
        self.gitStatusProvider = resolvedGitStatusProvider

        let resolvedRunningContainerEnginesProvider: RunningContainerEnginesProvider = runningContainerEnginesProvider ?? {
            ContainerSimulatorAuditor.activeRunningEngines()
        }
        self.runningContainerEnginesProvider = resolvedRunningContainerEnginesProvider

        let resolvedDomainTrashExecutor: DomainTrashExecutor
        if let domainTrashExecutor {
            resolvedDomainTrashExecutor = domainTrashExecutor
        } else if let trashExecutor {
            resolvedDomainTrashExecutor = { url, _ in
                await trashExecutor(url)
            }
        } else {
            resolvedDomainTrashExecutor = { url, domain in
                let service = TrashService(
                    policy: SafePathPolicy(
                        homeDirectory: stdHome,
                        optedInWorkspaceRoots: rootsBox.roots
                    ),
                    applicationRecycler: { _ in nil },
                    cleanupActivityProbe: {
                        guard let openPaths = await resolvedOpenFilesProvider() else {
                            return AgentWorkspaceOpenFileProbe.Result(
                                records: [],
                                succeeded: false,
                                diagnostic: "lsof_probe_unavailable"
                            )
                        }
                        let records = openPaths.map { AgentWorkspaceOpenFile(processID: 0, commandName: "", path: $0) }
                        return AgentWorkspaceOpenFileProbe.Result(records: records, succeeded: true, diagnostic: "")
                    }
                )
                return await service.trashProAutopilotTarget(
                    url,
                    domain: domain,
                    customDarwinUserRoot: stdDarwinRoot,
                    isolatedTrashDirectory: stdIsolatedTrash,
                    now: clock()
                )
            }
        }
        self.domainTrashExecutor = resolvedDomainTrashExecutor

        self.deferredQueue = deferredQueue ?? DeferredCleanupQueueService(
            ledgerURL: ledgerURL,
            homeDirectory: stdHome,
            preferenceStore: preferenceStore,
            customDarwinUserRoot: stdDarwinRoot,
            authorizedWorkspaceRoots: stdWorkspaces,
            isolatedTrashDirectory: stdIsolatedTrash,
            openFilesProvider: resolvedOpenFilesProvider,
            domainTrashExecutor: resolvedDomainTrashExecutor,
            gitStatusProvider: resolvedGitStatusProvider,
            runningContainerEnginesProvider: resolvedRunningContainerEnginesProvider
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
            await Self.defaultDiscoverCandidates(
                homeDirectory: stdHome,
                customDarwinUserRoot: stdDarwinRoot,
                authorizedWorkspaceRoots: rootsBox.roots,
                domains: domains,
                openFilesProvider: resolvedOpenFilesProvider,
                runningContainerEnginesProvider: resolvedRunningContainerEnginesProvider,
                dormantModelMinimumBytes: dormantModelMinimumBytes,
                now: clock()
            )
        }
    }

    public func updateAuthorizedWorkspaceRoots(_ roots: [URL]) {
        workspaceRootsBox.replace(with: roots)
        deferredQueue.updateAuthorizedWorkspaceRoots(roots)
    }

    // MARK: - IPC Request Dispatch

    public func handle(_ request: ProAutopilotIPCRequest) async -> ProAutopilotIPCResponse {
        // Defense-in-depth broker-side schema verification independent of MCP client validation.
        guard let descriptor = ProAutopilotMCPToolCatalog.descriptor(named: request.method) else {
            return .failure(code: "unknown_method", message: "Unsupported Pro IPC method")
        }
        if !ProAutopilotMCPToolCatalog.accepts(request.arguments, for: descriptor) {
            if request.method == "cleannest.pro_manage_preferences",
               Set(descriptor.properties.keys).isSuperset(of: request.arguments.keys),
               let action = request.arguments["action"]?.stringValue,
               !["list", "add_protect_shield", "raise_retention_days"].contains(action) {
                return .failure(
                    code: "non_monotonic_forbidden",
                    message: "MCP preference management is strictly monotonic (add/tighten only)"
                )
            }
            return .failure(code: "invalid_arguments", message: "Invalid tool arguments rejected by broker schema guard")
        }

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
        let ledger = preferenceStore.loadEffectiveLedger()
        let openPaths = await openFilesProvider()
        var cachedRunningContainerEngines: Set<ContainerEngineKind>?
        func liveRunningContainerEngines() -> Set<ContainerEngineKind> {
            if let existing = cachedRunningContainerEngines { return existing }
            let fetched = runningContainerEnginesProvider()
            cachedRunningContainerEngines = fetched
            return fetched
        }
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

            // Gate 4: Live identity verification (mandatory non-nil st_dev/st_ino/mtime_ns for file targets,
            // or process 5-tuple for process targets — strictly fail-closed).
            let isProcessDomain = candidate.domain == .orphanProcessTree || candidate.domain == .backgroundAppTurbo
            if isProcessDomain {
                guard let expectedProc = candidate.processIdentity,
                      let liveProc = liveProcessProbe(expectedProc.pid),
                      liveProc == expectedProc else {
                    outcomes.append(ProActionExecutionOutcome(
                        candidateToken: action.candidateToken,
                        domain: candidate.domain,
                        displayName: candidate.displayName,
                        status: .rejectedStaleIdentity,
                        detail: "Process 5-tuple missing or changed since discovery (staleIdentity fail-closed)"
                    ))
                    continue
                }
            } else {
                guard let expectedFileID = candidate.fileIdentity, let path = candidate.targetPath else {
                    outcomes.append(ProActionExecutionOutcome(
                        candidateToken: action.candidateToken,
                        domain: candidate.domain,
                        displayName: candidate.displayName,
                        status: .rejectedStaleIdentity,
                        detail: "File target missing required fileIdentity binding (fail-closed)"
                    ))
                    continue
                }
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

            // Gate 4b: Live Git dirty preflight for staleWorktree / Git-repo project artifacts.
            if let path = candidate.targetPath,
               let gitBlock = await checkGitPreflightBlock(
                targetPath: path,
                domain: candidate.domain,
                associatedProject: candidate.associatedProject
               ) {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: gitBlock.status,
                    detail: gitBlock.detail
                ))
                continue
            }

            // Gate 4c: Live running container engine check for `.containerVirtualDisk`.
            var effectiveActiveLocks = candidate.activeLocks
            let resolvedContainerEngine: ContainerEngineKind? = candidate.domain == .containerVirtualDisk
                ? (candidate.containerEngine
                    ?? candidate.targetPath.flatMap {
                        ContainerEngineKind.matchingEngine(for: URL(fileURLWithPath: $0), homeDirectory: homeDirectory)
                    })
                : nil
            if candidate.domain == .containerVirtualDisk {
                let activeEngines = liveRunningContainerEngines()
                let isEngineRunning: Bool = {
                    if let resolvedContainerEngine {
                        return activeEngines.contains(resolvedContainerEngine)
                    }
                    return !activeEngines.isEmpty
                }()
                if isEngineRunning {
                    let engineName = resolvedContainerEngine?.displayName ?? "Container Engine"
                    if !effectiveActiveLocks.contains(where: { $0.processName == engineName }) {
                        effectiveActiveLocks.append(ProCandidateActiveLock(processName: engineName, openHandleCount: 1))
                    }
                    if action.executionMode == .now {
                        outcomes.append(ProActionExecutionOutcome(
                            candidateToken: action.candidateToken,
                            domain: candidate.domain,
                            displayName: candidate.displayName,
                            status: .skippedLocked,
                            detail: "container_engine_running: \(engineName) is currently running; stop it or re-submit with defer_until_unlocked"
                        ))
                        continue
                    }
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
                    associatedProject: candidate.associatedProject,
                    containerEngineRawValue: resolvedContainerEngine?.rawValue,
                    estimatedBytes: candidate.estimatedBytes,
                    executionMode: action.executionMode,
                    rationale: action.rationale,
                    expectedDeviceID: candidate.fileIdentity?.deviceID,
                    expectedInode: candidate.fileIdentity?.fileID,
                    expectedMtimeSeconds: candidate.fileIdentity?.modificationSeconds,
                    expectedMtimeNanoseconds: candidate.fileIdentity?.modificationNanoseconds,
                    activeLocks: effectiveActiveLocks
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

            guard let targetPath = candidate.targetPath, let identity = candidate.fileIdentity else {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .rejectedStaleIdentity,
                    detail: "Candidate missing target path or file identity binding"
                ))
                continue
            }

            // Fail-closed: if lsof open-file probe failed/timed out, never allow any file cleanup.
            guard let liveOpenPaths = openPaths else {
                outcomes.append(ProActionExecutionOutcome(
                    candidateToken: action.candidateToken,
                    domain: candidate.domain,
                    displayName: candidate.displayName,
                    status: .skippedProbeUnavailable,
                    detail: "lsof_probe_unavailable: unable to verify open file locks (fail-closed)"
                ))
                continue
            }

            let isLockedByOpenFiles = IdleStorageProbe.containsOpenFile(liveOpenPaths, matchingPath: targetPath)
                || !effectiveActiveLocks.isEmpty

            if isLockedByOpenFiles {
                if action.executionMode == .deferUntilUnlocked {
                    let blocker = effectiveActiveLocks.first
                    let deferred = DeferredCleanupQueueItem(
                        transactionID: transactionID,
                        planID: planID,
                        domain: candidate.domain,
                        path: targetPath,
                        displayName: candidate.displayName,
                        modelFamilyKey: candidate.modelFamilyKey,
                        associatedProject: candidate.associatedProject,
                        containerEngineRawValue: resolvedContainerEngine?.rawValue,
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
                modifiedAt: Date(timeIntervalSince1970: TimeInterval(identity.modificationSeconds)),
                isRecommended: true,
                detail: action.rationale
            )
            executedCleanupCandidates.append((cleanupCandidate, candidate, action.candidateToken))
        }

        let trashDir = (isolatedTrashDirectory ?? homeDirectory.appendingPathComponent(".Trash", isDirectory: true))
            .standardizedFileURL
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
            let trashOutcome = await domainTrashExecutor(cleanupCandidate.url, candidate.domain)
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
            let matchedRecords = ledgerResult.snapshot.records.filter {
                $0.id == txID || $0.id.hasPrefix(txID + "_")
            }
            if !matchedRecords.isEmpty {
                let allItems = matchedRecords.flatMap(\.items)
                return .success(.object([
                    "transaction_id": .string(txID),
                    "status": .string("recorded"),
                    "item_count": .number(Double(allItems.count)),
                    "restored_count": .number(Double(allItems.filter { $0.status == .restored }.count)),
                    "trashed_allocated_bytes": .number(Double(allItems.reduce(0) { $0 + $1.candidateAllocatedBytes }))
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
        let matchingRecords = readResult.snapshot.records.filter {
            $0.id == txID || $0.id.hasPrefix(txID + "_")
        }
        guard !matchingRecords.isEmpty else {
            return .failure(code: "transaction_not_found", message: "Transaction not found in local execution ledger")
        }
        let restoreService = CleanupRestoreService(
            homeDirectory: homeDirectory,
            trashDirectory: isolatedTrashDirectory,
            optedInWorkspaceRoots: authorizedWorkspaceRoots,
            customDarwinUserRoot: customDarwinUserRoot
        )
        let now = clock()

        var restoredCount = 0
        var failedCount = 0
        var resultsJSON: [JSONValue] = []

        for priorRecord in matchingRecords {
            var record = priorRecord
            var recordTouched = false
            for item in record.items {
                if let requestedItemIDs, !requestedItemIDs.contains(item.id) {
                    continue
                }
                recordTouched = true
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
            if recordTouched {
                _ = CleanupLedgerTransactions.shared.transact(.update(record, replacing: priorRecord), at: ledgerURL)
            }
        }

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
                let resolvedGitRoot: String? = issued.candidate.domain == .staleWorktree
                    ? issued.candidate.targetPath.flatMap { resolveGitRepositoryRootForShield(targetPath: $0) }
                    : nil
                let shieldPathPrefix: String? = (issued.candidate.domain == .staleWorktree && resolvedGitRoot != nil)
                    ? nil
                    : issued.candidate.targetPath
                let shieldGitRepoRoot: String? = issued.candidate.domain == .staleWorktree
                    ? (resolvedGitRoot ?? issued.candidate.targetPath)
                    : nil
                let updated = try preferenceStore.addShieldFromMCP(
                    pathPrefix: shieldPathPrefix,
                    modelFamilyKey: issued.candidate.modelFamilyKey,
                    gitRepoRoot: shieldGitRepoRoot,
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

        // Guard against concurrent re-entry and terminal-state replay.
        guard acquireApprovalSlot(planID: planID) else {
            throw ProAutopilotIPCError.protocolViolation("Plan \(planID) approval is already in flight")
        }
        defer { releaseApprovalSlot(planID: planID) }

        guard var plan = planStore.plan(id: planID) else {
            throw ProAutopilotIPCError.protocolViolation("Plan not found: \(planID)")
        }
        guard plan.status == .pendingUserConfirmation else {
            throw ProAutopilotIPCError.protocolViolation("Plan \(planID) is not pending confirmation (status=\(plan.status.rawValue))")
        }

        let now = clock()
        let ledger = preferenceStore.loadEffectiveLedger()
        let openPaths = await openFilesProvider()
        let runningContainerEngines: Set<ContainerEngineKind>? = plan.items.contains(where: { $0.domain == .containerVirtualDisk })
            ? runningContainerEnginesProvider()
            : nil
        let txID = plan.transactionID ?? "tx_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16))"
        let freeBefore = freeDiskBytesProvider()

        let currentItemTokens = Set(plan.items.map(\.candidateToken))
        var newOutcomes = plan.executedOutcomes.filter { outcome in
            if outcome.status == .pendingUserConfirmation { return false }
            if outcome.status == .skippedProbeUnavailable && currentItemTokens.contains(outcome.candidateToken) {
                return false
            }
            return true
        }
        var approvalOutcomes: [ProActionExecutionOutcome] = []
        var approvedCandidates: [(CleanupCandidate, PendingAgentOptimizationItem)] = []
        var newlyDeferredCount = 0
        var trashedBytes: Int64 = plan.reconciliation?.trashedAllocatedBytes ?? 0

        func recordApprovalOutcome(_ outcome: ProActionExecutionOutcome) {
            newOutcomes.append(outcome)
            approvalOutcomes.append(outcome)
        }

        for item in plan.items {
            if excludedItemIDs.contains(item.id) {
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .rejectedProtected,
                    detail: "Excluded by user during confirmation"
                ))
                continue
            }
            if let path = item.targetPath, ledger.isPathProtected(path) {
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .rejectedProtected,
                    detail: "Protected by path preference shield"
                ))
                continue
            }
            if let family = item.modelFamilyKey, ledger.isModelFamilyProtected(family) {
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .rejectedProtected,
                    detail: "Protected by model family preference shield"
                ))
                continue
            }
            guard let targetPath = item.targetPath else {
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .rejectedStaleIdentity,
                    detail: "Missing target path binding (fail-closed)"
                ))
                continue
            }
            let url = URL(fileURLWithPath: targetPath).standardizedFileURL
            // Gate 4: File targets must carry full st_dev/st_ino/mtime identity — never skip when nil.
            guard let dev = item.expectedDeviceID,
                  let ino = item.expectedInode,
                  let sec = item.expectedMtimeSeconds,
                  let nsec = item.expectedMtimeNanoseconds,
                  let liveID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false),
                  liveID.deviceID == dev, liveID.fileID == ino,
                  liveID.modificationSeconds == sec, liveID.modificationNanoseconds == nsec else {
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .rejectedStaleIdentity,
                    detail: "File identity missing or changed before approval (fail-closed)"
                ))
                continue
            }

            // Gate 4b: Live Git dirty preflight before approval execution.
            if let gitBlock = await checkGitPreflightBlock(
                targetPath: targetPath,
                domain: item.domain,
                associatedProject: item.associatedProject
            ) {
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: gitBlock.status,
                    detail: gitBlock.detail
                ))
                continue
            }

            // Gate 4c: Live running container engine lock verification before approval execution.
            let owningContainerEngine: ContainerEngineKind? = item.domain == .containerVirtualDisk
                ? (item.containerEngineRawValue.flatMap(ContainerEngineKind.init(rawValue:))
                    ?? ContainerEngineKind.matchingEngine(for: url, homeDirectory: homeDirectory))
                : nil
            if item.domain == .containerVirtualDisk, let activeEngines = runningContainerEngines {
                let isEngineRunning: Bool = {
                    if let owningContainerEngine {
                        return activeEngines.contains(owningContainerEngine)
                    }
                    return !activeEngines.isEmpty
                }()
                if isEngineRunning {
                    let engineName = owningContainerEngine?.displayName ?? "Container Engine"
                    if item.executionMode == .deferUntilUnlocked {
                        let deferred = DeferredCleanupQueueItem(
                            transactionID: txID,
                            planID: plan.id,
                            domain: item.domain,
                            path: targetPath,
                            displayName: item.displayName,
                            modelFamilyKey: item.modelFamilyKey,
                            associatedProject: item.associatedProject,
                            containerEngineRawValue: owningContainerEngine?.rawValue,
                            allocatedBytes: item.estimatedBytes,
                            expectedDeviceID: dev,
                            expectedInode: ino,
                            expectedMtimeSeconds: sec,
                            expectedMtimeNanoseconds: nsec,
                            blockingProcessName: item.activeLocks.first?.processName ?? engineName,
                            blockingPID: item.activeLocks.first?.processID,
                            blockingBundleIdentifier: item.activeLocks.first?.bundleIdentifier,
                            createdAt: now
                        )
                        if (try? deferredQueue.enqueue(deferred)) != nil {
                            plan.deferredItemIDs.append(deferred.id)
                            newlyDeferredCount += 1
                            recordApprovalOutcome(ProActionExecutionOutcome(
                                candidateToken: item.candidateToken,
                                domain: item.domain,
                                displayName: item.displayName,
                                status: .queuedUntilExit,
                                bytesAffected: item.estimatedBytes,
                                deferredItemID: deferred.id,
                                detail: "container_engine_running: \(engineName) is running; queued until unlocked"
                            ))
                        } else {
                            recordApprovalOutcome(ProActionExecutionOutcome(
                                candidateToken: item.candidateToken,
                                domain: item.domain,
                                displayName: item.displayName,
                                status: .failed,
                                detail: "Failed to persist deferred cleanup queue item"
                            ))
                        }
                    } else {
                        recordApprovalOutcome(ProActionExecutionOutcome(
                            candidateToken: item.candidateToken,
                            domain: item.domain,
                            displayName: item.displayName,
                            status: .skippedLocked,
                            detail: "container_engine_running: \(engineName) is currently running at approval time; skipped safely"
                        ))
                    }
                    continue
                }
            }

            // Gate 5: Fail-closed if lsof open-file probe is unavailable.
            guard let liveOpenPaths = openPaths else {
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .skippedProbeUnavailable,
                    detail: "lsof_probe_unavailable: unable to verify open file locks during approval (fail-closed)"
                ))
                continue
            }

            let isLocked = IdleStorageProbe.containsOpenFile(liveOpenPaths, matchingPath: targetPath)
            if isLocked {
                if item.executionMode == .deferUntilUnlocked {
                    let deferred = DeferredCleanupQueueItem(
                        transactionID: txID,
                        planID: plan.id,
                        domain: item.domain,
                        path: targetPath,
                        displayName: item.displayName,
                        modelFamilyKey: item.modelFamilyKey,
                        associatedProject: item.associatedProject,
                        containerEngineRawValue: owningContainerEngine?.rawValue,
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
                        newlyDeferredCount += 1
                        recordApprovalOutcome(ProActionExecutionOutcome(
                            candidateToken: item.candidateToken,
                            domain: item.domain,
                            displayName: item.displayName,
                            status: .queuedUntilExit,
                            bytesAffected: item.estimatedBytes,
                            deferredItemID: deferred.id,
                            detail: "Queued for exit-triggered cleanup after approval"
                        ))
                    } else {
                        recordApprovalOutcome(ProActionExecutionOutcome(
                            candidateToken: item.candidateToken,
                            domain: item.domain,
                            displayName: item.displayName,
                            status: .failed,
                            detail: "Failed to persist deferred cleanup queue item"
                        ))
                    }
                } else {
                    recordApprovalOutcome(ProActionExecutionOutcome(
                        candidateToken: item.candidateToken,
                        domain: item.domain,
                        displayName: item.displayName,
                        status: .skippedLocked,
                        detail: "Target is still locked by an open file handle at approval time; skipped safely"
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
                modifiedAt: Date(timeIntervalSince1970: TimeInterval(sec)),
                isRecommended: false,
                detail: item.rationale
            )
            approvedCandidates.append((candidate, item))
        }

        let trashDir = (isolatedTrashDirectory ?? homeDirectory.appendingPathComponent(".Trash", isDirectory: true))
            .standardizedFileURL
        var initialRecord: CleanupExecutionRecord?
        if !approvedCandidates.isEmpty {
            let existingIDs = Set(
                CleanupLedgerTransactions.shared.transact(.read, at: ledgerURL).snapshot.records.map(\.id)
            )
            let ledgerRecordID = existingIDs.contains(txID)
                ? "\(txID)_gui_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(6))"
                : txID
            let record = CleanupExecutionRecord(
                id: ledgerRecordID,
                candidates: approvedCandidates.map(\.0),
                freeBytesBefore: freeBefore,
                now: now
            )
            _ = CleanupLedgerTransactions.shared.transact(.begin(record), at: ledgerURL)
            initialRecord = record
        }

        var approvedTrashOutcomes: [TrashOutcome] = []
        for (candidate, item) in approvedCandidates {
            let outcome = await domainTrashExecutor(candidate.url, item.domain)
            approvedTrashOutcomes.append(outcome)
            if outcome.succeeded {
                trashedBytes += item.estimatedBytes
                recordApprovalOutcome(ProActionExecutionOutcome(
                    candidateToken: item.candidateToken,
                    domain: item.domain,
                    displayName: item.displayName,
                    status: .executedNow,
                    bytesAffected: item.estimatedBytes,
                    detail: "Approved by user and moved to Trash"
                ))
            } else {
                recordApprovalOutcome(ProActionExecutionOutcome(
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
        let allApprovalItemsProbeUnavailable = !approvalOutcomes.isEmpty
            && approvalOutcomes.allSatisfy { $0.status == .skippedProbeUnavailable }
            && approvedCandidates.isEmpty
            && newlyDeferredCount == 0
        if allApprovalItemsProbeUnavailable {
            plan.status = .pendingUserConfirmation
            plan.diagnostic = "lsof_probe_unavailable: approval kept pending for retry because open-file probe was transiently unavailable."
        } else {
            plan.status = excludedItemIDs.isEmpty ? .approved : .partiallyApproved
            plan.diagnostic = nil
        }
        plan.updatedAt = now
        planStore.upsert(plan)
        return plan
    }

    /// Rejects a single item from a pending plan and permanently records a shield for it in the shared ledger,
    /// removing the protected item from `plan.items` and transitioning empty plans to `.rejected`.
    @discardableResult
    public func rejectAndProtectItem(planID: String, itemID: String) throws -> ProPreferenceLedger {
        guard var plan = planStore.plan(id: planID),
              let item = plan.items.first(where: { $0.id == itemID }) else {
            throw ProAutopilotIPCError.protocolViolation("Pending plan item not found")
        }
        let resolvedGitRoot = item.domain == .staleWorktree
            ? item.targetPath.flatMap { resolveGitRepositoryRootForShield(targetPath: $0) }
            : nil
        let updatedLedger = try preferenceStore.mutateGUI { ledger in
            if let resolvedGitRoot {
                ledger.addGitRepoShield(resolvedGitRoot)
            } else if let path = item.targetPath {
                ledger.addPathShield(path)
            }
            if let family = item.modelFamilyKey {
                ledger.addModelFamilyShield(family)
            }
        }
        plan.items.removeAll { $0.id == itemID }
        plan.executedOutcomes.removeAll {
            $0.candidateToken == item.candidateToken && $0.status == .pendingUserConfirmation
        }
        plan.executedOutcomes.append(ProActionExecutionOutcome(
            candidateToken: item.candidateToken,
            domain: item.domain,
            displayName: item.displayName,
            status: .rejectedProtected,
            detail: "Rejected and permanently added to the local protection shield ledger"
        ))
        if plan.items.isEmpty {
            plan.status = .rejected
        }
        plan.updatedAt = clock()
        planStore.upsert(plan)
        return updatedLedger
    }

    private func resolveGitRepositoryRootForShield(targetPath: String) -> String? {
        let targetURL = URL(fileURLWithPath: targetPath).standardizedFileURL
        let parentDir = targetURL.deletingLastPathComponent()
        let resolvedParent = parentDir.resolvingSymlinksInPath().standardizedFileURL.path
        let boundRoot = authorizedWorkspaceRoots.first(where: {
            let canon = $0.resolvingSymlinksInPath().standardizedFileURL.path
            return resolvedParent == canon || resolvedParent.hasPrefix(canon + "/")
        }) ?? homeDirectory
        return ProjectArtifactScanner.locateGitRepository(for: parentDir, boundedBy: boundRoot).repoRoot?.path
    }

    private func checkGitPreflightBlock(
        targetPath: String,
        domain: ProAutopilotDomain,
        associatedProject: String?
    ) async -> (status: ProActionExecutionStatus, detail: String)? {
        let targetURL = URL(fileURLWithPath: targetPath).standardizedFileURL
        let parentDir = targetURL.deletingLastPathComponent()
        let requiresGitCheck = domain == .staleWorktree || associatedProject != nil
        guard requiresGitCheck else { return nil }

        let boundRoot: URL = {
            if let matchedWorkspace = authorizedWorkspaceRoots.first(where: {
                let canon = $0.resolvingSymlinksInPath().standardizedFileURL.path
                let resolvedParent = parentDir.resolvingSymlinksInPath().standardizedFileURL.path
                return resolvedParent == canon || resolvedParent.hasPrefix(canon + "/")
            }) {
                return matchedWorkspace
            }
            return homeDirectory
        }()

        let gitInfo = ProjectArtifactScanner.locateGitRepository(for: parentDir, boundedBy: boundRoot)
        guard let repoRoot = gitInfo.repoRoot else {
            if domain == .staleWorktree {
                return (
                    .skippedProbeUnavailable,
                    "git_probe_unavailable: unable to locate Git repository root for stale worktree target (fail-closed)"
                )
            }
            return nil
        }

        let liveStatus = await gitStatusProvider(repoRoot)
        switch liveStatus {
        case .clean:
            return nil
        case .dirty:
            return (
                .rejectedProtected,
                "git_worktree_dirty: target Git worktree has uncommitted changes (fail-closed)"
            )
        case .unavailable, .notGitRepository:
            return (
                .skippedProbeUnavailable,
                "git_probe_unavailable: unable to verify Git worktree status (fail-closed)"
            )
        }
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

    private func acquireApprovalSlot(planID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return inFlightApprovalPlanIDs.insert(planID).inserted
    }

    private func releaseApprovalSlot(planID: String) {
        lock.lock()
        defer { lock.unlock() }
        inFlightApprovalPlanIDs.remove(planID)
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
        customDarwinUserRoot: URL? = nil,
        authorizedWorkspaceRoots: [URL] = [],
        domains: Set<ProAutopilotDomain>? = nil,
        openFilesProvider: OpenFilesProvider = { await IdleStorageProbe.openPaths() },
        runningContainerEnginesProvider: RunningContainerEnginesProvider = {
            ContainerSimulatorAuditor.activeRunningEngines()
        },
        dormantModelMinimumBytes: Int64 = 200_000_000,
        now: Date = Date()
    ) async -> [ProInternalCandidateRecord] {
        var results: [ProInternalCandidateRecord] = []
        let policy = SafePathPolicy(
            homeDirectory: homeDirectory,
            optedInWorkspaceRoots: authorizedWorkspaceRoots
        )
        let wants: (ProAutopilotDomain) -> Bool = { domain in
            domains == nil || domains!.contains(domain)
        }
        let openPaths = await openFilesProvider()
        let activeLocksForPath: (String) -> [ProCandidateActiveLock] = { path in
            guard let live = openPaths else {
                return [ProCandidateActiveLock(processName: "lsof_probe_unavailable", openHandleCount: 1)]
            }
            if IdleStorageProbe.containsOpenFile(live, matchingPath: path) {
                return [ProCandidateActiveLock(processName: "open_file_handle", openHandleCount: 1)]
            }
            return []
        }

        if wants(.regenerableCache) {
            let candidates = await CleanupScanner(homeDirectory: homeDirectory).scan(includeApplicationCaches: false)
            for item in candidates where item.isRecommended && item.allocatedBytes > 0 {
                let path = item.url.standardizedFileURL.path
                guard let fileID = try? CleanupExecutionIdentity.capture(at: item.url, allowSymbolicLink: false) else {
                    continue
                }
                let idle = item.modifiedAt.map { max(0, Int(Date().timeIntervalSince($0) / 86_400)) }
                results.append(ProInternalCandidateRecord(
                    domain: .regenerableCache,
                    displayName: item.name,
                    displayLocation: redactPath(path, homeDirectory: homeDirectory),
                    targetPath: path,
                    estimatedBytes: item.allocatedBytes,
                    activeLocks: activeLocksForPath(path),
                    idleDays: idle,
                    rebuildCost: "可自动重建",
                    fileIdentity: fileID
                ))
            }
        }

        if wants(.codeSignClone) || wants(.orphanedAppSupport) {
            let traps = HiddenSpaceTrapScanner(
                configuration: HiddenSpaceTrapScanner.Configuration(
                    homeDirectory: homeDirectory,
                    customDarwinUserRoot: customDarwinUserRoot
                )
            ).scan(
                openFilePaths: openPaths,
                openFileProbeFailed: openPaths == nil
            )
            if wants(.codeSignClone) {
                for group in traps.codeSignCloneGroups {
                    for path in group.staleClonePaths {
                        let url = URL(fileURLWithPath: path)
                        guard let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                            continue
                        }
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
                        guard let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                            continue
                        }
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
            if wants(.orphanedAppSupport) {
                for item in traps.orphanedAppSupportItems where item.allocatedBytes > 0 {
                    let url = URL(fileURLWithPath: item.directoryPath).standardizedFileURL
                    guard let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                        continue
                    }
                    let idle = item.lastModifiedAt.map { max(0, Int(Date().timeIntervalSince($0) / 86_400)) }
                    results.append(ProInternalCandidateRecord(
                        domain: .orphanedAppSupport,
                        displayName: item.displayName,
                        displayLocation: redactPath(url.path, homeDirectory: homeDirectory),
                        targetPath: url.path,
                        estimatedBytes: item.allocatedBytes,
                        activeLocks: activeLocksForPath(url.path),
                        idleDays: idle,
                        rebuildCost: "已卸载应用残留数据，重装后可重建",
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
                openFilePaths: openPaths ?? [],
                now: now
            )
            if wants(.dormantModelWeight) {
                for entry in ledger.entries where entry.source != .ollama && !entry.isLocked && entry.exclusiveBytes >= dormantModelMinimumBytes {
                    guard let loc = entry.locationPath else { continue }
                    let url = URL(fileURLWithPath: loc).standardizedFileURL
                    // Ensure strict symmetry with execution/restore SafePathPolicy rules.
                    guard (try? policy.resolvedProAutopilotTarget(url, domain: .dormantModelWeight, now: now)) != nil,
                          let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                        continue
                    }
                    let idle = entry.modifiedAt.map { max(0, Int(now.timeIntervalSince($0) / 86_400)) }
                    results.append(ProInternalCandidateRecord(
                        domain: .dormantModelWeight,
                        displayName: entry.displayName,
                        displayLocation: entry.displayLocation,
                        targetPath: url.path,
                        modelFamilyKey: entry.familyKey,
                        estimatedBytes: entry.exclusiveBytes,
                        activeLocks: activeLocksForPath(url.path),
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
                    let fullURL = kvRoot.appendingPathComponent(item.displayLocation).standardizedFileURL
                    guard let fileID = try? CleanupExecutionIdentity.capture(at: fullURL, allowSymbolicLink: false) else {
                        continue
                    }
                    results.append(ProInternalCandidateRecord(
                        domain: .deadMLXKVCache,
                        displayName: fullURL.lastPathComponent,
                        displayLocation: "~/.mlx-serve/\(item.displayLocation)",
                        targetPath: fullURL.path,
                        estimatedBytes: item.allocatedBytes,
                        activeLocks: activeLocksForPath(fullURL.path),
                        rebuildCost: "推理时自动重建 KV 缓存",
                        fileIdentity: fileID
                    ))
                }
            }
            if wants(.orphanModelBlob) {
                for blob in ledger.orphanBlobs where blob.allocatedBytes > 0 {
                    guard LocalModelStorageInspector.evaluatePartialBlobEligibility(
                        blob,
                        ollamaGraphIsComplete: ledger.ollamaGraphIsComplete,
                        now: now
                    ) == .eligibleForTrash else {
                        continue
                    }
                    guard let rawPath = blob.filePath else { continue }
                    let url = URL(fileURLWithPath: rawPath).standardizedFileURL
                    guard let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                        continue
                    }
                    let idle = blob.modifiedAt.map { max(0, Int(now.timeIntervalSince($0) / 86_400)) }
                    results.append(ProInternalCandidateRecord(
                        domain: .orphanModelBlob,
                        displayName: blob.fileName,
                        displayLocation: blob.displayLocation,
                        targetPath: url.path,
                        estimatedBytes: blob.allocatedBytes,
                        activeLocks: activeLocksForPath(url.path),
                        idleDays: idle,
                        rebuildCost: "中断下载分片，拉取时自动续传",
                        fileIdentity: fileID
                    ))
                }
                // Fail-closed: when lsof probe failed (`openPaths == nil`), skip orphanedHubBlobs
                // discovery so potentially active Hugging Face downloads are never surfaced.
                if openPaths != nil, let review = ledger.cacheReview {
                    for hubItem in review.orphanedHubBlobs where hubItem.allocatedBytes > 0 {
                        let expandedPath: String
                        if hubItem.displayLocation.hasPrefix("~/") {
                            expandedPath = homeDirectory
                                .appendingPathComponent(String(hubItem.displayLocation.dropFirst(2)))
                                .standardizedFileURL.path
                        } else {
                            expandedPath = URL(fileURLWithPath: hubItem.displayLocation).standardizedFileURL.path
                        }
                        let url = URL(fileURLWithPath: expandedPath)
                        guard let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                            continue
                        }
                        results.append(ProInternalCandidateRecord(
                            domain: .orphanModelBlob,
                            displayName: url.lastPathComponent,
                            displayLocation: hubItem.displayLocation,
                            targetPath: url.path,
                            estimatedBytes: hubItem.allocatedBytes,
                            activeLocks: activeLocksForPath(url.path),
                            rebuildCost: "脱链 Hugging Face 分片，按需重新下载",
                            fileIdentity: fileID
                        ))
                    }
                }
            }
        }

        if wants(.packageStoreOrphan), let liveOpen = openPaths {
            let storeChecks: [(String, PackageStoreStorageBreakdown)] = [
                ("uv 死缓存", PackageStoreStorageInspector.inspectUVCache(
                    root: homeDirectory.appendingPathComponent(".cache/uv", isDirectory: true),
                    openFilePaths: liveOpen
                )),
                ("pnpm 孤立块", PackageStoreStorageInspector.inspectPNPMStore(
                    root: homeDirectory.appendingPathComponent("Library/pnpm/store", isDirectory: true),
                    openFilePaths: liveOpen
                )),
                ("Homebrew 已装归档", PackageStoreStorageInspector.inspectHomebrewDownloads(
                    cacheDirectory: homeDirectory.appendingPathComponent("Library/Caches/Homebrew", isDirectory: true),
                    openFilePaths: liveOpen
                ))
            ]
            for (label, breakdown) in storeChecks {
                for rawPath in breakdown.reclaimablePaths {
                    let url = URL(fileURLWithPath: rawPath).standardizedFileURL
                    guard let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                        continue
                    }
                    var st = stat()
                    guard url.path.withCString({ Darwin.lstat($0, &st) }) == 0 else { continue }
                    let bytes = max(1, Int64(st.st_blocks) * 512)
                    results.append(ProInternalCandidateRecord(
                        domain: .packageStoreOrphan,
                        displayName: "\(label): \(url.lastPathComponent)",
                        displayLocation: redactPath(url.path, homeDirectory: homeDirectory),
                        targetPath: url.path,
                        estimatedBytes: bytes,
                        activeLocks: activeLocksForPath(url.path),
                        rebuildCost: "包管理器按需重新拉取",
                        fileIdentity: fileID
                    ))
                }
            }
        }

        if wants(.coldAgentSession) {
            let coldCandidates = discoverColdAgentSessions(
                homeDirectory: homeDirectory,
                openPaths: openPaths,
                activeLocksForPath: activeLocksForPath
            )
            results.append(contentsOf: coldCandidates)
        }

        if wants(.staleWorktree) {
            let slimmer = AgentWorktreeSlimmer(
                homeDirectory: homeDirectory,
                workspaceRoots: authorizedWorkspaceRoots.isEmpty ? nil : authorizedWorkspaceRoots,
                openFileProbe: { openPaths }
            )
            let artifacts = await slimmer.scan(now: now)
            for artifact in artifacts where artifact.allocatedBytes > 0 {
                let url = artifact.directory.standardizedFileURL
                guard (try? policy.resolvedProAutopilotTarget(url, domain: .staleWorktree, now: now)) != nil,
                      let fileID = try? CleanupExecutionIdentity.capture(at: url, allowSymbolicLink: false) else {
                    continue
                }
                results.append(ProInternalCandidateRecord(
                    domain: .staleWorktree,
                    displayName: "\(artifact.worktree.lastPathComponent)/\(artifact.kind)",
                    displayLocation: redactPath(url.path, homeDirectory: homeDirectory),
                    targetPath: url.path,
                    estimatedBytes: artifact.allocatedBytes,
                    activeLocks: activeLocksForPath(url.path),
                    associatedProject: artifact.worktree.lastPathComponent,
                    rebuildCost: "构建产物可重新编译生成",
                    fileIdentity: fileID
                ))
            }
        }

        if wants(.containerVirtualDisk) {
            let runningEngines = runningContainerEnginesProvider()
            for engine in ContainerEngineKind.allCases {
                let diskFiles = engine.locateVirtualDiskFiles(homeDirectory: homeDirectory)
                for diskFile in diskFiles where diskFile.allocatedBytes > 0 {
                    guard (try? policy.resolvedProAutopilotTarget(diskFile.url, domain: .containerVirtualDisk, now: now)) != nil,
                          let fileID = try? CleanupExecutionIdentity.capture(at: diskFile.url, allowSymbolicLink: false) else {
                        continue
                    }
                    var locks = activeLocksForPath(diskFile.url.path)
                    if runningEngines.contains(engine),
                       !locks.contains(where: { $0.processName == engine.displayName }) {
                        locks.append(ProCandidateActiveLock(
                            processName: engine.displayName,
                            openHandleCount: 1
                        ))
                    }
                    let idle = diskFile.modifiedAt.map { max(0, Int(now.timeIntervalSince($0) / 86_400)) }
                    results.append(ProInternalCandidateRecord(
                        domain: .containerVirtualDisk,
                        displayName: "\(engine.displayName) 虚拟磁盘",
                        displayLocation: redactPath(diskFile.url.path, homeDirectory: homeDirectory),
                        targetPath: diskFile.url.path,
                        containerEngine: engine,
                        estimatedBytes: diskFile.allocatedBytes,
                        activeLocks: locks,
                        idleDays: idle,
                        rebuildCost: "重启容器引擎后重建虚拟盘",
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

    private static func discoverColdAgentSessions(
        homeDirectory: URL,
        openPaths: [String]?,
        activeLocksForPath: (String) -> [ProCandidateActiveLock],
        minimumIdleDays: Int = 14,
        now: Date = Date()
    ) -> [ProInternalCandidateRecord] {
        let cutoff = now.addingTimeInterval(-TimeInterval(minimumIdleDays) * 86_400)
        let sessionRoots: [(label: String, url: URL)] = [
            ("Codex 历史冷会话", homeDirectory.appendingPathComponent(".codex/sessions", isDirectory: true)),
            ("Orca 历史冷会话", homeDirectory.appendingPathComponent("Library/Application Support/orca/agy-sessions", isDirectory: true)),
            ("Orca 临时会话草稿", homeDirectory.appendingPathComponent("Library/Application Support/orca/chat-scratch", isDirectory: true))
        ]
        var found: [ProInternalCandidateRecord] = []
        let fm = FileManager.default

        for (label, root) in sessionRoots {
            var rootStat = stat()
            guard root.path.withCString({ Darwin.lstat($0, &rootStat) }) == 0,
                  (rootStat.st_mode & S_IFMT) == S_IFDIR else { continue }
            guard let children = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for name in children.sorted().prefix(128) {
                let lower = name.lowercased()
                if lower == ".env" || lower.hasPrefix(".env.") || lower == "auth.json" || lower == "credentials.json" {
                    continue
                }
                let childURL = root.appendingPathComponent(name, isDirectory: false).standardizedFileURL
                var childStat = stat()
                guard childURL.path.withCString({ Darwin.lstat($0, &childStat) }) == 0,
                      childStat.st_dev == rootStat.st_dev else { continue }
                let type = childStat.st_mode & S_IFMT
                guard type == S_IFREG || type == S_IFDIR else { continue }
                let mod = Date(timeIntervalSince1970: TimeInterval(childStat.st_mtimespec.tv_sec))
                guard mod <= cutoff else { continue }
                guard let fileID = try? CleanupExecutionIdentity.capture(at: childURL, allowSymbolicLink: false) else {
                    continue
                }
                let bytes: Int64
                if type == S_IFREG {
                    bytes = max(0, Int64(childStat.st_blocks) * 512)
                } else {
                    bytes = directoryAllocatedBytes(at: childURL, expectedDevice: rootStat.st_dev)
                }
                guard bytes > 0 else { continue }
                let locks = activeLocksForPath(childURL.path)
                let idle = max(minimumIdleDays, Int(now.timeIntervalSince(mod) / 86_400))
                found.append(ProInternalCandidateRecord(
                    domain: .coldAgentSession,
                    displayName: "\(label): \(name)",
                    displayLocation: redactPath(childURL.path, homeDirectory: homeDirectory),
                    targetPath: childURL.path,
                    estimatedBytes: bytes,
                    activeLocks: locks,
                    idleDays: idle,
                    rebuildCost: "仅归档旧会话记录，不影响账号与记忆",
                    fileIdentity: fileID
                ))
            }
        }
        return found
    }

    private static func directoryAllocatedBytes(at root: URL, expectedDevice: dev_t) -> Int64 {
        var total: Int64 = 0
        var stack: [URL] = [root]
        var remaining = 20_000
        while let current = stack.popLast(), remaining > 0 {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: current.path) else { continue }
            for name in names {
                if remaining <= 0 { break }
                remaining -= 1
                let child = current.appendingPathComponent(name, isDirectory: false)
                var st = stat()
                guard child.path.withCString({ Darwin.lstat($0, &st) }) == 0,
                      st.st_dev == expectedDevice else { continue }
                let type = st.st_mode & S_IFMT
                if type == S_IFREG {
                    total += max(0, Int64(st.st_blocks) * 512)
                } else if type == S_IFDIR {
                    stack.append(child)
                }
            }
        }
        return total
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

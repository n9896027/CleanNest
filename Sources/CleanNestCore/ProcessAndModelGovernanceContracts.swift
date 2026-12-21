import Foundation

/// Immutable four-tuple process identity used across Port Radar, Runtime Process Tree,
/// System Status, Pro Turbo, and Autopilot to prevent stale-PID reuse bugs.
public struct ProcessIdentityQuadruple: Codable, Equatable, Hashable, Sendable {
    public let pid: Int32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let ownerUserID: UInt32
    public let executablePathFingerprint: String?

    public init(
        pid: Int32,
        startSeconds: UInt64,
        startMicroseconds: UInt64,
        ownerUserID: UInt32,
        executablePathFingerprint: String?
    ) {
        self.pid = pid
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.ownerUserID = ownerUserID
        self.executablePathFingerprint = executablePathFingerprint
    }

    public init(node: AgentProcessNode) {
        self.pid = node.pid
        self.startSeconds = node.startSeconds
        self.startMicroseconds = node.startMicroseconds
        self.ownerUserID = node.ownerUserID
        self.executablePathFingerprint = node.executablePathFingerprint
    }

    public func matches(_ live: ProcessIdentityQuadruple) -> Bool {
        guard pid == live.pid,
              startSeconds == live.startSeconds,
              startMicroseconds == live.startMicroseconds,
              ownerUserID == live.ownerUserID else {
            return false
        }
        if let expectedFP = executablePathFingerprint, let liveFP = live.executablePathFingerprint {
            return expectedFP == liveFP
        }
        return executablePathFingerprint == live.executablePathFingerprint
    }
}

public enum ProcessActionEntrySurface: String, Codable, Equatable, Sendable {
    case portRadar
    case localModelService
    case systemStatusMemoryRanking
    case runtimeOrphanTree
    case proPerformanceSession
    case proAutopilot
}

public enum ProcessInvalidationReason: String, Codable, Equatable, Sendable {
    case pidReusedOrIdentityChanged
    case hostRecovered
    case managedServiceProtected
    case portRadarLocateOnly
    case delegatedToLocalModelManager
    case forceKillProhibitedInAutomation
}

public enum ProcessRevalidationDecision: Equatable, Sendable {
    case eligibleForGentleTermination
    case eligibleForConfirmedForceKill
    case locateOnly(reason: ProcessInvalidationReason)
    case invalidated(reason: ProcessInvalidationReason)

    public var allowsTermination: Bool {
        switch self {
        case .eligibleForGentleTermination, .eligibleForConfirmedForceKill:
            return true
        case .locateOnly, .invalidated:
            return false
        }
    }
}

/// Shared process identity and host-protection verifier across all runtime surfaces.
public enum ProcessIdentityReverifier {
    public static func revalidate(
        selectedIdentity: ProcessIdentityQuadruple,
        liveIdentity: ProcessIdentityQuadruple?,
        hostCurrentlyAlive: Bool,
        isManagedSystemOrDaemonService: Bool,
        isLocalModelRuntime: Bool,
        entrySurface: ProcessActionEntrySurface,
        requestForceKill: Bool = false
    ) -> ProcessRevalidationDecision {
        if entrySurface == .portRadar {
            return .locateOnly(reason: .portRadarLocateOnly)
        }
        if isLocalModelRuntime && entrySurface != .localModelService {
            return .locateOnly(reason: .delegatedToLocalModelManager)
        }
        if isManagedSystemOrDaemonService {
            return .invalidated(reason: .managedServiceProtected)
        }
        if entrySurface == .proAutopilot && requestForceKill {
            return .invalidated(reason: .forceKillProhibitedInAutomation)
        }
        guard let liveIdentity, selectedIdentity.matches(liveIdentity) else {
            return .invalidated(reason: .pidReusedOrIdentityChanged)
        }
        if hostCurrentlyAlive && (entrySurface == .runtimeOrphanTree || entrySurface == .proAutopilot) {
            return .invalidated(reason: .hostRecovered)
        }
        return requestForceKill ? .eligibleForConfirmedForceKill : .eligibleForGentleTermination
    }
}

// MARK: - Shared Read-Only Local Model & Vault Storage Index

public enum ModelFileLifecycleState: Codable, Equatable, Hashable, Sendable {
    case ready
    case inUseByRuntime(runtimeName: String)
    case downloadingInProgress
    case locateOnly(reason: String)
}

public struct SharedModelFileRecord: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let source: LocalModelStorageSource
    public let displayName: String
    public let displayPath: String
    public let volumeID: UInt64
    public let isAPFSVolume: Bool
    public let inode: UInt64
    public let logicalBytes: Int64
    public let exclusiveBytes: Int64
    public let sharedBytes: Int64
    public let contentDigest: String?
    public let lifecycleState: ModelFileLifecycleState

    public init(
        id: String,
        source: LocalModelStorageSource,
        displayName: String,
        displayPath: String,
        volumeID: UInt64,
        isAPFSVolume: Bool,
        inode: UInt64,
        logicalBytes: Int64,
        exclusiveBytes: Int64,
        sharedBytes: Int64 = 0,
        contentDigest: String? = nil,
        lifecycleState: ModelFileLifecycleState = .ready
    ) {
        self.id = id
        self.source = source
        self.displayName = displayName
        self.displayPath = displayPath
        self.volumeID = volumeID
        self.isAPFSVolume = isAPFSVolume
        self.inode = inode
        self.logicalBytes = max(0, logicalBytes)
        self.exclusiveBytes = max(0, exclusiveBytes)
        self.sharedBytes = max(0, sharedBytes)
        self.contentDigest = contentDigest
        self.lifecycleState = lifecycleState
    }
}

public enum ModelCoWCloneEligibility: Equatable, Sendable {
    case eligibleSameAPFSVolume
    case ineligibleCrossVolume
    case ineligibleNonAPFS
    case ineligibleInUse(runtimeName: String)
    case ineligibleDownloading
    case ineligibleLocateOnly(reason: String)
    case ineligibleSameInode
    case ineligibleSizeOrDigestMismatch

    public var canPromiseCloneDeduplication: Bool {
        self == .eligibleSameAPFSVolume
    }
}

public struct ModelStorageDuplicateGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let canonical: SharedModelFileRecord
    public let duplicates: [SharedModelFileRecord]
    public let skippedReasons: [String: ModelCoWCloneEligibility]

    public var estimatedSameVolumeReclaimableBytes: Int64 {
        duplicates.reduce(Int64(0)) { $0 + $1.exclusiveBytes }
    }

    public init(
        id: String,
        canonical: SharedModelFileRecord,
        duplicates: [SharedModelFileRecord],
        skippedReasons: [String: ModelCoWCloneEligibility]
    ) {
        self.id = id
        self.canonical = canonical
        self.duplicates = duplicates
        self.skippedReasons = skippedReasons
    }
}

/// Shared read-only model index unifying Local Models and Pro Model Storage views.
/// Invariant: cross-volume pairs never receive a CoW clone promise, and active, downloading,
/// or locate-only files always produce deterministic exclusion reasons.
public enum SharedModelStorageIndex {
    public static func evaluateCoWEligibility(
        canonical: SharedModelFileRecord,
        candidate: SharedModelFileRecord
    ) -> ModelCoWCloneEligibility {
        switch canonical.lifecycleState {
        case .inUseByRuntime(let name):
            return .ineligibleInUse(runtimeName: name)
        case .downloadingInProgress:
            return .ineligibleDownloading
        case .locateOnly(let reason):
            return .ineligibleLocateOnly(reason: reason)
        case .ready:
            break
        }

        switch candidate.lifecycleState {
        case .inUseByRuntime(let name):
            return .ineligibleInUse(runtimeName: name)
        case .downloadingInProgress:
            return .ineligibleDownloading
        case .locateOnly(let reason):
            return .ineligibleLocateOnly(reason: reason)
        case .ready:
            break
        }

        guard canonical.isAPFSVolume && candidate.isAPFSVolume else {
            return .ineligibleNonAPFS
        }
        guard canonical.volumeID == candidate.volumeID else {
            return .ineligibleCrossVolume
        }
        guard canonical.inode != candidate.inode else {
            return .ineligibleSameInode
        }
        guard canonical.logicalBytes == candidate.logicalBytes,
              let d1 = canonical.contentDigest, !d1.isEmpty,
              let d2 = candidate.contentDigest, d1 == d2 else {
            return .ineligibleSizeOrDigestMismatch
        }
        return .eligibleSameAPFSVolume
    }

    public static func buildDuplicateGroups(
        from records: [SharedModelFileRecord]
    ) -> [ModelStorageDuplicateGroup] {
        let grouped = Dictionary(grouping: records.filter { ($0.contentDigest?.isEmpty == false) }) {
            $0.contentDigest ?? ""
        }
        var results: [ModelStorageDuplicateGroup] = []

        for (digest, members) in grouped.sorted(by: { $0.key < $1.key }) where members.count >= 2 {
            let readyAPFSVolumeCounts = Dictionary(
                grouping: members.filter { $0.lifecycleState == .ready && $0.isAPFSVolume },
                by: \.volumeID
            ).mapValues(\.count)

            let ordered = members.sorted { lhs, rhs in
                let lhsReady = (lhs.lifecycleState == .ready)
                let rhsReady = (rhs.lifecycleState == .ready)
                if lhsReady != rhsReady { return lhsReady }
                if lhs.isAPFSVolume != rhs.isAPFSVolume { return lhs.isAPFSVolume }
                let lhsVolCount = readyAPFSVolumeCounts[lhs.volumeID] ?? 0
                let rhsVolCount = readyAPFSVolumeCounts[rhs.volumeID] ?? 0
                if lhsVolCount != rhsVolCount { return lhsVolCount > rhsVolCount }
                return lhs.id < rhs.id
            }
            guard let canonical = ordered.first else { continue }
            var eligibleDuplicates: [SharedModelFileRecord] = []
            var skipped: [String: ModelCoWCloneEligibility] = [:]

            for candidate in ordered.dropFirst() {
                let verdict = evaluateCoWEligibility(canonical: canonical, candidate: candidate)
                if verdict.canPromiseCloneDeduplication {
                    eligibleDuplicates.append(candidate)
                } else {
                    skipped[candidate.id] = verdict
                }
            }

            if !eligibleDuplicates.isEmpty || !skipped.isEmpty {
                results.append(
                    ModelStorageDuplicateGroup(
                        id: digest,
                        canonical: canonical,
                        duplicates: eligibleDuplicates,
                        skippedReasons: skipped
                    )
                )
            }
        }

        return results
    }

    /// Projects a legacy `LocalModelStorageEntry` into a deterministic read-only lifecycle state.
    public static func lifecycleState(for entry: LocalModelStorageEntry) -> ModelFileLifecycleState {
        if entry.isLocked {
            let reasonText = entry.lockReasons.map { "\($0.kind.rawValue): \($0.detail)" }.joined(separator: "; ")
            return .inUseByRuntime(runtimeName: reasonText)
        }
        if entry.locationPath == nil {
            return .locateOnly(reason: "仅记录来源摘要，未映射可验证的本机路径。")
        }
        return .ready
    }
}

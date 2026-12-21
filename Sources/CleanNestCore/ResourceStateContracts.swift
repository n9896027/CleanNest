import Foundation

/// Six-state resource lifecycle model preventing uninspected views from displaying
/// misleading zeros and guaranteeing cancellation never overwrites the last valid snapshot.
public enum ResourceLoadState<Snapshot: Equatable & Sendable>: Equatable, Sendable {
    case unchecked
    case loading(previousValid: Snapshot?, lastValidAt: Date?, startedAt: Date)
    case emptyVerified(capturedAt: Date, skippedCount: Int)
    case filteredEmpty(snapshot: Snapshot, totalUnfilteredCount: Int, capturedAt: Date)
    case permissionRestricted(skippedCount: Int, previousValid: Snapshot?, lastValidAt: Date?, reason: String)
    case ready(snapshot: Snapshot, capturedAt: Date, isStale: Bool)
    case failed(message: String, previousValid: Snapshot?, lastValidAt: Date?)
    case cancelled(previousValid: Snapshot?, lastValidAt: Date?)

    /// Zero counts may only be displayed once an actual snapshot exists.
    public var allowsZeroValueDisplay: Bool {
        switch self {
        case .emptyVerified, .filteredEmpty, .ready:
            return true
        case .unchecked, .loading, .permissionRestricted, .failed, .cancelled:
            return false
        }
    }

    public var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    public var lastValidSnapshot: Snapshot? {
        switch self {
        case .ready(let snapshot, _, _), .filteredEmpty(let snapshot, _, _):
            return snapshot
        case .loading(let previous, _, _),
             .permissionRestricted(_, let previous, _, _),
             .failed(_, let previous, _),
             .cancelled(let previous, _):
            return previous
        case .unchecked, .emptyVerified:
            return nil
        }
    }

    public var lastValidTimestamp: Date? {
        switch self {
        case .ready(_, let date, _), .emptyVerified(let date, _), .filteredEmpty(_, _, let date):
            return date
        case .loading(_, let date, _),
             .permissionRestricted(_, _, let date, _),
             .failed(_, _, let date),
             .cancelled(_, let date):
            return date
        case .unchecked:
            return nil
        }
    }

    public var skippedItemCount: Int {
        switch self {
        case .emptyVerified(_, let count), .permissionRestricted(let count, _, _, _):
            return max(0, count)
        default:
            return 0
        }
    }

    /// Formats a metric count safely: unchecked / unverified states render an em-dash instead of `0`.
    public func formattedCount(_ count: Int?) -> String {
        guard allowsZeroValueDisplay, let count else {
            return "—"
        }
        return "\(max(0, count))"
    }

    public func transitioningToLoading(at now: Date = Date()) -> ResourceLoadState<Snapshot> {
        .loading(previousValid: lastValidSnapshot, lastValidAt: lastValidTimestamp, startedAt: now)
    }

    /// Cancelling an in-flight refresh strictly preserves the last valid snapshot and timestamp.
    public func transitioningToCancelled() -> ResourceLoadState<Snapshot> {
        .cancelled(previousValid: lastValidSnapshot, lastValidAt: lastValidTimestamp)
    }

    public func transitioningToFailed(_ message: String) -> ResourceLoadState<Snapshot> {
        .failed(message: message, previousValid: lastValidSnapshot, lastValidAt: lastValidTimestamp)
    }
}

/// Resource domains participating in cross-page refresh generation isolation.
public enum ResourceRefreshDomain: String, CaseIterable, Codable, Hashable, Sendable {
    case runtimeProcesses
    case portRadar
    case localModels
    case agentWorkspace
    case cleanup
    case spaceAdvisor
    case diskBrowser
    case systemStatus
    case devDoctor
    case proCockpit
}

public struct RefreshGenerationToken: Equatable, Hashable, Sendable {
    public let domain: ResourceRefreshDomain
    public let generation: UInt64
    public let startedAt: Date

    public init(domain: ResourceRefreshDomain, generation: UInt64, startedAt: Date) {
        self.domain = domain
        self.generation = generation
        self.startedAt = startedAt
    }
}

/// Tracks monotonic request generations per resource domain so fast page switches
/// only accept the active generation and stale async completions never overwrite newer data.
public struct PageRefreshGenerationCoordinator: Equatable, Sendable {
    private var activeGenerations: [ResourceRefreshDomain: UInt64] = [:]
    private var cancelledGenerations: [ResourceRefreshDomain: Set<UInt64>] = [:]
    private var inFlightDomains: Set<ResourceRefreshDomain> = []

    public init() {}

    public func currentGeneration(for domain: ResourceRefreshDomain) -> UInt64 {
        activeGenerations[domain] ?? 0
    }

    public func isInFlight(_ domain: ResourceRefreshDomain) -> Bool {
        inFlightDomains.contains(domain)
    }

    /// Starts a new generation for `domain`, superseding any earlier in-flight request.
    public mutating func beginRequest(
        for domain: ResourceRefreshDomain,
        at now: Date = Date()
    ) -> RefreshGenerationToken {
        let next = (activeGenerations[domain] ?? 0) &+ 1
        activeGenerations[domain] = next
        inFlightDomains.insert(domain)
        return RefreshGenerationToken(domain: domain, generation: next, startedAt: now)
    }

    /// Cancels the active request for `domain` by marking its generation cancelled and advancing
    /// the counter so late responses cannot commit.
    public mutating func cancelActiveRequest(for domain: ResourceRefreshDomain) {
        if let active = activeGenerations[domain] {
            var set = cancelledGenerations[domain] ?? []
            set.insert(active)
            cancelledGenerations[domain] = set
            activeGenerations[domain] = active &+ 1
        }
        inFlightDomains.remove(domain)
    }

    /// Returns true ONLY if `token` is still the latest uncancelled generation for its domain.
    public mutating func commitResultIfCurrent(for token: RefreshGenerationToken) -> Bool {
        guard activeGenerations[token.domain] == token.generation else {
            return false
        }
        if cancelledGenerations[token.domain]?.contains(token.generation) == true {
            return false
        }
        inFlightDomains.remove(token.domain)
        return true
    }

    public func isTokenCurrent(_ token: RefreshGenerationToken) -> Bool {
        guard activeGenerations[token.domain] == token.generation else {
            return false
        }
        return cancelledGenerations[token.domain]?.contains(token.generation) != true
    }

    /// Switching segments within the same destination (e.g., Cleanup Recommended vs All Items,
    /// or Processes vs Ports) must never trigger an implicit full-disk scan.
    public static func shouldTriggerFullDiskScan(
        from previousRoute: NavigationRoute,
        to nextRoute: NavigationRoute
    ) -> Bool {
        if previousRoute.destination == nextRoute.destination {
            return false
        }
        return false
    }
}

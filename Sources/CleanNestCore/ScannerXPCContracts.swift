import Foundation

public enum CleanNestScannerService {
    public static let bundleIdentifier = "com.zone.cleannest.scanner"
    public static let protocolVersion = 11
}

/// The XPC boundary intentionally transports only JSON `Data`. This keeps the
/// exported Objective-C surface small and avoids granting arbitrary secure-
/// coding classes to the connection.
@objc public protocol CleanNestScannerXPCProtocol {
    func protocolVersion(withReply reply: @escaping (Int) -> Void)
    func scanCleanup(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func scanDisk(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func scanSystemData(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func scanAgentWorkspace(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func progress(for requestID: String, withReply reply: @escaping (Data?) -> Void)
    func cancel(requestID: String, withReply reply: @escaping () -> Void)
}

public enum ScannerOperationKind: String, Codable, Sendable {
    case cleanup
    case disk
    case agentWorkspace
    case systemData
}

public enum ScannerProgressStage: String, Codable, Sendable {
    case preparing
    case cleanupCaches
    case cleanupPersonalFiles
    case cleanupWorkspaceArtifacts
    case diskContents
    case diskEvidence
    case agentWorkspaceMetadata
    case systemDataInventory
    case completed
}

public struct AgentWorkspaceScannerRequest: Codable, Equatable, Sendable {
    public let requestID: String
    public let homeDirectory: URL
    public let previousObservation: AgentWorkspaceObservation?
    public let ruleCatalog: AgentRuleCatalog
    public let providers: [AgentWorkspaceProvider]?
    public let detailProvider: AgentWorkspaceProvider?

    public init(
        requestID: String = UUID().uuidString,
        homeDirectory: URL,
        previousObservation: AgentWorkspaceObservation?,
        ruleCatalog: AgentRuleCatalog = .builtIn,
        providers: [AgentWorkspaceProvider]? = nil,
        detailProvider: AgentWorkspaceProvider? = nil
    ) {
        self.requestID = requestID
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.previousObservation = previousObservation
        self.ruleCatalog = ruleCatalog
        self.providers = providers
        self.detailProvider = detailProvider
    }
}

public struct AgentWorkspaceScannerResponse: Codable, Equatable, Sendable {
    public let requestID: String
    public let result: AgentWorkspaceScanResult
    public let elapsedSeconds: Double

    public init(requestID: String, result: AgentWorkspaceScanResult, elapsedSeconds: Double) {
        self.requestID = requestID
        self.result = result
        self.elapsedSeconds = elapsedSeconds
    }
}

public struct ScannerServiceProgress: Codable, Equatable, Sendable {
    public let requestID: String
    public let operation: ScannerOperationKind
    public let stage: ScannerProgressStage
    public let completed: Int
    public let total: Int
    public let currentName: String
    public let partialReport: DiskReport?
    public let cacheHitCount: Int
    public let scannedCount: Int

    public init(
        requestID: String,
        operation: ScannerOperationKind,
        stage: ScannerProgressStage,
        completed: Int = 0,
        total: Int = 0,
        currentName: String = "",
        partialReport: DiskReport? = nil,
        cacheHitCount: Int = 0,
        scannedCount: Int = 0
    ) {
        self.requestID = requestID
        self.operation = operation
        self.stage = stage
        self.completed = completed
        self.total = total
        self.currentName = String(currentName.prefix(160))
        self.partialReport = partialReport
        self.cacheHitCount = cacheHitCount
        self.scannedCount = scannedCount
    }
}

public struct CleanupScannerRequest: Codable, Equatable, Sendable {
    public let requestID: String
    public let homeDirectory: URL
    public let includeApplicationCaches: Bool
    public let includeMediaAndDuplicates: Bool
    public let developerMode: Bool
    public let workspaceRoots: [URL]
    public let projectArtifactMinimumInactiveDays: Int
    public let projectArtifactDormantThresholdDays: Int

    public init(
        requestID: String = UUID().uuidString,
        homeDirectory: URL,
        includeApplicationCaches: Bool,
        includeMediaAndDuplicates: Bool,
        developerMode: Bool,
        workspaceRoots: [URL] = [],
        projectArtifactMinimumInactiveDays: Int = ProjectArtifactScanConfiguration.defaultMinimumInactiveDays,
        projectArtifactDormantThresholdDays: Int = ProjectArtifactScanConfiguration.defaultDormantThresholdDays
    ) {
        self.requestID = requestID
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.includeApplicationCaches = includeApplicationCaches
        self.includeMediaAndDuplicates = includeMediaAndDuplicates
        self.developerMode = developerMode
        self.workspaceRoots = workspaceRoots.map(\.standardizedFileURL)
        self.projectArtifactMinimumInactiveDays = max(0, min(projectArtifactMinimumInactiveDays, 365))
        self.projectArtifactDormantThresholdDays = ProjectArtifactScanConfiguration.clampedDormantThresholdDays(
            projectArtifactDormantThresholdDays
        )
    }

    private enum CodingKeys: String, CodingKey {
        case requestID
        case homeDirectory
        case includeApplicationCaches
        case includeMediaAndDuplicates
        case developerMode
        case workspaceRoots
        case projectArtifactMinimumInactiveDays
        case projectArtifactDormantThresholdDays
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            requestID: try container.decode(String.self, forKey: .requestID),
            homeDirectory: try container.decode(URL.self, forKey: .homeDirectory),
            includeApplicationCaches: try container.decode(Bool.self, forKey: .includeApplicationCaches),
            includeMediaAndDuplicates: try container.decode(Bool.self, forKey: .includeMediaAndDuplicates),
            developerMode: try container.decode(Bool.self, forKey: .developerMode),
            workspaceRoots: try container.decodeIfPresent([URL].self, forKey: .workspaceRoots) ?? [],
            projectArtifactMinimumInactiveDays: try container.decodeIfPresent(
                Int.self,
                forKey: .projectArtifactMinimumInactiveDays
            ) ?? ProjectArtifactScanConfiguration.defaultMinimumInactiveDays,
            projectArtifactDormantThresholdDays: try container.decodeIfPresent(
                Int.self,
                forKey: .projectArtifactDormantThresholdDays
            ) ?? ProjectArtifactScanConfiguration.defaultDormantThresholdDays
        )
    }
}

public struct CleanupScannerResponse: Codable, Equatable, Sendable {
    public let requestID: String
    public let candidates: [CleanupCandidate]
    public let insights: CleanupScanInsights
    public let session: CleanupScanSession
    public let elapsedSeconds: Double
    public let protectedHotArtifacts: [ProjectArtifactHotNotice]

    public init(
        requestID: String,
        candidates: [CleanupCandidate],
        insights: CleanupScanInsights,
        session: CleanupScanSession,
        elapsedSeconds: Double,
        protectedHotArtifacts: [ProjectArtifactHotNotice] = []
    ) {
        self.requestID = requestID
        self.candidates = candidates
        self.insights = insights
        self.session = session
        self.elapsedSeconds = elapsedSeconds
        self.protectedHotArtifacts = protectedHotArtifacts
    }

    private enum CodingKeys: String, CodingKey {
        case requestID
        case candidates
        case insights
        case session
        case elapsedSeconds
        case protectedHotArtifacts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            requestID: try container.decode(String.self, forKey: .requestID),
            candidates: try container.decode([CleanupCandidate].self, forKey: .candidates),
            insights: try container.decode(CleanupScanInsights.self, forKey: .insights),
            session: try container.decode(CleanupScanSession.self, forKey: .session),
            elapsedSeconds: try container.decode(Double.self, forKey: .elapsedSeconds),
            protectedHotArtifacts: try container.decodeIfPresent([ProjectArtifactHotNotice].self, forKey: .protectedHotArtifacts) ?? []
        )
    }
}

public struct DiskScannerRequest: Codable, Equatable, Sendable {
    public let requestID: String
    public let root: URL
    public let homeDirectory: URL
    public let cache: DiskScanCacheStore
    public let mode: DiskScanMode
    public let previousEvidence: DiskEvidenceReport?
    public let includeProtectedLocations: Bool

    private enum CodingKeys: String, CodingKey {
        case requestID
        case root
        case homeDirectory
        case cache
        case mode
        case previousEvidence
        case includeProtectedLocations
    }

    public init(
        requestID: String = UUID().uuidString,
        root: URL,
        homeDirectory: URL,
        cache: DiskScanCacheStore,
        mode: DiskScanMode,
        previousEvidence: DiskEvidenceReport?,
        includeProtectedLocations: Bool = true
    ) {
        self.requestID = requestID
        self.root = root.standardizedFileURL
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.cache = cache
        self.mode = mode
        self.previousEvidence = previousEvidence
        self.includeProtectedLocations = includeProtectedLocations
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            requestID: try container.decode(String.self, forKey: .requestID),
            root: try container.decode(URL.self, forKey: .root),
            homeDirectory: try container.decode(URL.self, forKey: .homeDirectory),
            cache: try container.decode(DiskScanCacheStore.self, forKey: .cache),
            mode: try container.decode(DiskScanMode.self, forKey: .mode),
            previousEvidence: try container.decodeIfPresent(DiskEvidenceReport.self, forKey: .previousEvidence),
            includeProtectedLocations: try container.decodeIfPresent(Bool.self, forKey: .includeProtectedLocations) ?? true
        )
    }
}

public struct DiskScannerResponse: Codable, Equatable, Sendable {
    public let requestID: String
    public let outcome: DiskScanOutcome
    public let evidence: DiskEvidenceReport

    public init(requestID: String, outcome: DiskScanOutcome, evidence: DiskEvidenceReport) {
        self.requestID = requestID
        self.outcome = outcome
        self.evidence = evidence
    }
}

public enum ScannerServiceCodec {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        // Keep Foundation's full-precision reference-date representation.
        // Cleanup evidence compares file identities exactly before mutation;
        // millisecond rounding would make an unchanged file look replaced.
        encoder.dateEncodingStrategy = .deferredToDate
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        return try decoder.decode(type, from: data)
    }
}

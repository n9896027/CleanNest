import Foundation

public enum WidgetSnapshotStoreError: LocalizedError, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case payloadTooLarge(actualBytes: Int, maximumBytes: Int)
    case fileTooLarge(actualBytes: Int, maximumBytes: Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "不支持的小组件快照 schema 版本：\(version)。"
        case .payloadTooLarge(let actualBytes, let maximumBytes):
            return "小组件快照体积（\(actualBytes) 字节）超出上限（\(maximumBytes) 字节）。"
        case .fileTooLarge(let actualBytes, let maximumBytes):
            return "小组件快照文件（\(actualBytes) 字节）超出安全读取上限（\(maximumBytes) 字节）。"
        }
    }
}

/// Compact 5-bucket unified memory summary embedded in `CleanNestWidgetSnapshot`.
/// Guarantees non-negative values and `sum(usedBuckets) <= totalPhysicalBytes`.
public struct WidgetMemorySandboxSummary: Codable, Equatable, Hashable, Sendable {
    public let totalPhysicalBytes: Int64
    public let kernelWiredAndCompressedBytes: Int64
    public let localModelRuntimeBytes: Int64
    public let agentAndMCPBytes: Int64
    public let containersAndVMsBytes: Int64
    public let generalAppsBytes: Int64
    public let freeAndReclaimableBytes: Int64
    public let highestComfortableTier: ModelFitTier?

    private enum CodingKeys: String, CodingKey {
        case totalPhysicalBytes
        case kernelWiredAndCompressedBytes
        case localModelRuntimeBytes
        case agentAndMCPBytes
        case containersAndVMsBytes
        case generalAppsBytes
        case freeAndReclaimableBytes
        case highestComfortableTier
    }

    public init(
        totalPhysicalBytes: Int64,
        kernelWiredAndCompressedBytes: Int64,
        localModelRuntimeBytes: Int64,
        agentAndMCPBytes: Int64,
        containersAndVMsBytes: Int64,
        generalAppsBytes: Int64,
        highestComfortableTier: ModelFitTier? = nil
    ) {
        let total = max(0, totalPhysicalBytes)
        let rawBuckets = [
            max(0, kernelWiredAndCompressedBytes),
            max(0, localModelRuntimeBytes),
            max(0, agentAndMCPBytes),
            max(0, containersAndVMsBytes),
            max(0, generalAppsBytes)
        ]
        let rawSum = UnifiedMemorySandboxCalculator.saturatingSum(rawBuckets)
        let clamped: [Int64] = rawSum <= total
            ? rawBuckets
            : UnifiedMemorySandboxCalculator.clampProportionally(rawBuckets, to: total)

        let used = UnifiedMemorySandboxCalculator.saturatingSum(clamped)
        self.totalPhysicalBytes = total
        self.kernelWiredAndCompressedBytes = clamped[0]
        self.localModelRuntimeBytes = clamped[1]
        self.agentAndMCPBytes = clamped[2]
        self.containersAndVMsBytes = clamped[3]
        self.generalAppsBytes = clamped[4]
        self.freeAndReclaimableBytes = max(0, total - used)
        self.highestComfortableTier = highestComfortableTier
    }

    public init(sandbox: UnifiedMemorySandboxSnapshot) {
        self.init(
            totalPhysicalBytes: sandbox.totalPhysicalBytes,
            kernelWiredAndCompressedBytes: sandbox.kernelWiredAndCompressedBytes,
            localModelRuntimeBytes: sandbox.localModelRuntimeBytes,
            agentAndMCPBytes: sandbox.agentAndMCPBytes,
            containersAndVMsBytes: sandbox.containersAndVMsBytes,
            generalAppsBytes: sandbox.generalAppsBytes,
            highestComfortableTier: sandbox.highestComfortableTier
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            totalPhysicalBytes: try container.decode(Int64.self, forKey: .totalPhysicalBytes),
            kernelWiredAndCompressedBytes: try container.decode(Int64.self, forKey: .kernelWiredAndCompressedBytes),
            localModelRuntimeBytes: try container.decode(Int64.self, forKey: .localModelRuntimeBytes),
            agentAndMCPBytes: try container.decode(Int64.self, forKey: .agentAndMCPBytes),
            containersAndVMsBytes: try container.decode(Int64.self, forKey: .containersAndVMsBytes),
            generalAppsBytes: try container.decode(Int64.self, forKey: .generalAppsBytes),
            highestComfortableTier: try container.decodeIfPresent(ModelFitTier.self, forKey: .highestComfortableTier)
        )
    }

    public var totalUsedBytes: Int64 {
        UnifiedMemorySandboxCalculator.saturatingSum([
            kernelWiredAndCompressedBytes,
            localModelRuntimeBytes,
            agentAndMCPBytes,
            containersAndVMsBytes,
            generalAppsBytes
        ])
    }

    public var usedPercent: Double {
        guard totalPhysicalBytes > 0 else { return 0 }
        let value = (Double(totalUsedBytes) / Double(totalPhysicalBytes)) * 100.0
        guard value.isFinite else { return 0 }
        return min(100, max(0, value))
    }
}

/// Strictly redacted, `< 4 KB` shared snapshot powering both Track 5A (native
/// desktop HUD panels) and Track 5B (conditional WidgetKit extension).
///
/// Never stores paths, CLI arguments, environment variables, or credentials.
public struct CleanNestWidgetSnapshot: Codable, Equatable, Sendable {
    public typealias MemorySandboxSummary = WidgetMemorySandboxSummary

    public static let currentSchemaVersion = 1
    public static let maximumSerializedBytes = 4_096
    public static let maximumActiveModelCount = 6
    public static let maximumModelNameLength = 64
    public static let maximumIncidentSummaryLength = 120

    public let schemaVersion: Int
    public let generatedAt: Date
    public let memorySandbox: WidgetMemorySandboxSummary
    public let activeLocalModelNames: [String]
    public let safeModelHeadroomBytes: Int64
    public let apfsAvailableBytes: Int64
    public let reclaimableCandidateBytes: Int64
    public let orphanMCPCount: Int
    public let listeningPortCount: Int
    public let latestIncidentSummary: String?
    public let latestIncidentAt: Date?
    public let pressureLevel: MemoryPressureLevel

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case generatedAt
        case memorySandbox
        case activeLocalModelNames
        case safeModelHeadroomBytes
        case apfsAvailableBytes
        case reclaimableCandidateBytes
        case orphanMCPCount
        case listeningPortCount
        case latestIncidentSummary
        case latestIncidentAt
        case pressureLevel
    }

    public init(
        schemaVersion: Int = CleanNestWidgetSnapshot.currentSchemaVersion,
        generatedAt: Date = Date(),
        memorySandbox: WidgetMemorySandboxSummary,
        activeLocalModelNames: [String] = [],
        safeModelHeadroomBytes: Int64,
        apfsAvailableBytes: Int64,
        reclaimableCandidateBytes: Int64,
        orphanMCPCount: Int = 0,
        listeningPortCount: Int = 0,
        latestIncidentSummary: String? = nil,
        latestIncidentAt: Date? = nil,
        pressureLevel: MemoryPressureLevel = .unknown
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.memorySandbox = memorySandbox
        self.activeLocalModelNames = RuntimeTelemetryRedactor.sanitizeModelNames(
            activeLocalModelNames,
            maxCount: Self.maximumActiveModelCount,
            maxLength: Self.maximumModelNameLength
        )
        self.safeModelHeadroomBytes = max(0, safeModelHeadroomBytes)
        self.apfsAvailableBytes = max(0, apfsAvailableBytes)
        self.reclaimableCandidateBytes = max(0, reclaimableCandidateBytes)
        self.orphanMCPCount = max(0, orphanMCPCount)
        self.listeningPortCount = max(0, listeningPortCount)
        if let rawSummary = latestIncidentSummary {
            let cleaned = RuntimeTelemetryRedactor.sanitizeSummaryText(
                rawSummary,
                maxLength: Self.maximumIncidentSummaryLength
            )
            self.latestIncidentSummary = cleaned.isEmpty ? nil : cleaned
        } else {
            self.latestIncidentSummary = nil
        }
        self.latestIncidentAt = self.latestIncidentSummary == nil ? nil : latestIncidentAt
        self.pressureLevel = pressureLevel
    }

    public init(
        generatedAt: Date = Date(),
        sandbox: UnifiedMemorySandboxSnapshot,
        activeLocalModelNames: [String] = [],
        apfsAvailableBytes: Int64,
        reclaimableCandidateBytes: Int64,
        orphanMCPCount: Int = 0,
        listeningPortCount: Int = 0,
        latestIncident: IncidentSnapshot? = nil
    ) {
        self.init(
            schemaVersion: Self.currentSchemaVersion,
            generatedAt: generatedAt,
            memorySandbox: WidgetMemorySandboxSummary(sandbox: sandbox),
            activeLocalModelNames: activeLocalModelNames,
            safeModelHeadroomBytes: sandbox.safeModelHeadroomBytes,
            apfsAvailableBytes: apfsAvailableBytes,
            reclaimableCandidateBytes: reclaimableCandidateBytes,
            orphanMCPCount: orphanMCPCount,
            listeningPortCount: listeningPortCount,
            latestIncidentSummary: latestIncident?.triggerSummary,
            latestIncidentAt: latestIncident?.capturedAt,
            pressureLevel: sandbox.pressureLevel
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .schemaVersion)
        guard version == Self.currentSchemaVersion else {
            throw WidgetSnapshotStoreError.unsupportedSchemaVersion(version)
        }
        self.init(
            schemaVersion: version,
            generatedAt: try container.decode(Date.self, forKey: .generatedAt),
            memorySandbox: try container.decode(WidgetMemorySandboxSummary.self, forKey: .memorySandbox),
            activeLocalModelNames: try container.decodeIfPresent([String].self, forKey: .activeLocalModelNames) ?? [],
            safeModelHeadroomBytes: try container.decode(Int64.self, forKey: .safeModelHeadroomBytes),
            apfsAvailableBytes: try container.decode(Int64.self, forKey: .apfsAvailableBytes),
            reclaimableCandidateBytes: try container.decode(Int64.self, forKey: .reclaimableCandidateBytes),
            orphanMCPCount: try container.decodeIfPresent(Int.self, forKey: .orphanMCPCount) ?? 0,
            listeningPortCount: try container.decodeIfPresent(Int.self, forKey: .listeningPortCount) ?? 0,
            latestIncidentSummary: try container.decodeIfPresent(String.self, forKey: .latestIncidentSummary),
            latestIncidentAt: try container.decodeIfPresent(Date.self, forKey: .latestIncidentAt),
            pressureLevel: try container.decodeIfPresent(MemoryPressureLevel.self, forKey: .pressureLevel) ?? .unknown
        )
    }

    /// Encodes the snapshot to compact deterministic JSON and enforces the `< 4 KB` budget.
    public func encodedJSONData() throws -> Data {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw WidgetSnapshotStoreError.unsupportedSchemaVersion(schemaVersion)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(self)
        guard data.count < Self.maximumSerializedBytes else {
            throw WidgetSnapshotStoreError.payloadTooLarge(
                actualBytes: data.count,
                maximumBytes: Self.maximumSerializedBytes
            )
        }
        return data
    }
}

/// Atomic reader/writer for `CleanNestWidgetSnapshot`.
///
/// Writes to `primaryURL` (default `CleanNestDataPaths.widgetSnapshot()`) and,
/// only when an App Group mirror URL is explicitly supplied by the caller,
/// mirrors the exact redacted bytes atomically to that container path as well.
/// Never queries or requires `com.apple.security.application-groups` implicitly.
public struct WidgetSnapshotStore: Sendable {
    public static let maximumReadableFileBytes = 65_536

    public let primaryURL: URL
    public let appGroupMirrorURL: URL?

    public init(
        primaryURL: URL = CleanNestDataPaths.widgetSnapshot(),
        appGroupMirrorURL: URL? = nil
    ) {
        self.primaryURL = primaryURL.standardizedFileURL
        self.appGroupMirrorURL = appGroupMirrorURL?.standardizedFileURL
    }

    @discardableResult
    public func save(_ snapshot: CleanNestWidgetSnapshot) throws -> Int {
        try Self.save(snapshot, to: primaryURL, mirrorTo: appGroupMirrorURL)
    }

    public func load() throws -> CleanNestWidgetSnapshot? {
        if let primary = try Self.load(from: primaryURL) {
            return primary
        }
        if let mirrorURL = appGroupMirrorURL, mirrorURL != primaryURL {
            return try Self.load(from: mirrorURL)
        }
        return nil
    }

    public func clear() throws {
        try Self.clear(at: primaryURL, mirrorAt: appGroupMirrorURL)
    }

    @discardableResult
    public static func save(
        _ snapshot: CleanNestWidgetSnapshot,
        to url: URL = CleanNestDataPaths.widgetSnapshot(),
        mirrorTo appGroupMirrorURL: URL? = nil
    ) throws -> Int {
        let data = try snapshot.encodedJSONData()
        let primary = url.standardizedFileURL
        try writeAtomically(data, to: primary)

        if let mirror = appGroupMirrorURL?.standardizedFileURL, mirror != primary {
            try writeAtomically(data, to: mirror)
        }
        return data.count
    }

    public static func load(
        from url: URL = CleanNestDataPaths.widgetSnapshot()
    ) throws -> CleanNestWidgetSnapshot? {
        let standardized = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path) else { return nil }

        let attributes = try FileManager.default.attributesOfItem(atPath: standardized.path)
        if let fileSize = (attributes[.size] as? NSNumber)?.intValue,
           fileSize > maximumReadableFileBytes {
            throw WidgetSnapshotStoreError.fileTooLarge(
                actualBytes: fileSize,
                maximumBytes: maximumReadableFileBytes
            )
        }

        let data = try Data(contentsOf: standardized, options: [.mappedIfSafe])
        guard data.count <= maximumReadableFileBytes else {
            throw WidgetSnapshotStoreError.fileTooLarge(
                actualBytes: data.count,
                maximumBytes: maximumReadableFileBytes
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CleanNestWidgetSnapshot.self, from: data)
    }

    public static func clear(
        at url: URL = CleanNestDataPaths.widgetSnapshot(),
        mirrorAt appGroupMirrorURL: URL? = nil
    ) throws {
        let primary = url.standardizedFileURL
        if FileManager.default.fileExists(atPath: primary.path) {
            try FileManager.default.removeItem(at: primary)
        }
        if let mirror = appGroupMirrorURL?.standardizedFileURL,
           mirror != primary,
           FileManager.default.fileExists(atPath: mirror.path) {
            try FileManager.default.removeItem(at: mirror)
        }
    }

    private static func writeAtomically(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}

import Foundation

public enum WidgetSnapshotStoreError: LocalizedError, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case payloadTooLarge(actualBytes: Int, maximumBytes: Int)
    case fileTooLarge(actualBytes: Int, maximumBytes: Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return CoreText.format("不支持的小组件快照 schema 版本：%@。", "\(version)")
        case .payloadTooLarge(let actualBytes, let maximumBytes):
            return CoreText.format("小组件快照体积（%@ 字节）超出上限（%@ 字节）。", "\(actualBytes)", "\(maximumBytes)")
        case .fileTooLarge(let actualBytes, let maximumBytes):
            return CoreText.format("小组件快照文件（%@ 字节）超出安全读取上限（%@ 字节）。", "\(actualBytes)", "\(maximumBytes)")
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
                IncidentSummaryNormalizer.humanized(rawSummary),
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

    /// Encodes the snapshot to compact deterministic JSON and enforces the `< 4 KB` budget,
    /// progressively trimming multi-byte strings if needed before throwing.
    public func encodedJSONData() throws -> Data {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw WidgetSnapshotStoreError.unsupportedSchemaVersion(schemaVersion)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(self)
        if data.count < Self.maximumSerializedBytes {
            return data
        }

        // Progressive multi-byte UTF-8 / JSON-escape fallback so saving never fails due to CJK/Emoji strings
        for (maxModels, maxModelChars, maxSummaryChars) in [(4, 40, 72), (2, 28, 48), (0, 0, 24)] {
            let compactModels = Array(activeLocalModelNames.prefix(maxModels)).map { String($0.prefix(maxModelChars)) }
            let compactSummary = latestIncidentSummary.map { String($0.prefix(maxSummaryChars)) }
            let trimmed = CleanNestWidgetSnapshot(
                schemaVersion: schemaVersion,
                generatedAt: generatedAt,
                memorySandbox: memorySandbox,
                activeLocalModelNames: compactModels,
                safeModelHeadroomBytes: safeModelHeadroomBytes,
                apfsAvailableBytes: apfsAvailableBytes,
                reclaimableCandidateBytes: reclaimableCandidateBytes,
                orphanMCPCount: orphanMCPCount,
                listeningPortCount: listeningPortCount,
                latestIncidentSummary: compactSummary,
                latestIncidentAt: latestIncidentAt,
                pressureLevel: pressureLevel
            )
            let fallbackData = try encoder.encode(trimmed)
            if fallbackData.count < Self.maximumSerializedBytes {
                return fallbackData
            }
        }

        throw WidgetSnapshotStoreError.payloadTooLarge(
            actualBytes: data.count,
            maximumBytes: Self.maximumSerializedBytes
        )
    }

    /// Returns a copy updated with fresher listening-port or orphan-MCP counts
    /// retained by `RuntimeGuardSummaryCache` (or active live snapshots) so UI
    /// previews and floating HUD cards reflect fresh scans immediately without
    /// waiting for debounced disk writes.
    public func applyingRetainedRuntimeSummary(
        cache: RuntimeGuardSummaryCache,
        activePortRadar: LocalPortRadarSnapshot = .empty,
        activeProcessTopology: AgentProcessTopologySnapshot = .empty
    ) -> CleanNestWidgetSnapshot {
        let latestPortTimestamp = maxTimestamp(
            activePortRadar.capturedAt == .distantPast ? nil : activePortRadar.capturedAt,
            cache.portSampledAt
        )
        let latestOrphanTimestamp = maxTimestamp(
            activeProcessTopology.capturedAt == .distantPast ? nil : activeProcessTopology.capturedAt,
            cache.orphanSampledAt
        )
        let hasFresherPorts = latestPortTimestamp.map { $0 > generatedAt } ?? false
        let hasFresherOrphans = latestOrphanTimestamp.map { $0 > generatedAt } ?? false
        let resolvedPorts = cache.resolvedListeningPortCount(activeSnapshot: activePortRadar)
        let resolvedOrphans = cache.resolvedOrphanMCPCount(activeSnapshot: activeProcessTopology)

        let nextPortCount = hasFresherPorts ? resolvedPorts : listeningPortCount
        let nextOrphanCount = hasFresherOrphans ? resolvedOrphans : orphanMCPCount
        guard nextPortCount != listeningPortCount || nextOrphanCount != orphanMCPCount else {
            return self
        }

        var nextGeneratedAt = generatedAt
        if hasFresherPorts, let latestPortTimestamp, latestPortTimestamp > nextGeneratedAt {
            nextGeneratedAt = latestPortTimestamp
        }
        if hasFresherOrphans, let latestOrphanTimestamp, latestOrphanTimestamp > nextGeneratedAt {
            nextGeneratedAt = latestOrphanTimestamp
        }

        return CleanNestWidgetSnapshot(
            schemaVersion: schemaVersion,
            generatedAt: nextGeneratedAt,
            memorySandbox: memorySandbox,
            activeLocalModelNames: activeLocalModelNames,
            safeModelHeadroomBytes: safeModelHeadroomBytes,
            apfsAvailableBytes: apfsAvailableBytes,
            reclaimableCandidateBytes: reclaimableCandidateBytes,
            orphanMCPCount: nextOrphanCount,
            listeningPortCount: nextPortCount,
            latestIncidentSummary: latestIncidentSummary,
            latestIncidentAt: latestIncidentAt,
            pressureLevel: pressureLevel
        )
    }

    private func maxTimestamp(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case (let a?, let b?): return max(a, b)
        case (let a?, nil): return a
        case (nil, let b?): return b
        case (nil, nil): return nil
        }
    }
}

/// Lightweight summary metrics retained in memory after heavy runtime snapshots
/// (`LocalPortRadarSnapshot`, `AgentProcessTopologySnapshot`) are released on
/// page deactivation, so `CleanNestWidgetSnapshot`, Desktop HUD cards, and
/// `IncidentTelemetrySample` never revert to `0`.
public struct RuntimeGuardSummaryCache: Equatable, Sendable {
    public private(set) var listeningPortCount: Int
    public private(set) var lanExposedPortCount: Int
    public private(set) var portSampledAt: Date?
    public private(set) var orphanMCPCount: Int
    public private(set) var orphanSampledAt: Date?

    public init(
        listeningPortCount: Int = 0,
        lanExposedPortCount: Int = 0,
        portSampledAt: Date? = nil,
        orphanMCPCount: Int = 0,
        orphanSampledAt: Date? = nil
    ) {
        self.listeningPortCount = max(0, listeningPortCount)
        self.lanExposedPortCount = max(0, lanExposedPortCount)
        self.portSampledAt = portSampledAt == .distantPast ? nil : portSampledAt
        self.orphanMCPCount = max(0, orphanMCPCount)
        self.orphanSampledAt = orphanSampledAt == .distantPast ? nil : orphanSampledAt
    }

    public mutating func record(portRadar snapshot: LocalPortRadarSnapshot) {
        guard snapshot.capturedAt != .distantPast else { return }
        if let existing = portSampledAt, snapshot.capturedAt < existing {
            return
        }
        listeningPortCount = max(0, snapshot.uniquePortCount)
        lanExposedPortCount = max(0, snapshot.lanExposedCount)
        portSampledAt = snapshot.capturedAt
    }

    public mutating func record(portSummary summary: LocalPortRadarScanner.ListeningPortSummary) {
        guard summary.capturedAt != .distantPast else { return }
        if let existing = portSampledAt, summary.capturedAt < existing {
            return
        }
        listeningPortCount = max(0, summary.uniquePortCount)
        lanExposedPortCount = max(0, summary.lanExposedCount)
        portSampledAt = summary.capturedAt
    }

    public mutating func record(processTopology snapshot: AgentProcessTopologySnapshot) {
        guard snapshot.capturedAt != .distantPast else { return }
        if let existing = orphanSampledAt, snapshot.capturedAt < existing {
            return
        }
        orphanMCPCount = max(0, snapshot.orphanCount)
        orphanSampledAt = snapshot.capturedAt
    }

    /// Seeds counts from a previously persisted widget snapshot only when no
    /// live scan has occurred in this session, leaving sample timestamps `nil`
    /// so explicit or HUD refreshes still perform a live probe.
    public mutating func seedIfUninitialized(from widgetSnapshot: CleanNestWidgetSnapshot) {
        if portSampledAt == nil {
            listeningPortCount = max(0, widgetSnapshot.listeningPortCount)
        }
        if orphanSampledAt == nil {
            orphanMCPCount = max(0, widgetSnapshot.orphanMCPCount)
        }
    }

    public func isPortSampleStale(now: Date = Date(), maxAge: TimeInterval = 30) -> Bool {
        guard let portSampledAt else { return true }
        return now.timeIntervalSince(portSampledAt) >= maxAge
    }

    public func isOrphanSampleStale(now: Date = Date(), maxAge: TimeInterval = 60) -> Bool {
        guard let orphanSampledAt else { return true }
        return now.timeIntervalSince(orphanSampledAt) >= maxAge
    }

    /// True during cold start before either Port Radar or a lightweight socket
    /// summary probe has captured a live sample in this session.
    public func needsInitialPortProbe(activeSnapshot: LocalPortRadarSnapshot) -> Bool {
        portSampledAt == nil && activeSnapshot.capturedAt == .distantPast
    }

    public func resolvedListeningPortCount(activeSnapshot: LocalPortRadarSnapshot) -> Int {
        if activeSnapshot.capturedAt != .distantPast {
            if let portSampledAt, portSampledAt > activeSnapshot.capturedAt {
                return max(0, listeningPortCount)
            }
            return max(0, activeSnapshot.uniquePortCount)
        }
        return max(0, listeningPortCount)
    }

    public func resolvedLANExposedPortCount(activeSnapshot: LocalPortRadarSnapshot) -> Int {
        if activeSnapshot.capturedAt != .distantPast {
            if let portSampledAt, portSampledAt > activeSnapshot.capturedAt {
                return max(0, lanExposedPortCount)
            }
            return max(0, activeSnapshot.lanExposedCount)
        }
        return max(0, lanExposedPortCount)
    }

    public func resolvedOrphanMCPCount(activeSnapshot: AgentProcessTopologySnapshot) -> Int {
        if activeSnapshot.capturedAt != .distantPast {
            if let orphanSampledAt, orphanSampledAt > activeSnapshot.capturedAt {
                return max(0, orphanMCPCount)
            }
            return max(0, activeSnapshot.orphanCount)
        }
        return max(0, orphanMCPCount)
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

/// Throttling policy for background App Group snapshot mirroring and WidgetKit
/// timeline reloads when the floating Desktop HUD is disabled.
public enum WidgetBackgroundRefreshPolicy {
    public static let defaultAppGroupRefreshInterval: TimeInterval = 5 * 60
    public static let defaultTimelineReloadInterval: TimeInterval = 5 * 60

    public static func shouldRefreshAppGroupSnapshot(
        desktopWidgetsEnabled: Bool,
        hasAppGroupMirror: Bool,
        lastSnapshotAt: Date?,
        now: Date = Date(),
        minimumInterval: TimeInterval = defaultAppGroupRefreshInterval
    ) -> Bool {
        guard !desktopWidgetsEnabled, hasAppGroupMirror else { return false }
        guard let lastSnapshotAt else { return true }
        return now.timeIntervalSince(lastSnapshotAt) >= minimumInterval
    }

    public static func shouldReloadWidgetKitTimelines(
        hasAppGroupMirror: Bool,
        lastReloadAt: Date?,
        now: Date = Date(),
        minimumInterval: TimeInterval = defaultTimelineReloadInterval
    ) -> Bool {
        guard hasAppGroupMirror else { return false }
        guard let lastReloadAt else { return true }
        return now.timeIntervalSince(lastReloadAt) >= minimumInterval
    }
}

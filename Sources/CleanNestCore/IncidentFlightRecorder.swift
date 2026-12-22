import Foundation

public enum IncidentSummaryNormalizer {
    /// Normalizes legacy raw-English thermal state suffixes (e.g. `(热状态: nominal)`)
    /// into clear, localized plain-language Chinese without losing temperature readings.
    public static func humanized(_ raw: String) -> String {
        var result = raw
        let replacements: [(String, String)] = [
            ("（热状态：nominal）", "（未触发系统降频）"),
            ("(热状态: nominal)", "（未触发系统降频）"),
            ("（热状态：unknown）", "（未触发系统降频）"),
            ("(热状态: unknown)", "（未触发系统降频）"),
            ("（热状态：fair）", "（热状态：温升）"),
            ("(热状态: fair)", "（热状态：温升）"),
            ("（热状态：serious）", "（热状态：高温降频）"),
            ("(热状态: serious)", "（热状态：高温降频）"),
            ("（热状态：critical）", "（热状态：严重过热）"),
            ("(热状态: critical)", "（热状态：严重过热）"),
            ("系统热状态进入 nominal", "系统散热正常（未触发降频）"),
            ("系统热状态进入 fair", "系统热状态：温升"),
            ("系统热状态进入 serious", "系统热状态：高温降频"),
            ("系统热状态进入 critical", "系统热状态：严重过热")
        ]
        for (target, replacement) in replacements where result.contains(target) {
            result = result.replacingOccurrences(of: target, with: replacement)
        }
        return result
    }
}

public enum IncidentTriggerKind: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case memoryPressureEscalation
    case swapSpike
    case thermalEscalation

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .memoryPressureEscalation: return "内存压力跃升"
        case .swapSpike: return "Swap 激增"
        case .thermalEscalation: return "温度与热状态告警"
        }
    }
}

/// Shared strict redaction utility for incident flight-recorder snapshots and
/// desktop widget snapshots. Ensures zero raw CLI arguments, zero filesystem
/// paths, and zero credentials/tokens can ever be serialized to disk.
enum RuntimeTelemetryRedactor {
    private static let secretIndicators: [String] = [
        "api_key",
        "apikey",
        "api-key",
        "access_token",
        "refresh_token",
        "auth_token",
        "token",
        "secret",
        "password",
        "passwd",
        "bearer",
        "credential",
        "private_key",
        "private-key"
    ]

    private static let secretTokenPrefixes: [String] = [
        "sk-",
        "pk-",
        "ghp_",
        "gho_",
        "ghu_",
        "ghs_",
        "github_pat_",
        "xoxb-",
        "xoxp-",
        "xoxa-",
        "akia",
        "eyj"
    ]

    static func sanitizeFinite(
        _ value: Double?,
        minimum: Double? = nil,
        maximum: Double? = nil
    ) -> Double? {
        guard var value, value.isFinite else { return nil }
        if let minimum { value = max(minimum, value) }
        if let maximum { value = min(maximum, value) }
        return value
    }

    static func sanitizeProcessDisplayName(_ raw: String, maxLength: Int = 64) -> String {
        let stripped = stripControlCharacters(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return "unknown" }

        var working = stripped

        // If the value starts like a filesystem path outside an `.app` bundle,
        // drop any trailing CLI arguments after the first whitespace.
        if looksLikeFilesystemPath(working) {
            let lowered = working.lowercased()
            if lowered.contains(".app/") {
                working = truncateBeforeCLIArgumentOrPathToken(working)
            } else if let firstSpace = working.firstIndex(where: \.isWhitespace) {
                working = String(working[..<firstSpace])
            }
            working = basenameFromPath(working)
        } else {
            working = truncateBeforeCLIArgumentOrPathToken(working)
            if working.contains("/") || working.contains("\\") {
                working = basenameFromPath(working)
            }
        }

        let trimmed = working.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "." || trimmed == ".." {
            return "unknown"
        }
        if containsSecretMarker(trimmed) || trimmed.contains("://") || trimmed.contains("=") {
            return "<redacted>"
        }
        return String(trimmed.prefix(max(1, maxLength)))
    }

    static func sanitizeModelNames(
        _ rawNames: [String],
        maxCount: Int,
        maxLength: Int
    ) -> [String] {
        guard maxCount > 0, maxLength > 0 else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(min(rawNames.count, maxCount))

        for raw in rawNames {
            guard result.count < maxCount else { break }
            let cleaned = stripControlCharacters(raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }

            let lowered = cleaned.lowercased()
            if looksLikeFilesystemPath(cleaned)
                || cleaned.contains("\\")
                || cleaned.contains("..")
                || cleaned.contains("://")
                || lowered.hasPrefix("file:")
                || lowered.contains("/users/")
                || lowered.hasPrefix("users/")
                || lowered.contains("/volumes/")
                || lowered.contains("/library/")
                || lowered.contains("/private/")
                || lowered.contains("/tmp/")
                || lowered.contains("/var/")
                || cleaned.contains("=")
                || containsCLIFlagToken(cleaned)
                || containsSecretMarker(cleaned) {
                continue
            }

            // Allow at most one `/` for canonical org/model short IDs
            // (e.g. `mlx-community/Qwen2.5-32B-Instruct-4bit`), rejecting deeper paths.
            let slashCount = cleaned.filter { $0 == "/" }.count
            guard slashCount <= 1 else { continue }
            if slashCount == 1 {
                let parts = cleaned.split(separator: "/", omittingEmptySubsequences: false)
                guard parts.count == 2,
                      !parts[0].isEmpty,
                      !parts[1].isEmpty,
                      !parts[0].contains(where: \.isWhitespace) else {
                    continue
                }
            }

            let bounded = String(cleaned.prefix(maxLength))
            if seen.insert(bounded.lowercased()).inserted {
                result.append(bounded)
            }
        }
        return result
    }

    static func sanitizeSummaryText(_ raw: String, maxLength: Int) -> String {
        guard maxLength > 0 else { return "" }
        let normalized = stripControlCharacters(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return "" }

        let tokens = normalized.split(omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
        var sanitizedTokens: [String] = []
        sanitizedTokens.reserveCapacity(tokens.count)
        var scrubNextValueToken = false

        for rawToken in tokens {
            let token = String(rawToken)
            if scrubNextValueToken {
                scrubNextValueToken = false
                if !shouldScrubSummaryToken(token) {
                    if sanitizedTokens.last != "<redacted>" {
                        sanitizedTokens.append("<redacted>")
                    }
                    continue
                }
            }
            if shouldScrubSummaryToken(token) {
                if sanitizedTokens.last != "<redacted>" {
                    sanitizedTokens.append("<redacted>")
                }
                let trimmed = token.trimmingCharacters(in: CharacterSet(charactersIn: "()[]{}<>\"'`,;。；:"))
                let expectsSeparateValue = !trimmed.contains("=")
                    && (isCLIFlagToken(trimmed) || containsSecretMarker(trimmed))
                scrubNextValueToken = expectsSeparateValue
            } else {
                sanitizedTokens.append(token)
            }
        }
        return String(sanitizedTokens.joined(separator: " ").prefix(maxLength))
    }

    private static func stripControlCharacters(_ value: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(value.unicodeScalars.count)
        for scalar in value.unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar) {
                scalars.append(" ")
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    private static func looksLikeFilesystemPath(_ value: String) -> Bool {
        value.hasPrefix("/")
            || value.hasPrefix("~/")
            || value.hasPrefix("./")
            || value.hasPrefix("../")
            || value.hasPrefix("\\")
    }

    private static func basenameFromPath(_ value: String) -> String {
        let normalizedSlashes = value.replacingOccurrences(of: "\\", with: "/")
        let trimmedTrailing = normalizedSlashes.reversed().drop(while: { $0 == "/" }).reversed()
        let cleaned = String(trimmedTrailing)
        guard !cleaned.isEmpty else { return "unknown" }
        if let lastSlash = cleaned.lastIndex(of: "/") {
            return String(cleaned[cleaned.index(after: lastSlash)...])
        }
        return cleaned
    }

    private static func truncateBeforeCLIArgumentOrPathToken(_ value: String) -> String {
        let tokens = value.split(omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !tokens.isEmpty else { return "" }

        var kept: [String] = []
        for (index, token) in tokens.enumerated() {
            if index > 0 {
                if isCLIFlagToken(token)
                    || looksLikeFilesystemPath(token)
                    || token.contains("://")
                    || token.contains("=")
                    || containsSecretMarker(token) {
                    break
                }
            } else {
                if isCLIFlagToken(token)
                    || token.contains("://")
                    || token.contains("=")
                    || containsSecretMarker(token) {
                    return "<redacted>"
                }
            }
            kept.append(token)
        }
        return kept.joined(separator: " ")
    }

    private static func isCLIFlagToken(_ token: String) -> Bool {
        if token.hasPrefix("--"), token.count > 2 { return true }
        if token.hasPrefix("-"), token.count >= 2 {
            let second = token[token.index(after: token.startIndex)]
            return second.isASCII && (second.isLetter || second == "-")
        }
        return false
    }

    private static func containsCLIFlagToken(_ value: String) -> Bool {
        value.split(omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            .contains { isCLIFlagToken(String($0)) }
    }

    private static func containsSecretMarker(_ value: String) -> Bool {
        let lowered = value.lowercased()
        if secretIndicators.contains(where: { lowered.contains($0) }) {
            return true
        }
        if secretTokenPrefixes.contains(where: { lowered.hasPrefix($0) || lowered.contains("=\($0)") }) {
            return true
        }
        return false
    }

    private static func shouldScrubSummaryToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: CharacterSet(charactersIn: "()[]{}<>\"'`,;。；"))
        guard !trimmed.isEmpty else { return false }
        let lowered = trimmed.lowercased()
        if looksLikeFilesystemPath(trimmed)
            || lowered.contains("://")
            || lowered.hasPrefix("file:")
            || lowered.contains("/users/")
            || lowered.contains("/volumes/")
            || lowered.contains("/applications/")
            || lowered.contains("/private/")
            || lowered.contains("/library/")
            || isCLIFlagToken(trimmed)
            || containsSecretMarker(trimmed) {
            return true
        }
        if trimmed.contains("="), trimmed.count >= 3 {
            return true
        }
        return false
    }
}

/// Strictly redacted top-culprit process record stored inside an `IncidentSnapshot`.
/// Intentionally omits executable paths, CLI arguments, and environment variables.
public struct IncidentCulpritProcess: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let displayName: String
    public let pid: Int32
    public let category: MemorySandboxBucketKind
    public let physicalFootprintBytes: Int64
    public let cpuPercent: Double?

    public var id: String { "\(pid):\(displayName)" }

    private enum CodingKeys: String, CodingKey {
        case displayName
        case pid
        case category
        case physicalFootprintBytes
        case cpuPercent
    }

    public init(
        displayName: String,
        pid: Int32,
        category: MemorySandboxBucketKind,
        physicalFootprintBytes: Int64,
        cpuPercent: Double? = nil
    ) {
        self.displayName = RuntimeTelemetryRedactor.sanitizeProcessDisplayName(displayName)
        self.pid = pid
        self.category = category
        self.physicalFootprintBytes = max(0, physicalFootprintBytes)
        self.cpuPercent = RuntimeTelemetryRedactor.sanitizeFinite(cpuPercent, minimum: 0)
    }

    public init(
        process: MemoryProcessSnapshot,
        category: MemorySandboxBucketKind
    ) {
        self.init(
            displayName: process.applicationName ?? process.name,
            pid: process.pid,
            category: category,
            physicalFootprintBytes: process.physicalFootprintBytes,
            cpuPercent: process.cpuPercent
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            displayName: try container.decode(String.self, forKey: .displayName),
            pid: try container.decode(Int32.self, forKey: .pid),
            category: try container.decode(MemorySandboxBucketKind.self, forKey: .category),
            physicalFootprintBytes: try container.decode(Int64.self, forKey: .physicalFootprintBytes),
            cpuPercent: try container.decodeIfPresent(Double.self, forKey: .cpuPercent)
        )
    }

    /// Produces a strictly redacted, deduplicated Top-N culprit list from live
    /// `MemoryProcessSnapshot` items (defaulting to Top 6).
    public static func topCulprits(
        from processes: [MemoryProcessSnapshot],
        localModelPIDs: Set<Int32> = [],
        agentPIDs: Set<Int32> = [],
        limit: Int = IncidentSnapshot.maximumCulpritCount
    ) -> [IncidentCulpritProcess] {
        let cappedLimit = max(0, min(limit, IncidentSnapshot.maximumCulpritCount))
        guard cappedLimit > 0 else { return [] }

        let mapped = processes
            .filter { $0.pid > 0 }
            .map { process -> IncidentCulpritProcess in
                let category = UnifiedMemorySandboxCalculator.classifyBucket(
                    process: MemorySandboxProcessInput(snapshot: process),
                    localModelPIDs: localModelPIDs,
                    agentPIDs: agentPIDs
                )
                return IncidentCulpritProcess(process: process, category: category)
            }
        return normalizeCulprits(mapped, limit: cappedLimit)
    }

    static func normalizeCulprits(
        _ culprits: [IncidentCulpritProcess],
        limit: Int = IncidentSnapshot.maximumCulpritCount
    ) -> [IncidentCulpritProcess] {
        let cappedLimit = max(0, min(limit, IncidentSnapshot.maximumCulpritCount))
        guard cappedLimit > 0 else { return [] }

        var byPID: [Int32: IncidentCulpritProcess] = [:]
        byPID.reserveCapacity(culprits.count)
        for culprit in culprits {
            if let existing = byPID[culprit.pid] {
                if culprit.physicalFootprintBytes > existing.physicalFootprintBytes {
                    byPID[culprit.pid] = culprit
                }
            } else {
                byPID[culprit.pid] = culprit
            }
        }

        let sorted = byPID.values.sorted { lhs, rhs in
            if lhs.physicalFootprintBytes != rhs.physicalFootprintBytes {
                return lhs.physicalFootprintBytes > rhs.physicalFootprintBytes
            }
            let leftCPU = lhs.cpuPercent ?? -1
            let rightCPU = rhs.cpuPercent ?? -1
            if leftCPU != rightCPU {
                return leftCPU > rightCPU
            }
            return lhs.pid < rhs.pid
        }
        return Array(sorted.prefix(cappedLimit))
    }
}

public struct IncidentMemoryBreakdown: Codable, Equatable, Hashable, Sendable {
    public let kernelWiredAndCompressedBytes: Int64
    public let localModelRuntimeBytes: Int64
    public let agentAndMCPBytes: Int64
    public let containersAndVMsBytes: Int64
    public let generalAppsBytes: Int64
    public let freeAndReclaimableBytes: Int64

    public init(
        kernelWiredAndCompressedBytes: Int64,
        localModelRuntimeBytes: Int64,
        agentAndMCPBytes: Int64,
        containersAndVMsBytes: Int64,
        generalAppsBytes: Int64,
        freeAndReclaimableBytes: Int64
    ) {
        self.kernelWiredAndCompressedBytes = max(0, kernelWiredAndCompressedBytes)
        self.localModelRuntimeBytes = max(0, localModelRuntimeBytes)
        self.agentAndMCPBytes = max(0, agentAndMCPBytes)
        self.containersAndVMsBytes = max(0, containersAndVMsBytes)
        self.generalAppsBytes = max(0, generalAppsBytes)
        self.freeAndReclaimableBytes = max(0, freeAndReclaimableBytes)
    }

    public init(sandbox: UnifiedMemorySandboxSnapshot) {
        self.init(
            kernelWiredAndCompressedBytes: sandbox.kernelWiredAndCompressedBytes,
            localModelRuntimeBytes: sandbox.localModelRuntimeBytes,
            agentAndMCPBytes: sandbox.agentAndMCPBytes,
            containersAndVMsBytes: sandbox.containersAndVMsBytes,
            generalAppsBytes: sandbox.generalAppsBytes,
            freeAndReclaimableBytes: sandbox.freeAndReclaimableBytes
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
}

/// Compact, strictly redacted flight-recorder snapshot captured on an edge-triggered
/// memory pressure, swap spike, or thermal anomaly. Bounded to strictly `< 8 KB` serialized.
public struct IncidentSnapshot: Identifiable, Codable, Equatable, Sendable {
    public static let maximumSerializedBytes = 8_192
    public static let maximumCulpritCount = 6
    public static let maximumActiveModelCount = 8
    public static let maximumModelNameLength = 80
    public static let maximumSummaryLength = 160

    public let id: UUID
    public let capturedAt: Date
    public let trigger: IncidentTriggerKind
    public let triggerSummary: String
    public let totalPhysicalBytes: Int64
    public let memoryBreakdown: IncidentMemoryBreakdown
    public let memoryPressureLevel: MemoryPressureLevel
    public let swapUsedBytes: Int64
    public let swapDelta5MinBytes: Int64?
    public let cpuTemperatureCelsius: Double?
    public let thermalState: NativeThermalState
    public let fanRPM: Double?
    public let topCulprits: [IncidentCulpritProcess]
    public let activeModelNames: [String]
    public let orphanMCPCount: Int

    private enum CodingKeys: String, CodingKey {
        case id
        case capturedAt
        case trigger
        case triggerSummary
        case totalPhysicalBytes
        case memoryBreakdown
        case memoryPressureLevel
        case swapUsedBytes
        case swapDelta5MinBytes
        case cpuTemperatureCelsius
        case thermalState
        case fanRPM
        case topCulprits
        case activeModelNames
        case orphanMCPCount
    }

    public init(
        id: UUID = UUID(),
        capturedAt: Date,
        trigger: IncidentTriggerKind,
        triggerSummary: String,
        totalPhysicalBytes: Int64,
        memoryBreakdown: IncidentMemoryBreakdown,
        memoryPressureLevel: MemoryPressureLevel,
        swapUsedBytes: Int64,
        swapDelta5MinBytes: Int64? = nil,
        cpuTemperatureCelsius: Double? = nil,
        thermalState: NativeThermalState = .unknown,
        fanRPM: Double? = nil,
        topCulprits: [IncidentCulpritProcess] = [],
        activeModelNames: [String] = [],
        orphanMCPCount: Int = 0
    ) {
        self.id = id
        self.capturedAt = capturedAt
        self.trigger = trigger
        let cleanedSummary = RuntimeTelemetryRedactor.sanitizeSummaryText(
            IncidentSummaryNormalizer.humanized(triggerSummary),
            maxLength: Self.maximumSummaryLength
        )
        self.triggerSummary = cleanedSummary.isEmpty ? trigger.displayName : cleanedSummary
        self.totalPhysicalBytes = max(0, totalPhysicalBytes)
        self.memoryBreakdown = memoryBreakdown
        self.memoryPressureLevel = memoryPressureLevel
        self.swapUsedBytes = max(0, swapUsedBytes)
        self.swapDelta5MinBytes = swapDelta5MinBytes.map { max(0, $0) }
        self.cpuTemperatureCelsius = RuntimeTelemetryRedactor.sanitizeFinite(
            cpuTemperatureCelsius,
            minimum: -40,
            maximum: 160
        )
        self.thermalState = thermalState
        self.fanRPM = RuntimeTelemetryRedactor.sanitizeFinite(fanRPM, minimum: 0, maximum: 25_000)
        self.topCulprits = IncidentCulpritProcess.normalizeCulprits(
            topCulprits,
            limit: Self.maximumCulpritCount
        )
        self.activeModelNames = RuntimeTelemetryRedactor.sanitizeModelNames(
            activeModelNames,
            maxCount: Self.maximumActiveModelCount,
            maxLength: Self.maximumModelNameLength
        )
        self.orphanMCPCount = max(0, orphanMCPCount)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            capturedAt: try container.decode(Date.self, forKey: .capturedAt),
            trigger: try container.decode(IncidentTriggerKind.self, forKey: .trigger),
            triggerSummary: try container.decode(String.self, forKey: .triggerSummary),
            totalPhysicalBytes: try container.decode(Int64.self, forKey: .totalPhysicalBytes),
            memoryBreakdown: try container.decode(IncidentMemoryBreakdown.self, forKey: .memoryBreakdown),
            memoryPressureLevel: try container.decode(MemoryPressureLevel.self, forKey: .memoryPressureLevel),
            swapUsedBytes: try container.decode(Int64.self, forKey: .swapUsedBytes),
            swapDelta5MinBytes: try container.decodeIfPresent(Int64.self, forKey: .swapDelta5MinBytes),
            cpuTemperatureCelsius: try container.decodeIfPresent(Double.self, forKey: .cpuTemperatureCelsius),
            thermalState: try container.decodeIfPresent(NativeThermalState.self, forKey: .thermalState) ?? .unknown,
            fanRPM: try container.decodeIfPresent(Double.self, forKey: .fanRPM),
            topCulprits: try container.decodeIfPresent([IncidentCulpritProcess].self, forKey: .topCulprits) ?? [],
            activeModelNames: try container.decodeIfPresent([String].self, forKey: .activeModelNames) ?? [],
            orphanMCPCount: try container.decodeIfPresent(Int.self, forKey: .orphanMCPCount) ?? 0
        )
    }

    public func encodedJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}

public struct IncidentTelemetrySample: Equatable, Sendable {
    public let sampledAt: Date
    public let memorySandbox: UnifiedMemorySandboxSnapshot
    public let cpuTemperatureCelsius: Double?
    public let thermalState: NativeThermalState
    public let fanRPM: Double?
    public let culprits: [IncidentCulpritProcess]
    public let activeModelNames: [String]
    public let orphanMCPCount: Int

    public init(
        sampledAt: Date = Date(),
        memorySandbox: UnifiedMemorySandboxSnapshot,
        cpuTemperatureCelsius: Double? = nil,
        thermalState: NativeThermalState = .unknown,
        fanRPM: Double? = nil,
        culprits: [IncidentCulpritProcess] = [],
        activeModelNames: [String] = [],
        orphanMCPCount: Int = 0
    ) {
        self.sampledAt = sampledAt
        self.memorySandbox = memorySandbox
        self.cpuTemperatureCelsius = cpuTemperatureCelsius
        self.thermalState = thermalState
        self.fanRPM = fanRPM
        self.culprits = culprits
        self.activeModelNames = activeModelNames
        self.orphanMCPCount = max(0, orphanMCPCount)
    }
}

private struct IncidentSnapshotStoreEnvelope: Codable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let snapshots: [IncidentSnapshot]
}

/// Edge-triggered flight recorder with per-trigger 10-minute cooldown, 5-minute swap
/// delta tracking, and atomic JSON persistence capped at 50 FIFO entries.
public actor IncidentFlightRecorder {
    public static let defaultMaximumSnapshotCount = 50
    public static let defaultTriggerCooldown: TimeInterval = 10 * 60
    public static let defaultSwapSpikeWindow: TimeInterval = 5 * 60
    public static let defaultSwapSpikeDeltaBytes: Int64 = 4 * UnifiedMemorySandboxCalculator.giB
    public static let defaultCPUTemperatureThresholdCelsius: Double = 90.0
    public static let maximumCulpritCount = IncidentSnapshot.maximumCulpritCount

    private struct SwapReading {
        let sampledAt: Date
        let swapUsedBytes: Int64
    }

    public let storageURL: URL
    public let maximumSnapshots: Int
    public let triggerCooldown: TimeInterval
    public let swapSpikeWindow: TimeInterval
    public let swapSpikeDeltaBytes: Int64
    public let cpuTemperatureThresholdCelsius: Double

    private var snapshots: [IncidentSnapshot] = []
    private var hasLoadedPersistedSnapshots = false
    private var previousPressureLevel: MemoryPressureLevel?
    private var wasThermalElevated = false
    private var swapHistory: [SwapReading] = []
    private var lastTriggeredAt: [IncidentTriggerKind: Date] = [:]

    public init(
        storageURL: URL = CleanNestDataPaths.incidentSnapshots(),
        maximumSnapshots: Int = defaultMaximumSnapshotCount,
        triggerCooldown: TimeInterval = defaultTriggerCooldown,
        swapSpikeWindow: TimeInterval = defaultSwapSpikeWindow,
        swapSpikeDeltaBytes: Int64 = defaultSwapSpikeDeltaBytes,
        cpuTemperatureThresholdCelsius: Double = defaultCPUTemperatureThresholdCelsius
    ) {
        self.storageURL = storageURL.standardizedFileURL
        self.maximumSnapshots = max(1, maximumSnapshots)
        self.triggerCooldown = max(0, triggerCooldown)
        self.swapSpikeWindow = max(1, swapSpikeWindow)
        self.swapSpikeDeltaBytes = max(1, swapSpikeDeltaBytes)
        self.cpuTemperatureThresholdCelsius = cpuTemperatureThresholdCelsius.isFinite
            ? cpuTemperatureThresholdCelsius
            : Self.defaultCPUTemperatureThresholdCelsius
    }

    /// Evaluates one telemetry sample against all edge-triggered anomaly rules.
    ///
    /// Returns every snapshot recorded on this sample (typically empty, or one per
    /// fired trigger) and atomically persists updated FIFO history when `persist` is true.
    @discardableResult
    public func evaluate(
        _ sample: IncidentTelemetrySample,
        persist: Bool = true
    ) throws -> [IncidentSnapshot] {
        if persist && !hasLoadedPersistedSnapshots {
            if let existing = try? Self.load(from: storageURL, maximumSnapshots: maximumSnapshots) {
                snapshots = existing
            }
            hasLoadedPersistedSnapshots = true
        }

        let now = sample.sampledAt
        let currentPressure = sample.memorySandbox.pressureLevel
        let currentSwap = max(0, sample.memorySandbox.swapUsedBytes)
        let finiteCPUTemp = RuntimeTelemetryRedactor.sanitizeFinite(
            sample.cpuTemperatureCelsius,
            minimum: -40,
            maximum: 160
        )

        // 1. Evaluate memory pressure escalation edge (`.normal` -> `.warning`/`.critical`,
        //    or `.warning` -> `.critical`).
        let memoryPressureEdge: Bool
        switch (previousPressureLevel, currentPressure) {
        case (.normal, .warning), (.normal, .critical), (.warning, .critical):
            memoryPressureEdge = true
        default:
            memoryPressureEdge = false
        }
        previousPressureLevel = currentPressure

        // 2. Evaluate 5-minute swap net growth (`>= 4 GiB` within trailing window).
        swapHistory.removeAll { reading in
            reading.sampledAt > now || now.timeIntervalSince(reading.sampledAt) > swapSpikeWindow
        }
        let baselineSwap = swapHistory.map(\.swapUsedBytes).min()
        let swapDelta5Min: Int64? = baselineSwap.map { max(0, currentSwap - $0) }
        swapHistory.append(SwapReading(sampledAt: now, swapUsedBytes: currentSwap))
        if swapHistory.count > 600 {
            swapHistory.removeFirst(swapHistory.count - 600)
        }
        let swapSpikeDetected = (swapDelta5Min ?? 0) >= swapSpikeDeltaBytes

        // 3. Evaluate thermal escalation edge (`CPU >= 90.0°C` or `.serious` / `.critical`).
        let hotCPU = finiteCPUTemp.map { $0 >= cpuTemperatureThresholdCelsius } ?? false
        let severeThermal = sample.thermalState == .serious || sample.thermalState == .critical
        let isThermalElevated = hotCPU || severeThermal
        let thermalEdge = !wasThermalElevated && isThermalElevated
        wasThermalElevated = isThermalElevated

        var firedTriggers: [IncidentTriggerKind] = []
        if memoryPressureEdge && isCooldownElapsed(for: .memoryPressureEscalation, at: now) {
            firedTriggers.append(.memoryPressureEscalation)
        }
        if swapSpikeDetected && isCooldownElapsed(for: .swapSpike, at: now) {
            firedTriggers.append(.swapSpike)
        }
        if thermalEdge && isCooldownElapsed(for: .thermalEscalation, at: now) {
            firedTriggers.append(.thermalEscalation)
        }

        guard !firedTriggers.isEmpty else { return [] }

        let breakdown = IncidentMemoryBreakdown(sandbox: sample.memorySandbox)
        var created: [IncidentSnapshot] = []
        created.reserveCapacity(firedTriggers.count)

        for trigger in firedTriggers {
            lastTriggeredAt[trigger] = now
            let snapshot = IncidentSnapshot(
                capturedAt: now,
                trigger: trigger,
                triggerSummary: summaryText(
                    for: trigger,
                    pressure: currentPressure,
                    swapUsedBytes: currentSwap,
                    swapDelta5MinBytes: swapDelta5Min,
                    cpuTemperatureCelsius: finiteCPUTemp,
                    thermalState: sample.thermalState
                ),
                totalPhysicalBytes: sample.memorySandbox.totalPhysicalBytes,
                memoryBreakdown: breakdown,
                memoryPressureLevel: currentPressure,
                swapUsedBytes: currentSwap,
                swapDelta5MinBytes: swapDelta5Min,
                cpuTemperatureCelsius: finiteCPUTemp,
                thermalState: sample.thermalState,
                fanRPM: sample.fanRPM,
                topCulprits: sample.culprits,
                activeModelNames: sample.activeModelNames,
                orphanMCPCount: sample.orphanMCPCount
            )
            snapshots.append(snapshot)
            created.append(snapshot)
        }

        if snapshots.count > maximumSnapshots {
            snapshots.removeFirst(snapshots.count - maximumSnapshots)
        }

        if persist {
            try Self.save(snapshots, to: storageURL, maximumSnapshots: maximumSnapshots)
        }

        return created
    }

    /// Lightweight pre-gate for quiet background ticks: checks whether any edge-triggered
    /// anomaly rule would fire right now using kernel-level memory/swap/thermal readings.
    /// - If NO trigger fires: updates internal edge & 5-minute swap window state in O(1)
    ///   and returns `false` so the caller can skip enumerating 4,096 PIDs.
    /// - If ANY trigger WOULD fire: leaves internal state untouched and returns `true` so
    ///   the caller can capture full culprit processes and call `evaluate(_:persist:)`.
    public func recordQuietSampleIfNoTrigger(
        sampledAt now: Date,
        pressureLevel currentPressure: MemoryPressureLevel,
        swapUsedBytes rawSwap: Int64,
        cpuTemperatureCelsius rawCPUTemp: Double?,
        thermalState: NativeThermalState,
        persistLoadIfNeeded: Bool = true
    ) -> Bool {
        if persistLoadIfNeeded && !hasLoadedPersistedSnapshots {
            if let existing = try? Self.load(from: storageURL, maximumSnapshots: maximumSnapshots) {
                snapshots = existing
            }
            hasLoadedPersistedSnapshots = true
        }

        let currentSwap = max(0, rawSwap)
        let finiteCPUTemp = RuntimeTelemetryRedactor.sanitizeFinite(
            rawCPUTemp,
            minimum: -40,
            maximum: 160
        )

        let memoryPressureEdge: Bool
        switch (previousPressureLevel, currentPressure) {
        case (.normal, .warning), (.normal, .critical), (.warning, .critical):
            memoryPressureEdge = true
        default:
            memoryPressureEdge = false
        }

        let window = swapSpikeWindow
        let validHistorySwapMin = swapHistory
            .filter { $0.sampledAt <= now && now.timeIntervalSince($0.sampledAt) <= window }
            .map(\.swapUsedBytes)
            .min()
        let swapDelta5Min = validHistorySwapMin.map { max(0, currentSwap - $0) }
        let swapSpikeDetected = (swapDelta5Min ?? 0) >= swapSpikeDeltaBytes

        let hotCPU = finiteCPUTemp.map { $0 >= cpuTemperatureThresholdCelsius } ?? false
        let severeThermal = thermalState == .serious || thermalState == .critical
        let isThermalElevated = hotCPU || severeThermal
        let thermalEdge = !wasThermalElevated && isThermalElevated

        let wouldFire = (memoryPressureEdge && isCooldownElapsed(for: .memoryPressureEscalation, at: now))
            || (swapSpikeDetected && isCooldownElapsed(for: .swapSpike, at: now))
            || (thermalEdge && isCooldownElapsed(for: .thermalEscalation, at: now))

        guard !wouldFire else {
            return true
        }

        previousPressureLevel = currentPressure
        wasThermalElevated = isThermalElevated
        swapHistory.removeAll { reading in
            reading.sampledAt > now || now.timeIntervalSince(reading.sampledAt) > swapSpikeWindow
        }
        swapHistory.append(SwapReading(sampledAt: now, swapUsedBytes: currentSwap))
        if swapHistory.count > 600 {
            swapHistory.removeFirst(swapHistory.count - 600)
        }
        return false
    }

    public func load() throws -> [IncidentSnapshot] {
        let loaded = try Self.load(from: storageURL, maximumSnapshots: maximumSnapshots)
        snapshots = loaded
        hasLoadedPersistedSnapshots = true
        return loaded
    }

    public func clear() throws {
        snapshots.removeAll(keepingCapacity: false)
        hasLoadedPersistedSnapshots = true
        resetRuntimeState()
        try Self.clear(at: storageURL)
    }

    public func currentSnapshots() -> [IncidentSnapshot] {
        snapshots
    }

    public func latestSnapshot() -> IncidentSnapshot? {
        snapshots.last
    }

    /// Resets edge-detection and swap history (e.g. after system wake) without
    /// altering persisted incident history.
    public func resetRuntimeState() {
        previousPressureLevel = nil
        wasThermalElevated = false
        swapHistory.removeAll(keepingCapacity: false)
        lastTriggeredAt.removeAll(keepingCapacity: false)
    }

    private func isCooldownElapsed(for trigger: IncidentTriggerKind, at now: Date) -> Bool {
        guard let last = lastTriggeredAt[trigger] else { return true }
        return now.timeIntervalSince(last) >= triggerCooldown
    }

    private func summaryText(
        for trigger: IncidentTriggerKind,
        pressure: MemoryPressureLevel,
        swapUsedBytes: Int64,
        swapDelta5MinBytes: Int64?,
        cpuTemperatureCelsius: Double?,
        thermalState: NativeThermalState
    ) -> String {
        switch trigger {
        case .memoryPressureEscalation:
            let levelText = pressure == .critical ? "严重" : "警告"
            if swapUsedBytes > 0 {
                return CoreText.format("内存压力升至%@ · Swap %@", "\(levelText)", "\(CleanNestFormatting.memoryBytes(swapUsedBytes))")
            }
            return CoreText.format("内存压力升至%@", "\(levelText)")
        case .swapSpike:
            let delta = swapDelta5MinBytes ?? 0
            return CoreText.format("5 分钟内 Swap 净增 +%@（当前 %@）", "\(CleanNestFormatting.memoryBytes(delta))", "\(CleanNestFormatting.memoryBytes(swapUsedBytes))")
        case .thermalEscalation:
            if let cpuTemperatureCelsius {
                if thermalState == .nominal || thermalState == .unknown {
                    return String(
                        format: "CPU 瞬时峰值 %.1f°C（未触发系统降频）",
                        cpuTemperatureCelsius
                    )
                }
                return String(
                    format: "CPU 温度达 %.1f°C（热状态：%@）",
                    cpuTemperatureCelsius,
                    thermalState.displayName
                )
            }
            return CoreText.format("系统热状态：%@", "\(thermalState.displayName)")
        }
    }

    // MARK: - Static Atomic JSON Persistence (Read-Only Safe for CLI / MCP)

    public static func load(
        from url: URL = CleanNestDataPaths.incidentSnapshots(),
        maximumSnapshots: Int = defaultMaximumSnapshotCount
    ) throws -> [IncidentSnapshot] {
        let standardized = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path) else { return [] }
        let data = try Data(contentsOf: standardized, options: [.mappedIfSafe])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded: [IncidentSnapshot]
        if let envelope = try? decoder.decode(IncidentSnapshotStoreEnvelope.self, from: data) {
            decoded = envelope.snapshots
        } else {
            decoded = try decoder.decode([IncidentSnapshot].self, from: data)
        }
        let cap = max(1, maximumSnapshots)
        if decoded.count > cap {
            return Array(decoded.suffix(cap))
        }
        return decoded
    }

    public static func save(
        _ snapshots: [IncidentSnapshot],
        to url: URL = CleanNestDataPaths.incidentSnapshots(),
        maximumSnapshots: Int = defaultMaximumSnapshotCount
    ) throws {
        let standardized = url.standardizedFileURL
        let cap = max(1, maximumSnapshots)
        let trimmed = snapshots.count > cap ? Array(snapshots.suffix(cap)) : snapshots

        try FileManager.default.createDirectory(
            at: standardized.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let envelope = IncidentSnapshotStoreEnvelope(
            schemaVersion: IncidentSnapshotStoreEnvelope.currentSchemaVersion,
            snapshots: trimmed
        )
        let data = try encoder.encode(envelope)
        try data.write(to: standardized, options: .atomic)
    }

    public static func clear(
        at url: URL = CleanNestDataPaths.incidentSnapshots()
    ) throws {
        let standardized = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path) else { return }
        try FileManager.default.removeItem(at: standardized)
    }
}

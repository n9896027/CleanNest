import Foundation

// MARK: - Pro License Read-Only Overview

public enum ProLicenseTier: String, Codable, Equatable, Hashable, Sendable {
    case unlicensed
    case foundingPro = "founding_pro"
    case teamPack = "team_pack"

    public var displayNameZh: String {
        switch self {
        case .unlicensed: return "未激活"
        case .foundingPro: return "创始专业版"
        case .teamPack: return "团队席位版"
        }
    }

    public var displayNameEn: String {
        switch self {
        case .unlicensed: return "Unlicensed"
        case .foundingPro: return "Founding Pro"
        case .teamPack: return "Team Pack"
        }
    }
}

/// Lightweight read-only license overview safe to expose across `CleanNestCore` and UI.
public struct ProLicenseOverview: Codable, Equatable, Sendable {
    public let tier: ProLicenseTier
    public let seats: Int
    public let maskedLicenseID: String?
    public let issuedAt: Date?
    public let isProUnlocked: Bool
    public let isTeamPolicyApplyUnlocked: Bool

    public static let unlicensed = ProLicenseOverview(
        tier: .unlicensed,
        seats: 0,
        maskedLicenseID: nil,
        issuedAt: nil
    )

    public init(
        tier: ProLicenseTier,
        seats: Int,
        maskedLicenseID: String?,
        issuedAt: Date? = nil
    ) {
        self.tier = tier
        self.seats = max(0, seats)
        self.maskedLicenseID = maskedLicenseID
        self.issuedAt = issuedAt
        self.isProUnlocked = tier == .foundingPro || tier == .teamPack
        self.isTeamPolicyApplyUnlocked = tier == .teamPack
    }
}

// MARK: - LLM Turbo Pure Plan

/// Pure value description of a running background GUI application candidate for LLM Turbo.
public struct LLMTurboBackgroundAppCandidate: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { "\(bundleIdentifier):\(pid)" }
    public let bundleIdentifier: String
    public let displayName: String
    public let bundleURL: URL
    public let pid: Int32
    public let physicalFootprintBytes: Int64
    public let isFrontmost: Bool
    public let isSystemProcess: Bool
    public let isCleanNestSelf: Bool
    public let isActiveInferenceRuntime: Bool

    public init(
        bundleIdentifier: String,
        displayName: String,
        bundleURL: URL,
        pid: Int32,
        physicalFootprintBytes: Int64,
        isFrontmost: Bool = false,
        isSystemProcess: Bool = false,
        isCleanNestSelf: Bool = false,
        isActiveInferenceRuntime: Bool = false
    ) {
        self.bundleIdentifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bundleURL = bundleURL.standardizedFileURL
        self.pid = pid
        self.physicalFootprintBytes = max(0, physicalFootprintBytes)
        self.isFrontmost = isFrontmost
        self.isSystemProcess = isSystemProcess
        self.isCleanNestSelf = isCleanNestSelf
        self.isActiveInferenceRuntime = isActiveInferenceRuntime
    }
}

/// Pure before/after memory headroom and `ModelFitTier` (3B–120B) upgrade plan.
public struct LLMTurboPlan: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let eligibleOrphanProcesses: [AgentProcessNode]
    public let eligibleBackgroundApps: [LLMTurboBackgroundAppCandidate]
    public let skippedProtectedAppNames: [String]
    public let estimatedReclaimableOrphanBytes: Int64
    public let estimatedReclaimableAppBytes: Int64
    public let estimatedTotalReclaimableBytes: Int64
    public let currentSafeHeadroomBytes: Int64
    public let projectedSafeHeadroomBytes: Int64
    public let currentHighestComfortableTier: ModelFitTier?
    public let projectedHighestComfortableTier: ModelFitTier?
    public let currentAssessments: [ModelFitAssessment]
    public let projectedAssessments: [ModelFitAssessment]
    public let tierUpgradeSteps: Int

    public init(
        capturedAt: Date,
        eligibleOrphanProcesses: [AgentProcessNode],
        eligibleBackgroundApps: [LLMTurboBackgroundAppCandidate],
        skippedProtectedAppNames: [String],
        estimatedReclaimableOrphanBytes: Int64,
        estimatedReclaimableAppBytes: Int64,
        currentSafeHeadroomBytes: Int64,
        projectedSafeHeadroomBytes: Int64,
        currentHighestComfortableTier: ModelFitTier?,
        projectedHighestComfortableTier: ModelFitTier?,
        currentAssessments: [ModelFitAssessment],
        projectedAssessments: [ModelFitAssessment],
        tierUpgradeSteps: Int
    ) {
        self.capturedAt = capturedAt
        self.eligibleOrphanProcesses = eligibleOrphanProcesses
        self.eligibleBackgroundApps = eligibleBackgroundApps
        self.skippedProtectedAppNames = skippedProtectedAppNames
        self.estimatedReclaimableOrphanBytes = max(0, estimatedReclaimableOrphanBytes)
        self.estimatedReclaimableAppBytes = max(0, estimatedReclaimableAppBytes)
        self.estimatedTotalReclaimableBytes = max(0, estimatedReclaimableOrphanBytes) + max(0, estimatedReclaimableAppBytes)
        self.currentSafeHeadroomBytes = max(0, currentSafeHeadroomBytes)
        self.projectedSafeHeadroomBytes = max(0, projectedSafeHeadroomBytes)
        self.currentHighestComfortableTier = currentHighestComfortableTier
        self.projectedHighestComfortableTier = projectedHighestComfortableTier
        self.currentAssessments = currentAssessments
        self.projectedAssessments = projectedAssessments
        self.tierUpgradeSteps = max(0, tierUpgradeSteps)
    }
}

public enum LLMTurboPlanner {
    private static let protectedSystemBundlePrefixes: [String] = [
        "com.apple.",
        "com.zone.cleannest"
    ]

    private static let knownInferenceBundleHints: [String] = [
        "ollama",
        "lmstudio",
        "mlx",
        "llama",
        "vllm",
        "jan.ai"
    ]

    /// Returns whether a background GUI app is protected and must never be terminated by Turbo.
    public static func isProtectedBackgroundApp(
        _ app: LLMTurboBackgroundAppCandidate,
        activeModels: [ActiveLocalModelDescriptor]
    ) -> Bool {
        if app.isFrontmost || app.isSystemProcess || app.isCleanNestSelf || app.isActiveInferenceRuntime {
            return true
        }
        if app.pid <= 1 || app.bundleIdentifier.isEmpty {
            return true
        }
        let lowerBundleID = app.bundleIdentifier.lowercased()
        if protectedSystemBundlePrefixes.contains(where: { lowerBundleID.hasPrefix($0) }) {
            return true
        }
        let lowerName = app.displayName.lowercased()
        if knownInferenceBundleHints.contains(where: {
            lowerBundleID.contains($0) || lowerName.contains($0)
        }) {
            return true
        }
        for model in activeModels {
            if let modelPath = model.modelPath,
               ActiveLocalModelMatcher.pathsMatch(entryPath: app.bundleURL.path, activePath: modelPath) {
                return true
            }
            if let platformName = model.platform?.displayName.lowercased(),
               !platformName.isEmpty,
               (lowerName.contains(platformName) || lowerBundleID.contains(platformName.replacingOccurrences(of: " ", with: ""))) {
                return true
            }
        }
        return false
    }

    /// Computes a pure-value LLM Turbo headroom and `ModelFitTier` upgrade plan.
    public static func buildPlan(
        memorySnapshot: UnifiedMemorySandboxSnapshot,
        activeModels: [ActiveLocalModelDescriptor] = [],
        orphanCandidates: [AgentProcessNode] = [],
        backgroundAppCandidates: [LLMTurboBackgroundAppCandidate] = [],
        capturedAt: Date = Date()
    ) -> LLMTurboPlan {
        let eligibleOrphans = orphanCandidates.filter {
            $0.disposition == .orphanedCandidate && $0.role != .agentHost && $0.pid > 1
        }
        var eligibleApps: [LLMTurboBackgroundAppCandidate] = []
        var skippedNames: [String] = []

        for app in backgroundAppCandidates {
            if isProtectedBackgroundApp(app, activeModels: activeModels) {
                skippedNames.append(app.displayName.isEmpty ? app.bundleIdentifier : app.displayName)
            } else {
                eligibleApps.append(app)
            }
        }

        let orphanBytes = eligibleOrphans.reduce(Int64(0)) { $0 + max(0, $1.physicalFootprintBytes) }
        let appBytes = eligibleApps.reduce(Int64(0)) { $0 + max(0, $1.physicalFootprintBytes) }
        let totalReclaimable = orphanBytes + appBytes

        let currentHeadroom = memorySnapshot.safeModelHeadroomBytes
        let maxPossibleHeadroom = max(
            0,
            memorySnapshot.totalPhysicalBytes - memorySnapshot.safetyReserveBytes
        )
        let projectedHeadroom = min(maxPossibleHeadroom, currentHeadroom + totalReclaimable)
        let projectedIfUnloaded = min(
            maxPossibleHeadroom,
            memorySnapshot.headroomIfModelsUnloadedBytes + totalReclaimable
        )

        let projectedAssessments = ModelFitTier.allCases.map { tier in
            ModelFitAssessment(
                tier: tier,
                currentVerdict: UnifiedMemorySandboxCalculator.verdict(
                    for: tier,
                    availableHeadroomBytes: projectedHeadroom
                ),
                verdictIfModelsUnloaded: UnifiedMemorySandboxCalculator.verdict(
                    for: tier,
                    availableHeadroomBytes: projectedIfUnloaded
                )
            )
        }

        let currentHighest = memorySnapshot.highestComfortableTier
        let projectedHighest = projectedAssessments
            .filter { $0.currentVerdict == .comfortable }
            .last?
            .tier

        let allTiers = ModelFitTier.allCases
        let currentIndex = currentHighest.flatMap { allTiers.firstIndex(of: $0) } ?? -1
        let projectedIndex = projectedHighest.flatMap { allTiers.firstIndex(of: $0) } ?? -1
        let upgradeSteps = max(0, projectedIndex - currentIndex)

        return LLMTurboPlan(
            capturedAt: capturedAt,
            eligibleOrphanProcesses: eligibleOrphans,
            eligibleBackgroundApps: eligibleApps,
            skippedProtectedAppNames: skippedNames,
            estimatedReclaimableOrphanBytes: orphanBytes,
            estimatedReclaimableAppBytes: appBytes,
            currentSafeHeadroomBytes: currentHeadroom,
            projectedSafeHeadroomBytes: projectedHeadroom,
            currentHighestComfortableTier: currentHighest,
            projectedHighestComfortableTier: projectedHighest,
            currentAssessments: memorySnapshot.modelFitAssessments,
            projectedAssessments: projectedAssessments,
            tierUpgradeSteps: upgradeSteps
        )
    }
}

// MARK: - Pro Value Ledger Snapshot

public struct ProAutopilotRunSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let ranAt: Date
    public let mode: String
    public let diskFreePercent: Double
    public let trashedItemCount: Int
    public let trashedBytes: Int64
    public let reapedOrphanCount: Int
    public let summary: String
    /// Exact `CleanupExecutionRecord.id` when files were moved to Trash and the recovery ledger persisted.
    public let executionRecordID: String?

    public init(
        id: String = UUID().uuidString,
        ranAt: Date = Date(),
        mode: String,
        diskFreePercent: Double,
        trashedItemCount: Int,
        trashedBytes: Int64,
        reapedOrphanCount: Int,
        summary: String,
        executionRecordID: String? = nil
    ) {
        self.id = id
        self.ranAt = ranAt
        self.mode = mode
        self.diskFreePercent = diskFreePercent.isFinite ? min(100, max(0, diskFreePercent)) : 0
        self.trashedItemCount = max(0, trashedItemCount)
        self.trashedBytes = max(0, trashedBytes)
        self.reapedOrphanCount = max(0, reapedOrphanCount)
        self.summary = summary
        self.executionRecordID = executionRecordID
    }
}

public struct ProValueLedgerSnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maximumRecentRuns = 30

    public let schemaVersion: Int
    public var updatedAt: Date
    public var cumulativeCoWDeduplicatedBytes: Int64
    public var cumulativeAutopilotTrashedBytes: Int64
    public var cumulativeOrphansReapedCount: Int
    public var cumulativeThermalSteadySeconds: Int64
    public var cumulativeTurboSessionsCount: Int
    public var cumulativeTurboReclaimedBytes: Int64
    public var recentAutopilotRuns: [ProAutopilotRunSummary]

    public var totalSavedAndReclaimedBytes: Int64 {
        cumulativeCoWDeduplicatedBytes + cumulativeAutopilotTrashedBytes
    }

    public init(
        schemaVersion: Int = ProValueLedgerSnapshot.currentSchemaVersion,
        updatedAt: Date = Date(),
        cumulativeCoWDeduplicatedBytes: Int64 = 0,
        cumulativeAutopilotTrashedBytes: Int64 = 0,
        cumulativeOrphansReapedCount: Int = 0,
        cumulativeThermalSteadySeconds: Int64 = 0,
        cumulativeTurboSessionsCount: Int = 0,
        cumulativeTurboReclaimedBytes: Int64 = 0,
        recentAutopilotRuns: [ProAutopilotRunSummary] = []
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.cumulativeCoWDeduplicatedBytes = max(0, cumulativeCoWDeduplicatedBytes)
        self.cumulativeAutopilotTrashedBytes = max(0, cumulativeAutopilotTrashedBytes)
        self.cumulativeOrphansReapedCount = max(0, cumulativeOrphansReapedCount)
        self.cumulativeThermalSteadySeconds = max(0, cumulativeThermalSteadySeconds)
        self.cumulativeTurboSessionsCount = max(0, cumulativeTurboSessionsCount)
        self.cumulativeTurboReclaimedBytes = max(0, cumulativeTurboReclaimedBytes)
        self.recentAutopilotRuns = Array(recentAutopilotRuns.prefix(Self.maximumRecentRuns))
    }
}

// MARK: - Team Policy Pack & Compliance

public enum ProThermalPreset: String, Codable, CaseIterable, Equatable, Sendable {
    case silent
    case balanced
    case strong
    case maxInference = "max_inference"

    public func displayName(for language: ProReportLanguage) -> String {
        switch (self, language) {
        case (.silent, .zhHans): return "安静"
        case (.balanced, .zhHans): return "均衡"
        case (.strong, .zhHans): return "强冷"
        case (.maxInference, .zhHans): return "极限推理"
        case (.silent, .en): return "Quiet"
        case (.balanced, .en): return "Balanced"
        case (.strong, .en): return "Strong"
        case (.maxInference, .en): return "Max Inference"
        }
    }
}

public enum ProTeamPolicyValidationError: LocalizedError, Equatable, Sendable {
    case invalidJSON
    case unsupportedSchemaVersion(Int)
    case invalidPolicyName
    case diskThresholdOutOfRange(Int)
    case retentionDaysOutOfRange(Int)
    case adeDriftToleranceOutOfRange(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "团队策略包 JSON 格式无效或包含缺失字段。"
        case .unsupportedSchemaVersion(let version):
            return CoreText.format("不支持的团队策略包版本（v%@），当前仅支持 schemaVersion == 1。", "\(version)")
        case .invalidPolicyName:
            return "策略名称不能为空，且长度必须在 1 到 120 个字符之间。"
        case .diskThresholdOutOfRange(let value):
            return CoreText.format("磁盘水位阈值（%@%%）超出允许范围（5%%–40%%）。", "\(value)")
        case .retentionDaysOutOfRange(let value):
            return CoreText.format("冷构建缓存保留天数（%@ 天）超出允许范围（1–365 天）。", "\(value)")
        case .adeDriftToleranceOutOfRange(let value):
            return CoreText.format("ADE 规则漂移容忍度（%@）超出允许范围（0–100）。", "\(value)")
        }
    }
}

public struct ProTeamPolicyComplianceItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { fieldKey }
    public let fieldKey: String
    public let expectedValue: String
    public let observedValue: String
    public let isCompliant: Bool

    public init(
        fieldKey: String,
        expectedValue: String,
        observedValue: String,
        isCompliant: Bool
    ) {
        self.fieldKey = fieldKey
        self.expectedValue = expectedValue
        self.observedValue = observedValue
        self.isCompliant = isCompliant
    }

    public func formattedExpectedValue(language: ProReportLanguage) -> String {
        Self.formattedValue(expectedValue, fieldKey: fieldKey, language: language)
    }

    public func formattedObservedValue(language: ProReportLanguage) -> String {
        Self.formattedValue(observedValue, fieldKey: fieldKey, language: language)
    }

    /// Formats machine-stable compliance values (`14d`, `true`, `strong`, etc.) into
    /// human-readable localized strings without altering the underlying JSON contract.
    public static func formattedValue(
        _ rawValue: String,
        fieldKey: String,
        language: ProReportLanguage
    ) -> String {
        switch fieldKey {
        case "coldBuildCacheRetentionDays":
            if rawValue.hasSuffix("d"), let days = Int(rawValue.dropLast()) {
                return language == .zhHans ? CoreText.source("%@ 天", "\(days)") : "\(days)d"
            }
            return rawValue
        case "orphanAgentAutoReapEnabled":
            switch rawValue.lowercased() {
            case "true":
                return language == .zhHans ? "开启" : "Enabled"
            case "false":
                return language == .zhHans ? "关闭" : "Disabled"
            default:
                return rawValue
            }
        case "defaultThermalPreset":
            let normalized = rawValue.lowercased()
            if normalized == "quiet" {
                return ProThermalPreset.silent.displayName(for: language)
            }
            if let preset = ProThermalPreset(rawValue: normalized) {
                return preset.displayName(for: language)
            }
            return rawValue
        default:
            return rawValue
        }
    }
}

public struct ProTeamPolicyComplianceReport: Codable, Equatable, Sendable {
    public let policyName: String
    public let isCompliant: Bool
    public let driftCount: Int
    public let items: [ProTeamPolicyComplianceItem]

    public init(
        policyName: String,
        items: [ProTeamPolicyComplianceItem]
    ) {
        self.policyName = policyName
        self.items = items
        let drifts = items.filter { !$0.isCompliant }.count
        self.driftCount = drifts
        self.isCompliant = drifts == 0
    }
}

public struct ProTeamPolicyPack: Codable, Equatable, Sendable {
    public static let supportedSchemaVersion = 1
    public static let diskThresholdRange = 5...40
    public static let retentionDaysRange = 1...365
    public static let adeDriftToleranceRange = 0...100

    public let schemaVersion: Int
    public let policyName: String
    public let diskFreeThresholdPercent: Int
    public let coldBuildCacheRetentionDays: Int
    public let orphanAgentAutoReapEnabled: Bool
    public let defaultThermalPreset: ProThermalPreset
    public let adeRuleDriftTolerance: Int

    public init(
        schemaVersion: Int = ProTeamPolicyPack.supportedSchemaVersion,
        policyName: String,
        diskFreeThresholdPercent: Int = 15,
        coldBuildCacheRetentionDays: Int = 14,
        orphanAgentAutoReapEnabled: Bool = true,
        defaultThermalPreset: ProThermalPreset = .strong,
        adeRuleDriftTolerance: Int = 5
    ) {
        self.schemaVersion = schemaVersion
        self.policyName = policyName
        self.diskFreeThresholdPercent = diskFreeThresholdPercent
        self.coldBuildCacheRetentionDays = coldBuildCacheRetentionDays
        self.orphanAgentAutoReapEnabled = orphanAgentAutoReapEnabled
        self.defaultThermalPreset = defaultThermalPreset
        self.adeRuleDriftTolerance = adeRuleDriftTolerance
    }

    public func validate() throws {
        guard schemaVersion == Self.supportedSchemaVersion else {
            throw ProTeamPolicyValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        let trimmed = policyName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else {
            throw ProTeamPolicyValidationError.invalidPolicyName
        }
        guard Self.diskThresholdRange.contains(diskFreeThresholdPercent) else {
            throw ProTeamPolicyValidationError.diskThresholdOutOfRange(diskFreeThresholdPercent)
        }
        guard Self.retentionDaysRange.contains(coldBuildCacheRetentionDays) else {
            throw ProTeamPolicyValidationError.retentionDaysOutOfRange(coldBuildCacheRetentionDays)
        }
        guard Self.adeDriftToleranceRange.contains(adeRuleDriftTolerance) else {
            throw ProTeamPolicyValidationError.adeDriftToleranceOutOfRange(adeRuleDriftTolerance)
        }
    }

    public static func decodeAndValidate(from data: Data) throws -> ProTeamPolicyPack {
        let pack: ProTeamPolicyPack
        do {
            pack = try JSONDecoder().decode(ProTeamPolicyPack.self, from: data)
        } catch {
            throw ProTeamPolicyValidationError.invalidJSON
        }
        try pack.validate()
        return pack
    }

    public func encodeCanonicalJSON() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Compares this authoritative team policy pack against a local machine configuration.
    public func evaluateCompliance(against localConfig: ProTeamPolicyPack) -> ProTeamPolicyComplianceReport {
        let items: [ProTeamPolicyComplianceItem] = [
            ProTeamPolicyComplianceItem(
                fieldKey: "diskFreeThresholdPercent",
                expectedValue: "\(diskFreeThresholdPercent)%",
                observedValue: "\(localConfig.diskFreeThresholdPercent)%",
                isCompliant: localConfig.diskFreeThresholdPercent == diskFreeThresholdPercent
            ),
            ProTeamPolicyComplianceItem(
                fieldKey: "coldBuildCacheRetentionDays",
                expectedValue: "\(coldBuildCacheRetentionDays)d",
                observedValue: "\(localConfig.coldBuildCacheRetentionDays)d",
                isCompliant: localConfig.coldBuildCacheRetentionDays == coldBuildCacheRetentionDays
            ),
            ProTeamPolicyComplianceItem(
                fieldKey: "orphanAgentAutoReapEnabled",
                expectedValue: orphanAgentAutoReapEnabled ? "true" : "false",
                observedValue: localConfig.orphanAgentAutoReapEnabled ? "true" : "false",
                isCompliant: localConfig.orphanAgentAutoReapEnabled == orphanAgentAutoReapEnabled
            ),
            ProTeamPolicyComplianceItem(
                fieldKey: "defaultThermalPreset",
                expectedValue: defaultThermalPreset.rawValue,
                observedValue: localConfig.defaultThermalPreset.rawValue,
                isCompliant: localConfig.defaultThermalPreset == defaultThermalPreset
            ),
            ProTeamPolicyComplianceItem(
                fieldKey: "adeRuleDriftTolerance",
                expectedValue: "\(adeRuleDriftTolerance)",
                observedValue: "\(localConfig.adeRuleDriftTolerance)",
                isCompliant: localConfig.adeRuleDriftTolerance == adeRuleDriftTolerance
            )
        ]
        return ProTeamPolicyComplianceReport(policyName: policyName, items: items)
    }
}

// MARK: - Deterministic Privacy Redactor

public struct ProRedactionContext: Equatable, Sendable {
    public let username: String?
    public let hostNames: [String]

    public init(username: String? = nil, hostNames: [String] = []) {
        self.username = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.hostNames = hostNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public static func currentHost() -> ProRedactionContext {
        let user = NSUserName()
        let processHost = ProcessInfo.processInfo.hostName
        let localizedHost = Host.current().localizedName
        let canonicalHost = Host.current().name

        var names: [String] = []
        for raw in [processHost, localizedHost, canonicalHost].compactMap({ $0 }) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            names.append(trimmed)
            if trimmed.lowercased().hasSuffix(".local") {
                let base = String(trimmed.dropLast(".local".count))
                if !base.isEmpty { names.append(base) }
            }
        }
        return ProRedactionContext(username: user, hostNames: names)
    }
}

/// Deterministic privacy redactor for exported weekly reports, shareable cards, and ledgers.
/// Always strips `/Users/<name>` home paths, hostnames, IPv4/IPv6 addresses, and credential-like tokens.
public enum ProPrivacyRedactor {
    public static let hostPlaceholder = "<local-host>"
    public static let ipPlaceholder = "<redacted-ip>"
    public static let secretPlaceholder = "<redacted>"

    private static let macOSUserPathRegex = try! NSRegularExpression(
        pattern: "/Users/" + #"[A-Za-z0-9._-]+(?=/|$|[\s"'`,;:)\]}])"#,
        options: []
    )

    private static let ipv4Regex = try! NSRegularExpression(
        pattern: #"\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b"#,
        options: []
    )

    private static let ipv6Regex = try! NSRegularExpression(
        pattern: #"(?<![0-9A-Fa-f:])(?:fe80:[0-9A-Fa-f:%._-]+|(?:[0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}|(?:[0-9A-Fa-f]{1,4}:){1,7}:|(?:[0-9A-Fa-f]{1,4}:){1,6}:[0-9A-Fa-f]{1,4}|(?:[0-9A-Fa-f]{1,4}:){1,5}(?::[0-9A-Fa-f]{1,4}){1,2}|(?:[0-9A-Fa-f]{1,4}:){1,4}(?::[0-9A-Fa-f]{1,4}){1,3}|(?:[0-9A-Fa-f]{1,4}:){1,3}(?::[0-9A-Fa-f]{1,4}){1,4}|(?:[0-9A-Fa-f]{1,4}:){1,2}(?::[0-9A-Fa-f]{1,4}){1,5}|[0-9A-Fa-f]{1,4}:(?::[0-9A-Fa-f]{1,4}){1,6}|:(?::[0-9A-Fa-f]{1,4}){1,7})(?![0-9A-Fa-f:])"#,
        options: [.caseInsensitive]
    )

    private static let cn1CredentialRegex = try! NSRegularExpression(
        pattern: #"\bCN1\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{16,}\b"#,
        options: []
    )

    private static let genericTokenRegex = try! NSRegularExpression(
        pattern: #"\b(?:sk-(?:proj-|ant-api\d+-|ant-|live-|test-)?[A-Za-z0-9_-]{10,}|gh[pousr]_[A-Za-z0-9]{12,}|github_pat_[A-Za-z0-9_]{12,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{16,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b"#,
        options: []
    )

    private static let bearerHeaderRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(bearer)\s+([A-Za-z0-9._~+/=-]{8,})"#,
        options: []
    )

    private static let keyValueSecretRegex = try! NSRegularExpression(
        pattern: #"(?i)\b([A-Za-z0-9_.-]*(?:api[_-]?key|access[_-]?token|secret|password|passwd|auth[_-]?token|private[_-]?key)[A-Za-z0-9_.-]*)\s*([:=])\s*([^\s,;\"']+)"#,
        options: []
    )

    public static func redact(
        _ input: String,
        context: ProRedactionContext = .currentHost()
    ) -> String {
        guard !input.isEmpty else { return input }
        var output = input

        // 1. Replace every macOS home directory prefix with `~`.
        output = replacingMatches(of: macOSUserPathRegex, in: output, with: "~")
        if let username = context.username, !username.isEmpty {
            output = output.replacingOccurrences(of: "/Users/\(username)", with: "~")
        }

        // 2. Strip CN1 credentials, known API tokens, bearer headers, and inline secret pairs.
        output = replacingMatches(of: cn1CredentialRegex, in: output, with: secretPlaceholder)
        output = replacingMatches(of: genericTokenRegex, in: output, with: secretPlaceholder)
        output = replacingMatches(of: bearerHeaderRegex, in: output, with: "$1 \(secretPlaceholder)")
        output = replacingMatches(of: keyValueSecretRegex, in: output, with: "$1$2\(secretPlaceholder)")

        // 3. Strip IPv4 and IPv6 addresses.
        output = replacingMatches(of: ipv4Regex, in: output, with: ipPlaceholder)
        output = replacingMatches(of: ipv6Regex, in: output, with: ipPlaceholder)

        // 4. Strip local hostnames (longest first to avoid partial `.local` remnants).
        let uniqueHosts = Array(Set(context.hostNames))
            .filter { $0.count >= 2 }
            .sorted { $0.count > $1.count }
        for host in uniqueHosts {
            output = output.replacingOccurrences(
                of: host,
                with: hostPlaceholder,
                options: [.caseInsensitive]
            )
        }

        return output
    }

    private static func replacingMatches(
        of regex: NSRegularExpression,
        in text: String,
        with template: String
    ) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}

// MARK: - Bilingual Weekly Report & AI Rig Card Builder

public enum ProReportLanguage: String, Codable, CaseIterable, Equatable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"
}

/// Pure, privacy-redacted data contract for offscreen rendering of a shareable AI Rig Card.
public struct AIRigCardSnapshot: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let chipLabel: String
    public let totalMemoryGiB: Int
    public let highestComfortableModelTier: String
    public let safeModelHeadroomGiB: Double
    public let peakBandwidthGBps: Double?
    public let observedBandwidthGBps: Double?
    public let wiredVRAMRiskLevel: WiredVRAMGuardRiskLevel
    public let adeResidentTokens: Int?
    public let vaultExclusiveModelBytes: Int64
    public let vaultSharedCoWBytes: Int64
    public let cumulativeSavedBytes: Int64
    public let cumulativeOrphansReaped: Int
    public let cumulativeThermalSteadySeconds: Int64

    public init(
        generatedAt: Date,
        chipLabel: String,
        totalMemoryGiB: Int,
        highestComfortableModelTier: String,
        safeModelHeadroomGiB: Double,
        peakBandwidthGBps: Double?,
        observedBandwidthGBps: Double?,
        wiredVRAMRiskLevel: WiredVRAMGuardRiskLevel,
        adeResidentTokens: Int?,
        vaultExclusiveModelBytes: Int64,
        vaultSharedCoWBytes: Int64,
        cumulativeSavedBytes: Int64,
        cumulativeOrphansReaped: Int,
        cumulativeThermalSteadySeconds: Int64
    ) {
        self.generatedAt = generatedAt
        self.chipLabel = chipLabel
        self.totalMemoryGiB = max(0, totalMemoryGiB)
        self.highestComfortableModelTier = highestComfortableModelTier
        self.safeModelHeadroomGiB = max(0, safeModelHeadroomGiB)
        self.peakBandwidthGBps = peakBandwidthGBps
        self.observedBandwidthGBps = observedBandwidthGBps
        self.wiredVRAMRiskLevel = wiredVRAMRiskLevel
        self.adeResidentTokens = adeResidentTokens
        self.vaultExclusiveModelBytes = max(0, vaultExclusiveModelBytes)
        self.vaultSharedCoWBytes = max(0, vaultSharedCoWBytes)
        self.cumulativeSavedBytes = max(0, cumulativeSavedBytes)
        self.cumulativeOrphansReaped = max(0, cumulativeOrphansReaped)
        self.cumulativeThermalSteadySeconds = max(0, cumulativeThermalSteadySeconds)
    }
}

public struct ProWeeklyReportInput: Sendable {
    public let generatedAt: Date
    public let chipLabel: String
    public let licenseOverview: ProLicenseOverview
    public let memorySandbox: UnifiedMemorySandboxSnapshot
    public let bandwidthSnapshot: MemoryBandwidthSnapshot?
    public let wiredVRAMGuard: WiredVRAMGuardRecommendation
    public let adeContextTax: ADEContextTaxReport?
    public let vaultReport: AIModelVaultScanReport?
    public let valueLedger: ProValueLedgerSnapshot
    public let notes: [String]

    public init(
        generatedAt: Date = Date(),
        chipLabel: String,
        licenseOverview: ProLicenseOverview,
        memorySandbox: UnifiedMemorySandboxSnapshot,
        bandwidthSnapshot: MemoryBandwidthSnapshot? = nil,
        wiredVRAMGuard: WiredVRAMGuardRecommendation,
        adeContextTax: ADEContextTaxReport? = nil,
        vaultReport: AIModelVaultScanReport? = nil,
        valueLedger: ProValueLedgerSnapshot = ProValueLedgerSnapshot(),
        notes: [String] = []
    ) {
        self.generatedAt = generatedAt
        self.chipLabel = chipLabel
        self.licenseOverview = licenseOverview
        self.memorySandbox = memorySandbox
        self.bandwidthSnapshot = bandwidthSnapshot
        self.wiredVRAMGuard = wiredVRAMGuard
        self.adeContextTax = adeContextTax
        self.vaultReport = vaultReport
        self.valueLedger = valueLedger
        self.notes = notes
    }
}

public struct ProWeeklyReportOutput: Equatable, Sendable {
    public let language: ProReportLanguage
    public let markdown: String
    public let jsonData: Data
    public let rigCard: AIRigCardSnapshot

    public init(
        language: ProReportLanguage,
        markdown: String,
        jsonData: Data,
        rigCard: AIRigCardSnapshot
    ) {
        self.language = language
        self.markdown = markdown
        self.jsonData = jsonData
        self.rigCard = rigCard
    }
}

public enum ProWeeklyReportBuilder {
    private struct WeeklyReportJSONEnvelope: Codable {
        let schemaVersion: Int
        let language: String
        let generatedAt: Date
        let licenseTier: String
        let rigCard: AIRigCardSnapshot
        let notes: [String]
    }

    public static func build(
        input: ProWeeklyReportInput,
        language: ProReportLanguage = .zhHans,
        redactionContext: ProRedactionContext = .currentHost()
    ) -> ProWeeklyReportOutput {
        let totalGiB = Int((Double(input.memorySandbox.totalPhysicalBytes) / Double(UnifiedMemorySandboxCalculator.giB)).rounded())
        let safeHeadroomGiB = (Double(input.memorySandbox.safeModelHeadroomBytes) / Double(UnifiedMemorySandboxCalculator.giB) * 10).rounded() / 10
        let highestTier = input.memorySandbox.highestComfortableTier?.displayName ?? (language == .zhHans ? "无可用档位" : "None")
        let cleanChip = ProPrivacyRedactor.redact(input.chipLabel, context: redactionContext)

        let rigCard = AIRigCardSnapshot(
            generatedAt: input.generatedAt,
            chipLabel: cleanChip,
            totalMemoryGiB: totalGiB,
            highestComfortableModelTier: highestTier,
            safeModelHeadroomGiB: safeHeadroomGiB,
            peakBandwidthGBps: input.bandwidthSnapshot?.theoreticalPeakGBps
                ?? SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: cleanChip),
            observedBandwidthGBps: input.bandwidthSnapshot?.totalGBps,
            wiredVRAMRiskLevel: input.wiredVRAMGuard.riskLevel,
            adeResidentTokens: input.adeContextTax?.approximateResidentTokens,
            vaultExclusiveModelBytes: input.vaultReport?.totalExclusivePhysicalBytes ?? 0,
            vaultSharedCoWBytes: input.vaultReport?.totalSharedBlockBytes ?? 0,
            cumulativeSavedBytes: input.valueLedger.totalSavedAndReclaimedBytes,
            cumulativeOrphansReaped: input.valueLedger.cumulativeOrphansReapedCount,
            cumulativeThermalSteadySeconds: input.valueLedger.cumulativeThermalSteadySeconds
        )

        let sanitizedNotes = input.notes.map { ProPrivacyRedactor.redact($0, context: redactionContext) }

        let rawMarkdown = renderMarkdown(
            input: input,
            rigCard: rigCard,
            sanitizedNotes: sanitizedNotes,
            language: language
        )
        let redactedMarkdown = ProPrivacyRedactor.redact(rawMarkdown, context: redactionContext)

        let envelope = WeeklyReportJSONEnvelope(
            schemaVersion: 1,
            language: language.rawValue,
            generatedAt: input.generatedAt,
            licenseTier: input.licenseOverview.tier.rawValue,
            rigCard: rigCard,
            notes: sanitizedNotes
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        // All dynamic string fields in `envelope` (`rigCard.chipLabel`, `notes`) are already
        // redacted prior to JSON encoding, so we never run blind post-encode substring replacement
        // that could corrupt JSON schema keys when a short hostname matches a key name (e.g. "pro", "rig", "notes").
        let encodedData = (try? encoder.encode(envelope)) ?? Data("{}".utf8)

        return ProWeeklyReportOutput(
            language: language,
            markdown: redactedMarkdown,
            jsonData: encodedData,
            rigCard: rigCard
        )
    }

    public static func formatThermalSteadyDuration(
        seconds: Int64,
        language: ProReportLanguage
    ) -> String {
        let clamped = max(0, seconds)
        if clamped >= 3_600 {
            let hours = Double(clamped) / 3_600.0
            return language == .zhHans
                ? String(format: "%.1f 小时", hours)
                : String(format: "%.1f h", hours)
        }
        if clamped >= 60 {
            let minutes = clamped / 60
            return language == .zhHans ? CoreText.source("%@ 分钟", "\(minutes)") : "\(minutes) min"
        }
        return language == .zhHans ? CoreText.source("%@ 秒", "\(clamped)") : "\(clamped) s"
    }

    public static func formatIntegerWithThousandsSeparator(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static func renderMarkdown(
        input: ProWeeklyReportInput,
        rigCard: AIRigCardSnapshot,
        sanitizedNotes: [String],
        language: ProReportLanguage
    ) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let stamp = formatter.string(from: input.generatedAt)

        let bwLine: String
        if let observed = rigCard.observedBandwidthGBps, let peak = rigCard.peakBandwidthGBps {
            bwLine = String(format: "%.1f GB/s / %.0f GB/s", observed, peak)
        } else if let peak = rigCard.peakBandwidthGBps {
            bwLine = language == .zhHans
                ? String(format: "理论峰值 %.0f GB/s（实时硬件通道不可用）", peak)
                : String(format: "Theoretical peak %.0f GB/s (live hardware channel unavailable)", peak)
        } else {
            bwLine = language == .zhHans ? "硬件带宽通道不可用" : "Hardware bandwidth channel unavailable"
        }

        let adeLine: String
        if let tokens = rigCard.adeResidentTokens {
            let formattedTokens = formatIntegerWithThousandsSeparator(tokens)
            adeLine = language == .zhHans ? CoreText.source("约 %@ tokens", "\(formattedTokens)") : "~\(formattedTokens) tokens"
        } else {
            adeLine = language == .zhHans ? "未采集" : "Not captured"
        }

        let steadyDuration = formatThermalSteadyDuration(
            seconds: rigCard.cumulativeThermalSteadySeconds,
            language: language
        )

        let vramLabelZh: String
        let vramLabelEn: String
        switch rigCard.wiredVRAMRiskLevel {
        case .systemDefault:
            vramLabelZh = "动态显存池"
            vramLabelEn = "Dynamic VRAM Pool"
        case .safe:
            vramLabelZh = "安全护栏内"
            vramLabelEn = "Within Safe Guard"
        case .elevated:
            vramLabelZh = "高于保守推荐"
            vramLabelEn = "Elevated"
        case .criticalBrickRisk:
            vramLabelZh = "高风险 · 建议下调"
            vramLabelEn = "Over-Cap · Lower Recommended"
        }

        var lines: [String] = []
        if language == .zhHans {
            lines.append("# CleanNest Pro 本地 AI 工作站周报")
            lines.append("")
            lines.append(CoreText.source("- 生成时间：%@", "\(stamp)"))
            lines.append(CoreText.source("- 授权档位：%@", "\(input.licenseOverview.tier.displayNameZh)"))
            lines.append(CoreText.source("- 硬件概览：%@ / %@ GB 统一内存", "\(rigCard.chipLabel)", "\(rigCard.totalMemoryGiB)"))
            lines.append(CoreText.source("- 安全模型余量：%@ GB（最高流畅档位：%@）", "\(String(format: "%.1f", rigCard.safeModelHeadroomGiB))", "\(rigCard.highestComfortableModelTier)"))
            lines.append(CoreText.source("- DRAM 内存带宽：%@", "\(bwLine)"))
            lines.append(CoreText.source("- 内核 Wired VRAM 护栏：%@", "\(vramLabelZh)"))
            lines.append(CoreText.source("- ADE 上下文税（常驻规则）：%@", "\(adeLine)"))
            lines.append(CoreText.source("- AI 模型金库物理空间：独立占用 %@，APFS 共享块 %@", "\(CleanNestFormatting.bytes(rigCard.vaultExclusiveModelBytes))", "\(CleanNestFormatting.bytes(rigCard.vaultSharedCoWBytes))"))
            lines.append(CoreText.source("- 累计守护战绩：累计节省/回收 %@，收割孤儿进程 %@ 个，热护航稳频 %@", "\(CleanNestFormatting.bytes(rigCard.cumulativeSavedBytes))", "\(rigCard.cumulativeOrphansReaped)", "\(steadyDuration)"))
            if !sanitizedNotes.isEmpty {
                lines.append("")
                lines.append("## 巡航摘要")
                for note in sanitizedNotes {
                    lines.append("- \(note)")
                }
            }
        } else {
            lines.append("# CleanNest Pro Local AI Rig Weekly Report")
            lines.append("")
            lines.append("- Generated At: \(stamp)")
            lines.append("- License Tier: \(input.licenseOverview.tier.displayNameEn)")
            lines.append("- Hardware: \(rigCard.chipLabel) / \(rigCard.totalMemoryGiB) GB Unified Memory")
            lines.append("- Safe Model Headroom: \(String(format: "%.1f", rigCard.safeModelHeadroomGiB)) GB (Highest Comfortable Tier: \(rigCard.highestComfortableModelTier))")
            lines.append("- DRAM Bandwidth: \(bwLine)")
            lines.append("- Kernel Wired VRAM Guard: \(vramLabelEn)")
            lines.append("- ADE Resident Context Tax: \(adeLine)")
            lines.append("- AI Model Vault Physical Storage: Exclusive \(CleanNestFormatting.bytes(rigCard.vaultExclusiveModelBytes)), APFS Shared \(CleanNestFormatting.bytes(rigCard.vaultSharedCoWBytes))")
            lines.append("- Cumulative Value Ledger: Saved/Reclaimed \(CleanNestFormatting.bytes(rigCard.cumulativeSavedBytes)), Orphans Reaped \(rigCard.cumulativeOrphansReaped), Thermal Steady \(steadyDuration)")
            if !sanitizedNotes.isEmpty {
                lines.append("")
                lines.append("## Patrol Notes")
                for note in sanitizedNotes {
                    lines.append("- \(note)")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

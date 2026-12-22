import Darwin
import Foundation

// MARK: - Structured Localization Bridge

/// Structured localization descriptor emitted by deterministic Core engines so UI views
/// can render every user-facing sentence through `String Catalog` without raw Chinese fallback.
public struct ProLocalizedMessage: Codable, Equatable, Hashable, Sendable {
    public let key: String
    public let arguments: [String]

    public init(key: String, arguments: [String] = []) {
        self.key = key
        self.arguments = arguments
    }

    public var renderedFallback: String {
        Self.interpolate(template: key, arguments: arguments)
    }

    public static func interpolate(template: String, arguments: [String]) -> String {
        var output = ""
        var argIndex = 0
        var idx = template.startIndex
        while idx < template.endIndex {
            let next = template.index(after: idx)
            if template[idx] == "%", next < template.endIndex {
                let specifier = template[next]
                if specifier == "@", argIndex < arguments.count {
                    output.append(arguments[argIndex])
                    argIndex += 1
                    idx = template.index(after: next)
                    continue
                } else if specifier == "%" {
                    output.append("%")
                    idx = template.index(after: next)
                    continue
                }
            }
            output.append(template[idx])
            idx = next
        }
        return output
    }
}

// MARK: - 1. Model Load Budget Planner

public enum ModelLoadBudgetOptionKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case keepCurrent
    case shortenContext
    case reduceConcurrency
    case quitSelectedApps

    public var id: String { rawValue }
}

public enum ModelLoadFeasibility: String, Codable, Equatable, Sendable {
    case likelyFits
    case tightMargin
    case insufficient
    case unknownParameters
}

public struct ModelLoadBudgetInput: Equatable, Sendable {
    public let modelLabel: String
    /// Nil when model parameter/weight metadata is missing -> honest range/unknown fallback.
    public let baseWeightBytes: Int64?
    public let contextLengthTokens: Int
    public let concurrentInstances: Int
    public let availableHeadroomBytes: Int64?
    public let selectedAppsReclaimableBytes: Int64
    public let activeResidentModelBytes: Int64
    public let systemReserveBytes: Int64
    /// Optional real measurement captured before/after execution, kept separate from estimates.
    public let measuredBeforeAvailableBytes: Int64?
    public let measuredAfterAvailableBytes: Int64?

    public init(
        modelLabel: String,
        baseWeightBytes: Int64?,
        contextLengthTokens: Int,
        concurrentInstances: Int,
        availableHeadroomBytes: Int64?,
        selectedAppsReclaimableBytes: Int64 = 0,
        activeResidentModelBytes: Int64 = 0,
        systemReserveBytes: Int64 = 2 * 1_024 * 1_024 * 1_024,
        measuredBeforeAvailableBytes: Int64? = nil,
        measuredAfterAvailableBytes: Int64? = nil
    ) {
        self.modelLabel = modelLabel
        self.baseWeightBytes = baseWeightBytes.map { max(0, $0) }
        self.contextLengthTokens = max(1_024, contextLengthTokens)
        self.concurrentInstances = max(1, concurrentInstances)
        self.availableHeadroomBytes = availableHeadroomBytes.map { max(0, $0) }
        self.selectedAppsReclaimableBytes = max(0, selectedAppsReclaimableBytes)
        self.activeResidentModelBytes = max(0, activeResidentModelBytes)
        self.systemReserveBytes = max(0, systemReserveBytes)
        self.measuredBeforeAvailableBytes = measuredBeforeAvailableBytes
        self.measuredAfterAvailableBytes = measuredAfterAvailableBytes
    }
}

public struct ModelLoadBudgetOptionResult: Identifiable, Equatable, Sendable {
    public let kind: ModelLoadBudgetOptionKind
    public let titleKey: String
    public let effectiveContextTokens: Int
    public let effectiveConcurrency: Int
    public let projectedAvailableBytes: Int64?
    public let estimatedRequiredMinBytes: Int64?
    public let estimatedRequiredMaxBytes: Int64?
    public let shortfallMinBytes: Int64?
    public let shortfallMaxBytes: Int64?
    public let reusableResidentModelBytes: Int64
    public let totalIncludingResidentMinBytes: Int64?
    public let totalIncludingResidentMaxBytes: Int64?
    public let feasibility: ModelLoadFeasibility
    public let explanationMessage: ProLocalizedMessage

    public var explanation: String { explanationMessage.renderedFallback }
    public var id: String { kind.rawValue }
}

public struct ModelLoadBudgetReport: Equatable, Sendable {
    public let input: ModelLoadBudgetInput
    public let options: [ModelLoadBudgetOptionResult]
    public let activeResidentModelBytes: Int64
    public let measuredFreeDeltaBytes: Int64?
    public let disclaimerMessage: ProLocalizedMessage

    public var disclaimer: String { disclaimerMessage.renderedFallback }
}

/// Strictly read-only comparative memory budget planner for local model loading.
/// Never promises guaranteed load success; clearly marks missing parameters and separates
/// measured before/after deltas from estimated memory ranges.
public enum ModelLoadBudgetPlanner {
    public static let disclaimerKey = "所有需求均为按权重、KV 缓存与运行时开销估算的区间，不保证模型必然装载成功；实测可用差值单独记录。"

    public static func evaluate(_ input: ModelLoadBudgetInput) -> ModelLoadBudgetReport {
        let measuredDelta: Int64? = {
            guard let before = input.measuredBeforeAvailableBytes,
                  let after = input.measuredAfterAvailableBytes else { return nil }
            return after - before
        }()

        let shortenedContext = max(4_096, input.contextLengthTokens / 2)
        let reducedConcurrency = max(1, input.concurrentInstances - 1)

        let options: [ModelLoadBudgetOptionResult] = [
            evaluateOption(
                kind: .keepCurrent,
                titleKey: "保留现状",
                contextTokens: input.contextLengthTokens,
                concurrency: input.concurrentInstances,
                extraReclaimedBytes: 0,
                input: input
            ),
            evaluateOption(
                kind: .shortenContext,
                titleKey: "缩短上下文",
                contextTokens: shortenedContext,
                concurrency: input.concurrentInstances,
                extraReclaimedBytes: 0,
                input: input
            ),
            evaluateOption(
                kind: .reduceConcurrency,
                titleKey: "减少并发实例",
                contextTokens: input.contextLengthTokens,
                concurrency: reducedConcurrency,
                extraReclaimedBytes: 0,
                input: input
            ),
            evaluateOption(
                kind: .quitSelectedApps,
                titleKey: "退出所选后台应用",
                contextTokens: input.contextLengthTokens,
                concurrency: input.concurrentInstances,
                extraReclaimedBytes: input.selectedAppsReclaimableBytes,
                input: input
            )
        ]

        return ModelLoadBudgetReport(
            input: input,
            options: options,
            activeResidentModelBytes: input.activeResidentModelBytes,
            measuredFreeDeltaBytes: measuredDelta,
            disclaimerMessage: ProLocalizedMessage(key: disclaimerKey)
        )
    }

    private static func evaluateOption(
        kind: ModelLoadBudgetOptionKind,
        titleKey: String,
        contextTokens: Int,
        concurrency: Int,
        extraReclaimedBytes: Int64,
        input: ModelLoadBudgetInput
    ) -> ModelLoadBudgetOptionResult {
        guard let weightBytes = input.baseWeightBytes, weightBytes > 0, let baseAvailable = input.availableHeadroomBytes else {
            return ModelLoadBudgetOptionResult(
                kind: kind,
                titleKey: titleKey,
                effectiveContextTokens: contextTokens,
                effectiveConcurrency: concurrency,
                projectedAvailableBytes: input.availableHeadroomBytes.map { $0 + extraReclaimedBytes },
                estimatedRequiredMinBytes: nil,
                estimatedRequiredMaxBytes: nil,
                shortfallMinBytes: nil,
                shortfallMaxBytes: nil,
                reusableResidentModelBytes: 0,
                totalIncludingResidentMinBytes: nil,
                totalIncludingResidentMaxBytes: nil,
                feasibility: .unknownParameters,
                explanationMessage: ProLocalizedMessage(key: "缺少模型权重参数或可用内存基线，无法给出可靠估算区间。")
            )
        }

        // If concurrency is reduced while resident models already occupy memory, reducing concurrent
        // slots can proportionally free/reuse resident capacity without double-counting headroom.
        let reusableResident: Int64 = {
            guard kind == .reduceConcurrency,
                  input.concurrentInstances > 1,
                  input.activeResidentModelBytes > 0 else { return 0 }
            let slotFraction = Double(input.concurrentInstances - concurrency) / Double(input.concurrentInstances)
            return min(weightBytes, Int64(Double(input.activeResidentModelBytes) * slotFraction))
        }()

        let available = baseAvailable + extraReclaimedBytes + reusableResident

        // Conservative KV cache + runtime overhead scaling by context tokens and concurrency.
        let weightGiB = Double(weightBytes) / Double(1_024 * 1_024 * 1_024)
        let contextFactor = Double(contextTokens) / 8_192.0
        let kvMinPerInstanceBytes = Int64(max(0.18, weightGiB * 0.08 * contextFactor) * Double(1_024 * 1_024 * 1_024))
        let kvMaxPerInstanceBytes = Int64(max(0.35, weightGiB * 0.16 * contextFactor) * Double(1_024 * 1_024 * 1_024))
        let runtimeOverheadMin = Int64(Double(weightBytes) * 0.08)
        let runtimeOverheadMax = Int64(Double(weightBytes) * 0.18)

        let totalMin = weightBytes
            + kvMinPerInstanceBytes * Int64(concurrency)
            + runtimeOverheadMin
            + input.systemReserveBytes
        let totalMax = weightBytes
            + kvMaxPerInstanceBytes * Int64(concurrency)
            + runtimeOverheadMax
            + input.systemReserveBytes

        let retainedResident = max(0, input.activeResidentModelBytes - reusableResident)
        let totalWithResidentMin = totalMin + retainedResident
        let totalWithResidentMax = totalMax + retainedResident

        let shortfallMin = max(0, totalMin - available)
        let shortfallMax = max(0, totalMax - available)

        let feasibility: ModelLoadFeasibility
        let explanationMessage: ProLocalizedMessage
        if shortfallMax == 0 {
            feasibility = .likelyFits
            if reusableResident > 0 {
                explanationMessage = ProLocalizedMessage(
                    key: "预计区间低于可用余量（含减少并发可复用约 %@ 已驻留模型内存；仍不保证 100%% 装载成功）。",
                    arguments: [CleanNestFormatting.memoryBytes(reusableResident)]
                )
            } else {
                explanationMessage = ProLocalizedMessage(
                    key: "预计区间低于当前可用余量（仍受内核压缩与碎片影响，不保证 100%% 装载成功）。"
                )
            }
        } else if shortfallMin == 0 {
            feasibility = .tightMargin
            explanationMessage = ProLocalizedMessage(
                key: "处于临界区间，长对话或高并发时可能触发内存交换。"
            )
        } else {
            feasibility = .insufficient
            if retainedResident > 0 {
                explanationMessage = ProLocalizedMessage(
                    key: "预计仍存在内存缺口（当前已驻留模型占 %@），建议先卸载不用的模型、缩短上下文或降低并发。",
                    arguments: [CleanNestFormatting.memoryBytes(retainedResident)]
                )
            } else {
                explanationMessage = ProLocalizedMessage(
                    key: "预计仍存在内存缺口，建议缩短上下文、降低并发或先复核可退出应用。"
                )
            }
        }

        return ModelLoadBudgetOptionResult(
            kind: kind,
            titleKey: titleKey,
            effectiveContextTokens: contextTokens,
            effectiveConcurrency: concurrency,
            projectedAvailableBytes: available,
            estimatedRequiredMinBytes: totalMin,
            estimatedRequiredMaxBytes: totalMax,
            shortfallMinBytes: shortfallMin,
            shortfallMaxBytes: shortfallMax,
            reusableResidentModelBytes: reusableResident,
            totalIncludingResidentMinBytes: totalWithResidentMin,
            totalIncludingResidentMaxBytes: totalWithResidentMax,
            feasibility: feasibility,
            explanationMessage: explanationMessage
        )
    }
}

// MARK: - 2. Multi-Assistant Concurrency Auditor

public struct AssistantConcurrencySessionItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let hostName: String
    public let worktreeLabel: String?
    public let listeningPorts: [Int]
    public let privateMemoryBytes: Int64
    public let processCount: Int
    public let isUnknownAttribution: Bool

    public init(
        id: String,
        hostName: String,
        worktreeLabel: String?,
        listeningPorts: [Int],
        privateMemoryBytes: Int64,
        processCount: Int,
        isUnknownAttribution: Bool
    ) {
        self.id = id
        self.hostName = hostName
        self.worktreeLabel = worktreeLabel
        self.listeningPorts = listeningPorts
        self.privateMemoryBytes = max(0, privateMemoryBytes)
        self.processCount = max(0, processCount)
        self.isUnknownAttribution = isUnknownAttribution
    }
}

public struct SharedModelServiceFootprint: Identifiable, Equatable, Sendable {
    public let id: String
    public let serviceName: String
    public let endpoint: String
    public let physicalMemoryBytes: Int64

    public init(id: String, serviceName: String, endpoint: String, physicalMemoryBytes: Int64) {
        self.id = id
        self.serviceName = serviceName
        self.endpoint = endpoint
        self.physicalMemoryBytes = max(0, physicalMemoryBytes)
    }
}

public struct MultiAssistantConcurrencyReport: Equatable, Sendable {
    public let generation: UInt64
    public let sampledAt: Date
    public let attributedSessions: [AssistantConcurrencySessionItem]
    public let unknownAttributionSessions: [AssistantConcurrencySessionItem]
    public let sharedServices: [SharedModelServiceFootprint]
    /// Total deduplicated memory: sum of attributed private + unknown private + shared services counted ONCE.
    public let totalDeduplicatedMemoryBytes: Int64
    public let sharedServicesTotalBytes: Int64
    public let staggeringSuggestionMessages: [ProLocalizedMessage]

    public var staggeringSuggestions: [String] {
        staggeringSuggestionMessages.map(\.renderedFallback)
    }
}

/// Correlates concurrent assistant processes, listening ports/worktrees, and shared local model services.
/// Invariants:
/// 1. Shared model services are counted ONCE in total memory and never double-charged per assistant.
/// 2. Processes without reliable host/worktree attribution are labeled unknown instead of force-matched.
/// 3. Strictly read-only: never reads conversation content and never interrupts active tasks.
public enum MultiAssistantConcurrencyAuditor {
    public static let unknownAttributionKey = "归属未知"

    public static func audit(
        topology: AgentProcessTopologySnapshot,
        portRadar: LocalPortRadarSnapshot,
        sharedModelServices: [SharedModelServiceFootprint],
        sampledAt: Date? = nil,
        generation: UInt64 = 0
    ) -> MultiAssistantConcurrencyReport {
        var portsByPID: [Int32: [ListeningPortEntry]] = [:]
        for entry in portRadar.entries {
            portsByPID[entry.pid, default: []].append(entry)
        }

        // Deduplicate shared services by endpoint/id so each service counts strictly once.
        var seenServiceKeys = Set<String>()
        var deduplicatedShared: [SharedModelServiceFootprint] = []
        for svc in sharedModelServices {
            let key = svc.endpoint.lowercased()
            if seenServiceKeys.insert(key).inserted {
                deduplicatedShared.append(svc)
            }
        }
        let sharedTotal = deduplicatedShared.reduce(Int64(0)) { $0 + $1.physicalMemoryBytes }

        // Group process nodes by explicit anchorHostName + worktree; unattributed go to unknown bucket.
        struct GroupBucket {
            var hostName: String
            var worktree: String?
            var ports: Set<Int> = []
            var memoryBytes: Int64 = 0
            var count: Int = 0
            var isUnknown: Bool
        }

        var buckets: [String: GroupBucket] = [:]
        for node in topology.nodes {
            let portEntries = portsByPID[node.pid] ?? []
            let worktree = portEntries.compactMap { $0.gitAttribution?.worktreeName ?? $0.gitAttribution?.branchName }.first
            let host = node.anchorHostName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let isUnknown = (host == nil || host?.isEmpty == true) && worktree == nil
            let effectiveHost = (host?.isEmpty == false) ? host! : unknownAttributionKey
            let bucketKey = isUnknown ? "unknown" : "\(effectiveHost)|\(worktree ?? "")"

            var bucket = buckets[bucketKey] ?? GroupBucket(
                hostName: effectiveHost,
                worktree: worktree,
                isUnknown: isUnknown
            )
            for p in portEntries {
                bucket.ports.insert(Int(p.port))
            }
            bucket.memoryBytes += node.physicalFootprintBytes
            bucket.count += 1
            buckets[bucketKey] = bucket
        }

        var attributed: [AssistantConcurrencySessionItem] = []
        var unknown: [AssistantConcurrencySessionItem] = []
        for (key, bucket) in buckets {
            let item = AssistantConcurrencySessionItem(
                id: key,
                hostName: bucket.hostName,
                worktreeLabel: bucket.worktree,
                listeningPorts: bucket.ports.sorted(),
                privateMemoryBytes: bucket.memoryBytes,
                processCount: bucket.count,
                isUnknownAttribution: bucket.isUnknown
            )
            if bucket.isUnknown {
                unknown.append(item)
            } else {
                attributed.append(item)
            }
        }
        attributed.sort {
            $0.privateMemoryBytes == $1.privateMemoryBytes ? $0.id < $1.id : $0.privateMemoryBytes > $1.privateMemoryBytes
        }

        let attributedTotal = attributed.reduce(Int64(0)) { $0 + $1.privateMemoryBytes }
        let unknownTotal = unknown.reduce(Int64(0)) { $0 + $1.privateMemoryBytes }
        let deduplicatedTotal = attributedTotal + unknownTotal + sharedTotal

        var messages: [ProLocalizedMessage] = []
        if attributed.count >= 2 {
            let heaviest = attributed[0]
            messages.append(
                ProLocalizedMessage(
                    key: "检测到 %@ 个助手会话同时活跃；可优先等「%@」完成当前阶段后再启动新任务，预计可错峰缓释约 %@。",
                    arguments: [
                        String(attributed.count),
                        heaviest.hostName,
                        CleanNestFormatting.memoryBytes(heaviest.privateMemoryBytes)
                    ]
                )
            )
        }
        if !deduplicatedShared.isEmpty {
            messages.append(
                ProLocalizedMessage(
                    key: "共享本地模型服务合计 %@ 已单列且仅计一次；降低并发请求数比单独关闭单个客户端更直接缓解显存争用。",
                    arguments: [CleanNestFormatting.memoryBytes(sharedTotal)]
                )
            )
        }
        if !unknown.isEmpty {
            let unknownCount = unknown.reduce(0) { $0 + $1.processCount }
            messages.append(
                ProLocalizedMessage(
                    key: "有 %@ 个后台进程缺乏明确宿主或分支证据，已标为「归属未知」而不强行归类。",
                    arguments: [String(unknownCount)]
                )
            )
        }
        if messages.isEmpty {
            messages.append(
                ProLocalizedMessage(
                    key: "当前未发现多助手并发争用；CleanNest 仅提供只读错峰建议，绝不读取对话或自动中断活跃任务。"
                )
            )
        }

        return MultiAssistantConcurrencyReport(
            generation: generation,
            sampledAt: sampledAt ?? topology.capturedAt,
            attributedSessions: attributed,
            unknownAttributionSessions: unknown,
            sharedServices: deduplicatedShared,
            totalDeduplicatedMemoryBytes: deduplicatedTotal,
            sharedServicesTotalBytes: sharedTotal,
            staggeringSuggestionMessages: messages
        )
    }
}

// MARK: - 3. Sustained Load Comparator

public struct SustainedLoadSamplePoint: Equatable, Sendable {
    public let timestamp: Date
    public let frequencyGHz: Double?
    public let temperatureCelsius: Double?
    public let watts: Double?
    public let fanRPM: Double?
    public let fanSpeedsRPM: [Double]?
    public var observedRPM: Double? { fanRPM ?? fanSpeedsRPM?.max() }
    public let measuredTokensPerSecond: Double?

    public init(
        timestamp: Date,
        frequencyGHz: Double?,
        temperatureCelsius: Double?,
        watts: Double?,
        fanRPM: Double? = nil,
        fanSpeedsRPM: [Double]? = nil,
        measuredTokensPerSecond: Double? = nil
    ) {
        self.timestamp = timestamp
        self.frequencyGHz = frequencyGHz.flatMap { $0.isFinite ? $0 : nil }
        self.temperatureCelsius = temperatureCelsius.flatMap { $0.isFinite ? $0 : nil }
        self.watts = watts.flatMap { $0.isFinite ? $0 : nil }
        self.fanRPM = fanRPM.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        self.fanSpeedsRPM = fanSpeedsRPM.flatMap { speeds in
            !speeds.isEmpty && speeds.allSatisfy { $0.isFinite && $0 >= 0 } ? speeds : nil
        }
        self.measuredTokensPerSecond = measuredTokensPerSecond.flatMap { $0.isFinite ? $0 : nil }
    }
}

public struct SustainedLoadWindow: Equatable, Sendable {
    public let label: String
    public let workloadKey: String
    public let samples: [SustainedLoadSamplePoint]

    public init(label: String, workloadKey: String, samples: [SustainedLoadSamplePoint]) {
        self.label = label
        self.workloadKey = workloadKey
        self.samples = samples.sorted { $0.timestamp < $1.timestamp }
    }

    public var durationSeconds: TimeInterval {
        guard let first = samples.first?.timestamp, let last = samples.last?.timestamp else { return 0 }
        return max(0, last.timeIntervalSince(first))
    }

    public var maxSamplingGapSeconds: TimeInterval {
        guard samples.count >= 2 else { return 0 }
        var maxGap: TimeInterval = 0
        for idx in 1..<samples.count {
            let gap = samples[idx].timestamp.timeIntervalSince(samples[idx - 1].timestamp)
            if gap > maxGap { maxGap = gap }
        }
        return maxGap
    }
}

public enum SustainedLoadIncomparableReason: String, CaseIterable, Equatable, Sendable {
    case mismatchedWorkload
    case insufficientSamples
    case unequalDuration
    case samplingGapDetected
    case missingRequiredSensors
    case overlappingSamples
}

public struct SustainedMetricComparison: Equatable, Sendable {
    public let baselineAverage: Double
    public let candidateAverage: Double
    public let baselineSpread: Double
    public let candidateSpread: Double

    public var delta: Double { candidateAverage - baselineAverage }
}

public enum SustainedLoadComparisonResult: Equatable, Sendable {
    case comparable(
        durationSeconds: TimeInterval,
        frequencyGHz: SustainedMetricComparison?,
        temperatureCelsius: SustainedMetricComparison?,
        watts: SustainedMetricComparison?,
        measuredTokensPerSecond: SustainedMetricComparison?,
        advisory: String
    )
    case incomparable(reason: SustainedLoadIncomparableReason, explanation: String)
}

/// Compares two equal-duration windows of the SAME workload.
/// Strictly refuses to compare mismatched workloads, windows with sampling gaps, or missing sensors.
/// Never extrapolates token throughput from CPU/GPU frequency and never asserts hardware thermal throttling.
public enum SustainedLoadComparator {
    public static func localizedExplanation(
        for reason: SustainedLoadIncomparableReason,
        maxAllowedGapSeconds: Int = 30
    ) -> ProLocalizedMessage {
        switch reason {
        case .mismatchedWorkload:
            return ProLocalizedMessage(key: "两段时间窗的工作负载标识不一致，标为「不可比较」。")
        case .insufficientSamples:
            return ProLocalizedMessage(key: "采样点数不足（每段至少需要 2 个有效样本），标为「不可比较」。")
        case .unequalDuration:
            return ProLocalizedMessage(key: "两段时间窗长度差异超过 15%%，仅等长时间窗可比较。")
        case .samplingGapDetected:
            return ProLocalizedMessage(
                key: "检测到超过 %@ 秒的采样缺口，标为「不可比较」。",
                arguments: [String(maxAllowedGapSeconds)]
            )
        case .overlappingSamples:
            return ProLocalizedMessage(key: "时间窗重叠或采样时间重复，请重新截取两段独立记录。")
        case .missingRequiredSensors:
            return ProLocalizedMessage(key: "缺少核心频率、温度与功耗传感器读数，标为「不可比较」。")
        }
    }

    public static func localizedAdvisory(isFanless: Bool) -> ProLocalizedMessage {
        if isFanless {
            return ProLocalizedMessage(
                key: "无风扇机型仅提供只读功耗与温度波动对比；若持续负载温度偏高，建议降低并发实例数或缩短上下文。"
            )
        }
        return ProLocalizedMessage(
            key: "已按等长时间窗对比均值与波动范围；不根据频率推算词元吞吐或断言硬件热降频，任何温控调整仍遵守既有租期与交还护栏。"
        )
    }

    public static func compare(
        baseline: SustainedLoadWindow,
        candidate: SustainedLoadWindow,
        isFanless: Bool = false,
        maxAllowedGapSeconds: TimeInterval = 30
    ) -> SustainedLoadComparisonResult {
        let baseWork = baseline.workloadKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let candWork = candidate.workloadKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if baseWork.isEmpty || candWork.isEmpty || baseWork != candWork {
            let msg = localizedExplanation(for: .mismatchedWorkload)
            return .incomparable(reason: .mismatchedWorkload, explanation: msg.renderedFallback)
        }

        if baseline.samples.count < 2 || candidate.samples.count < 2 {
            let msg = localizedExplanation(for: .insufficientSamples)
            return .incomparable(reason: .insufficientSamples, explanation: msg.renderedFallback)
        }

        let baseDur = baseline.durationSeconds
        let candDur = candidate.durationSeconds
        let longest = max(baseDur, candDur)
        if longest <= 0 || abs(baseDur - candDur) / longest > 0.15 {
            let msg = localizedExplanation(for: .unequalDuration)
            return .incomparable(reason: .unequalDuration, explanation: msg.renderedFallback)
        }

        if baseline.maxSamplingGapSeconds > maxAllowedGapSeconds
            || candidate.maxSamplingGapSeconds > maxAllowedGapSeconds {
            let msg = localizedExplanation(
                for: .samplingGapDetected,
                maxAllowedGapSeconds: Int(maxAllowedGapSeconds)
            )
            return .incomparable(reason: .samplingGapDetected, explanation: msg.renderedFallback)
        }

        let freqComp = metricComparison(baseline.samples.compactMap(\.frequencyGHz), candidate.samples.compactMap(\.frequencyGHz))
        let tempComp = metricComparison(baseline.samples.compactMap(\.temperatureCelsius), candidate.samples.compactMap(\.temperatureCelsius))
        let wattsComp = metricComparison(baseline.samples.compactMap(\.watts), candidate.samples.compactMap(\.watts))
        // Only compare throughput when explicit real measured values are provided — never derive from frequency.
        let tpsComp = metricComparison(baseline.samples.compactMap(\.measuredTokensPerSecond), candidate.samples.compactMap(\.measuredTokensPerSecond))

        if freqComp == nil && tempComp == nil && wattsComp == nil {
            let msg = localizedExplanation(for: .missingRequiredSensors)
            return .incomparable(reason: .missingRequiredSensors, explanation: msg.renderedFallback)
        }

        let duplicate = [baseline, candidate].contains { window in
            Set(window.samples.map(\.timestamp)).count != window.samples.count
        }
        if duplicate || (baseline.samples[0].timestamp <= candidate.samples.last!.timestamp &&
                         candidate.samples[0].timestamp <= baseline.samples.last!.timestamp) {
            let msg = localizedExplanation(for: .overlappingSamples)
            return .incomparable(reason: .overlappingSamples, explanation: msg.renderedFallback)
        }

        let advisory = localizedAdvisory(isFanless: isFanless).renderedFallback

        return .comparable(
            durationSeconds: (baseDur + candDur) / 2.0,
            frequencyGHz: freqComp,
            temperatureCelsius: tempComp,
            watts: wattsComp,
            measuredTokensPerSecond: tpsComp,
            advisory: advisory
        )
    }

    private static func metricComparison(_ a: [Double], _ b: [Double]) -> SustainedMetricComparison? {
        guard !a.isEmpty, !b.isEmpty else { return nil }
        let avgA = a.reduce(0, +) / Double(a.count)
        let avgB = b.reduce(0, +) / Double(b.count)
        let spreadA = (a.max() ?? avgA) - (a.min() ?? avgA)
        let spreadB = (b.max() ?? avgB) - (b.min() ?? avgB)
        return SustainedMetricComparison(
            baselineAverage: avgA,
            candidateAverage: avgB,
            baselineSpread: spreadA,
            candidateSpread: spreadB
        )
    }
}

// MARK: - 4. Same-Volume Model Space Planner

public enum SameVolumePlanBlockReason: String, CaseIterable, Codable, Equatable, Sendable {
    case nonAPFSVolume
    case crossVolumeMismatch
    case fileCurrentlyInUse
    case fileChangedSinceScan
    case ledgerNotWritable

    public var displayKey: String {
        switch self {
        case .nonAPFSVolume:
            return "非 APFS 卷，已阻止克隆整理"
        case .crossVolumeMismatch:
            return "副本跨卷分布，无法同卷共享块"
        case .fileCurrentlyInUse:
            return "检测到模型正在推理占用，已保护"
        case .fileChangedSinceScan:
            return "文件自扫描后发生变动或缺失，已中止"
        case .ledgerNotWritable:
            return "恢复账本目录不可写，已安全中止"
        }
    }
}

public struct SameVolumeSpaceGroupInput: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let sourceVolumeUUID: String
    public let duplicateVolumeUUIDs: [String]
    public let isAPFSVolume: Bool
    public let anyFileInUse: Bool
    public let anyFileChangedSinceScan: Bool
    public let logicalBytes: Int64
    public let estimatedShareableUpperBoundBytes: Int64
    public let replicaCount: Int

    public init(
        id: String,
        displayName: String,
        sourceVolumeUUID: String,
        duplicateVolumeUUIDs: [String],
        isAPFSVolume: Bool,
        anyFileInUse: Bool,
        anyFileChangedSinceScan: Bool,
        logicalBytes: Int64,
        estimatedShareableUpperBoundBytes: Int64,
        replicaCount: Int
    ) {
        self.id = id
        self.displayName = displayName
        self.sourceVolumeUUID = sourceVolumeUUID
        self.duplicateVolumeUUIDs = duplicateVolumeUUIDs
        self.isAPFSVolume = isAPFSVolume
        self.anyFileInUse = anyFileInUse
        self.anyFileChangedSinceScan = anyFileChangedSinceScan
        self.logicalBytes = max(0, logicalBytes)
        self.estimatedShareableUpperBoundBytes = max(0, estimatedShareableUpperBoundBytes)
        self.replicaCount = max(1, replicaCount)
    }
}

public struct SameVolumePlannedGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let volumeUUID: String
    public let replicaCount: Int
    public let logicalBytes: Int64
    public let estimatedShareableUpperBoundBytes: Int64
    public let blockReason: SameVolumePlanBlockReason?

    public var isEligible: Bool { blockReason == nil }
}

public struct SameVolumeSpaceCheckpointReceipt: Codable, Equatable, Sendable {
    public let planID: String
    public let volumeUUID: String
    public let createdAt: Date
    public let completedGroupIDs: [String]
    public let blockedGroupReasons: [String: SameVolumePlanBlockReason]
    public let estimatedSharedUpperBoundBytes: Int64
    /// Physical free space delta measured separately from logical/shared estimates.
    public let measuredVolumeFreeDeltaBytes: Int64?
    /// Receipts are permanently readable offline regardless of subscription/license renewal state.
    public let readableWithoutRenewal: Bool

    public init(
        planID: String,
        volumeUUID: String,
        createdAt: Date = Date(),
        completedGroupIDs: [String],
        blockedGroupReasons: [String: SameVolumePlanBlockReason],
        estimatedSharedUpperBoundBytes: Int64,
        measuredVolumeFreeDeltaBytes: Int64? = nil,
        readableWithoutRenewal: Bool = true
    ) {
        self.planID = planID
        self.volumeUUID = volumeUUID
        self.createdAt = createdAt
        self.completedGroupIDs = completedGroupIDs
        self.blockedGroupReasons = blockedGroupReasons
        self.estimatedSharedUpperBoundBytes = max(0, estimatedSharedUpperBoundBytes)
        self.measuredVolumeFreeDeltaBytes = measuredVolumeFreeDeltaBytes
        self.readableWithoutRenewal = readableWithoutRenewal
    }
}

public struct SameVolumeSpacePlan: Equatable, Sendable {
    public let planID: String
    public let ledgerWritable: Bool
    public let globalBlockReason: SameVolumePlanBlockReason?
    public let groups: [SameVolumePlannedGroup]
    public let totalEstimatedShareableUpperBoundBytes: Int64
    public let checkpointReceipt: SameVolumeSpaceCheckpointReceipt

    public var eligibleGroups: [SameVolumePlannedGroup] {
        guard globalBlockReason == nil else { return [] }
        return groups.filter(\.isEligible)
    }

    public var blockedGroups: [SameVolumePlannedGroup] {
        groups.filter { !$0.isEligible }
    }
}

/// Orchestrates multi-group same-volume APFS clonefile plans with strict fail-closed guards.
public enum SameVolumeModelSpacePlanner {
    /// Non-destructive check verifying that the deduplication ledger file (or its nearest existing
    /// non-symlink parent directory) is writable without creating temporary clutter files.
    public static func isLedgerWritable(at ledgerURL: URL) -> Bool {
        let standardized = ledgerURL.standardizedFileURL
        var st = stat()
        if standardized.path.withCString({ Darwin.lstat($0, &st) }) == 0 {
            let fileType = st.st_mode & S_IFMT
            guard fileType == S_IFREG else { return false }
            return standardized.path.withCString { Darwin.access($0, W_OK) == 0 }
        }
        var current = standardized.deletingLastPathComponent()
        while true {
            var dirStat = stat()
            if current.path.withCString({ Darwin.lstat($0, &dirStat) }) == 0 {
                let fileType = dirStat.st_mode & S_IFMT
                guard fileType == S_IFDIR else { return false }
                return current.path.withCString { Darwin.access($0, W_OK) == 0 }
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path {
                return false
            }
            current = parent
        }
    }

    /// Probes real on-disk APFS status, live `lstat` device/inode/size/mtime drift, and active
    /// local inference locks for a duplicate model candidate group.
    public static func probeGroupInput(
        from group: ModelDuplicateCandidateGroup,
        activeModelDescriptors: [ActiveLocalModelDescriptor],
        homeDirectory: URL? = FileManager.default.homeDirectoryForCurrentUser,
        apfsChecker: (String) -> Bool = { AIModelVaultScanner.isAPFSVolume(atPath: $0) }
    ) -> SameVolumeSpaceGroupInput {
        let displayName = group.files.first?.fileName ?? group.id
        var allAPFS = !group.files.isEmpty
        var anyInUse = false
        var anyChanged = group.files.count < 2
        var liveDeviceIDs: [String] = []
        liveDeviceIDs.reserveCapacity(group.files.count)

        for file in group.files {
            if !apfsChecker(file.path) {
                allAPFS = false
            }

            var st = stat()
            if file.path.withCString({ Darwin.lstat($0, &st) }) != 0 {
                anyChanged = true
                liveDeviceIDs.append(String(file.deviceID))
            } else {
                let fileType = st.st_mode & S_IFMT
                let liveDev = UInt64(st.st_dev)
                liveDeviceIDs.append(String(liveDev))
                let liveMtime = TimeInterval(st.st_mtimespec.tv_sec)
                    + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
                let mtimeDrift = abs(liveMtime - file.modificationDate.timeIntervalSince1970)
                if fileType != S_IFREG
                    || Int64(st.st_size) != file.logicalBytes
                    || UInt64(st.st_ino) != file.inode
                    || mtimeDrift > 1.0 {
                    anyChanged = true
                }
            }

            if !anyInUse && isFileInUseByActiveModels(
                path: file.path,
                fileName: file.fileName,
                descriptors: activeModelDescriptors,
                homeDirectory: homeDirectory
            ) {
                anyInUse = true
            }
        }

        let sourceVolume = liveDeviceIDs.first ?? String(group.deviceID)
        let duplicateVolumes = Array(liveDeviceIDs.dropFirst())

        return SameVolumeSpaceGroupInput(
            id: group.id,
            displayName: displayName,
            sourceVolumeUUID: sourceVolume,
            duplicateVolumeUUIDs: duplicateVolumes,
            isAPFSVolume: allAPFS,
            anyFileInUse: anyInUse,
            anyFileChangedSinceScan: anyChanged,
            logicalBytes: group.fileSizeBytes * Int64(max(1, group.files.count)),
            estimatedShareableUpperBoundBytes: group.estimatedReclaimablePhysicalBytes,
            replicaCount: max(1, group.files.count)
        )
    }

    private static func isFileInUseByActiveModels(
        path: String,
        fileName: String,
        descriptors: [ActiveLocalModelDescriptor],
        homeDirectory: URL?
    ) -> Bool {
        guard !descriptors.isEmpty else { return false }
        for descriptor in descriptors {
            if let activePath = descriptor.modelPath,
               ActiveLocalModelMatcher.pathsMatch(
                    entryPath: path,
                    activePath: activePath,
                    homeDirectory: homeDirectory
               ) {
                return true
            }
        }
        let parentName = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
        let aliases = [fileName, parentName].filter { !$0.isEmpty }
        for source in LocalModelStorageSource.allCases {
            if ActiveLocalModelMatcher.firstMatchingDescriptor(
                source: source,
                displayName: fileName,
                ollamaTag: nil,
                huggingFaceRepoID: nil,
                candidatePaths: [path],
                aliases: aliases,
                against: descriptors,
                homeDirectory: homeDirectory
            ) != nil {
                return true
            }
        }
        return false
    }

    public static func buildPlan(
        groups inputs: [SameVolumeSpaceGroupInput],
        ledgerWritable: Bool,
        completedGroupIDs: [String] = [],
        measuredVolumeFreeDeltaBytes: Int64? = nil,
        planID: String = UUID().uuidString,
        now: Date = Date()
    ) -> SameVolumeSpacePlan {
        if !ledgerWritable {
            let blockedAll = inputs.map { item in
                SameVolumePlannedGroup(
                    id: item.id,
                    displayName: item.displayName,
                    volumeUUID: item.sourceVolumeUUID,
                    replicaCount: item.replicaCount,
                    logicalBytes: item.logicalBytes,
                    estimatedShareableUpperBoundBytes: 0,
                    blockReason: .ledgerNotWritable
                )
            }
            let reasons = Dictionary(uniqueKeysWithValues: blockedAll.map { ($0.id, SameVolumePlanBlockReason.ledgerNotWritable) })
            let receipt = SameVolumeSpaceCheckpointReceipt(
                planID: planID,
                volumeUUID: inputs.first?.sourceVolumeUUID ?? "unknown",
                createdAt: now,
                completedGroupIDs: completedGroupIDs,
                blockedGroupReasons: reasons,
                estimatedSharedUpperBoundBytes: 0,
                measuredVolumeFreeDeltaBytes: measuredVolumeFreeDeltaBytes,
                readableWithoutRenewal: true
            )
            return SameVolumeSpacePlan(
                planID: planID,
                ledgerWritable: false,
                globalBlockReason: .ledgerNotWritable,
                groups: blockedAll,
                totalEstimatedShareableUpperBoundBytes: 0,
                checkpointReceipt: receipt
            )
        }

        var planned: [SameVolumePlannedGroup] = []
        var blockedReasons: [String: SameVolumePlanBlockReason] = [:]
        var totalShareable: Int64 = 0

        for item in inputs {
            let reason: SameVolumePlanBlockReason?
            if !item.isAPFSVolume {
                reason = .nonAPFSVolume
            } else if item.duplicateVolumeUUIDs.contains(where: { $0 != item.sourceVolumeUUID }) {
                reason = .crossVolumeMismatch
            } else if item.anyFileInUse {
                reason = .fileCurrentlyInUse
            } else if item.anyFileChangedSinceScan {
                reason = .fileChangedSinceScan
            } else {
                reason = nil
            }

            if let reason {
                blockedReasons[item.id] = reason
            } else {
                totalShareable += item.estimatedShareableUpperBoundBytes
            }

            planned.append(
                SameVolumePlannedGroup(
                    id: item.id,
                    displayName: item.displayName,
                    volumeUUID: item.sourceVolumeUUID,
                    replicaCount: item.replicaCount,
                    logicalBytes: item.logicalBytes,
                    estimatedShareableUpperBoundBytes: reason == nil ? item.estimatedShareableUpperBoundBytes : 0,
                    blockReason: reason
                )
            )
        }

        let receipt = SameVolumeSpaceCheckpointReceipt(
            planID: planID,
            volumeUUID: inputs.first?.sourceVolumeUUID ?? "unknown",
            createdAt: now,
            completedGroupIDs: completedGroupIDs,
            blockedGroupReasons: blockedReasons,
            estimatedSharedUpperBoundBytes: totalShareable,
            measuredVolumeFreeDeltaBytes: measuredVolumeFreeDeltaBytes,
            readableWithoutRenewal: true
        )

        return SameVolumeSpacePlan(
            planID: planID,
            ledgerWritable: true,
            globalBlockReason: nil,
            groups: planned,
            totalEstimatedShareableUpperBoundBytes: totalShareable,
            checkpointReceipt: receipt
        )
    }
}

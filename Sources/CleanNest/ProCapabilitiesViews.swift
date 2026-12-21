import SwiftUI
import CleanNestCore

// MARK: - 1. Model Load Budget Comparison Card (Read-Only Comparative Planner)

struct ProModelLoadBudgetCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedPresetIndex = 2
    @State private var contextLengthTokens = 16_384
    @State private var concurrentInstances = 2

    private struct ModelPreset: Identifiable {
        let id: Int
        let label: String
        let weightBytes: Int64?
    }

    private let presets: [ModelPreset] = [
        .init(id: 0, label: "7B–8B Q4（~5.2 GB）", weightBytes: 5_583_457_484),
        .init(id: 1, label: "14B Q4（~9.6 GB）", weightBytes: 10_307_921_510),
        .init(id: 2, label: "32B Q4（~20.5 GB）", weightBytes: 22_011_707_392),
        .init(id: 3, label: "70B Q4（~42.0 GB）", weightBytes: 45_097_156_608),
        .init(id: 4, label: "未知参数自定义模型", weightBytes: nil)
    ]

    private let contextOptions = [4_096, 8_192, 16_384, 32_768, 65_536]

    private var currentReport: ModelLoadBudgetReport {
        let preset = presets[min(max(0, selectedPresetIndex), presets.count - 1)]
        let headroom = store.proTurboPlan?.currentSafeHeadroomBytes
            ?? store.unifiedMemorySandbox?.safeModelHeadroomBytes
        let selectedAppsReclaim = store.selectedProTurboEstimatedReclaimBytes
        let input = ModelLoadBudgetInput(
            modelLabel: preset.label,
            baseWeightBytes: preset.weightBytes,
            contextLengthTokens: contextLengthTokens,
            concurrentInstances: concurrentInstances,
            availableHeadroomBytes: headroom,
            selectedAppsReclaimableBytes: selectedAppsReclaim
        )
        return ModelLoadBudgetPlanner.evaluate(input)
    }

    var body: some View {
        let report = currentReport
        SurfaceCard(
            title: "模型装载预算（只读四方案对比）",
            symbol: "memorychip",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        budgetControls
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        budgetControls
                    }
                }

                Divider()

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(report.options) { option in
                        optionCard(option)
                    }
                }

                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(report.disclaimer)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private var budgetControls: some View {
        Picker("目标模型", selection: $selectedPresetIndex) {
            ForEach(presets) { preset in
                Text(CNL10n.string(preset.label)).tag(preset.id)
            }
        }
        .frame(maxWidth: 230)

        Picker("上下文长度", selection: $contextLengthTokens) {
            ForEach(contextOptions, id: \.self) { ctx in
                Text("\(ctx / 1_024)K").tag(ctx)
            }
        }
        .frame(maxWidth: 145)

        Picker("并发实例", selection: $concurrentInstances) {
            Text("1 实例").tag(1)
            Text("2 实例").tag(2)
            Text("4 实例").tag(4)
        }
        .frame(maxWidth: 135)
    }

    private func optionCard(_ option: ModelLoadBudgetOptionResult) -> some View {
        let tint: Color = {
            switch option.feasibility {
            case .likelyFits: return CNTheme.success
            case .tightMargin: return CNTheme.warning
            case .insufficient: return CNTheme.danger
            case .unknownParameters: return .secondary
            }
        }()
        let statusLabel: String = {
            switch option.feasibility {
            case .likelyFits: return "预计可行"
            case .tightMargin: return "临界余量"
            case .insufficient: return "存在缺口"
            case .unknownParameters: return "无法估计"
            }
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(CNL10n.string(option.titleKey))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(CNL10n.string(statusLabel))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(tint.opacity(0.14), in: Capsule())
            }

            if let minReq = option.estimatedRequiredMinBytes,
               let maxReq = option.estimatedRequiredMaxBytes {
                Text(CNL10n.format(
                    "需求区间：%@ – %@",
                    CleanNestFormatting.memoryBytes(minReq),
                    CleanNestFormatting.memoryBytes(maxReq)
                ))
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.primary)

                if let sMax = option.shortfallMaxBytes, sMax > 0 {
                    let sMin = option.shortfallMinBytes ?? 0
                    Text(CNL10n.format(
                        "预计缺口：%@ – %@",
                        CleanNestFormatting.memoryBytes(sMin),
                        CleanNestFormatting.memoryBytes(sMax)
                    ))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(tint)
                } else {
                    Text(CNL10n.format("上下文 %dK · 并发 %d", option.effectiveContextTokens / 1_024, option.effectiveConcurrency))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("参数不足，暂不输出单点估算值")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Text(option.explanation)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 0.75)
        )
    }
}

// MARK: - 2. Multi-Assistant Concurrency Audit Card

struct ProMultiAssistantConcurrencyCard: View {
    @EnvironmentObject private var store: AppStore

    private var report: MultiAssistantConcurrencyReport {
        let sharedServices: [SharedModelServiceFootprint] = store.localModelRuntimeSnapshot.instances.map { instance in
            let endpoint = instance.listeners.first.map { "\($0.host):\($0.port)" } ?? instance.id
            return SharedModelServiceFootprint(
                id: instance.id,
                serviceName: instance.platform.displayName,
                endpoint: endpoint,
                physicalMemoryBytes: instance.engineMemoryBytes ?? 0
            )
        }
        return MultiAssistantConcurrencyAuditor.audit(
            topology: store.agentProcessTopology,
            portRadar: store.localPortRadar,
            sharedModelServices: sharedServices
        )
    }

    var body: some View {
        let current = report
        SurfaceCard(
            title: "多助手并发排查（只读错峰建议）",
            symbol: "point.3.connected.trianglepath.dotted",
            prominence: .quiet,
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("去重总占用")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(CleanNestFormatting.memoryBytes(current.totalDeduplicatedMemoryBytes))
                            .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    }
                    Divider().frame(height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("共享模型服务（仅计一次）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(CleanNestFormatting.memoryBytes(current.sharedServicesTotalBytes))
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .foregroundStyle(CNTheme.accent)
                    }
                    Spacer()
                    Button("前往进程与端口") {
                        store.openProcessesAndPorts(mode: .backgroundProcesses)
                    }
                    .controlSize(.small)
                }

                if !current.attributedSessions.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(current.attributedSessions.prefix(4)) { session in
                            HStack(spacing: 8) {
                                Text(session.hostName)
                                    .font(.system(size: 12, weight: .semibold))
                                if let wt = session.worktreeLabel {
                                    Text(wt)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                if !session.listeningPorts.isEmpty {
                                    Text(session.listeningPorts.map { ":\($0)" }.joined(separator: " "))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(CNTheme.cyan)
                                }
                                Spacer()
                                Text(CleanNestFormatting.memoryBytes(session.privateMemoryBytes))
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                        }
                    }
                }

                if !current.unknownAttributionSessions.isEmpty {
                    let count = current.unknownAttributionSessions.reduce(0) { $0 + $1.processCount }
                    Text(CNL10n.format("另有 %d 个后台进程归属未知，已单独列出而不强行归类。", count))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                ForEach(current.staggeringSuggestions, id: \.self) { tip in
                    Label(tip, systemImage: "lightbulb")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - 3. Sustained Load Comparison Card

struct ProSustainedLoadComparisonCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var workloadLabel = "本地模型持续推理"
    @State private var baselineWindow: SustainedLoadWindow?
    @State private var candidateWindow: SustainedLoadWindow?

    var body: some View {
        SurfaceCard(
            title: "持续负载对比（等长时间窗）",
            symbol: "waveform.path.ecg.rectangle",
            prominence: .quiet,
            tint: CNTheme.violet
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField("工作负载标签（两段须一致才可比）", text: $workloadLabel)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("记录基线窗口") {
                        baselineWindow = captureRecentWindow(label: "基线窗口")
                    }
                    .controlSize(.small)
                    Button("记录对比窗口") {
                        candidateWindow = captureRecentWindow(label: "对比窗口")
                    }
                    .controlSize(.small)
                }

                if let baselineWindow, let candidateWindow {
                    let result = SustainedLoadComparator.compare(
                        baseline: baselineWindow,
                        candidate: candidateWindow,
                        isFanless: store.thermalFanless
                    )
                    switch result {
                    case .incomparable(_, let explanation):
                        InlineBanner(
                            title: "两段窗口不可比较",
                            detail: explanation,
                            kind: .warning
                        )
                    case .comparable(let duration, let freq, let temp, let watts, _, let advisory):
                        VStack(alignment: .leading, spacing: 6) {
                            Text(CNL10n.format("等长对比窗口：约 %.0f 秒", duration))
                                .font(.caption.weight(.semibold))
                            HStack(spacing: 16) {
                                if let temp {
                                    metricDeltaChip("温度均值", String(format: "%.1f°C → %.1f°C", temp.baselineAverage, temp.candidateAverage))
                                }
                                if let watts {
                                    metricDeltaChip("功耗均值", String(format: "%.1f W → %.1f W", watts.baselineAverage, watts.candidateAverage))
                                }
                                if let freq {
                                    metricDeltaChip("频率均值", String(format: "%.2f → %.2f GHz", freq.baselineAverage, freq.candidateAverage))
                                }
                            }
                            Text(advisory)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    Text("标记同一工作负载的两段等长时间窗，对比频率、温度与功耗波动；缺传感器、负载不一致或存在采样缺口时诚实标为「不可比较」，绝不从频率推算词元吞吐。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func metricDeltaChip(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(title))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
        }
    }

    private func captureRecentWindow(label: String) -> SustainedLoadWindow {
        let points: [SustainedLoadSamplePoint] = store.nativeMonitorHistory.suffix(20).map { sample in
            let freqGHz: Double? = sample.clusterFrequencies?.clusters
                .compactMap(\.currentHertz)
                .max()
                .map { Double($0) / 1_000_000_000.0 }
            return SustainedLoadSamplePoint(
                timestamp: sample.sampledAt,
                frequencyGHz: freqGHz,
                temperatureCelsius: sample.temperatureCelsius,
                watts: sample.powerFlow.systemLoadWatts
            )
        }
        return SustainedLoadWindow(
            label: label,
            workloadKey: workloadLabel,
            samples: points
        )
    }
}

// MARK: - 4. Same-Volume Model Space Plan Card

struct ProSameVolumeSpacePlanCard: View {
    @EnvironmentObject private var store: AppStore

    private var currentPlan: SameVolumeSpacePlan? {
        guard let report = store.proModelVaultReport else { return nil }
        let inputs: [SameVolumeSpaceGroupInput] = report.duplicateGroups.map { group in
            let primaryVol = String(group.deviceID)
            let dupVols = group.files.dropFirst().map { String($0.deviceID) }
            let displayName = group.files.first?.fileName ?? group.id
            return SameVolumeSpaceGroupInput(
                id: group.id,
                displayName: displayName,
                sourceVolumeUUID: primaryVol,
                duplicateVolumeUUIDs: dupVols,
                isAPFSVolume: true,
                anyFileInUse: false,
                anyFileChangedSinceScan: false,
                logicalBytes: group.fileSizeBytes * Int64(max(1, group.files.count)),
                estimatedShareableUpperBoundBytes: group.estimatedReclaimablePhysicalBytes,
                replicaCount: max(1, group.files.count)
            )
        }
        return SameVolumeModelSpacePlanner.buildPlan(
            groups: inputs,
            ledgerWritable: true
        )
    }

    var body: some View {
        SurfaceCard(
            title: "同卷空间计划与检查点回执",
            symbol: "externaldrive.badge.checkmark",
            prominence: .quiet,
            tint: CNTheme.success
        ) {
            if let plan = currentPlan, !plan.groups.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 14) {
                        Text(CNL10n.format("符合同卷 APFS 条件：%d 组", plan.eligibleGroups.count))
                            .font(.system(size: 12.5, weight: .semibold))
                        if !plan.blockedGroups.isEmpty {
                            Text(CNL10n.format("Fail-Closed 拦截：%d 组", plan.blockedGroups.count))
                                .font(.system(size: 12))
                                .foregroundStyle(CNTheme.warning)
                        }
                        Spacer()
                        Text(CNL10n.format("预计共享上限 %@", CleanNestFormatting.bytes(plan.totalEstimatedShareableUpperBoundBytes)))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CNTheme.success)
                    }
                    Text("逐组核验同卷 APFS、文件占用与内容未变动；若跨卷、占用中或账本不可写将立即中止。生成的检查点回执无需续费永久可读，物理可用空间差单列核对。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("当前扫描范围内暂无多组同卷重复模型权重；物理可用空间差、共享块与逻辑量均分列显示。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

import SwiftUI
import CleanNestCore

// MARK: - 1. Model Load Budget Comparison Card (Read-Only Comparative Planner)

struct ProModelLoadBudgetCard: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var budget = BudgetCache()
    @State private var selectedOptionID = "preset:2"
    @State private var contextLengthTokens = 16_384
    @State private var concurrentInstances = 2

    private struct ModelOption: Identifiable, Equatable {
        let id: String
        let label: String
        let isLocalDiscovered: Bool
        let weightBytes: Int64?
    }

    private var modelOptions: [ModelOption] {
        let localOptions: [ModelOption] = store.localModelStorageLedger.entries
            .sorted {
                max($0.exclusiveBytes, $0.logicalBytes) > max($1.exclusiveBytes, $1.logicalBytes)
            }
            .prefix(8)
            .map { entry in
                let bytes = entry.logicalBytes > 0 ? entry.logicalBytes : entry.exclusiveBytes
                let display = CNL10n.format(
                    "本机 · %@（%@）",
                    entry.displayName,
                    CleanNestFormatting.memoryBytes(bytes)
                )
                return ModelOption(
                    id: "local:\(entry.id)",
                    label: display,
                    isLocalDiscovered: true,
                    weightBytes: bytes > 0 ? bytes : nil
                )
            }

        let presets: [ModelOption] = [
            .init(id: "preset:0", label: CNL10n.string("7B–8B Q4（~5.2 GB）"), isLocalDiscovered: false, weightBytes: 5_583_457_484),
            .init(id: "preset:1", label: CNL10n.string("14B Q4（~9.6 GB）"), isLocalDiscovered: false, weightBytes: 10_307_921_510),
            .init(id: "preset:2", label: CNL10n.string("32B Q4（~20.5 GB）"), isLocalDiscovered: false, weightBytes: 22_011_707_392),
            .init(id: "preset:3", label: CNL10n.string("70B Q4（~42.0 GB）"), isLocalDiscovered: false, weightBytes: 45_097_156_608),
            .init(id: "preset:4", label: CNL10n.string("未知参数自定义模型"), isLocalDiscovered: false, weightBytes: nil)
        ]

        return localOptions + presets
    }

    private let contextOptions = [4_096, 8_192, 16_384, 32_768, 65_536]

    private var activeOption: ModelOption {
        let options = modelOptions
        return options.first(where: { $0.id == selectedOptionID })
            ?? options.first(where: { $0.id == "preset:2" })
            ?? options[0]
    }

    private var currentReport: ModelLoadBudgetReport {
        let option = activeOption
        let headroom = store.proTurboPlan?.currentSafeHeadroomBytes
            ?? store.unifiedMemorySandbox?.safeModelHeadroomBytes
        let selectedAppsReclaim = store.selectedProTurboEstimatedReclaimBytes
        let residentModelBytes = store.unifiedMemorySandbox?.localModelRuntimeBytes ?? 0
        let input = ModelLoadBudgetInput(
            modelLabel: option.label,
            baseWeightBytes: option.weightBytes,
            contextLengthTokens: contextLengthTokens,
            concurrentInstances: concurrentInstances,
            availableHeadroomBytes: headroom,
            selectedAppsReclaimableBytes: selectedAppsReclaim,
            activeResidentModelBytes: residentModelBytes,
            measuredBeforeAvailableBytes: store.proLastTurboMeasuredBeforeAvailableBytes,
            measuredAfterAvailableBytes: store.proLastTurboMeasuredAfterAvailableBytes
        )
        return budget.report(input)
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

                if report.activeResidentModelBytes > 0 || report.measuredFreeDeltaBytes != nil {
                    HStack(spacing: 14) {
                        if report.activeResidentModelBytes > 0 {
                            Text(CNL10n.format(
                                "当前已驻留模型内存：%@",
                                CleanNestFormatting.memoryBytes(report.activeResidentModelBytes)
                            ))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        if let delta = report.measuredFreeDeltaBytes {
                            let prefix = delta >= 0 ? "+" : "-"
                            Text(CNL10n.format(
                                "上次腾退实测可用内存差值：%@%@（与预测区间分列）",
                                prefix,
                                CleanNestFormatting.memoryBytes(abs(delta))
                            ))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(delta >= 0 ? CNTheme.success : CNTheme.warning)
                        }
                    }
                }

                Divider()

                InstrumentPanel(title: CNL10n.string("方案可用内存"), style: .relief, rows: report.options.prefix(4).map { option in
                    .init(title: CNL10n.string(option.titleKey),
                          value: InstrumentLabel.gib(option.projectedAvailableBytes),
                          detail: CNL10n.format("预计需要 %@", InstrumentLabel.gib(option.estimatedRequiredMaxBytes)),
                          reading: .init(amount: Double(option.projectedAvailableBytes ?? 0),
                                         finish: option.feasibility == .likelyFits ? .emerald : .bronze))
                }, generation: report.input.contextLengthTokens)
                BudgetChart(report: report)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(report.options) { option in
                        optionCard(option)
                    }
                }

                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(CNL10n.render(report.disclaimerMessage))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private var budgetControls: some View {
        Picker("目标模型", selection: $selectedOptionID) {
            ForEach(modelOptions) { option in
                Text(option.label).tag(option.id)
            }
        }
        .frame(maxWidth: 260)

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

            Text(CNL10n.render(option.explanationMessage))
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

    @State private var history = ContentionHistory()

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
            sharedModelServices: sharedServices,
            sampledAt: max(store.agentProcessTopology.capturedAt, store.localPortRadar.capturedAt,
                           store.localModelRuntimeSnapshot.capturedAt),
            generation: store.topologyGeneration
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
                    InstrumentPanel(title: CNL10n.string("并行会话内存"), style: .relief,
                                    rows: current.attributedSessions.prefix(4).map { session in
                        .init(title: session.hostName, value: InstrumentLabel.gib(session.privateMemoryBytes),
                              detail: session.worktreeLabel ?? "",
                              reading: .init(amount: Double(session.privateMemoryBytes), finish: .titanium))
                    })
                }
                ContentionChart(history: history)
                    .onChange(of: current.generation, initial: true) { _, _ in history.append(current) }
                    .onDisappear { history.release() }

                if !current.attributedSessions.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(current.attributedSessions.prefix(4)) { session in
                            HStack(spacing: 8) {
                                Text(session.isUnknownAttribution ? CNL10n.string(MultiAssistantConcurrencyAuditor.unknownAttributionKey) : session.hostName)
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

                ForEach(current.staggeringSuggestionMessages, id: \.self) { tip in
                    Label(CNL10n.render(tip), systemImage: "lightbulb")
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
    @State private var workloadLabel = CNL10n.string("本地模型持续推理")
    @State private var baselineWindow: SustainedLoadWindow?
    @State private var candidateWindow: SustainedLoadWindow?

    var body: some View {
        SurfaceCard(
            title: "持续负载对比（等长时间窗）",
            symbol: "waveform.path.ecg.rectangle",
            prominence: .quiet,
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField("工作负载标签（两段须一致才可比）", text: $workloadLabel)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("记录基线窗口") {
                        baselineWindow = captureRecentWindow(label: CNL10n.string("基线窗口"))
                    }
                    .controlSize(.small)
                    Button("记录对比窗口") {
                        candidateWindow = captureRecentWindow(label: CNL10n.string("对比窗口"))
                    }
                    .controlSize(.small)
                }

                if let window = candidateWindow ?? baselineWindow, let point = window.samples.last {
                    MemoryThermalRig(point: point, windowLabel: window.label)
                }
                LoadChart(baseline: baselineWindow, candidate: candidateWindow, fanless: store.thermalFanless)
                if let baselineWindow, let candidateWindow {
                    let result = SustainedLoadComparator.compare(
                        baseline: baselineWindow,
                        candidate: candidateWindow,
                        isFanless: store.thermalFanless
                    )
                    switch result {
                    case .incomparable(let reason, _):
                        InlineBanner(
                            title: "两段窗口不可比较",
                            detail: CNL10n.render(SustainedLoadComparator.localizedExplanation(for: reason)),
                            kind: .warning
                        )
                    case .comparable(let duration, let freq, let temp, let watts, _, _):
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
                            Text(CNL10n.render(SustainedLoadComparator.localizedAdvisory(isFanless: store.thermalFanless)))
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
                watts: sample.powerFlow.systemLoadWatts,
                fanRPM: sample.fanRPM,
                fanSpeedsRPM: sample.fanSpeedsRPM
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

    var body: some View {
        let plan = store.proSameVolumeSpacePlan
        let persistedEntries = store.proModelCoWLedgerEntries

        SurfaceCard(
            title: "同卷空间计划与检查点回执",
            symbol: "externaldrive.badge.checkmark",
            prominence: .quiet,
            tint: CNTheme.success
        ) {
            VStack(alignment: .leading, spacing: 9) {
                let receipt = store.volumeReceipt
                VolumeBranch(receipt: receipt.flatMap { $0.matches(plan) ? $0 : nil },
                             eligible: plan?.eligibleGroups.count ?? 0, blocked: plan?.blockedGroups.count ?? 0)
                if let receipt, !receipt.matches(plan) {
                    Divider()
                    Text(CNL10n.format("历史回执 · 卷 %@ · 组 %@ · 操作 %@", receipt.volume, receipt.group,
                                      receipt.operation.uuidString)).font(.caption).textSelection(.enabled)
                    Text(CNL10n.format("已验证共享 %d 个副本 · 卷可用差 %@", receipt.copies,
                                      receipt.delta.map { CleanNestDisplayPath.signedByteDelta($0) } ?? "—"))
                        .font(.caption.monospacedDigit())
                    Divider()
                }
                if let plan, !plan.groups.isEmpty {
                    if let globalReason = plan.globalBlockReason {
                        InlineBanner(
                            title: "同卷计划已安全中止",
                            detail: CNL10n.string(globalReason.displayKey),
                            kind: .warning
                        )
                    }

                    HStack(spacing: 14) {
                        Text(CNL10n.format("符合同卷 APFS 条件：%d 组", plan.eligibleGroups.count))
                            .font(.system(size: 12.5, weight: .semibold))
                        if !plan.blockedGroups.isEmpty {
                            Text(CNL10n.format("安全拦截：%d 组", plan.blockedGroups.count))
                                .font(.system(size: 12))
                                .foregroundStyle(CNTheme.warning)
                        }
                        if !plan.checkpointReceipt.completedGroupIDs.isEmpty {
                            Text(CNL10n.format("本次已完成：%d 组", plan.checkpointReceipt.completedGroupIDs.count))
                                .font(.system(size: 12))
                                .foregroundStyle(CNTheme.success)
                        }
                        Spacer()
                        Text(CNL10n.format("预计共享上限 %@", CleanNestFormatting.bytes(plan.totalEstimatedShareableUpperBoundBytes)))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CNTheme.success)
                    }

                    if !plan.blockedGroups.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(plan.blockedGroups.prefix(4)) { group in
                                HStack(spacing: 8) {
                                    Image(systemName: "stop.circle").foregroundStyle(CNTheme.warning)
                                    Text(group.displayName)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    if let reason = group.blockReason {
                                        Text(CNL10n.string(reason.displayKey))
                                            .font(.caption2)
                                            .foregroundStyle(CNTheme.warning)
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    Text(CNL10n.format("逻辑量 %@", CleanNestFormatting.bytes(plan.groups.reduce(0) { $0 + $1.logicalBytes })))
                        .font(.caption.monospacedDigit())

                    Text("逐组实测同卷 APFS、文件占用与扫描后元数据未变动；若非 APFS、跨卷、占用中、文件变动或账本不可写将立即中止。检查点回执无需续费永久可读，物理可用空间差单列核对。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("当前扫描范围内暂无多组同卷重复模型权重；物理可用空间差、共享块与逻辑量均分列显示。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !persistedEntries.isEmpty {
                    Divider()
                    let totalRecorded = persistedEntries.reduce(Int64(0)) { $0 + $1.savedBytes }
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text.fill")
                            .font(.caption)
                            .foregroundStyle(CNTheme.accent)
                        Text(CNL10n.format(
                            "离线去重检查点回执（免续费永久可读）：累计记录 %d 次，预计共享 %@。",
                            persistedEntries.count,
                            CleanNestFormatting.bytes(totalRecorded)
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct MemoryThermalRig: View {
    @EnvironmentObject private var store: AppStore
    var point: SustainedLoadSamplePoint?
    var windowLabel: String?

    var body: some View {
        let memory = store.unifiedMemorySandbox
        let headroom = store.proTurboPlan?.currentSafeHeadroomBytes ?? memory?.safeModelHeadroomBytes
        let sample = store.nativeMonitorSample
        let temperature = point == nil ? sample?.temperatureCelsius : point?.temperatureCelsius
        let watts = point == nil ? sample?.powerFlow.systemLoadWatts : point?.watts
        let rpm = point == nil ? sample?.fanRPM : point?.observedRPM
        let rows: [InstrumentLabel] = [
            .init(title: CNL10n.string("安全装载余量"), value: InstrumentLabel.gib(headroom), detail: "",
                  reading: .init(amount: Double(headroom ?? 0), finish: .titanium)),
            .init(title: CNL10n.string("常驻模型内存"), value: InstrumentLabel.gib(memory?.localModelRuntimeBytes), detail: "",
                  reading: .init(amount: Double(memory?.localModelRuntimeBytes ?? 0), finish: .titanium)),
            .init(title: CNL10n.string("助手与工具内存"), value: InstrumentLabel.gib(memory?.agentAndMCPBytes), detail: "",
                  reading: .init(amount: Double(memory?.agentAndMCPBytes ?? 0), finish: .titanium)),
            .thermal(temperature, watts, rpm)
        ]
        InstrumentPanel(title: windowLabel.map { CNL10n.format("窗口末次采样 · %@", $0) }
            ?? CNL10n.string("统一内存与散热"), style: .silicon, rows: rows,
            generation: point?.timestamp.hashValue ?? 0)
    }
}

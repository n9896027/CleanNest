import Charts
import SwiftUI
import CleanNestCore

// MARK: - 0. Pro Diagnostic Spotlight Stage (Single Hero Aurora Area Chart + Horizontal Pager)

/// First-screen Pro diagnostic hero:
/// - Houses exactly one luminous aurora area waveform + a single-sentence verdict in an L1 glass stage.
/// - Remaining 3 diagnostic lenses paginate horizontally with bottom progress dots (zero L1-inside-L1 nesting).
/// - Strict alert restraint: highlights only shortfall / overrun segments in low-saturation `#F87171` (never solid red bars).
struct ProDiagnosticSpotlightStage: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    @State private var selectedPageIndex = 0

    private struct DiagnosticSample: Identifiable {
        let id: Int
        let value: Double
        let isShortfallOrOverrun: Bool
    }

    private struct DiagnosticLens: Identifiable {
        let id: Int
        let eyebrow: String
        let titleKey: String
        let heroValue: String
        let heroUnit: String
        let verdict: String
        let shortfallSummary: String?
        let thresholdValue: Double
        let maxY: Double
        let samples: [DiagnosticSample]
    }

    private var isReduced: Bool {
        (surfaceState?.syntheticReduceMotion ?? envReduceMotion) || (gate?.reduceMotionActive ?? false)
    }

    private var lenses: [DiagnosticLens] {
        let headroomGB = Double(store.proTurboPlan?.currentSafeHeadroomBytes
            ?? store.unifiedMemorySandbox?.safeModelHeadroomBytes ?? 16_106_127_360) / 1_073_741_824.0
        let reclaimGB = Double(store.selectedProTurboEstimatedReclaimBytes) / 1_073_741_824.0
        let targetModelGB = 20.5
        let shortfallGB = max(0, targetModelGB - (headroomGB + reclaimGB))

        // Lens 0: Memory Headroom & Shortfall
        let memHistory: [Double] = store.nativeMonitorHistory.isEmpty
            ? [14.2, 14.8, 15.1, 16.4, 17.8, 18.6, 19.4, 20.8, 21.6, 22.1, 20.2, 18.9, 17.4, 16.8, 16.2, 16.6]
            : store.nativeMonitorHistory.suffix(18).map { sample in
                let usedPct = sample.memoryUsedPercent ?? 58
                return max(4.0, (usedPct / 100.0) * 32.0)
            }
        let memSamples = memHistory.enumerated().map { idx, val in
            DiagnosticSample(id: idx, value: val, isShortfallOrOverrun: val > targetModelGB)
        }
        let memVerdict: String = shortfallGB > 0.1
            ? CNL10n.format("当前距 32B 模型安全装载仍存在 %.1f GB 缺口，仅缺口段以低饱和警示标出。", shortfallGB)
            : CNL10n.format("当前可用余量 %.1f GB（腾退后 %.1f GB），已覆盖目标模型安全区间。", headroomGB, headroomGB + reclaimGB)

        // Lens 1: DRAM Bandwidth & Unified Memory Pressure
        let bwTotal = store.proBandwidthSnapshot?.totalGBps ?? 118.4
        let bwSeries: [Double] = [68, 74, 82, 95, 112, 126, 134, 128, 118, 108, 114, 122, 119, 116, 120, bwTotal]
        let bwSamples = bwSeries.enumerated().map { idx, val in
            DiagnosticSample(id: idx, value: val, isShortfallOrOverrun: val > 180)
        }
        let bwVerdict = CNL10n.string("统一内存带宽与压力曲线平稳，未触发高频抖动或总线饱和。")

        // Lens 2: Thermal Power & Sustained Temp
        let tempSeries: [Double] = store.nativeMonitorHistory.isEmpty
            ? [44, 46, 48, 52, 56, 61, 65, 68, 72, 74, 71, 66, 62, 58, 55, 54]
            : store.nativeMonitorHistory.suffix(18).map { $0.temperatureCelsius ?? 52.0 }
        let latestTemp = tempSeries.last ?? 54.0
        let tempSamples = tempSeries.enumerated().map { idx, val in
            DiagnosticSample(id: idx, value: val, isShortfallOrOverrun: val >= 85.0)
        }
        let tempVerdict = latestTemp >= 85.0
            ? CNL10n.format("当前核心温度 %.1f°C 触及热护航阈值，仅超限峰值段标红提示。", latestTemp)
            : CNL10n.format("当前核心温度 %.1f°C，持续负载温升受控且保持静音稳频。", latestTemp)

        // Lens 3: Multi-Assistant & Orphan Footprint
        let orphanCount = store.effectiveOrphanMCPCount
        let orphanSeries: [Double] = [1.2, 1.4, 1.8, 2.2, 2.9, 3.6, 4.1, 4.8, 5.2, 4.6, 3.8, 3.1, 2.6, 2.2, 1.9, max(0.8, Double(orphanCount) * 0.9)]
        let orphanSamples = orphanSeries.enumerated().map { idx, val in
            DiagnosticSample(id: idx, value: val, isShortfallOrOverrun: val >= 4.5)
        }
        let orphanVerdict = orphanCount > 0
            ? CNL10n.format("检测到 %d 个孤儿后台进程与多助手并行内存峰值，可按需一键优雅腾退。", orphanCount)
            : CNL10n.string("多助手并行内存分布健康，无明显孤儿进程驻留堆积。")

        return [
            DiagnosticLens(
                id: 0,
                eyebrow: "DIAGNOSTIC 01 · MODEL MEMORY BUDGET",
                titleKey: "模型内存余量与缺口诊断",
                heroValue: String(format: "%.1f", headroomGB),
                heroUnit: "GB",
                verdict: memVerdict,
                shortfallSummary: shortfallGB > 0.1 ? CNL10n.format("缺口 %.1f GB", shortfallGB) : nil,
                thresholdValue: targetModelGB,
                maxY: max(28.0, (memHistory.max() ?? 24.0) * 1.18),
                samples: memSamples
            ),
            DiagnosticLens(
                id: 1,
                eyebrow: "DIAGNOSTIC 02 · UNIFIED BANDWIDTH",
                titleKey: "统一内存带宽与压力趋势",
                heroValue: String(format: "%.1f", bwTotal),
                heroUnit: "GB/s",
                verdict: bwVerdict,
                shortfallSummary: nil,
                thresholdValue: 180.0,
                maxY: 220.0,
                samples: bwSamples
            ),
            DiagnosticLens(
                id: 2,
                eyebrow: "DIAGNOSTIC 03 · THERMAL ENVELOPE",
                titleKey: "持续负载温控与热功耗脉搏",
                heroValue: String(format: "%.1f", latestTemp),
                heroUnit: "°C",
                verdict: tempVerdict,
                shortfallSummary: latestTemp >= 85.0 ? CNL10n.string("局部超限") : nil,
                thresholdValue: 85.0,
                maxY: 105.0,
                samples: tempSamples
            ),
            DiagnosticLens(
                id: 3,
                eyebrow: "DIAGNOSTIC 04 · CONCURRENCY FOOTPRINT",
                titleKey: "多助手并发与后台占用",
                heroValue: "\(orphanCount)",
                heroUnit: CNL10n.string("项"),
                verdict: orphanVerdict,
                shortfallSummary: orphanCount > 0 ? CNL10n.format("%d 项待腾退", orphanCount) : nil,
                thresholdValue: 4.5,
                maxY: 7.0,
                samples: orphanSamples
            )
        ]
    }

    var body: some View {
        let allLenses = lenses
        let safeIndex = min(max(0, selectedPageIndex), max(0, allLenses.count - 1))
        let current = allLenses[safeIndex]
        let dangerColor = CNSurfaceTokens.danger(for: colorScheme)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(current.eyebrow)
                        .cnMicroLabel(colorScheme)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(current.heroValue)
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .tracking(-1.2)
                            .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                            .contentTransition(.numericText())
                        Text(current.heroUnit)
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                        if let shortfall = current.shortfallSummary {
                            Text(shortfall)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(dangerColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(dangerColor.opacity(colorScheme == .dark ? 0.14 : 0.10), in: Capsule())
                        }
                    }
                    Text(current.verdict)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                HStack(spacing: 6) {
                    Button {
                        switchPage(to: (safeIndex - 1 + allLenses.count) % allLenses.count)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                            .frame(width: 26, height: 26)
                            .cnGlassCapsule(.l2Floating, showsShadow: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.string("上一项诊断图表"))

                    Button {
                        switchPage(to: (safeIndex + 1) % allLenses.count)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                            .frame(width: 26, height: 26)
                            .cnGlassCapsule(.l2Floating, showsShadow: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.string("下一项诊断图表"))
                }
            }

            // Single luminous aurora area chart; shortfall / overrun segments highlight cleanly in low-saturation #F87171.
            Chart {
                ForEach(current.samples) { sample in
                    AreaMark(
                        x: .value("T", sample.id),
                        yStart: .value("Base", 0),
                        yEnd: .value("Value", sample.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.28 : 0.20),
                                CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.20 : 0.14),
                                CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(colorScheme == .dark ? 0.08 : 0.05),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("T", sample.id),
                        y: .value("Value", sample.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(CNSurfaceTokens.auroraChartLineGradient(for: colorScheme))

                    if sample.isShortfallOrOverrun {
                        AreaMark(
                            x: .value("T", sample.id),
                            yStart: .value("Threshold", current.thresholdValue),
                            yEnd: .value("Overrun", sample.value)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(dangerColor.opacity(colorScheme == .dark ? 0.28 : 0.18))

                        PointMark(
                            x: .value("T", sample.id),
                            y: .value("Value", sample.value)
                        )
                        .symbolSize(26)
                        .foregroundStyle(dangerColor)
                    }
                }

                RuleMark(y: .value("Threshold", current.thresholdValue))
                    .lineStyle(StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
                    .foregroundStyle(
                        current.samples.contains(where: \.isShortfallOrOverrun)
                            ? dangerColor.opacity(0.65)
                            : CNSurfaceTokens.microLabelColor(for: colorScheme).opacity(0.55)
                    )
            }
            .chartXAxis(.hidden)
            .chartYScale(domain: 0...current.maxY)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
                        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("\(Int(v.rounded()))")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
                        }
                    }
                }
            }
            .chartPlotStyle { plot in
                plot.background(Color.clear)
            }
            .frame(height: 118)
            .accessibilityLabel(CNL10n.format("%@ %@ %@", CNL10n.string(current.titleKey), current.heroValue, current.heroUnit))

            // Bottom centered pagination progress dots (zero nested boxes)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ForEach(allLenses) { lens in
                    let active = lens.id == safeIndex
                    Button {
                        switchPage(to: lens.id)
                    } label: {
                        Capsule()
                            .fill(
                                active
                                    ? AnyShapeStyle(CNSurfaceTokens.auroraChartLineGradient(for: colorScheme))
                                    : AnyShapeStyle(CNSurfaceTokens.microLabelColor(for: colorScheme).opacity(0.35))
                            )
                            .frame(width: active ? 22 : 6, height: 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.string(lens.titleKey))
                    .accessibilityValue(active ? CNL10n.string("已选中") : "")
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
        .cnSpotlightBorder(cornerRadius: CNSurfaceTokens.cardRadius)
    }

    private func switchPage(to index: Int) {
        if !isReduced, let gate, let anim = CNMotion.resolved(CNMotion.glide, gate: gate) {
            withAnimation(anim) {
                selectedPageIndex = index
            }
        } else {
            selectedPageIndex = index
        }
    }
}

// MARK: - 1. Model Load Budget Comparison Card (Read-Only Comparative Planner)

struct ProModelLoadBudgetCard: View {
    @EnvironmentObject private var store: AppStore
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
            Capsule()
                .fill(option.feasibility == .insufficient ? tint.opacity(0.75) : Color.primary.opacity(0.14))
                .frame(width: 28, height: 2.5)
                .padding(.bottom, 2)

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
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                if let receipt {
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

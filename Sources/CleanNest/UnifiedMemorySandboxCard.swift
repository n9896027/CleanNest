import SwiftUI
import CleanNestCore

extension MemorySandboxBucketKind {
    var themeColor: Color {
        switch self {
        case .generalApps: return CNTheme.accent
        case .kernelWiredAndCompressed: return CNTheme.cyan
        case .localModelRuntime: return CNTheme.mint
        case .agentAndMCPStack: return CNTheme.mint
        case .containersAndVMs: return CNTheme.warning
        case .freeAndReclaimable: return Color.secondary.opacity(0.24)
        }
    }
}

struct UnifiedMemorySandboxBar: View {
    let totalPhysicalBytes: Int64
    let segments: [(kind: MemorySandboxBucketKind, bytes: Int64)]
    @Environment(\.colorScheme) private var colorScheme

    private struct RenderSegment: Identifiable {
        let kind: MemorySandboxBucketKind
        let width: CGFloat
        var id: MemorySandboxBucketKind { kind }
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        GeometryReader { proxy in
            let inset: CGFloat = isDark ? 0 : 1.5
            let totalWidth = max(0, proxy.size.width - inset * 2)
            let validSegments = computeSegments(totalWidth: totalWidth)
            ZStack(alignment: .leading) {
                if isDark {
                    Capsule()
                        .fill(
                            Color(red: 0.082, green: 0.094, blue: 0.133)
                                .shadow(.inner(color: .black.opacity(0.75), radius: 2, x: 0, y: 1))
                        )
                } else {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.871, green: 0.851, blue: 0.816),
                                    Color(red: 0.929, green: 0.914, blue: 0.886)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .shadow(.inner(color: Color(red: 0.35, green: 0.31, blue: 0.27).opacity(0.20), radius: 2.5, x: 0, y: 1.5))
                        )
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.88), lineWidth: 0.65))
                }
                HStack(spacing: 2) {
                    ForEach(validSegments) { segment in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(segment.kind.themeColor)
                            .overlay(alignment: .top) {
                                if !isDark {
                                    Capsule()
                                        .fill(Color.white.opacity(0.45))
                                        .frame(height: 3)
                                }
                            }
                            .frame(width: segment.width, height: isDark ? 9 : 8)
                    }
                }
                .clipShape(Capsule())
                .padding(.horizontal, inset)
            }
        }
        .frame(height: isDark ? 9 : 11)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CNL10n.string("统一内存五维分布条"))
    }

    private func computeSegments(totalWidth: CGFloat) -> [RenderSegment] {
        guard totalPhysicalBytes > 0,
              totalWidth.isFinite,
              !totalWidth.isNaN,
              totalWidth >= 2 else {
            return []
        }
        let usedOnly = segments.filter { $0.kind.isUsedBucket && $0.bytes > 0 }
        guard !usedOnly.isEmpty else { return [] }

        var result: [RenderSegment] = []
        var consumed: CGFloat = 0
        for item in usedOnly {
            let ratio = Double(item.bytes) / Double(totalPhysicalBytes)
            guard ratio.isFinite, ratio > 0 else { continue }
            let rawWidth = totalWidth * CGFloat(min(1, ratio))
            guard rawWidth.isFinite, rawWidth >= 2 else { continue }
            let clamped = min(rawWidth, max(0, totalWidth - consumed))
            guard clamped >= 2 else { continue }
            result.append(RenderSegment(kind: item.kind, width: clamped))
            consumed += clamped
        }
        return result
    }
}

/// Scheme C Sculptural Unified Memory & Linear Model-Fit Card (replaces 12 nested wireframe boxes
/// with a calm ceramic surface, continuous proportion bar, inline breakdown, and 6-node linear scale).
struct UnifiedMemorySandboxCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var simulateModelsUnloaded = false
    @State private var showingBreakdownPopover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let sandbox = store.unifiedMemorySandbox {
                topMetaRow(sandbox)
                headroomHero(sandbox)
                UnifiedMemorySandboxBar(
                    totalPhysicalBytes: sandbox.totalPhysicalBytes,
                    segments: sandbox.buckets.map { ($0.kind, $0.bytes) }
                )
                inlineBucketCaption(sandbox)
                Spacer(minLength: 0)
                linearModelScale(sandbox)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("内存余量与本地模型参考")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if store.unifiedMemorySandboxIsRefreshing {
                        HStack(spacing: 8) {
                            StaticBusyIndicator().controlSize(.small)
                            Text("正在查看当前内存还剩多少余量…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("看看当前内存都被谁占了，以及如果你想在本机离线跑开源大模型，电脑能带得动多大尺寸。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        CNCeramicActionButton(title: "查看内存余量") {
                            Task { await store.refreshUnifiedMemorySandbox(force: true) }
                        }
                    }
                }
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: 226, alignment: .topLeading)
        .cnCard(prominence: .standard, tint: CNTheme.cyan)
    }

    private func topMetaRow(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        HStack(spacing: 8) {
            Text("内存余量与本地模型参考")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            Spacer(minLength: 6)

            CNTelemetryTag(
                text: "\(CleanNestFormatting.memoryBytes(sandbox.totalUsedBytes)) / \(CleanNestFormatting.memoryBytes(sandbox.totalPhysicalBytes))"
            )

            Button {
                showingBreakdownPopover.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .help("查看内存都被谁占了")
            .accessibilityLabel(CNL10n.string("查看内存都被谁占了"))
            .popover(isPresented: $showingBreakdownPopover, arrowEdge: .bottom) {
                breakdownPopover(sandbox)
                    .cnModalAppearance(store.appearancePreference)
            }

            Button {
                Task { await store.refreshUnifiedMemorySandbox(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(store.unifiedMemorySandboxIsRefreshing)
            .accessibilityLabel(CNL10n.string("刷新内存余量"))
        }
    }

    private func headroomHero(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        let activeHeadroom = simulateModelsUnloaded
            ? sandbox.headroomIfModelsUnloadedBytes
            : sandbox.safeModelHeadroomBytes
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(CleanNestFormatting.memoryBytes(activeHeadroom))
                .font(.system(size: 32, weight: .light))
                .tracking(-1.0)
                .monospacedDigit()
            Text("空闲可用内存（跑本地模型参考）")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func inlineBucketCaption(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        let topUsed = sandbox.buckets
            .filter { $0.kind.isUsedBucket && $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
            .prefix(2)
        let summaryParts = topUsed.map { bucket in
            "\(CNL10n.string(bucket.kind.displayName)) \(CleanNestFormatting.memoryBytes(bucket.bytes))"
        }
        let joined = summaryParts.isEmpty
            ? CNL10n.string("内存压力正常")
            : summaryParts.joined(separator: " · ")

        return Text(joined)
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.92)
    }

    private func linearModelScale(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        let assessments = sandbox.modelFitAssessments
        let peakComfortableID = assessments
            .last(where: { $0.verdict(unloadingCurrentModels: simulateModelsUnloaded) == .comfortable })?
            .id

        return VStack(spacing: 11) {
            Rectangle()
                .fill(CNTheme.divider)
                .frame(height: 0.75)

            HStack(alignment: .bottom, spacing: 4) {
                ForEach(assessments) { item in
                    let verdict = item.verdict(unloadingCurrentModels: simulateModelsUnloaded)
                    let isPeak = item.id == peakComfortableID
                    let isOver = verdict == .insufficient
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(verdictColor(verdict))
                            .frame(width: isPeak ? 3.0 : 2.0, height: isPeak ? 11.5 : 8.0)
                            .shadow(
                                color: isPeak ? CNTheme.accent.opacity(0.55) : .clear,
                                radius: 4
                            )
                        Text(compactTierLabel(item.tier.displayName, isPeak: isPeak))
                            .font(.system(size: 11, weight: isPeak ? .bold : .medium, design: .monospaced))
                            .foregroundStyle(
                                isPeak ? CNTheme.accent : (isOver ? Color.secondary.opacity(0.65) : Color.secondary)
                            )
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(item.tier.displayName) · \(CleanNestFormatting.memoryBytes(item.requiredBytes)) · \(CNL10n.string(shortVerdictLabel(verdict)))")
                }
            }
        }
    }

    private func compactTierLabel(_ displayName: String, isPeak: Bool) -> String {
        let short = displayName
            .replacingOccurrences(of: " Q4", with: "")
            .replacingOccurrences(of: "7B/", with: "")
        return isPeak ? "\(short) ✓" : short
    }

    private func breakdownPopover(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("当前内存都被谁占了")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                StatusPill(
                    text: pressureLabel(sandbox.pressureLevel),
                    symbol: pressureSymbol(sandbox.pressureLevel),
                    style: pressureStyle(sandbox.pressureLevel)
                )
            }

            VStack(spacing: 7) {
                ForEach(sandbox.buckets) { bucket in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(bucket.kind.themeColor)
                            .frame(width: 7, height: 7)
                        Text(CNL10n.string(bucket.kind.displayName))
                            .font(.system(size: 12.5))
                        Spacer(minLength: 12)
                        Text(CleanNestFormatting.memoryBytes(bucket.bytes))
                            .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    }
                }
            }

            Rectangle().fill(CNTheme.divider).frame(height: 0.7)

            Toggle("假设先关掉后台本地大模型", isOn: $simulateModelsUnloaded)
                .font(.system(size: 12))
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel(CNL10n.string("假设先关掉后台本地大模型"))

            Text("小提示：平时用云端 Claude / ChatGPT / Kimi 网页或客户端几乎不占多少内存；下方 3B～120B 仅在你打算离线下载跑开源大模型时作参考，打 ✓ 代表电脑带得动。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 320)
    }

    private func shortVerdictLabel(_ verdict: ModelFitVerdict) -> String {
        switch verdict {
        case .comfortable: return "可流畅装载"
        case .tight: return "接近临界"
        case .insufficient: return "超出安全余量"
        }
    }

    private func verdictColor(_ verdict: ModelFitVerdict) -> Color {
        switch verdict {
        case .comfortable: return CNTheme.success
        case .tight: return CNTheme.warning
        case .insufficient: return CNTheme.danger
        }
    }

    private func pressureLabel(_ level: MemoryPressureLevel) -> String {
        switch level {
        case .normal: return "内存压力正常"
        case .warning: return "内存压力警告"
        case .critical: return "内存压力严重"
        case .unknown: return "内存压力未知"
        }
    }

    private func pressureSymbol(_ level: MemoryPressureLevel) -> String {
        switch level {
        case .normal: return "checkmark.shield"
        case .warning: return "exclamationmark.triangle"
        case .critical: return "exclamationmark.octagon.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private func pressureStyle(_ level: MemoryPressureLevel) -> StatusPill.Style {
        switch level {
        case .normal: return .success
        case .warning: return .warning
        case .critical: return .danger
        case .unknown: return .neutral
        }
    }
}

struct CockpitIncidentStrip: View {
    @EnvironmentObject private var store: AppStore
    @State private var inspectedIncident: IncidentSnapshot?

    var body: some View {
        Group {
            if let latest = store.incidentSnapshots.last {
                CNOpenPaperRow(
                    indicator: .warning,
                    title: CNL10n.string("最近一次电脑卡顿/高内存记录"),
                    badge: "自动记录",
                    note: IncidentSummaryNormalizer.humanized(latest.triggerSummary),
                    trailingText: CNL10n.string("看看是谁占的"),
                    showsDivider: false
                ) {
                    inspectedIncident = latest
                }
            } else {
                CNOpenPaperRow(
                    indicator: .active,
                    title: CNL10n.string("近期电脑运行平稳，无卡顿告警"),
                    badge: "流畅",
                    note: nil,
                    trailingText: CNL10n.string("查看曲线"),
                    showsDivider: false
                ) {
                    store.openSystemStatusTrends()
                }
            }
        }
        .sheet(item: $inspectedIncident) { snapshot in
            IncidentFlightRecorderDetailSheet(snapshot: snapshot)
                .cnModalAppearance(store.appearancePreference)
        }
    }
}

struct IncidentFlightRecorderDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let snapshot: IncidentSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("异常黑匣子回放")
                            .font(.title3.weight(.semibold))
                        StatusPill(text: snapshot.trigger.displayName, symbol: "waveform.badge.exclamationmark", style: .warning)
                    }
                    Text(CNL10n.format(
                        "抓拍时间：%@ · %@",
                        snapshot.capturedAt.formatted(date: .abbreviated, time: .standard),
                        IncidentSummaryNormalizer.humanized(snapshot.triggerSummary)
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .cnGlassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SurfaceCard(title: "当时五维统一内存快照", symbol: "memorychip", prominence: .quiet, tint: CNTheme.cyan) {
                        VStack(alignment: .leading, spacing: 10) {
                            UnifiedMemorySandboxBar(
                                totalPhysicalBytes: snapshot.totalPhysicalBytes,
                                segments: [
                                    (.kernelWiredAndCompressed, snapshot.memoryBreakdown.kernelWiredAndCompressedBytes),
                                    (.localModelRuntime, snapshot.memoryBreakdown.localModelRuntimeBytes),
                                    (.agentAndMCPStack, snapshot.memoryBreakdown.agentAndMCPBytes),
                                    (.containersAndVMs, snapshot.memoryBreakdown.containersAndVMsBytes),
                                    (.generalApps, snapshot.memoryBreakdown.generalAppsBytes)
                                ]
                            )

                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                                incidentStat("内核与压缩", CleanNestFormatting.memoryBytes(snapshot.memoryBreakdown.kernelWiredAndCompressedBytes))
                                incidentStat("本地模型", CleanNestFormatting.memoryBytes(snapshot.memoryBreakdown.localModelRuntimeBytes))
                                incidentStat("Agent 与 MCP", CleanNestFormatting.memoryBytes(snapshot.memoryBreakdown.agentAndMCPBytes))
                                incidentStat("容器与虚拟机", CleanNestFormatting.memoryBytes(snapshot.memoryBreakdown.containersAndVMsBytes))
                                incidentStat("常规应用", CleanNestFormatting.memoryBytes(snapshot.memoryBreakdown.generalAppsBytes))
                                incidentStat("Swap 用量", CleanNestFormatting.memoryBytes(snapshot.swapUsedBytes))
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        incidentStat(
                            "CPU 温度",
                            snapshot.cpuTemperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—"
                        )
                        incidentStat(
                            "风扇转速",
                            snapshot.fanRPM.map { "\(Int($0.rounded())) RPM" } ?? "—"
                        )
                        incidentStat(
                            "孤儿 MCP 计数",
                            "\(snapshot.orphanMCPCount)"
                        )
                    }

                    if !snapshot.activeModelNames.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("当时驻留本地模型")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(snapshot.activeModelNames.joined(separator: " · "))
                                .font(.caption.monospaced())
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    SurfaceCard(title: "Top 6 高占用进程（已脱敏）", symbol: "list.number", prominence: .quiet, tint: CNTheme.warning) {
                        if snapshot.topCulprits.isEmpty {
                            Text("本次抓拍未附带进程排行。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(snapshot.topCulprits.enumerated()), id: \.element.id) { index, culprit in
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(culprit.category.themeColor)
                                            .frame(width: 7, height: 7)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(culprit.displayName)
                                                .font(.system(size: 12.5, weight: .medium))
                                            Text(CNL10n.format("PID %@ · %@", String(culprit.pid), CNL10n.string(culprit.category.displayName)))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(CleanNestFormatting.memoryBytes(culprit.physicalFootprintBytes))
                                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                            if let cpu = culprit.cpuPercent {
                                                Text(String(format: "CPU %.1f%%", cpu))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                    }
                                    .padding(.vertical, 6)
                                    if index < snapshot.topCulprits.count - 1 {
                                        Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                                    }
                                }
                            }
                        }
                    }

                    Text("安全边界：黑匣子快照单条严格小于 8 KB，仅保存进程显示名、PID、分类与数值，绝不保存命令行原文、环境变量或文件路径。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(22)
        .background(CNTheme.stage)
        .frame(width: 640, height: 540)
    }

    private func incidentStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(label))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
        )
    }
}

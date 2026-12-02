import SwiftUI
import CleanNestCore

extension MemorySandboxBucketKind {
    var themeColor: Color {
        switch self {
        case .kernelWiredAndCompressed: return CNTheme.violet
        case .localModelRuntime: return CNTheme.cyan
        case .agentAndMCPStack: return CNTheme.accent
        case .containersAndVMs: return CNTheme.warning
        case .generalApps: return CNTheme.mint
        case .freeAndReclaimable: return Color.secondary.opacity(0.32)
        }
    }
}

struct UnifiedMemorySandboxBar: View {
    let totalPhysicalBytes: Int64
    let segments: [(kind: MemorySandboxBucketKind, bytes: Int64)]

    private struct RenderSegment: Identifiable {
        let kind: MemorySandboxBucketKind
        let width: CGFloat
        var id: MemorySandboxBucketKind { kind }
    }

    var body: some View {
        GeometryReader { proxy in
            let totalWidth = proxy.size.width
            let validSegments = computeSegments(totalWidth: totalWidth)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(CNTheme.surfaceSubtle)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
                    )
                HStack(spacing: 1.5) {
                    ForEach(validSegments) { segment in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(segment.kind.themeColor)
                            .frame(width: segment.width)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .frame(height: 10)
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

struct UnifiedMemorySandboxCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var simulateModelsUnloaded = false

    private let threeColumnGrid = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    private let twoColumnGrid = Array(repeating: GridItem(.flexible(), spacing: 8), count: 2)

    var body: some View {
        SurfaceCard(
            title: "统一内存沙盘与模型容量试算",
            symbol: "memorychip",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            if let sandbox = store.unifiedMemorySandbox {
                VStack(alignment: .leading, spacing: 12) {
                    headerRow(sandbox)
                    UnifiedMemorySandboxBar(
                        totalPhysicalBytes: sandbox.totalPhysicalBytes,
                        segments: sandbox.buckets.map { ($0.kind, $0.bytes) }
                    )
                    bucketLegendGrid(sandbox)
                    Rectangle()
                        .fill(CNTheme.divider)
                        .frame(height: 0.75)
                    modelFitSection(sandbox)
                }
            } else {
                HStack(spacing: 12) {
                    if store.unifiedMemorySandboxIsRefreshing {
                        ProgressView().controlSize(.small)
                        Text("正在读取统一内存五维分布…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("点击刷新计算当前统一内存五维归因与本地模型安全装载余量。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("读取内存沙盘") {
                            Task { await store.refreshUnifiedMemorySandbox(force: true) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func headerRow(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                headerSummary(sandbox)
                Spacer(minLength: 10)
                headerBadges(sandbox)
            }
            VStack(alignment: .leading, spacing: 8) {
                headerSummary(sandbox)
                headerBadges(sandbox)
            }
        }
    }

    private func headerSummary(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.format(
                "已归因 %@ / 总物理内存 %@（%@）",
                CleanNestFormatting.memoryBytes(sandbox.totalUsedBytes),
                CleanNestFormatting.memoryBytes(sandbox.totalPhysicalBytes),
                CleanNestFormatting.percent(sandbox.usedPercent)
            ))
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            Text(CNL10n.format(
                "空闲与可回收缓存 %@ · 安全保留余量 %@",
                CleanNestFormatting.memoryBytes(sandbox.freeAndReclaimableBytes),
                CleanNestFormatting.memoryBytes(sandbox.safetyReserveBytes)
            ))
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
    }

    private func headerBadges(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        HStack(spacing: 8) {
            StatusPill(
                text: pressureLabel(sandbox.pressureLevel),
                symbol: pressureSymbol(sandbox.pressureLevel),
                style: pressureStyle(sandbox.pressureLevel)
            )
            if sandbox.swapUsedBytes > 0 {
                StatusPill(
                    text: CNL10n.format("Swap %@", CleanNestFormatting.memoryBytes(sandbox.swapUsedBytes)),
                    symbol: "arrow.left.arrow.right",
                    style: sandbox.swapUsedBytes >= 4 * UnifiedMemorySandboxCalculator.giB ? .warning : .neutral
                )
            }
            Button {
                Task { await store.refreshUnifiedMemorySandbox(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.unifiedMemorySandboxIsRefreshing)
            .accessibilityLabel(CNL10n.string("刷新内存沙盘"))
        }
    }

    /// Strict 3×2 (or 2×3 on narrow viewports) balanced grid — eliminates 5+1 orphan wrapping.
    private func bucketLegendGrid(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        ViewThatFits(in: .horizontal) {
            LazyVGrid(columns: threeColumnGrid, spacing: 7) {
                ForEach(sandbox.buckets) { bucket in
                    bucketCell(bucket)
                }
            }
            .frame(minWidth: 540)

            LazyVGrid(columns: twoColumnGrid, spacing: 7) {
                ForEach(sandbox.buckets) { bucket in
                    bucketCell(bucket)
                }
            }
        }
    }

    private func bucketCell(_ bucket: MemorySandboxBucket) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(bucket.kind.themeColor)
                .frame(width: 3.5, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(CNL10n.string(bucket.kind.displayName))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(CleanNestFormatting.memoryBytes(bucket.bytes))
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    if bucket.processCount > 0 {
                        Text(CNL10n.format("(%d)", bucket.processCount))
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
        )
    }

    private func modelFitSection(_ sandbox: UnifiedMemorySandboxSnapshot) -> some View {
        let activeHeadroom = simulateModelsUnloaded
            ? sandbox.headroomIfModelsUnloadedBytes
            : sandbox.safeModelHeadroomBytes
        return VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    modelFitSummary(activeHeadroom: activeHeadroom)
                    Spacer(minLength: 10)
                    unloadSimulationToggle
                }
                VStack(alignment: .leading, spacing: 8) {
                    modelFitSummary(activeHeadroom: activeHeadroom)
                    unloadSimulationToggle
                }
            }

            ViewThatFits(in: .horizontal) {
                LazyVGrid(columns: threeColumnGrid, spacing: 7) {
                    ForEach(sandbox.modelFitAssessments) { assessment in
                        modelFitCell(assessment)
                    }
                }
                .frame(minWidth: 540)

                LazyVGrid(columns: twoColumnGrid, spacing: 7) {
                    ForEach(sandbox.modelFitAssessments) { assessment in
                        modelFitCell(assessment)
                    }
                }
            }
        }
    }

    /// Calibrated hardware tier cell: comfortable tiers stay calm on neutral graphite with
    /// an emerald micro-dot; tight/insufficient tiers surface subtle amber/coral framing.
    private func modelFitCell(_ assessment: ModelFitAssessment) -> some View {
        let verdict = assessment.verdict(unloadingCurrentModels: simulateModelsUnloaded)
        let tint = verdictColor(verdict)
        let isConstrained = verdict != .comfortable

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(tint)
                        .frame(width: 5.5, height: 5.5)
                    Text(assessment.tier.displayName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                Text(CNL10n.string(shortVerdictLabel(verdict)))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(isConstrained ? tint : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(CleanNestFormatting.memoryBytes(assessment.requiredBytes))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            isConstrained ? tint.opacity(0.065) : CNTheme.surfaceSubtle,
            in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .strokeBorder(isConstrained ? tint.opacity(0.24) : CNTheme.hairline, lineWidth: 0.65)
        )
    }

    private func modelFitSummary(activeHeadroom: Int64) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(CNL10n.format(
                "本地模型安全装载余量：%@",
                CleanNestFormatting.memoryBytes(activeHeadroom)
            ))
            .font(.system(size: 12.5, weight: .semibold))
            .monospacedDigit()
            Text("扣除系统保留余量后估算 Q4 量化模型 + KV 缓存可装载档位（二进制 GiB 口径）。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var unloadSimulationToggle: some View {
        Toggle("假设先卸载当前驻留模型", isOn: $simulateModelsUnloaded)
            .font(.system(size: 11.5))
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityLabel(CNL10n.string("假设先卸载当前驻留模型"))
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
        HStack(spacing: 11) {
            if let latest = store.incidentSnapshots.last {
                CNIconTile(symbol: "waveform.badge.exclamationmark", tint: CNTheme.warning, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("最近异常黑匣子")
                            .font(.system(size: 12.5, weight: .semibold))
                        StatusPill(text: latest.trigger.displayName, symbol: nil, style: .warning)
                    }
                    Text(CNL10n.format(
                        "%@ · %@",
                        latest.capturedAt.formatted(date: .abbreviated, time: .shortened),
                        latest.triggerSummary
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button("回放快照") {
                    inspectedIncident = latest
                }
                .controlSize(.small)
                Button("趋势时间线") {
                    store.openSystemStatusTrends()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12, weight: .medium))
            } else {
                Circle()
                    .fill(CNTheme.success)
                    .frame(width: 6, height: 6)
                Text("异常时刻黑匣子待命中")
                    .font(.system(size: 12, weight: .semibold))
                Text("·")
                    .foregroundStyle(.tertiary)
                Text("仅在内存压力跃升、5 分钟 Swap 净增 ≥ 4 GiB 或高温告警时自动抓拍 Top 6 脱敏快照。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("趋势时间线") {
                    store.openSystemStatusTrends()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.7)
        )
        .sheet(item: $inspectedIncident) { snapshot in
            IncidentFlightRecorderDetailSheet(snapshot: snapshot)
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
                        snapshot.triggerSummary
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }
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

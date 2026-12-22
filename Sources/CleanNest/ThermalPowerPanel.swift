import AppKit
import SwiftUI
import CleanNestCore

// Limit the existing 30 fps rim to the first two seconds of an active presentation.
// Sensor changes must not restart this interval or affect the independent fan lease clock.
struct ThermalRimActivity: Equatable {
    let sceneActive: Bool
    let monitorActive: Bool
    let hostAllowsMotion: Bool

    var eligible: Bool { sceneActive && monitorActive && hostAllowsMotion }

    @MainActor
    func run(setMoving: (Bool) -> Void) async {
        guard !Task.isCancelled else { return }
        setMoving(eligible)
        guard eligible else { return }
        do {
            try await Task.sleep(for: .seconds(2))
        } catch { return }
        setMoving(false)
    }
}

struct ThermalPowerPanel: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var rimMoving = false
    @State private var liveSample: NativeMonitorSample?
    @State private var windowVisible = false
    @State private var occlusionVisible = false

    private var sample: NativeMonitorSample? {
        liveSample ?? store.nativeMonitorSample
    }

    private var animates: Bool {
        ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: windowVisible,
            occlusionContainsVisible: occlusionVisible,
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        let rimActivity = ThermalRimActivity(
            sceneActive: scenePhase == .active && store.isMainWindowVisible && store.selection == .status,
            monitorActive: store.nativeMonitorIsActive,
            hostAllowsMotion: animates
        )
        let core = ThermalPowerPresentation.opticalCore(from: sample?.powerFlow ?? .unavailable)
        let rows = ThermalPowerPresentation.clusterRows(from: sample?.clusterFrequencies)
        let labels = activeInferenceLabels
        let reason = ThermalPowerPresentation.attributionReason(
            thermalState: sample?.thermalState ?? .unknown,
            clusterRows: rows,
            activeInferenceCount: labels.count
        )
        let chart = ThermalPowerPresentation.chart(
            slice: store.thermalSeriesSlice,
            fanCount: sample?.fanCount,
            now: sample?.sampledAt ?? Date()
        )

        SurfaceCard(
            title: "热功耗与核簇",
            symbol: "bolt.circle",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 16) {
                Text(CNL10n.string("实时监测整机功耗、核簇频率与关键传感器温度。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 22) {
                        OpticalPowerCore(model: core, animates: animates, rimMoving: rimActivity.eligible && rimMoving)
                        clusterColumn(rows: rows, reason: reason, labels: labels)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        OpticalPowerCore(model: core, animates: animates, rimMoving: rimActivity.eligible && rimMoving)
                        clusterColumn(rows: rows, reason: reason, labels: labels)
                    }
                }

                AlignedThermalChart(model: chart) { window in
                    store.selectThermalSeriesWindow(window)
                }
                ThermalControlStrip(
                    sample: sample,
                    ticks: animates
                )
            }
        }
        .padding(.top, 4)
        .id("thermal-power-core")
        .background {
            ThermalHostProbe { visible, occlusion in
                if windowVisible != visible { windowVisible = visible }
                if occlusionVisible != occlusion { occlusionVisible = occlusion }
            }
        }
        .task(id: rimActivity.eligible) {
            await rimActivity.run { rimMoving = $0 }
        }
        .onAppear { liveSample = store.nativeMonitorSample }
        .onReceive(store.nativeMonitorSamplePublisher) { liveSample = $0 }
        .accessibilityElement(children: .contain)
    }

    private var activeInferenceLabels: [String] {
        store.localModelRuntimeSnapshot.instances.compactMap { instance in
            guard instance.phase == .runningHealthy || instance.phase == .runningUnverified else { return nil }
            let name = instance.primaryModelID ?? instance.platform.displayName
            return name
        }
    }

    private func clusterColumn(
        rows: [ClusterFrequencyRowModel],
        reason: ThermalAttributionReason,
        labels: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Text(CNL10n.string("核簇频率"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                StatusPill(
                    text: thermalTitle(sample?.thermalState ?? .unknown),
                    symbol: "thermometer.medium",
                    style: thermalStyle(sample?.thermalState ?? .unknown)
                )
            }
            if rows.isEmpty {
                Text("本机未提供核簇频率")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows) { row in
                        ClusterFrequencyRow(row: row, emphasized: !animates)
                    }
                }
            }
            if reason != .none {
                ThermalAttributionStrip(reason: reason, labels: labels, state: sample?.thermalState ?? .unknown)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func thermalTitle(_ state: NativeThermalState) -> String {
        switch state {
        case .nominal: return "热状态正常"
        case .fair: return "热状态需留意"
        case .serious: return "热状态严重"
        case .critical: return "热状态临界"
        case .unknown: return "只读检查"
        }
    }

    private func thermalStyle(_ state: NativeThermalState) -> StatusPill.Style {
        switch state {
        case .nominal: return .success
        case .fair: return .warning
        case .serious, .critical: return .danger
        case .unknown: return .neutral
        }
    }
}

struct ThermalMenuBarPill: View {
    let sample: NativeMonitorSample
    let onOpen: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var pill: ThermalMenuBarPillModel {
        ThermalPowerPresentation.menuBarPill(
            flow: sample.powerFlow,
            coreCelsius: sample.temperatureCelsius,
            thermalState: sample.thermalState
        )
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                Text(CNL10n.string("热功耗"))
                    .font(.caption.weight(.semibold))
                Text(pill.systemWattsText.map { $0 + " W" } ?? "—")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(pill.peakCelsiusText.map { $0 + "°" } ?? "—")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text(CNL10n.string(thermalTitle(pill.thermalState)))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                CNTheme.accent.opacity(colorScheme == .dark ? 0.14 : 0.08),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(CNTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.16), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CNL10n.string("打开热功耗"))
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        let watts = pill.systemWattsText.map { CNL10n.format("整机功耗 %@", $0 + " W") } ?? CNL10n.string("未取得整机功耗")
        let peak = pill.peakCelsiusText.map { CNL10n.format("峰值核心 %@", $0 + "°") } ?? CNL10n.string("未取得核心温度")
        return watts + "，" + peak
    }

    private func thermalTitle(_ state: NativeThermalState) -> String {
        switch state {
        case .nominal: return "热状态正常"
        case .fair: return "热状态需留意"
        case .serious: return "热状态严重"
        case .critical: return "热状态临界"
        case .unknown: return "只读检查"
        }
    }
}

private struct OpticalPowerCore: View {
    let model: OpticalPowerCoreModel
    let animates: Bool
    let rimMoving: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [CNTheme.ceramicHeroStart, CNTheme.ceramicHeroEnd],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                tickRing
                rim
                VStack(spacing: 2) {
                    Text(CNL10n.string("整机"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(ThermalPowerPresentation.wattsNumber(model.systemWatts) ?? "—")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .tracking(-0.6)
                        .contentTransition(.numericText())
                    Text(model.systemWatts == nil ? "—" : "W")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .frame(width: 168, height: 168)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(CNL10n.string("整机功耗"))

            HStack(spacing: 8) {
                flowCell(
                    title: "适配器",
                    value: ThermalPowerPresentation.wattsNumber(model.adapterWatts),
                    missing: "未取得适配器输入"
                )
                flowCell(
                    title: "电池",
                    value: ThermalPowerPresentation.signedWattsNumber(model.batteryNetWatts),
                    missing: "未取得电池功率"
                )
            }
            Text(CNL10n.string(routeTitle))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(routeColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(routeColor.opacity(animates ? 0.1 : 0.16), in: Capsule())
        }
        .frame(width: 188)
    }

    private var routeTitle: String {
        switch model.route {
        case .adapterSupply: return "适配器直供"
        case .charging: return "充电中"
        case .discharging: return "电池放电"
        case .unavailable: return "传感器不可用"
        }
    }

    private var routeColor: Color {
        switch model.route {
        case .adapterSupply: return CNTheme.accent
        case .charging: return CNTheme.success
        case .discharging: return CNTheme.warning
        case .unavailable: return .secondary
        }
    }

    private var tickRing: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 10
            for index in 0..<ThermalPowerPresentation.tickCount {
                let angle = (Double(index) / Double(ThermalPowerPresentation.tickCount)) * .pi * 2 - .pi / 2
                let lit = index < model.illuminatedTickCount
                var path = Path()
                let inner = radius - (lit ? 9 : 6)
                path.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * inner, y: center.y + CGFloat(sin(angle)) * inner))
                path.addLine(to: CGPoint(
                    x: center.x + CGFloat(cos(angle)) * (radius - 1),
                    y: center.y + CGFloat(sin(angle)) * (radius - 1)
                ))
                context.stroke(
                    path,
                    with: .color(lit ? CNTheme.accent : CNTheme.forestInk.opacity(animates ? 0.18 : 0.28)),
                    style: StrokeStyle(lineWidth: lit ? (animates ? 1.4 : 1.8) : 1, lineCap: .round)
                )
            }
        }
        .padding(6)
    }

    @ViewBuilder
    private var rim: some View {
        let trim = max(0.015, model.loadFraction)
        if rimMoving && model.loadFraction > 0 {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                rimArc(
                    trim: trim,
                    degrees: ThermalPowerPresentation.ringAngleDegrees(
                        at: context.date,
                        loadFraction: model.loadFraction
                    )
                )
            }
        } else {
            rimArc(trim: model.systemWatts == nil ? 0 : trim, degrees: -90)
        }
    }

    private func rimArc(trim: CGFloat, degrees: Double) -> some View {
        Circle()
            .trim(from: 0, to: trim)
            .stroke(
                CNTheme.thinFilmRimGradient(isDark: colorScheme == .dark, angleOffset: degrees),
                style: StrokeStyle(lineWidth: animates ? 2.4 : 3.0, lineCap: .round)
            )
            .rotationEffect(.degrees(degrees))
            .padding(14)
    }

    private func flowCell(title: String, value: String?, missing: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(title))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value.map { $0 + " W" } ?? "—")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
            Text(CNL10n.string(value == nil ? missing : "W"))
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .opacity(value == nil ? 1 : 0)
                .accessibilityHidden(value != nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ClusterFrequencyRow: View {
    let row: ClusterFrequencyRowModel
    let emphasized: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(CNL10n.string(roleTitle))
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 8)
                Text(row.frequencyText)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(CNTheme.surfaceSubtle)
                    Capsule()
                        .fill(CNTheme.accent.opacity(emphasized ? 0.95 : 0.82))
                        .frame(width: max(3, proxy.size.width * row.activeFraction))
                }
            }
            .frame(height: emphasized ? 4 : 3)
            Text(CNL10n.format("相对峰值 %d%%", Int((row.activeFraction * 100).rounded())))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(CNTheme.hairline, lineWidth: 0.6)
        )
        .accessibilityElement(children: .combine)
    }

    private var roleTitle: String {
        switch row.role {
        case .efficiency: return "能效核簇"
        case .performance: return "性能核簇"
        case .performanceSuper: return "超高性能核簇"
        }
    }
}

private struct ThermalAttributionStrip: View {
    let reason: ThermalAttributionReason
    let labels: [String]
    let state: NativeThermalState

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "waveform.path")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CNTheme.warning)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.string("只读归因"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(CNTheme.warning)
                Text(CNL10n.string(thermalTitle(state)))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CNTheme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(CNTheme.warning.opacity(0.28), lineWidth: 0.7)
        )
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let names = inferenceSummary
        switch reason {
        case .none:
            return ""
        case .thermalPressure:
            return CNL10n.format("热压力下有 %d 个本地推理正在运行：%@", labels.count, names)
        case .clusterHighLoad:
            return CNL10n.format("核簇高载，同时有 %d 个本地推理正在运行：%@", labels.count, names)
        case .thermalPressureAndClusterHighLoad:
            return CNL10n.format("热压力与核簇高载同时出现，%d 个本地推理正在运行：%@", labels.count, names)
        }
    }

    private func thermalTitle(_ state: NativeThermalState) -> String {
        switch state {
        case .nominal: return "热状态正常"
        case .fair: return "热状态需留意"
        case .serious: return "热状态严重"
        case .critical: return "热状态临界"
        case .unknown: return "只读检查"
        }
    }

    private var inferenceSummary: String {
        if labels.isEmpty { return CNL10n.string("本地推理") }
        if labels.count <= 2 { return labels.joined(separator: "、") }
        return CNL10n.format("%@ 等 %d 个", labels.prefix(2).joined(separator: "、"), labels.count)
    }
}

private struct AlignedThermalChart: View {
    let model: ThermalChartModel
    let onSelectWindow: (ThermalSeriesWindow) -> Void
    @State private var selectedStart: Date?
    @Environment(\.colorScheme) private var colorScheme

    private var selected: ThermalBucketReadout? {
        if let selectedStart, let match = model.buckets.first(where: { $0.startedAt == selectedStart }) {
            return match
        }
        return model.buckets.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text(CNL10n.string("温度与风扇"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                if model.fan == .fanless {
                    Text(CNL10n.string("无风扇 · 被动散热"))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CNTheme.surfaceSubtle, in: Capsule())
                        .overlay(Capsule().stroke(CNTheme.hairline, lineWidth: 0.6))
                }
                windowSwitcher
            }

            if model.coverage == .empty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("还没有温度历史")
                        .font(.subheadline.weight(.semibold))
                    Text("采样开始后这里会保留历史趋势，系统休眠期间保持断线。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            } else {
                chartPlot
                legend
                if let selected {
                    bucketReadout(selected)
                }
                coverageNote
            }
        }
    }

    private var windowSwitcher: some View {
        HStack(spacing: 4) {
            windowButton(.tenMinutes, title: "10 分钟")
            windowButton(.thirtyMinutes, title: "30 分钟")
            windowButton(.oneHour, title: "1 小时")
        }
    }

    private func windowButton(_ window: ThermalSeriesWindow, title: String) -> some View {
        let selected = model.window == window
        return Button {
            onSelectWindow(window)
        } label: {
            Text(CNL10n.string(title))
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(selected ? CNTheme.forestInkForeground : .secondary)
                .background(
                    Capsule().fill(selected ? CNTheme.forestInk : CNTheme.surfaceSubtle.opacity(0.01))
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var chartPlot: some View {
        GeometryReader { geo in
            let plot = plotRect(in: geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    drawGrid(context, plot: plot)
                    drawSeries(context, plot: plot)
                    if let selected {
                        let x = xPosition(selected.startedAt, plot: plot)
                        var rule = Path()
                        rule.move(to: CGPoint(x: x, y: plot.minY))
                        rule.addLine(to: CGPoint(x: x, y: plot.maxY))
                        context.stroke(rule, with: .color(CNTheme.forestInk.opacity(0.35)), lineWidth: 0.7)
                    }
                }
                axisLabels(plot: plot, in: geo.size)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    select(at: value.location, plot: plot)
                }
            )
            .onContinuousHover { phase in
                if case .active(let location) = phase {
                    select(at: location, plot: plot)
                }
            }
        }
        .frame(height: 196)
        .accessibilityElement()
        .accessibilityLabel(CNL10n.string("温度与风扇"))
        .accessibilityValue(CNL10n.string("悬停或点选曲线查看该采样时刻的读数。"))
        .accessibilityAdjustableAction { direction in
            stepSelection(direction)
        }
        .focusable()
    }

    private func plotRect(in size: CGSize) -> CGRect {
        let right: CGFloat = model.fan == .measured ? 72 : 8
        return CGRect(x: 40, y: 8, width: max(10, size.width - 40 - right), height: max(10, size.height - 28))
    }

    private func axisLabels(plot: CGRect, in size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Text(String(format: "%.0f°", model.temperatureUpper))
                .position(x: 18, y: plot.minY + 6)
            Text(String(format: "%.0f°", (model.temperatureLower + model.temperatureUpper) / 2))
                .position(x: 18, y: plot.midY)
            Text(String(format: "%.0f°", model.temperatureLower))
                .position(x: 18, y: plot.maxY - 6)
            if model.fan == .measured {
                Text(rpmLabel(model.fanUpper) + " RPM")
                    .position(x: plot.maxX + 36, y: plot.minY + 6)
                Text("0 RPM")
                    .position(x: plot.maxX + 36, y: plot.maxY - 6)
            }
            Text(timeLabel(model.domainStart))
                .position(x: plot.minX + 18, y: plot.maxY + 12)
            Text(timeLabel(model.domainEnd))
                .position(x: plot.maxX - 18, y: plot.maxY + 12)
        }
        .font(.system(size: 9, weight: .medium, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(tickInk)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func drawGrid(_ context: GraphicsContext, plot: CGRect) {
        for index in 0..<4 {
            let y = plot.minY + plot.height * CGFloat(index) / 3
            var path = Path()
            path.move(to: CGPoint(x: plot.minX, y: y))
            path.addLine(to: CGPoint(x: plot.maxX, y: y))
            context.stroke(path, with: .color(CNTheme.divider.opacity(0.9)), lineWidth: 0.5)
        }
    }

    private func drawSeries(_ context: GraphicsContext, plot: CGRect) {
        let groups = Dictionary(grouping: model.points) { "\($0.channel.rawValue)#\($0.segment)" }
        for points in groups.values {
            let ordered = points.sorted { $0.startedAt < $1.startedAt }
            guard let channel = ordered.first?.channel else { continue }
            var path = Path()
            var previousStart: Date?
            for point in ordered {
                let location = CGPoint(
                    x: xPosition(point.startedAt, plot: plot),
                    y: yPosition(point, plot: plot)
                )
                if let previousStart,
                   point.startedAt.timeIntervalSince(previousStart) <= ThermalTimeSeriesBuffer.bucketSeconds * 1.5 {
                    path.addLine(to: location)
                } else {
                    path.move(to: location)
                }
                previousStart = point.startedAt
                let mark = Path(ellipseIn: CGRect(x: location.x - 2.1, y: location.y - 2.1, width: 4.2, height: 4.2))
                context.fill(mark, with: .color(color(channel)))
            }
            context.stroke(
                path,
                with: .color(color(channel)),
                style: StrokeStyle(
                    lineWidth: channel == .fan ? 1.25 : 1.65,
                    lineCap: .round,
                    dash: channel == .fan ? [3.5, 3] : []
                )
            )
        }
    }

    private func select(at location: CGPoint, plot: CGRect) {
        guard plot.width > 0, !model.buckets.isEmpty else { return }
        let fraction = min(1, max(0, (location.x - plot.minX) / plot.width))
        let span = model.domainEnd.timeIntervalSince(model.domainStart)
        let date = model.domainStart.addingTimeInterval(span * Double(fraction))
        selectedStart = ThermalPowerPresentation.nearestBucket(in: model.buckets, to: date)?.startedAt
    }

    private func stepSelection(_ direction: AccessibilityAdjustmentDirection) {
        guard !model.buckets.isEmpty else { return }
        let current = selected?.startedAt ?? model.buckets[model.buckets.count - 1].startedAt
        guard let index = model.buckets.firstIndex(where: { $0.startedAt == current }) else {
            selectedStart = model.buckets.last?.startedAt
            return
        }
        let next = direction == .increment ? index + 1 : index - 1
        let clamped = min(model.buckets.count - 1, max(0, next))
        selectedStart = model.buckets[clamped].startedAt
    }

    private func xPosition(_ date: Date, plot: CGRect) -> CGFloat {
        let span = model.domainEnd.timeIntervalSince(model.domainStart)
        guard span > 0 else { return plot.midX }
        let fraction = date.timeIntervalSince(model.domainStart) / span
        return plot.minX + CGFloat(min(1, max(0, fraction))) * plot.width
    }

    private func yPosition(_ point: ThermalChartPoint, plot: CGRect) -> CGFloat {
        if point.channel == .fan {
            let fraction = model.fanUpper > 0 ? point.value / model.fanUpper : 0
            return plot.maxY - CGFloat(min(1, max(0, fraction))) * plot.height
        }
        let span = model.temperatureUpper - model.temperatureLower
        guard span > 0 else { return plot.midY }
        let fraction = (point.value - model.temperatureLower) / span
        return plot.maxY - CGFloat(min(1, max(0, fraction))) * plot.height
    }

    private var legend: some View {
        HStack(spacing: 12) {
            legendItem(.cpu, title: "CPU")
            legendItem(.gpu, title: "GPU")
            legendItem(.nvme, title: "NVMe")
            legendItem(.battery, title: "电池温度")
            if model.fan == .measured {
                legendItem(.fan, title: "风扇")
            } else if model.fan == .unavailable {
                Text(CNL10n.string("风扇读数不可用"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func legendItem(_ channel: ThermalChartChannel, title: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color(channel)).frame(width: 6, height: 6)
            Text(CNL10n.string(title))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func bucketReadout(_ bucket: ThermalBucketReadout) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(CNL10n.format(
                "采样时刻 %@ · %d 次采样",
                timeLabel(bucket.startedAt),
                bucket.sampleCount
            ))
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(tickInk)
            HStack(spacing: 10) {
                readout("CPU", bucket.cpu, suffix: "°")
                readout("GPU", bucket.gpu, suffix: "°")
                readout("NVMe", bucket.nvme, suffix: "°")
                readout("电池温度", bucket.battery, suffix: "°")
                if model.fan == .measured {
                    readout("风扇", bucket.fanRPM, suffix: " RPM")
                }
            }
        }
    }

    private func readout(_ title: String, _ value: Double?, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(CNL10n.string(title))
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(tickInk)
            Text(value.map { String(format: "%.1f", $0) + suffix } ?? "—")
                .font(.caption2.weight(.semibold).monospacedDigit())
        }
    }

    @ViewBuilder
    private var coverageNote: some View {
        switch model.coverage {
        case .collecting:
            Text(CNL10n.format("正在采集。目前有 %d 个采样窗口，曲线会随采样变完整。", model.buckets.count))
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .degraded:
            Text(CNL10n.format("部分温度传感器未返回：%@", missingNames))
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .empty, .ready:
            EmptyView()
        }
    }

    private var missingNames: String {
        model.missingChannels.map { channel in
            switch channel {
            case .cpu: return CNL10n.string("CPU")
            case .gpu: return CNL10n.string("GPU")
            case .nvme: return CNL10n.string("NVMe")
            case .battery: return CNL10n.string("电池温度")
            case .fan: return CNL10n.string("风扇")
            }
        }.joined(separator: "、")
    }

    private var tickInk: Color {
        if colorScheme == .dark {
            return Color(nsColor: NSColor(srgbRed: 0.84, green: 0.86, blue: 0.90, alpha: 1))
        }
        return Color(nsColor: NSColor(srgbRed: 0.36, green: 0.35, blue: 0.33, alpha: 1))
    }

    private func color(_ channel: ThermalChartChannel) -> Color {
        if colorScheme == .light {
            switch channel {
            case .cpu:
                return Color(nsColor: NSColor(srgbRed: 0.08, green: 0.35, blue: 0.76, alpha: 1))
            case .gpu:
                return Color(nsColor: NSColor(srgbRed: 0.66, green: 0.14, blue: 0.56, alpha: 1))
            case .nvme:
                return Color(nsColor: NSColor(srgbRed: 0.78, green: 0.36, blue: 0.04, alpha: 1))
            case .battery:
                return Color(nsColor: NSColor(srgbRed: 0.06, green: 0.50, blue: 0.34, alpha: 1))
            case .fan:
                return Color(nsColor: NSColor(srgbRed: 0.28, green: 0.32, blue: 0.38, alpha: 1))
            }
        }
        switch channel {
        case .cpu: return CNTheme.accent
        case .gpu: return CNTheme.violet
        case .nvme: return CNTheme.haloAmber
        case .battery: return CNTheme.haloCyan
        case .fan: return CNTheme.forestInk.opacity(0.72)
        }
    }

    private func timeLabel(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func rpmLabel(_ value: Double) -> String {
        String(Int(value.rounded()))
    }
}

struct ThermalHostProbe: NSViewRepresentable {
    var onChange: (Bool, Bool) -> Void

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        nsView.onChange = onChange
        nsView.schedulePublishIfStateChanged()
    }

    final class ProbeView: NSView {
        var onChange: ((Bool, Bool) -> Void)?
        private var tokens: [NSObjectProtocol] = []
        private var publishScheduled = false
        private var lastPublishedState: (visible: Bool, occlusion: Bool)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
            tokens.removeAll()
            if let window {
                let windowNotificationNames: [Notification.Name] = [
                    NSWindow.didChangeOcclusionStateNotification,
                    NSWindow.didBecomeKeyNotification,
                    NSWindow.didResignKeyNotification,
                    NSWindow.didMiniaturizeNotification,
                    NSWindow.didDeminiaturizeNotification,
                    NSWindow.willCloseNotification
                ]
                for name in windowNotificationNames {
                    tokens.append(NotificationCenter.default.addObserver(
                        forName: name,
                        object: window,
                        queue: .main
                    ) { [weak self] _ in
                        self?.schedulePublish()
                    })
                }
            }
            let appNotificationNames: [Notification.Name] = [
                NSApplication.didHideNotification,
                NSApplication.didUnhideNotification
            ]
            for name in appNotificationNames {
                tokens.append(NotificationCenter.default.addObserver(
                    forName: name,
                    object: NSApp,
                    queue: .main
                ) { [weak self] _ in
                    self?.schedulePublish()
                })
            }
            schedulePublish()
        }

        override func viewDidHide() {
            super.viewDidHide()
            schedulePublish()
        }

        override func viewDidUnhide() {
            super.viewDidUnhide()
            schedulePublish()
        }

        func currentVisibilityState() -> (visible: Bool, occlusion: Bool) {
            let visible = window?.isVisible == true && !isHiddenOrHasHiddenAncestor
            let occlusion = visible && (window?.occlusionState.contains(.visible) == true)
            return (visible, occlusion)
        }

        func schedulePublishIfStateChanged() {
            let current = currentVisibilityState()
            if let last = lastPublishedState,
               last.visible == current.visible,
               last.occlusion == current.occlusion {
                return
            }
            schedulePublish()
        }

        @discardableResult
        func publishIfNeeded(visible: Bool, occlusion: Bool) -> Bool {
            if let last = lastPublishedState,
               last.visible == visible,
               last.occlusion == occlusion {
                return false
            }
            lastPublishedState = (visible, occlusion)
            onChange?(visible, occlusion)
            return true
        }

        func schedulePublish() {
            guard !publishScheduled else { return }
            publishScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.publishScheduled = false
                let current = self.currentVisibilityState()
                self.publishIfNeeded(visible: current.visible, occlusion: current.occlusion)
            }
        }

        deinit {
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
        }
    }
}

struct MenuBarPopoverSnapshotHost: View {
    @StateObject private var viewModel = MenuBarPopoverViewModel()

    var body: some View {
        MenuBarMonitorPopover(viewModel: viewModel, onClosePopover: {})
    }
}

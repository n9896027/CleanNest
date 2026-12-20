import SwiftUI
import CleanNestCore

/// Live thermal control strip on the monitoring panel.
/// Free/unlicensed and fanless Macs strictly remain read-only/fail-closed with no fan-write controls.
/// Licensed fanned Macs with an enabled helper get compact quick controls plus a direct link to Settings.
struct ThermalControlStrip: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var quickPercent = 40.0
    let sample: NativeMonitorSample?
    let ticks: Bool

    private var fanless: Bool {
        store.thermalFanless || sample?.fanCount == 0
    }

    private var licensed: Bool {
        store.thermalLicenseTierKey != "未激活"
    }

    private var helperEnabled: Bool {
        store.thermalHelperStatusKey == "已启用"
    }

    private var limits: [ThermalFanHardwareLimit] {
        (sample?.fanLimits ?? []).filter(\.isUsable)
    }

    private var hasFanHardware: Bool {
        !fanless && (sample?.fanCount ?? 0) > 0
    }

    private var quickControlsUnlocked: Bool {
        licensed && helperEnabled && hasFanHardware
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if fanless {
                Text(CNL10n.string("这台 Mac 没有风扇。这里只显示温度和功耗，不会安装助手，也不会写入转速。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !licensed {
                HStack(alignment: .center, spacing: 12) {
                    Text(CNL10n.string("转速仍由 macOS 控制。离线凭证只保存在这台 Mac 上。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(CNL10n.string("前往 Pro 驾驶舱解锁热护航")) {
                        store.openProCockpit(section: .turboAndTelemetry)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if quickControlsUnlocked {
                proQuickControlContent
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Text(CNL10n.string(helperStatusSentence))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(CNL10n.string("温控与许可设置…")) {
                        store.openSettings(.thermal)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.62 : 0.72),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(CNTheme.hairline, lineWidth: 0.7)
        )
        .onAppear {
            quickPercent = clampedPercent(store.thermalManualPercent ?? 40)
        }
        .onChange(of: store.thermalManualPercent) { _, updated in
            if let updated {
                quickPercent = clampedPercent(updated)
            }
        }
    }

    private var proQuickControlContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    escortStatusSummary
                    Spacer(minLength: 8)
                    escortHeaderActions
                }
                VStack(alignment: .leading, spacing: 8) {
                    escortStatusSummary
                    escortHeaderActions
                }
            }

            Rectangle()
                .fill(CNTheme.divider)
                .frame(height: 0.65)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    autopilotQuickToggle
                    Spacer(minLength: 10)
                    curveQuickPicker
                        .frame(maxWidth: 268)
                }
                VStack(alignment: .leading, spacing: 8) {
                    autopilotQuickToggle
                    curveQuickPicker
                }
            }

            quickSpeedSection
        }
    }

    private var escortStatusSummary: some View {
        HStack(alignment: .center, spacing: 10) {
            StatusPill(
                text: store.thermalEscortActive ? "热护航正在强冷" : "热护航跟随系统",
                symbol: store.thermalEscortActive ? "fan.fill" : "fan",
                style: store.thermalEscortActive ? .warning : .success
            )
            ThermalLeaseReadout(store: store, ticks: ticks)
        }
    }

    private var escortHeaderActions: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(CNL10n.string("立即交还 macOS")) {
                _ = store.handBackThermalControl()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                store.openSettings(.thermal)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(CNL10n.string("温控与许可设置…"))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var autopilotQuickToggle: some View {
        HStack(spacing: 8) {
            Text(CNL10n.string("AI 算力热护航"))
                .font(.system(size: 12.5, weight: .semibold))
            Toggle(
                CNL10n.string("AI 算力热护航"),
                isOn: Binding(
                    get: { store.thermalAutopilotEnabled },
                    set: { store.setThermalAutopilotEnabled($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(CNHaloToggleStyle(width: 38, height: 21))
            .accessibilityLabel(CNL10n.string("AI 算力热护航"))
        }
    }

    private var curveQuickPicker: some View {
        Picker(
            CNL10n.string("温控曲线"),
            selection: Binding(
                get: { store.thermalCurveChoice },
                set: { store.thermalCurveChoice = $0 }
            )
        ) {
            ForEach(ThermalCurveChoice.allCases) { choice in
                Text(CNL10n.string(choice.titleKey)).tag(choice)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.small)
        .accessibilityLabel(CNL10n.string("温控曲线"))
    }

    @ViewBuilder
    private var quickSpeedSection: some View {
        if limits.isEmpty {
            Text(CNL10n.string("没有读到这台风扇的安全转速范围，不会写入。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 8) {
                    Text(CNL10n.string(limits.count > 1 ? "联动转速" : "转速"))
                        .font(.system(size: 12, weight: .semibold))
                    if limits.count >= 2 {
                        Button {
                            store.setThermalFansLinked(!store.thermalFansLinked)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: store.thermalFansLinked ? "link" : "link.badge.plus")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(CNL10n.string(store.thermalFansLinked ? "双风扇联动已锁定" : "双风扇独立控制"))
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(store.thermalFansLinked ? CNTheme.accent : .secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                (store.thermalFansLinked ? CNTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.11) : CNTheme.surface),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .stroke(
                                        store.thermalFansLinked ? CNTheme.accent.opacity(0.32) : CNTheme.hairline,
                                        lineWidth: 0.65
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .help(CNL10n.string("切换双风扇联动锁定；分风扇独立微调请前往温控与许可设置。"))
                    }
                    Spacer(minLength: 8)
                    Text(quickSpeedSummary)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Slider(value: $quickPercent, in: 0...100, step: 1) { editing in
                    if !editing {
                        let clamped = clampedPercent(quickPercent)
                        quickPercent = clamped
                        store.applyManualThermalPercent(clamped)
                    }
                }
                .controlSize(.small)
                .accessibilityLabel(CNL10n.string(limits.count > 1 ? "联动转速" : "转速"))
                .accessibilityValue(quickSpeedSummary)

                HStack(spacing: 12) {
                    ForEach(Array(limits.enumerated()), id: \.element.index) { offset, limit in
                        Text(compactFanReadout(offset: offset, limit: limit, percent: quickPercent))
                            .font(.system(size: 11, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var quickSpeedSummary: String {
        let pct = Int(clampedPercent(quickPercent).rounded())
        if limits.count > 1 {
            if store.thermalFansLinked {
                return CNL10n.format("%d%% · 双风扇同步钳位", pct)
            }
            return CNL10n.format("%d%% · 双风扇安全钳位", pct)
        }
        if let first = limits.first {
            let rpm = first.rpm(forPercent: quickPercent).map { Int($0.rounded()) } ?? Int(first.minRPM.rounded())
            return CNL10n.format("%d%% · %d RPM", pct, rpm)
        }
        return CNL10n.format("%d%%", pct)
    }

    private func compactFanReadout(offset: Int, limit: ThermalFanHardwareLimit, percent: Double) -> String {
        let rpm = limit.rpm(forPercent: percent).map { Int($0.rounded()) } ?? Int(limit.minRPM.rounded())
        return CNL10n.format(
            "%@：%d RPM（%d–%d）",
            CNL10n.string(fanTitle(offset)),
            rpm,
            Int(limit.minRPM.rounded()),
            Int(limit.maxRPM.rounded())
        )
    }

    private func fanTitle(_ offset: Int) -> String {
        switch offset {
        case 0: return "风扇 1"
        case 1: return "风扇 2"
        case 2: return "风扇 3"
        case 3: return "风扇 4"
        default: return "转速"
        }
    }

    private func clampedPercent(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(100, max(0, value))
    }

    private var helperStatusSentence: String {
        switch store.thermalHelperStatusKey {
        case "需要批准":
            return "温控助手等待在“登录项与扩展”中允许。"
        case "已启用":
            return "温控助手已启用。"
        default:
            return "温控助手还没有启用，转速仍由 macOS 控制。"
        }
    }
}

struct ThermalLeaseReadout: View {
    @ObservedObject var store: AppStore
    let ticks: Bool

    var body: some View {
        if let deadline = store.thermalLeaseDeadline {
            if ticks {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    readout(deadline: deadline, now: context.date)
                        .onChange(of: context.date) { _, now in
                            store.noteThermalLeaseClock(now)
                        }
                }
            } else {
                readout(deadline: deadline, now: Date())
            }
        }
    }

    private func readout(deadline: Date, now: Date) -> some View {
        Text(Self.sentence(deadline: deadline, now: now))
            .font(.system(size: 12.5, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }

    static func sentence(deadline: Date, now: Date) -> String {
        let remaining = deadline.timeIntervalSince(now)
        guard remaining > 0 else {
            return CNL10n.string("租约已结束，控制权会交还系统。")
        }
        let total = Int(remaining.rounded(.down))
        return CNL10n.format("租约剩余 %d 分 %d 秒", total / 60, total % 60)
    }
}

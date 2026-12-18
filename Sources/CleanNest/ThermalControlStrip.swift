import SwiftUI
import CleanNestCore

/// Live consequence of thermal control on the monitoring panel.
/// Writes stay in Settings. This strip only explains the hardware, offers
/// the offline credential when control is locked, or shows the escort and
/// the remaining lease when control is already on.
struct ThermalControlStrip: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                    Button(CNL10n.string("用离线凭证解锁热护航")) {
                        store.openSettings(.thermal)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if helperEnabled {
                HStack(alignment: .center, spacing: 10) {
                    StatusPill(
                        text: store.thermalEscortActive ? "热护航正在强冷" : "热护航跟随系统",
                        symbol: store.thermalEscortActive ? "fan.fill" : "fan",
                        style: store.thermalEscortActive ? .warning : .success
                    )
                    ThermalLeaseReadout(store: store, ticks: ticks)
                    Spacer(minLength: 8)
                    Button(CNL10n.string("立即交还 macOS")) {
                        _ = store.handBackThermalControl()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Text(CNL10n.string(helperStatusSentence))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(CNL10n.string("打开温控设置")) {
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

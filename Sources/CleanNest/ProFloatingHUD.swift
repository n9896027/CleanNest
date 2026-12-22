import AppKit
import Combine
import SwiftUI
import CleanNestCore

/// Lightweight borderless floating holographic capsule HUD (`NSPanel`).
///
/// Strict memory & 0-FPS invariants:
/// - Never allocates an `NSPanel` until `store.proFloatingHUDEnabled` is explicitly true.
/// - Destroys panel and cancels all subscriptions immediately when disabled.
/// - Never starts high-frequency animations when hidden, occluded, or Reduce Motion is active.
@MainActor
final class ProFloatingHUDController {
    private weak var store: AppStore?
    private var panel: ProFloatingCapsulePanel?
    private var cancellables = Set<AnyCancellable>()
    private var lastOriginKey = "proFloatingHUDOrigin"

    func connect(store: AppStore) {
        self.store = store
        cancellables.removeAll()

        store.$proFloatingHUDEnabled
            .combineLatest(store.$proLicenseOverview, store.$appearancePreference)
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled, overview, appearance in
                guard let self else { return }
                let shouldShow = enabled && overview.isProUnlocked
                self.syncPanel(visible: shouldShow, appearance: appearance)
            }
            .store(in: &cancellables)
    }

    func disconnect() {
        cancellables.removeAll()
        destroyPanel()
        store = nil
    }

    private func syncPanel(visible: Bool, appearance: AppAppearancePreference) {
        guard visible, let store else {
            destroyPanel()
            return
        }

        if let existing = panel {
            existing.appearance = appearance.nsAppearance
            existing.orderFrontRegardless()
            return
        }

        let size = NSSize(width: 444, height: 64)
        let origin = resolvedInitialOrigin(for: size)
        let created = ProFloatingCapsulePanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.level = .floating
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        created.isMovableByWindowBackground = true
        created.hidesOnDeactivate = false
        created.appearance = appearance.nsAppearance
        created.onOriginCommitted = { [weak self] newOrigin in
            self?.persistOrigin(newOrigin)
        }

        let rootView = ProFloatingCapsuleHUDView(
            onVisibilityChange: { [weak self, weak created, weak store] state in
                guard let created, self?.panel === created, let store, store.proFloatingHUDEnabled else { return }
                store.updateTelemetrySurfaceVisibility(state, for: .proFloatingCapsule)
            },
            onOpenCockpit: { [weak store] in
                store?.openProCockpit(section: .turboAndTelemetry)
            },
            onClose: { [weak store] in
                store?.setProFloatingHUDEnabled(false)
            }
        )
        .environmentObject(store)
        .preferredColorScheme(appearance.preferredColorScheme)

        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.isOpaque = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        created.contentView = hosting
        panel = created
        created.orderFrontRegardless()
    }

    private func destroyPanel() {
        if let existing = panel {
            persistOrigin(existing.frame.origin)
            existing.orderOut(nil)
            existing.contentView = nil
            panel = nil
            store?.updateTelemetrySurfaceVisibility(.closedReleased, for: .proFloatingCapsule)
        }
    }

    private func resolvedInitialOrigin(for size: NSSize) -> NSPoint {
        if let saved = UserDefaults.standard.string(forKey: lastOriginKey) {
            let point = NSPointFromString(saved)
            if point.x.isFinite, point.y.isFinite,
               let screen = NSScreen.screens.first(where: { $0.visibleFrame.insetBy(dx: -40, dy: -40).contains(point) }) {
                let frame = screen.visibleFrame
                let clampedX = min(max(point.x, frame.minX + 8), frame.maxX - size.width - 8)
                let clampedY = min(max(point.y, frame.minY + 8), frame.maxY - size.height - 8)
                return NSPoint(x: clampedX, y: clampedY)
            }
        }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 18
        )
    }

    private func persistOrigin(_ origin: NSPoint) {
        guard origin.x.isFinite, origin.y.isFinite else { return }
        UserDefaults.standard.set(NSStringFromPoint(origin), forKey: lastOriginKey)
    }
}

private final class ProFloatingCapsulePanel: NSPanel {
    var onOriginCommitted: ((NSPoint) -> Void)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        onOriginCommitted?(frame.origin)
    }
}

extension SurfaceVisibilityState {
    static func floatingCapsule(windowVisible: Bool, occlusionVisible: Bool) -> Self {
        guard windowVisible else { return .hidden }
        return occlusionVisible ? .visibleUnoccluded : .occluded
    }
}

private struct ProFloatingCapsuleHUDView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var liveSample: NativeMonitorSample?
    @State private var visibility = SurfaceVisibilityState.closedReleased
    let onVisibilityChange: (SurfaceVisibilityState) -> Void
    let onOpenCockpit: () -> Void
    let onClose: () -> Void

    private var sample: NativeMonitorSample? {
        liveSample ?? store.nativeMonitorSample
    }

    private var animates: Bool {
        visibility == .visibleUnoccluded && !reduceMotion
    }

    private var wattsText: String {
        if let watts = sample?.powerFlow.systemLoadWatts, watts.isFinite, watts >= 0 {
            return String(format: "%.1f W", watts)
        }
        return "— W"
    }

    private var secondaryMetricReading: HardwareDisplayReading {
        let peakFrequencyGHz: Double? = {
            guard let maxHz = sample?.clusterFrequencies?.clusters.compactMap(\.currentHertz).max(),
                  maxHz > 0 else { return nil }
            return maxHz / 1_000_000_000.0
        }()
        return HardwareMetricFallbackResolver.resolveCapsuleSecondaryMetric(
            liveBandwidthGBps: store.proBandwidthSnapshot?.totalGBps,
            peakClusterFrequencyGHz: peakFrequencyGHz,
            temperatureCelsius: sample?.temperatureCelsius,
            sampledAt: store.proBandwidthSnapshot?.capturedAt ?? sample?.sampledAt
        )
    }

    private var activeModelCount: Int {
        store.activeLocalModelDescriptors.count
    }

    private var escortLabelKey: String {
        if store.thermalEscortActive { return "强冷护航" }
        if store.thermalAutopilotEnabled { return "热护航待命" }
        return "系统温控"
    }

    var body: some View {
        let isDark = colorScheme == .dark
        HStack(spacing: 12) {
            Button(action: onOpenCockpit) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(
                                (store.thermalEscortActive ? CNTheme.warning : CNTheme.accent)
                                    .opacity(isDark ? 0.22 : 0.14)
                            )
                            .frame(width: 28, height: 28)
                        Image(systemName: "bolt.shield.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isDark ? CNTheme.haloCyan : CNTheme.accent)
                    }

                    metricChip(labelKey: "功耗", value: wattsText, tint: isDark ? CNTheme.haloCoral : CNTheme.accent)
                    dividerBar
                    metricChip(
                        labelKey: secondaryMetricReading.labelKey,
                        value: secondaryMetricReading.formattedValue,
                        tint: isDark ? CNTheme.haloCyan : CNTheme.cyan
                    )
                    dividerBar
                    metricChip(
                        labelKey: "模型",
                        value: "\(activeModelCount)",
                        tint: isDark ? CNTheme.haloViolet : CNTheme.violet
                    )
                    dividerBar

                    HStack(spacing: 5) {
                        Circle()
                            .fill(store.thermalEscortActive ? CNTheme.warning : CNTheme.success)
                            .frame(width: 6.5, height: 6.5)
                        Text(CNL10n.string(escortLabelKey))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(CNL10n.format("温控状态：%@", CNL10n.string(escortLabelKey)))
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(CNL10n.string("点击返回 Pro 工作台"))

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(CNTheme.surfaceSubtle.opacity(0.75), in: Circle())
            }
            .buttonStyle(.plain)
            .help(CNL10n.string("关闭桌面遥测胶囊"))
            .accessibilityLabel(CNL10n.string("关闭桌面遥测胶囊"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background {
            Capsule()
                .fill(
                    isDark
                        ? Color(red: 0.055, green: 0.067, blue: 0.098).opacity(0.94)
                        : Color(red: 0.992, green: 0.988, blue: 0.980).opacity(0.96)
                )
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    CNTheme.thinFilmRimGradient(isDark: isDark, angleOffset: animates ? 18 : 0),
                    lineWidth: isDark ? 1.15 : 1.25
                )
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.55) : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.16),
            radius: 12,
            y: 4
        )
        .padding(8)
        .background {
            ThermalHostProbe { visible, occlusion in
                let state = SurfaceVisibilityState.floatingCapsule(
                    windowVisible: visible, occlusionVisible: occlusion
                )
                guard state != visibility else { return }
                visibility = state
                if state == .visibleUnoccluded { liveSample = store.nativeMonitorSample }
                onVisibilityChange(state)
            }
        }
        .onReceive(store.nativeMonitorSamplePublisher) { sample in
            if visibility == .visibleUnoccluded { liveSample = sample }
        }
    }

    private var dividerBar: some View {
        Rectangle()
            .fill(CNTheme.divider)
            .frame(width: 0.75, height: 20)
    }

    private func metricChip(labelKey: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(CNL10n.string(labelKey))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
        }
    }
}

/// Compact Pro tactical strip displayed right beneath `ThermalMenuBarPill` in the menu bar popover.
struct ProMenuBarTacticalStrip: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let onClosePopover: () -> Void

    private var isUnlocked: Bool {
        store.proLicenseOverview.isProUnlocked
    }

    var body: some View {
        if isUnlocked {
            unlockedStrip
        } else {
            unlicensedStrip
        }
    }

    private var unlicensedStrip: some View {
        let reclaimable = store.estimatedProMenuBarReclaimBytes
        return Button {
            onClosePopover()
            store.openProCockpit(section: .turboAndTelemetry)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "bolt.shield")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(CNL10n.string("Pro 工作台 · 先预演再执行"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(
                        reclaimable > 0
                            ? CNL10n.format("本机预估可腾退 %@ · 查看性能与温控预演", CleanNestFormatting.memoryBytes(reclaimable))
                            : CNL10n.string("查看可用功能 · 性能与温控 · 模型空间")
                    )
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("PRO")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CNTheme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(CNTheme.accent.opacity(0.14), in: Capsule())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background(
                CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.65 : 0.72),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(CNTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.18), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    private var unlockedStrip: some View {
        HStack(spacing: 7) {
            Button {
                onClosePopover()
                store.openProCockpit(section: .turboAndTelemetry)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(CNTheme.accent)
                    Text("LLM Turbo")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(CNTheme.accent.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                store.setProFloatingHUDEnabled(!store.proFloatingHUDEnabled)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.proFloatingHUDEnabled ? "capsule.fill" : "capsule")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(store.proFloatingHUDEnabled ? CNTheme.success : .secondary)
                    Text(CNL10n.string("遥测胶囊"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(store.proFloatingHUDEnabled ? .primary : .secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    (store.proFloatingHUDEnabled ? CNTheme.success.opacity(0.15) : CNTheme.surfaceSubtle.opacity(0.7)),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                onClosePopover()
                store.openProCockpit()
            } label: {
                HStack(spacing: 3) {
                    Text(CNL10n.string("Pro 工作台"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CNTheme.accent)
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(CNTheme.accent)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.58 : 0.68),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(CNTheme.hairline, lineWidth: 0.7)
        )
    }
}

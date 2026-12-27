import AppKit
import Combine
import SwiftUI
import CleanNestCore

@MainActor
final class LocalModelMenuBarController: NSObject, NSPopoverDelegate {
    private struct RenderSignature: Equatable {
        let topValue: String
        let phase: LocalModelRuntimePhase
        let description: String
        let isDarkBar: Bool
    }

    private weak var store: AppStore?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()
    private let popover = NSPopover()
    private var lastRenderSignature: RenderSignature?

    func connect(store: AppStore) {
        guard self.store !== store else { return }
        self.store = store
        cancellables.removeAll()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 380, height: 306)
        popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: store.effectiveVisualSkin)

        store.$appearancePreference
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] pref in
                guard let self, let store else { return }
                self.popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: pref, skin: store.effectiveVisualSkin)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest4(
            store.$preferredVisualSkin,
            store.$isCosmicPreviewActive,
            store.$proLicenseOverview,
            store.$forcedVisualSkinOverride
        )
        .receive(on: RunLoop.main)
        .sink { [weak self, weak store] _, _, _, _ in
            guard let self, let store else { return }
            self.popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: store.effectiveVisualSkin)
        }
        .store(in: &cancellables)

        Publishers.CombineLatest4(
            store.$localModelRuntimeSnapshot,
            store.$localModelDiscoveryPhase,
            store.$localModelMenuBarEnabled,
            store.$menuBarConfiguration
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] snapshot, phase, enabled, menuBarConfig in
            self?.update(
                snapshot: snapshot,
                phase: phase,
                enabled: enabled,
                autoHideIdle: menuBarConfig.autoHideIdleMetrics
            )
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .cleanNestSystemUIReloaded)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.popover.performClose(nil)
                self.lastRenderSignature = nil
                self.statusItem?.isVisible = true
                self.update(
                    snapshot: store.localModelRuntimeSnapshot,
                    phase: store.localModelDiscoveryPhase,
                    enabled: store.localModelMenuBarEnabled,
                    autoHideIdle: store.menuBarConfiguration.autoHideIdleMetrics
                )
            }
            .store(in: &cancellables)
    }

    private func update(
        snapshot: LocalModelRuntimeSnapshot,
        phase: LocalModelRuntimePhase,
        enabled: Bool,
        autoHideIdle: Bool
    ) {
        let isIdlePhase = (phase == .stopped || phase == .unknown)
        guard enabled, !(autoHideIdle && isIdlePhase) else {
            removeStatusItem()
            return
        }
        let item = statusItem ?? makeStatusItem()
        guard let button = item.button else { return }
        let topValue: String
        switch phase {
        case .runningHealthy:
            topValue = String(max(1, snapshot.healthyInstances.count))
        case .runningUnverified: topValue = "!"
        case .failed: topValue = "×"
        case .discovering: topValue = "…"
        case .unknown, .stopped: topValue = "—"
        }
        let description = statusDescription(snapshot: snapshot, phase: phase)
        let isDarkBar = button.effectiveAppearance.bestMatch(
            from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]
        ).map { $0 == .darkAqua || $0 == .vibrantDark } ?? true
        let signature = RenderSignature(
            topValue: topValue,
            phase: phase,
            description: description,
            isDarkBar: isDarkBar
        )
        guard signature != lastRenderSignature || button.image == nil else { return }
        lastRenderSignature = signature

        let image = statusImage(topValue: topValue, phase: phase, isDarkBar: isDarkBar)
        item.length = image.size.width + 2
        button.title = ""
        button.imagePosition = .imageOnly
        button.image = image
        button.target = self
        button.action = #selector(statusItemPressed(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = CNL10n.string("本地模型") + " · " + CNL10n.string(description)
        button.setAccessibilityLabel(CNL10n.string("本地模型") + CNL10n.string("，") + CNL10n.string(description))
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "CleanNest.LocalModelRuntime"
        statusItem = item
        return item
    }

    private func removeStatusItem() {
        lastRenderSignature = nil
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
        popover.performClose(nil)
        popover.contentViewController = nil
    }

    func popoverDidClose(_ notification: Notification) {
        store?.modelPopoverVisible = false
        popover.contentViewController = nil
    }

    @objc private func statusItemPressed(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            presentContextMenu(from: sender)
            return
        }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let store else { return }
        let hasRuntime = store.localModelRuntimeSnapshot.primaryInstance != nil
        popover.contentSize = NSSize(width: 380, height: hasRuntime ? 306 : 216)
        popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: store.effectiveVisualSkin)
        popover.contentViewController = NSHostingController(
            rootView: LocalModelMenuBarPopoverHost(store: store)
        )
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        store.modelPopoverVisible = popover.isShown
        popover.contentViewController?.view.window?.makeKey()
    }

    private func presentContextMenu(from sender: NSStatusBarButton) {
        guard let store else { return }
        let menu = NSMenu()
        let autoHideItem = NSMenuItem(
            title: CNL10n.string("未运行模型时自动隐藏"),
            action: #selector(toggleIdleAutoHide),
            keyEquivalent: ""
        )
        autoHideItem.target = self
        autoHideItem.state = store.menuBarConfiguration.autoHideIdleMetrics ? .on : .off
        menu.addItem(autoHideItem)

        let refreshItem = NSMenuItem(
            title: CNL10n.string("重新扫描本地模型"),
            action: #selector(refreshLocalModelsNow),
            keyEquivalent: ""
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())
        let openItem = NSMenuItem(
            title: CNL10n.string("打开模型运行中心"),
            action: #selector(openModelsWorkspace),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func toggleIdleAutoHide() {
        guard let store else { return }
        store.setMenuBarAutoHideIdleMetrics(!store.menuBarConfiguration.autoHideIdleMetrics)
    }

    @objc private func refreshLocalModelsNow() {
        guard let store else { return }
        Task { await store.refreshLocalModelRuntimes(force: true) }
    }

    @objc private func openModelsWorkspace() {
        popover.performClose(nil)
        store?.showMainWindow(selection: .models)
    }

    private func statusImage(topValue: String, phase: LocalModelRuntimePhase, isDarkBar: Bool) -> NSImage {
        let size = NSSize(width: 36, height: 22)
        let usesTemplate = phase == .stopped || phase == .unknown
        let image = NSImage(size: size, flipped: false) { rect in
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let primaryColor = usesTemplate
                ? NSColor.black
                : (isDarkBar ? NSColor.white : NSColor.black.withAlphaComponent(0.88))
            let secondaryColor = primaryColor.withAlphaComponent(0.56)
            let stateColor = usesTemplate ? primaryColor.withAlphaComponent(0.72) : phase.nsColor

            let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .semibold)
            let valueAttributes: [NSAttributedString.Key: Any] = [
                .font: valueFont,
                .foregroundColor: primaryColor
            ]
            let valueSize = (topValue as NSString).size(withAttributes: valueAttributes)
            let dotSize: CGFloat = 4.6
            let dotGap: CGFloat = 3.2
            let groupWidth = dotSize + dotGap + valueSize.width
            let groupOriginX = max(2, floor((rect.width - groupWidth) / 2 * 2) / 2)
            let textOriginY: CGFloat = 9.6
            let dotOriginY = textOriginY + (valueSize.height - dotSize) / 2 - 0.3

            let dot = NSBezierPath(
                ovalIn: NSRect(x: groupOriginX, y: dotOriginY, width: dotSize, height: dotSize)
            )
            stateColor.setFill()
            dot.fill()

            (topValue as NSString).draw(
                at: NSPoint(x: groupOriginX + dotSize + dotGap, y: textOriginY),
                withAttributes: valueAttributes
            )

            ("MODEL" as NSString).draw(
                in: NSRect(x: 0, y: 1.4, width: rect.width, height: 8.5),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 6.3, weight: .semibold),
                    .foregroundColor: secondaryColor,
                    .paragraphStyle: paragraph,
                    .kern: 0.30
                ]
            )
            return true
        }
        image.isTemplate = usesTemplate
        return image
    }

    private func statusDescription(
        snapshot: LocalModelRuntimeSnapshot,
        phase: LocalModelRuntimePhase
    ) -> String {
        switch phase {
        case .runningHealthy:
            let runtime = snapshot.primaryInstance
            return CNL10n.format("%@ 正在运行，%@", String(describing: runtime?.platform.displayName ?? "模型服务"), String(describing: runtime?.primaryModelID ?? "短 ID 已确认"))
        case .runningUnverified: return "发现进程或端口，模型身份尚未确认"
        case .failed: return "发现失败，可打开详情重试"
        case .discovering: return "正在检查进程、端口与模型 API"
        case .unknown: return "尚未检查"
        case .stopped: return "当前没有模型在运行"
        }
    }
}

private struct LocalModelMenuBarPopoverHost: View {
    @ObservedObject var store: AppStore

    var body: some View {
        LocalModelMenuBarPopover()
            .environmentObject(store)
            .environment(\.cnVisualSkin, store.effectiveVisualSkin)
            .tint(store.effectiveVisualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : nil)
            // The Cosmic Sovereign skin is a warm-obsidian dark surface; never pair it with light ink.
            .preferredColorScheme(CNSurfaceTokens.resolvedColorScheme(for: store.appearancePreference, skin: store.effectiveVisualSkin))
            // Re-identify the popover root on skin change so every cached token re-resolves instantly.
            .id(store.effectiveVisualSkin)
    }
}

struct LocalModelMenuBarPopover: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var rawColorScheme

    private var colorScheme: ColorScheme {
        CNSurfaceTokens.resolvedEffectiveColorScheme(rawColorScheme, skin: visualSkin)
    }

    private var runtime: LocalModelRuntimeInstance? {
        store.localModelRuntimeSnapshot.primaryInstance
    }

    private var isCosmic: Bool { visualSkin == .cosmic }

    private var tint: Color {
        switch store.localModelDiscoveryPhase {
        case .runningHealthy:
            return isCosmic ? CNTheme.accent(for: .cosmic) : CNSurfaceTokens.auroraEmerald(for: colorScheme)
        case .runningUnverified: return CNTheme.warning
        case .failed: return CNSurfaceTokens.danger(for: colorScheme)
        case .discovering:
            return isCosmic ? CNTheme.accentSecondary(for: .cosmic) : CNSurfaceTokens.auroraIce(for: colorScheme)
        case .unknown, .stopped: return CNSurfaceTokens.secondaryInk(for: colorScheme)
        }
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        let isClassic = (visualSkin == .classic)
        let isHealthy = store.localModelDiscoveryPhase == .runningHealthy

        ZStack {
            CNSurfaceTokens.resolvedSceneBase(for: colorScheme, skin: visualSkin)
            if isCosmic {
                // Opaque warm-obsidian backplate: colorful desktop wallpapers can no longer tint the card green,
                // and only a faint copper key-light remains (zero cool cyan / emerald wash).
                CNSurfaceTokens.cosmicObsidianGlass.opacity(0.97)
                RadialGradient(
                    colors: [
                        CNSurfaceTokens.cosmicAmberGold.opacity(0.11),
                        CNSurfaceTokens.cosmicCopperGlow.opacity(0.05),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.14, y: 0.0),
                    startRadius: 8,
                    endRadius: 250
                )
                CNStarshipCornerReticles(
                    colorScheme: colorScheme,
                    armLength: 8.5,
                    inset: 7,
                    lineWidth: 1.1
                )
            } else if !isClassic {
                if isDark {
                    RadialGradient(
                        colors: [
                            tint.opacity(0.20),
                            CNSurfaceTokens.auroraIce(for: .dark).opacity(0.10),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.14, y: 0.0),
                        startRadius: 8,
                        endRadius: 250
                    )
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraIndigo(for: .dark).opacity(0.13),
                            CNSurfaceTokens.auroraAmber(for: .dark).opacity(0.05),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.88, y: 0.12),
                        startRadius: 6,
                        endRadius: 190
                    )
                } else {
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraEmerald(for: .light).opacity(0.12),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.14, y: 0.0),
                        startRadius: 8,
                        endRadius: 230
                    )
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraIce(for: .light).opacity(0.13),
                            CNSurfaceTokens.auroraAmber(for: .light).opacity(0.06),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.86, y: 0.10),
                        startRadius: 8,
                        endRadius: 210
                    )
                }
                CNStarshipCornerReticles(
                    colorScheme: colorScheme,
                    armLength: 8.5,
                    inset: 7,
                    lineWidth: 1.1
                )
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(tint.opacity(isDark ? 0.18 : 0.12))
                            .frame(width: 34, height: 34)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(tint.opacity(isDark ? 0.34 : 0.22), lineWidth: 0.8)
                            )
                        Image(systemName: "rectangle.stack.badge.play")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地模型运行中心")
                            .font(.system(size: 14, weight: .semibold))
                            .tracking(-0.2)
                            .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                        Text(store.localModelRuntimeStatusTitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    }
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(tint.opacity(isDark ? 0.34 : 0.22))
                            .frame(width: 14, height: 14)
                            .blur(radius: 2.5)
                        Circle()
                            .fill(tint)
                            .frame(width: 7, height: 7)
                    }
                    .accessibilityLabel(store.localModelRuntimeStatusTitle)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                CNOpticalDivider()

                VStack(alignment: .leading, spacing: 12) {
                    if let runtime {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(runtime.primaryModelID ?? CNL10n.string("本机模型服务运行中"))
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .tracking(-0.25)
                                .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                                .lineLimit(2)
                                .textSelection(.enabled)

                            // Slender aurora status energy ribbon
                            GeometryReader { barGeo in
                                let memBytes = runtime.engineMemoryBytes ?? runtime.process?.physicalFootprintBytes ?? 0
                                let totalMem = max(Int64(1), Int64(ProcessInfo.processInfo.physicalMemory))
                                let ratio = memBytes > 0 ? min(1.0, max(0.18, Double(memBytes) / Double(totalMem) * 2.2)) : 0.42
                                let fillW = max(16, barGeo.size.width * CGFloat(ratio))
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.06))
                                        .frame(height: 3.5)
                                    Capsule()
                                        .fill(
                                            isClassic
                                                ? LinearGradient(
                                                    colors: [isHealthy ? CNSurfaceTokens.classicPrimaryAccent(for: colorScheme) : tint],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                                : (isHealthy
                                                    ? CNSurfaceTokens.scanGradient(for: colorScheme)
                                                    : LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .leading, endPoint: .trailing))
                                        )
                                        .frame(width: fillW, height: 3.5)
                                }
                            }
                            .frame(height: 4)
                        }

                        HStack(spacing: 8) {
                            compactFact(
                                title: "平台",
                                value: runtime.platform.shortName,
                                symbol: "server.rack"
                            )
                            compactFact(
                                title: "地址",
                                value: runtime.primaryAddress ?? "—",
                                symbol: "network"
                            )
                        }

                        HStack(spacing: 8) {
                            compactFact(
                                title: "进程",
                                value: runtime.process.map { "PID \($0.pid)" } ?? CNL10n.string("未关联"),
                                symbol: "gearshape.2"
                            )
                            compactFact(
                                title: runtime.supervisor == nil ? "暴露" : "守护",
                                value: runtime.supervisor.map {
                                    $0.isDisabled ? CNL10n.string("已停用") : ($0.keepAlive ? "KeepAlive" : "launchd")
                                } ?? runtime.exposure.displayName,
                                symbol: runtime.supervisor == nil
                                    ? (runtime.exposure == .localNetwork ? "exclamationmark.shield" : "lock.shield")
                                    : "arrow.triangle.2.circlepath"
                            )
                        }

                        Text(CNL10n.string(runtime.diagnostic))
                            .font(.system(size: 11))
                            .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if runtime.exposure == .localNetwork {
                            Label("该服务可能被局域网访问", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CNTheme.warning)
                        }
                    } else {
                        Text("未发现正在运行的本机模型服务")
                            .font(.system(size: 15, weight: .semibold))
                            .tracking(-0.2)
                            .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                        Text("仅在启动 oMLX、Ollama、LM Studio 或 MLX-LM 后显示端口、进程与客户端连接。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Spacer(minLength: 0)

                CNOpticalDivider()

                HStack(spacing: 8) {
                    Button {
                        store.showMainWindow(selection: .models)
                    } label: {
                        Label("打开本地模型", systemImage: "rectangle.stack.badge.play")
                    }
                    .cnPrimaryAuroraButton(size: .small)

                    Spacer()

                    if runtime?.canStopDirectly == true {
                        Button(role: .destructive) {
                            Task { await store.stopOwnedLocalModelRuntime() }
                        } label: {
                            Label("停止", systemImage: "stop.fill")
                        }
                        .cnDestructiveGlassButton(size: .small)
                        .disabled(store.localAIServiceState.isBusy)
                    } else if runtime?.supervisor?.canDisableAndStop == true {
                        Button {
                            store.showMainWindow(selection: .models)
                        } label: {
                            Label("停用守护", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .cnDestructiveGlassButton(size: .small)
                        .help("打开本地模型，查看自动重启风险并停用精确守护服务")
                    } else if runtime?.supervisor?.canEnable == true {
                        Button {
                            store.showMainWindow(selection: .models)
                        } label: {
                            Label("重新启用…", systemImage: "play.circle")
                        }
                        .cnSecondaryGlassButton(size: .small)
                    } else if runtime?.canRequestExternalStop == true {
                        Button {
                            store.showMainWindow(selection: .models)
                        } label: {
                            Label("管理/关闭…", systemImage: "exclamationmark.shield")
                        }
                        .cnDestructiveGlassButton(size: .small)
                        .help("打开本地模型，查看风险并确认关闭外部服务")
                    } else if store.localModelRuntimeSnapshot.healthyInstances.isEmpty,
                              store.configuredLocalModelCanStart {
                        Button {
                            Task { await store.startConfiguredLocalModelRuntime() }
                        } label: {
                            Label("启动", systemImage: "play.fill")
                        }
                        .cnSecondaryGlassButton(size: .small)
                        .disabled(store.localAIServiceState.isBusy)
                    } else {
                        Button {
                            Task { await store.refreshLocalModelRuntimes() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .cnGhostPillButton(iconOnly: true, size: .small)
                        .accessibilityLabel("重新发现本地模型")
                        .disabled(store.localModelDiscoveryIsRunning)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .monospacedDigit()
        .frame(width: 380, height: runtime == nil ? 216 : 306)
    }

    private func compactFact(title: String, value: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isCosmic ? CNTheme.accent(for: .cosmic) : CNSurfaceTokens.auroraIce(for: colorScheme))
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.innerBlockRadius, showsShadow: false)
        .accessibilityElement(children: .combine)
    }
}

private extension LocalModelRuntimePhase {
    var nsColor: NSColor {
        switch self {
        case .runningHealthy: return .systemGreen
        case .runningUnverified: return .systemOrange
        case .failed: return .systemRed
        case .discovering: return .systemCyan
        case .unknown, .stopped: return .secondaryLabelColor
        }
    }
}

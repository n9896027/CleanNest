import AppKit
import Combine
import CoreGraphics
import SwiftUI
import CleanNestCore

enum DesktopWidgetCardKind: String, CaseIterable, Identifiable {
    case memoryAndModels
    case spaceAndWorkspace
    case runtimeGuard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .memoryAndModels: return "AI 内存与模型卡"
        case .spaceAndWorkspace: return "空间与工作区卡"
        case .runtimeGuard: return "运行守卫卡"
        }
    }

    var symbol: String {
        switch self {
        case .memoryAndModels: return "memorychip"
        case .spaceAndWorkspace: return "internaldrive"
        case .runtimeGuard: return "shield.lefthalf.filled"
        }
    }

    var tint: Color {
        switch self {
        case .memoryAndModels: return CNTheme.cyan
        case .spaceAndWorkspace: return CNTheme.mint
        case .runtimeGuard: return CNTheme.violet
        }
    }

    var defaultDestination: SidebarItem {
        switch self {
        case .memoryAndModels: return .overview
        case .spaceAndWorkspace: return .cleanup
        case .runtimeGuard: return .runtimeProcesses
        }
    }

    var panelSize: NSSize {
        switch self {
        case .memoryAndModels: return NSSize(width: 300, height: 158)
        case .spaceAndWorkspace: return NSSize(width: 300, height: 138)
        case .runtimeGuard: return NSSize(width: 300, height: 146)
        }
    }

    var defaultsOriginKey: String {
        "desktopWidgetOrigin.\(rawValue)"
    }
}

private final class DesktopWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DesktopWidgetHUDController: NSObject, NSWindowDelegate {
    private weak var store: AppStore?
    private var panels: [DesktopWidgetCardKind: DesktopWidgetPanel] = [:]
    private var hoveredCards = Set<DesktopWidgetCardKind>()
    private var cancellables = Set<AnyCancellable>()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var isRestoringFrames = false
    private var hasRequestedInitialHUDRefresh = false

    func connect(store: AppStore) {
        guard self.store !== store else { return }
        disconnect()
        self.store = store

        let visibilityStream = Publishers.CombineLatest4(
            store.$desktopWidgetsEnabled,
            store.$desktopWidgetShowMemoryCard,
            store.$desktopWidgetShowStorageCard,
            store.$desktopWidgetShowGuardCard
        )
        let behaviorStream = Publishers.CombineLatest(
            store.$desktopWidgetAutoDimWhenCovered,
            store.$desktopWidgetLockPosition
        )

        Publishers.CombineLatest(visibilityStream, behaviorStream)
            .receive(on: RunLoop.main)
            .sink { [weak self] visibility, behavior in
                self?.syncPanels(
                    enabled: visibility.0,
                    showMemory: visibility.1,
                    showStorage: visibility.2,
                    showGuard: visibility.3,
                    autoDim: behavior.0,
                    locked: behavior.1
                )
            }
            .store(in: &cancellables)

        store.$desktopWidgetPositionResetToken
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.resetCardPositions()
            }
            .store(in: &cancellables)

        registerEnvironmentObservers()
    }

    func disconnect() {
        cancellables.removeAll()
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        let appCenter = NotificationCenter.default
        for observer in appObservers {
            appCenter.removeObserver(observer)
        }
        appObservers.removeAll()

        closeAllPanels()
        hasRequestedInitialHUDRefresh = false
        store = nil
    }

    private func registerEnvironmentObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let wsNames: [NSNotification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in wsNames {
            let token = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updatePanelOpacity(animated: true)
                }
            }
            workspaceObservers.append(token)
        }

        let appCenter = NotificationCenter.default
        let appOpacityNames: [NSNotification.Name] = [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
            NSWindow.didMoveNotification,
            NSWindow.didResizeNotification,
            NSWindow.willCloseNotification
        ]
        for name in appOpacityNames {
            let token = appCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updatePanelOpacity(animated: true)
                }
            }
            appObservers.append(token)
        }

        let screenToken = appCenter.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clampAllPanelsToVisibleScreen()
            }
        }
        appObservers.append(screenToken)
    }

    private func syncPanels(
        enabled: Bool,
        showMemory: Bool,
        showStorage: Bool,
        showGuard: Bool,
        autoDim: Bool,
        locked: Bool
    ) {
        guard enabled, let store else {
            hasRequestedInitialHUDRefresh = false
            closeAllPanels()
            return
        }

        if !hasRequestedInitialHUDRefresh && !store.demoMode {
            hasRequestedInitialHUDRefresh = true
            Task { @MainActor [weak store] in
                await store?.ensureWidgetSnapshotReadyForHUD()
            }
        }

        let activeKinds: [DesktopWidgetCardKind] = [
            showMemory ? .memoryAndModels : nil,
            showStorage ? .spaceAndWorkspace : nil,
            showGuard ? .runtimeGuard : nil
        ].compactMap { $0 }
        let activeSet = Set(activeKinds)

        for kind in Array(panels.keys) where !activeSet.contains(kind) {
            removePanel(for: kind)
        }

        for (index, kind) in activeKinds.enumerated() {
            let panel = panels[kind] ?? makePanel(for: kind, stackIndex: index, store: store)
            panel.isMovableByWindowBackground = !locked
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        }

        _ = autoDim
        updatePanelOpacity(animated: false)
    }

    private func makePanel(
        for kind: DesktopWidgetCardKind,
        stackIndex: Int,
        store: AppStore
    ) -> DesktopWidgetPanel {
        let size = kind.panelSize
        let origin = resolvedOrigin(for: kind, stackIndex: stackIndex, size: size)
        let frame = NSRect(origin: origin, size: size)

        let panel = DesktopWidgetPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = !store.desktopWidgetLockPosition
        panel.delegate = self

        let rootView = DesktopWidgetHUDCardView(
            kind: kind,
            onHoverChanged: { [weak self] hovered in
                self?.setHovered(hovered, for: kind)
            },
            onOpenDestination: { [weak store] destination in
                store?.showMainWindow(selection: destination)
            },
            onHideCard: { [weak store] in
                store?.setDesktopWidgetCardEnabled(kind, enabled: false)
            }
        )
        .environmentObject(store)

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        panels[kind] = panel
        return panel
    }

    private func removePanel(for kind: DesktopWidgetCardKind) {
        hoveredCards.remove(kind)
        guard let panel = panels.removeValue(forKey: kind) else { return }
        panel.delegate = nil
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    private func closeAllPanels() {
        for kind in Array(panels.keys) {
            removePanel(for: kind)
        }
    }

    private func setHovered(_ hovered: Bool, for kind: DesktopWidgetCardKind) {
        if hovered {
            hoveredCards.insert(kind)
        } else {
            hoveredCards.remove(kind)
        }
        updatePanelOpacity(animated: true)
    }

    private func updatePanelOpacity(animated: Bool) {
        guard let store else { return }
        let autoDim = store.desktopWidgetAutoDimWhenCovered
        let frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let isDesktopFrontmost = frontmostBundleID == "com.apple.finder" || frontmostBundleID == "com.apple.dock"
        let isCleanNestFrontmost = ownBundleID != nil && frontmostBundleID == ownBundleID
        let visibleCleanNestFrames: [NSRect] = NSApp.windows
            .filter { !($0 is NSPanel) && $0.isVisible && !$0.isMiniaturized }
            .map(\.frame)

        for (kind, panel) in panels {
            let targetAlpha: CGFloat
            if !autoDim || hoveredCards.contains(kind) || isDesktopFrontmost {
                targetAlpha = 1.0
            } else if isCleanNestFrontmost {
                let coveredByCleanNest = visibleCleanNestFrames.contains { $0.intersects(panel.frame) }
                targetAlpha = coveredByCleanNest ? 0.42 : 1.0
            } else {
                targetAlpha = 0.42
            }

            if abs(panel.alphaValue - targetAlpha) < 0.01 {
                continue
            }
            if animated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.18
                    context.allowsImplicitAnimation = true
                    panel.animator().alphaValue = targetAlpha
                }
            } else {
                panel.alphaValue = targetAlpha
            }
        }
    }

    private func resetCardPositions() {
        guard let store else { return }
        if !store.demoMode {
            for kind in DesktopWidgetCardKind.allCases {
                UserDefaults.standard.removeObject(forKey: kind.defaultsOriginKey)
            }
        }
        isRestoringFrames = true
        defer { isRestoringFrames = false }

        let orderedKinds = DesktopWidgetCardKind.allCases.filter { panels[$0] != nil }
        for (index, kind) in orderedKinds.enumerated() {
            guard let panel = panels[kind] else { continue }
            let origin = defaultOrigin(for: kind, stackIndex: index, size: kind.panelSize)
            panel.setFrameOrigin(origin)
        }
    }

    private func clampAllPanelsToVisibleScreen() {
        isRestoringFrames = true
        defer { isRestoringFrames = false }
        for (_, panel) in panels {
            let clamped = clampedOrigin(panel.frame.origin, size: panel.frame.size)
            if clamped != panel.frame.origin {
                panel.setFrameOrigin(clamped)
            }
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard !isRestoringFrames,
              let store,
              !store.demoMode,
              let movedPanel = notification.object as? DesktopWidgetPanel,
              let kind = panels.first(where: { $0.value === movedPanel })?.key else {
            return
        }
        let origin = movedPanel.frame.origin
        guard origin.x.isFinite, origin.y.isFinite else { return }
        let encoded: [Double] = [Double(origin.x), Double(origin.y)]
        UserDefaults.standard.set(encoded, forKey: kind.defaultsOriginKey)
    }

    private func resolvedOrigin(
        for kind: DesktopWidgetCardKind,
        stackIndex: Int,
        size: NSSize
    ) -> NSPoint {
        if let store,
           !store.demoMode,
           let saved = UserDefaults.standard.array(forKey: kind.defaultsOriginKey) as? [Double],
           saved.count == 2,
           saved[0].isFinite,
           saved[1].isFinite {
            return clampedOrigin(NSPoint(x: saved[0], y: saved[1]), size: size)
        }
        return defaultOrigin(for: kind, stackIndex: stackIndex, size: size)
    }

    private func defaultOrigin(
        for kind: DesktopWidgetCardKind,
        stackIndex: Int,
        size: NSSize
    ) -> NSPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 20
        let verticalGap: CGFloat = 12
        var accumulatedHeight: CGFloat = 0
        for previous in DesktopWidgetCardKind.allCases.prefix(stackIndex) {
            accumulatedHeight += previous.panelSize.height + verticalGap
        }
        let x = visible.maxX - size.width - margin
        let y = visible.maxY - size.height - margin - accumulatedHeight
        return clampedOrigin(NSPoint(x: x, y: y), size: size)
    }

    private func clampedOrigin(_ raw: NSPoint, size: NSSize) -> NSPoint {
        let screens = NSScreen.screens
        let matchingScreen = screens.first { screen in
            let rect = NSRect(origin: raw, size: size)
            return screen.visibleFrame.intersects(rect)
        } ?? NSScreen.main ?? screens.first
        let visible = matchingScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let safeWidth = max(1, size.width)
        let safeHeight = max(1, size.height)
        let minX = visible.minX + 8
        let maxX = max(minX, visible.maxX - safeWidth - 8)
        let minY = visible.minY + 8
        let maxY = max(minY, visible.maxY - safeHeight - 8)
        let clampedX = min(maxX, max(minX, raw.x.isFinite ? raw.x : maxX))
        let clampedY = min(maxY, max(minY, raw.y.isFinite ? raw.y : maxY))
        return NSPoint(x: clampedX, y: clampedY)
    }
}

private struct DesktopWidgetHUDCardView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    let kind: DesktopWidgetCardKind
    let onHoverChanged: (Bool) -> Void
    let onOpenDestination: (SidebarItem) -> Void
    let onHideCard: () -> Void

    private var snapshot: CleanNestWidgetSnapshot {
        store.currentWidgetPreviewSnapshot()
    }

    private var readableSuccessTint: Color {
        colorScheme == .dark
            ? Color(red: 0.36, green: 0.88, blue: 0.64)
            : Color(red: 0.08, green: 0.48, blue: 0.31)
    }

    private var readableWarningTint: Color {
        colorScheme == .dark
            ? Color(red: 0.98, green: 0.75, blue: 0.28)
            : Color(red: 0.68, green: 0.40, blue: 0.02)
    }

    private var readableMintTint: Color {
        colorScheme == .dark
            ? Color(red: 0.34, green: 0.88, blue: 0.72)
            : Color(red: 0.07, green: 0.48, blue: 0.36)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            cardHeader
            cardContent
            Spacer(minLength: 0)
            cardFooter
        }
        .padding(14)
        .frame(width: kind.panelSize.width, height: kind.panelSize.height, alignment: .topLeading)
        .background {
            ZStack {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor))
                } else {
                    CNVisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor).opacity(colorScheme == .dark ? 0.34 : 0.28))
                }
                LinearGradient(
                    colors: [
                        kind.tint.opacity(colorScheme == .dark ? 0.14 : 0.08),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    isHovering
                        ? kind.tint.opacity(0.45)
                        : Color.white.opacity(colorScheme == .dark ? 0.16 : 0.32),
                    lineWidth: 0.85
                )
        )
        .onHover { hovering in
            isHovering = hovering
            onHoverChanged(hovering)
        }
        .contextMenu {
            Button(CNL10n.string("打开对应工作台")) {
                onOpenDestination(kind.defaultDestination)
            }
            Button(CNL10n.string(store.desktopWidgetLockPosition ? "解锁桌面卡片位置" : "锁定桌面卡片位置")) {
                store.setDesktopWidgetLockPosition(!store.desktopWidgetLockPosition)
            }
            Button(CNL10n.string("立即刷新快照")) {
                Task { await store.refreshWidgetSnapshotNow() }
            }
            Divider()
            Button(CNL10n.string("隐藏此卡片")) {
                onHideCard()
            }
            Button(CNL10n.string("桌面小组件设置…")) {
                onOpenDestination(.desktopWidgets)
            }
        }
    }

    private var cardHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: kind.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(kind.tint)
                .frame(width: 22, height: 22)
                .background(kind.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            Text(CNL10n.string(kind.title))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                store.setDesktopWidgetLockPosition(!store.desktopWidgetLockPosition)
            } label: {
                Image(systemName: store.desktopWidgetLockPosition ? "lock.fill" : "lock.open")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(store.desktopWidgetLockPosition ? kind.tint : .secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(CNL10n.string(store.desktopWidgetLockPosition ? "已锁定位置（点击解锁拖动）" : "可拖动位置（点击锁定）"))
            .accessibilityLabel(CNL10n.string(store.desktopWidgetLockPosition ? "解锁桌面卡片位置" : "锁定桌面卡片位置"))

            Button {
                onOpenDestination(kind.defaultDestination)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(CNL10n.string("打开对应工作台"))
            .accessibilityLabel(CNL10n.string("打开对应工作台"))
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch kind {
        case .memoryAndModels:
            memoryCardBody
        case .spaceAndWorkspace:
            storageCardBody
        case .runtimeGuard:
            guardCardBody
        }
    }

    private var memoryCardBody: some View {
        let mem = snapshot.memorySandbox
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(CleanNestFormatting.percent(mem.usedPercent))
                    .font(.system(size: 20, weight: .semibold))
                    .tracking(-0.4)
                    .monospacedDigit()
                Text(CNL10n.format("安全余量 %@", CleanNestFormatting.memoryBytes(snapshot.safeModelHeadroomBytes)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(mem.highestComfortableTier?.displayName ?? CNL10n.string("受限"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(mem.highestComfortableTier != nil ? readableSuccessTint : readableWarningTint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        (mem.highestComfortableTier != nil ? readableSuccessTint : readableWarningTint)
                            .opacity(colorScheme == .dark ? 0.22 : 0.16),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                (mem.highestComfortableTier != nil ? readableSuccessTint : readableWarningTint)
                                    .opacity(colorScheme == .dark ? 0.38 : 0.28),
                                lineWidth: 0.6
                            )
                    )
            }

            DesktopWidgetMemoryBar(summary: mem)

            if snapshot.activeLocalModelNames.isEmpty {
                Text(CNL10n.string("当前未检出驻留本地模型"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Button {
                    onOpenDestination(.models)
                } label: {
                    Text(snapshot.activeLocalModelNames.joined(separator: " · "))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var storageCardBody: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(
                    snapshot.apfsAvailableBytes > 0
                        ? CleanNestFormatting.bytes(snapshot.apfsAvailableBytes)
                        : CNL10n.string("等待读取")
                )
                .font(.system(size: 21, weight: .semibold))
                .tracking(-0.4)
                .monospacedDigit()
                Spacer()
                Button {
                    onOpenDestination(.analyze)
                } label: {
                    Text(CNL10n.string("磁盘空间图"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(readableMintTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            readableMintTint.opacity(colorScheme == .dark ? 0.18 : 0.12),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .stroke(readableMintTint.opacity(colorScheme == .dark ? 0.34 : 0.24), lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
            }

            Text(CNL10n.format(
                "APFS 可用空间 · 待复核清理候选 %@",
                CleanNestFormatting.bytes(snapshot.reclaimableCandidateBytes)
            ))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
    }

    private var guardCardBody: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 14) {
                Button {
                    onOpenDestination(.runtimeProcesses)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(CNL10n.string("孤儿 MCP"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(snapshot.orphanMCPCount)")
                            .font(.system(size: 19, weight: .semibold))
                            .tracking(-0.35)
                            .monospacedDigit()
                            .foregroundStyle(snapshot.orphanMCPCount > 0 ? readableWarningTint : readableSuccessTint)
                    }
                }
                .buttonStyle(.plain)

                Divider().frame(height: 26)

                Button {
                    onOpenDestination(.portRadar)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(CNL10n.string("监听端口"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(snapshot.listeningPortCount)")
                            .font(.system(size: 19, weight: .semibold))
                            .tracking(-0.35)
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()
            }

            if let incident = snapshot.latestIncidentSummary {
                Text(CNL10n.format("最近黑匣子：%@", incident))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(readableWarningTint)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(CNL10n.string("最近黑匣子：暂无异常抓拍"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var cardFooter: some View {
        HStack(spacing: 6) {
            Text(CNL10n.format("更新于 %@", snapshot.generatedAt.formatted(date: .omitted, time: .shortened)))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
            Text(CNL10n.string("CleanNest · 只读"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

private struct DesktopWidgetMemoryBar: View {
    let summary: WidgetMemorySandboxSummary

    private struct Segment: Identifiable {
        let id: MemorySandboxBucketKind
        let width: CGFloat
    }

    var body: some View {
        GeometryReader { proxy in
            let totalWidth = proxy.size.width
            let segments = computeSegments(totalWidth: totalWidth)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.16))
                HStack(spacing: 1.5) {
                    ForEach(segments) { segment in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(segment.id.themeColor)
                            .frame(width: segment.width)
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    private func computeSegments(totalWidth: CGFloat) -> [Segment] {
        guard summary.totalPhysicalBytes > 0,
              totalWidth.isFinite,
              !totalWidth.isNaN,
              totalWidth >= 2 else {
            return []
        }
        let buckets: [(MemorySandboxBucketKind, Int64)] = [
            (.kernelWiredAndCompressed, summary.kernelWiredAndCompressedBytes),
            (.localModelRuntime, summary.localModelRuntimeBytes),
            (.agentAndMCPStack, summary.agentAndMCPBytes),
            (.containersAndVMs, summary.containersAndVMsBytes),
            (.generalApps, summary.generalAppsBytes)
        ]
        var result: [Segment] = []
        var consumed: CGFloat = 0
        for (kind, bytes) in buckets where bytes > 0 {
            let ratio = Double(bytes) / Double(summary.totalPhysicalBytes)
            guard ratio.isFinite, ratio > 0 else { continue }
            let rawWidth = totalWidth * CGFloat(min(1, ratio))
            guard rawWidth.isFinite, rawWidth >= 1.5 else { continue }
            let clamped = min(rawWidth, max(0, totalWidth - consumed))
            guard clamped >= 1.5 else { continue }
            result.append(Segment(id: kind, width: clamped))
            consumed += clamped
        }
        return result
    }
}

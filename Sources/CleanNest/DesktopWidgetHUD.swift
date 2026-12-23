import AppKit
import Combine
import CoreGraphics
import SwiftUI
import CleanNestCore

enum DesktopWidgetCardKind: String, CaseIterable, Identifiable {
    case memoryAndModels
    case spaceAndWorkspace
    case runtimeGuard

    /// Transparent outer padding around each HUD card so soft drop shadows and
    /// hover thin-film / mother-of-pearl rims never clip at the NSPanel edge.
    static let shadowOutset: CGFloat = 12
    static let cornerRadius: CGFloat = 22

    var id: String { rawValue }

    /// Full title used in Settings toggles.
    var title: String {
        switch self {
        case .memoryAndModels: return "AI 内存与模型卡"
        case .spaceAndWorkspace: return "空间与工作区卡"
        case .runtimeGuard: return "运行守卫卡"
        }
    }

    /// Concise macOS widget-style header title shown on the card itself.
    var headerTitle: String {
        switch self {
        case .memoryAndModels: return "AI 内存与模型"
        case .spaceAndWorkspace: return "可用空间与减负"
        case .runtimeGuard: return "运行守卫"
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
        case .runtimeGuard: return CNTheme.mint
        }
    }

    var defaultDestination: SidebarItem {
        switch self {
        case .memoryAndModels: return .overview
        case .spaceAndWorkspace: return .spaceAdvisor
        case .runtimeGuard: return .runtimeProcesses
        }
    }

    /// Visible squircle card size (aligned with macOS Sonoma/Sequoia desktop widget proportions).
    var cardSize: NSSize {
        switch self {
        case .memoryAndModels: return NSSize(width: 316, height: 158)
        case .spaceAndWorkspace: return NSSize(width: 316, height: 154)
        case .runtimeGuard: return NSSize(width: 316, height: 154)
        }
    }

    /// Backing NSPanel content size including transparent shadow margin on all 4 sides.
    var panelSize: NSSize {
        let inset = Self.shadowOutset * 2
        return NSSize(width: cardSize.width + inset, height: cardSize.height + inset)
    }

    var defaultsOriginKey: String {
        "desktopWidgetOrigin.\(rawValue)"
    }
}

// MARK: - Masked Wallpaper Blur Backdrop (Zero Rectangular Bleed)

/// Wraps `NSVisualEffectView` with `.behindWindow` blending and `.active` state,
/// strictly masked to a continuous squircle so `CABackdropLayer` never bleeds
/// sharp 90-degree corners on the desktop wallpaper.
struct CNHudFrostedBackdrop: NSViewRepresentable {
    let cornerRadius: CGFloat
    let isDark: Bool

    func makeNSView(context: Context) -> MaskedVisualEffectView {
        let view = MaskedVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = false
        view.configure(cornerRadius: cornerRadius, isDark: isDark)
        return view
    }

    func updateNSView(_ nsView: MaskedVisualEffectView, context: Context) {
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.configure(cornerRadius: cornerRadius, isDark: isDark)
    }

    final class MaskedVisualEffectView: NSVisualEffectView {
        private var currentRadius: CGFloat = 22

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.masksToBounds = true
            layer?.cornerCurve = .continuous
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func configure(cornerRadius: CGFloat, isDark: Bool) {
            let targetMaterial: NSVisualEffectView.Material = isDark ? .hudWindow : .popover
            if material != targetMaterial {
                material = targetMaterial
            }
            if abs(currentRadius - cornerRadius) > 0.1 || maskImage == nil {
                currentRadius = cornerRadius
                layer?.cornerRadius = cornerRadius
                layer?.cornerCurve = .continuous
                layer?.masksToBounds = true
                maskImage = Self.makeResizableMaskImage(radius: cornerRadius)
            }
        }

        private static func makeResizableMaskImage(radius: CGFloat) -> NSImage {
            let r = max(4, radius)
            let edge = r * 2 + 4
            let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
                NSColor.clear.setFill()
                rect.fill()
                let path = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
                NSColor.black.setFill()
                path.fill()
                return true
            }
            image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
            image.resizingMode = .stretch
            return image
        }
    }
}

// MARK: - Non-Activating Transparent Panel & Hit-Test Guarded Hosting View

private final class DesktopWidgetHostingView<Content: View>: NSHostingView<Content> {
    var hitInset: CGFloat = DesktopWidgetCardKind.shadowOutset

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let cardRect = bounds.insetBy(dx: hitInset, dy: hitInset)
        guard cardRect.contains(point) else {
            return nil
        }
        return super.hitTest(point)
    }
}

private final class DesktopWidgetPanel: NSPanel {
    var allowsCardDrag: Bool = true
    var resolveDraggedOrigin: ((NSPoint, NSSize, Bool) -> NSPoint)?
    var onDragStateChanged: ((Bool) -> Void)?

    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var isDraggingCard = false
    private let dragThreshold: CGFloat = 3.5

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if allowsCardDrag && !event.modifierFlags.contains(.control) {
                dragStartScreenPoint = NSEvent.mouseLocation
                dragStartWindowOrigin = frame.origin
                isDraggingCard = false
            } else {
                dragStartScreenPoint = nil
                dragStartWindowOrigin = nil
                isDraggingCard = false
            }
            super.sendEvent(event)

        case .leftMouseDragged:
            guard allowsCardDrag,
                  let startScreen = dragStartScreenPoint,
                  let startOrigin = dragStartWindowOrigin else {
                super.sendEvent(event)
                return
            }
            let currentScreen = NSEvent.mouseLocation
            let dx = currentScreen.x - startScreen.x
            let dy = currentScreen.y - startScreen.y

            if !isDraggingCard {
                guard hypot(dx, dy) >= dragThreshold else {
                    super.sendEvent(event)
                    return
                }
                isDraggingCard = true
                NSCursor.closedHand.push()
                onDragStateChanged?(true)
            }

            let rawOrigin = NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
            let disableSnap = event.modifierFlags.contains(.option)
            let nextOrigin = resolveDraggedOrigin?(rawOrigin, frame.size, !disableSnap) ?? rawOrigin
            setFrameOrigin(nextOrigin)

        case .leftMouseUp:
            let wasDragging = isDraggingCard
            dragStartScreenPoint = nil
            dragStartWindowOrigin = nil
            isDraggingCard = false

            if wasDragging {
                NSCursor.pop()
                onDragStateChanged?(false)
                // Send an out-of-bounds mouseUp so any pressed SwiftUI control cancels cleanly without firing its action.
                if let cancelEvent = NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: NSPoint(x: -10_000, y: -10_000),
                    modifierFlags: event.modifierFlags,
                    timestamp: event.timestamp,
                    windowNumber: windowNumber,
                    context: nil,
                    eventNumber: event.eventNumber,
                    clickCount: 0,
                    pressure: 0
                ) {
                    super.sendEvent(cancelEvent)
                }
            } else {
                super.sendEvent(event)
            }

        default:
            super.sendEvent(event)
        }
    }
}

// MARK: - Window-Server Occlusion Geometry Helper

enum DesktopWidgetOcclusionProbe {
    enum Refresh { case suspended, showUndimmed, sampleAndRecheck, sampleOnce }

    // Only layer-zero windows contribute to visibleNormalWindowRects. Our
    // desktop panels are below that layer, but moving a card changes its target.
    static func affectsCoverage(level: NSWindow.Level, isCard: Bool, visible: Bool) -> Bool {
        isCard || (level == .normal && visible)
    }

    static func refresh(
        hasVisiblePanel: Bool, sleeping: Bool, autoDim: Bool, isRecheck: Bool
    ) -> Refresh {
        guard hasVisiblePanel, !sleeping else { return .suspended }
        guard autoDim else { return .showUndimmed }
        return isRecheck ? .sampleOnce : .sampleAndRecheck
    }

    static let recheckInterval: TimeInterval = 1.5

    static func makeRecheckTimer(_ action: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: recheckInterval, repeats: false) { _ in
            // Only installed on the main run loop.
            MainActor.assumeIsolated { action() }
        }
        timer.tolerance = 0.4
        return timer
    }

    static func appKitRect(fromCGWindowBounds boundsDict: NSDictionary, primaryScreenHeight: CGFloat) -> NSRect? {
        DesktopWidgetOcclusionGeometry.appKitRect(
            fromCGWindowBounds: boundsDict,
            primaryScreenHeight: primaryScreenHeight
        )
    }

    /// Returns all currently visible normal-layer (`kCGWindowLayer == 0`) application window rects
    /// in AppKit screen coordinates without requiring Screen Recording permissions.
    static func visibleNormalWindowRects(excludingWindowNumbers excluded: Set<Int>) -> [NSRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height,
              primaryHeight > 0,
              let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var rects: [NSRect] = []
        rects.reserveCapacity(16)
        for entry in infoList {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else {
                continue
            }
            if let winNum = entry[kCGWindowNumber as String] as? Int, excluded.contains(winNum) {
                continue
            }
            if let alpha = entry[kCGWindowAlpha as String] as? Double, alpha <= 0.05 {
                continue
            }
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let appKitRect = appKitRect(fromCGWindowBounds: boundsDict, primaryScreenHeight: primaryHeight) else {
                continue
            }
            rects.append(appKitRect)
        }
        return rects
    }

    static func isCardOccluded(
        cardRect: NSRect,
        by windowRects: [NSRect],
        minimumCoverageRatio: CGFloat = DesktopWidgetOcclusionGeometry.defaultMinimumCoverageRatio
    ) -> Bool {
        DesktopWidgetOcclusionGeometry.isCardOccluded(
            cardRect: cardRect,
            by: windowRects,
            minimumCoverageRatio: minimumCoverageRatio
        )
    }
}

private extension CleanNestWidgetSnapshot {
    var storageBarBytes: Int64 {
        let sum = apfsAvailableBytes.addingReportingOverflow(reclaimableCandidateBytes)
        return sum.overflow ? .max : sum.partialValue
    }
}

@MainActor
final class DesktopWidgetHUDViewModel: ObservableObject {
    let kind: DesktopWidgetCardKind
    @Published private(set) var snapshot: CleanNestWidgetSnapshot
    private(set) var diskTotalBytes: Int64
    private(set) var isLocked: Bool
    private(set) var appearancePreference: AppAppearancePreference

    init(kind: DesktopWidgetCardKind, snapshot: CleanNestWidgetSnapshot, diskTotalBytes: Int64,
         isLocked: Bool, appearancePreference: AppAppearancePreference) {
        self.kind = kind
        self.snapshot = snapshot
        self.diskTotalBytes = diskTotalBytes
        self.isLocked = isLocked
        self.appearancePreference = appearancePreference
    }

    func update(snapshot next: CleanNestWidgetSnapshot, diskTotalBytes total: Int64,
                isLocked locked: Bool, appearancePreference appearance: AppAppearancePreference) {
        guard locked != isLocked || appearance != appearancePreference ||
                !matchesDisplay(next, total: total) else { return }
        diskTotalBytes = total
        isLocked = locked
        appearancePreference = appearance
        // One publication per changed card, after its other drawing inputs agree.
        snapshot = next
    }

    // Compare against the last rendered values, not the previous poll. Even a
    // slow drift eventually crosses a text or bar boundary. Raw storage stays exact.
    private func matchesDisplay(_ next: CleanNestWidgetSnapshot, total: Int64) -> Bool {
        if next.generatedAt != snapshot.generatedAt,
           next.generatedAt.formatted(date: .omitted, time: .shortened) !=
            snapshot.generatedAt.formatted(date: .omitted, time: .shortened) { return false }
        // The track is at most 284 pt wide. One bin is below a 2x pixel.
        func bar(_ bytes: Int64, _ size: Int64) -> Double {
            size > 0 ? (Double(bytes) / Double(size) * 1024).rounded() : 0
        }
        switch kind {
        case .memoryAndModels:
            let a = snapshot.memorySandbox, b = next.memorySandbox
            guard snapshot.activeLocalModelNames == next.activeLocalModelNames,
                  a.highestComfortableTier == b.highestComfortableTier,
                  CleanNestFormatting.percent(a.usedPercent) == CleanNestFormatting.percent(b.usedPercent),
                  CleanNestFormatting.memoryBytes(snapshot.safeModelHeadroomBytes) ==
                    CleanNestFormatting.memoryBytes(next.safeModelHeadroomBytes) else { return false }
            func segments(_ memory: WidgetMemorySandboxSummary) -> [Double] {
                [memory.kernelWiredAndCompressedBytes, memory.localModelRuntimeBytes, memory.agentAndMCPBytes,
                 memory.containersAndVMsBytes, memory.generalAppsBytes].map { bar($0, memory.totalPhysicalBytes) }
            }
            return segments(a) == segments(b)
        case .spaceAndWorkspace:
            let a = snapshot.apfsAvailableBytes, b = next.apfsAvailableBytes
            let c = snapshot.reclaimableCandidateBytes, d = next.reclaimableCandidateBytes
            let oldTotal = max(diskTotalBytes, snapshot.storageBarBytes)
            let newTotal = max(total, next.storageBarBytes)
            return (oldTotal > 0) == (newTotal > 0) && (a > 0) == (b > 0) && (c > 0) == (d > 0)
                && CleanNestFormatting.bytes(a) == CleanNestFormatting.bytes(b)
                && CleanNestFormatting.bytes(c) == CleanNestFormatting.bytes(d)
                && bar(snapshot.storageBarBytes, oldTotal) == bar(next.storageBarBytes, newTotal)
                && bar(c, oldTotal) == bar(d, newTotal)
        case .runtimeGuard:
            return snapshot.orphanMCPCount == next.orphanMCPCount
                && snapshot.listeningPortCount == next.listeningPortCount
                && snapshot.latestIncidentSummary == next.latestIncidentSummary
        }
    }
}

// MARK: - Desktop HUD Controller

@MainActor
final class DesktopWidgetHUDController: NSObject, NSWindowDelegate {
    private weak var store: AppStore?
    private var hudViewModels: [DesktopWidgetCardKind: DesktopWidgetHUDViewModel] = [:]
    private var panels: [DesktopWidgetCardKind: DesktopWidgetPanel] = [:]
    private var hoveredCards = Set<DesktopWidgetCardKind>()
    private var draggingCards = Set<DesktopWidgetCardKind>()
    private var cancellables = Set<AnyCancellable>()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var isSystemSleeping = false
    private var screensSleeping = false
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
        let behaviorStream = Publishers.CombineLatest3(
            store.$desktopWidgetAutoDimWhenCovered,
            store.$desktopWidgetLockPosition,
            store.$appearancePreference
        )

        Publishers.CombineLatest(visibilityStream, behaviorStream)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] visibility, behavior in
                if let store {
                    self?.updateViewModels(from: store)
                }
                self?.syncPanels(
                    enabled: visibility.0,
                    showMemory: visibility.1,
                    showStorage: visibility.2,
                    showGuard: visibility.3,
                    locked: behavior.1,
                    appearancePreference: behavior.2
                )
            }
            .store(in: &cancellables)

        // Sync deduplicated HUD data only when snapshot-contributing state changes,
        // completely isolating floating desktop cards from 2s CPU/network monitor ticks.
        let snapshotSourceA = Publishers.CombineLatest4(
            store.$latestWidgetSnapshot,
            store.$unifiedMemorySandbox,
            store.$runtimeGuardSummary,
            store.$localModelRuntimeSnapshot
        )
        let snapshotSourceB = Publishers.CombineLatest4(
            store.$diskFreeBytes,
            store.$diskTotalBytes,
            store.$spaceAdvisorReport,
            store.$incidentSnapshots
        )
        Publishers.CombineLatest(snapshotSourceA, snapshotSourceB)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] _, _ in
                guard let self, let store, !self.panels.isEmpty else { return }
                self.updateViewModels(from: store)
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
        isSystemSleeping = false
        screensSleeping = false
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
                    self?.updatePanelOpacity()
                }
            }
            workspaceObservers.append(token)
        }

        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            let token = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch name {
                    case NSWorkspace.willSleepNotification: self.isSystemSleeping = true
                    case NSWorkspace.didWakeNotification: self.isSystemSleeping = false
                    case NSWorkspace.screensDidSleepNotification: self.screensSleeping = true
                    default: self.screensSleeping = false
                    }
                    self.updatePanelOpacity()
                }
            }
            workspaceObservers.append(token)
        }

        let appCenter = NotificationCenter.default
        let immediateNames: [NSNotification.Name] = [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
            NSWindow.didMoveNotification,
            NSWindow.didResizeNotification
        ]
        for name in immediateNames {
            let token = appCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                // Status-item layout can emit several moves per sensor update.
                if let window = note.object as? NSWindow {
                    let relevant = MainActor.assumeIsolated {
                        DesktopWidgetOcclusionProbe.affectsCoverage(
                            level: window.level, isCard: window is DesktopWidgetPanel, visible: window.isVisible
                        )
                    }
                    guard relevant else { return }
                }
                Task { @MainActor [weak self] in
                    self?.updatePanelOpacity()
                }
            }
            appObservers.append(token)
        }

        // Defer close notification slightly so the closing window is already ordered out
        // when WindowServer geometry is sampled.
        let closeToken = appCenter.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.updatePanelOpacity()
            }
        }
        appObservers.append(closeToken)

        let screenToken = appCenter.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clampAllPanelsToVisibleScreen()
                self?.updatePanelOpacity()
            }
        }
        appObservers.append(screenToken)

        let uiReloadToken = appCenter.addObserver(
            forName: .cleanNestSystemUIReloaded,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.clampAllPanelsToVisibleScreen()
                for panel in self.panels.values {
                    panel.orderFrontRegardless()
                }
                self.updatePanelOpacity()
            }
        }
        appObservers.append(uiReloadToken)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        // Full coverage stops sampling. AppKit reports the transition back to visible.
        updatePanelOpacity()
    }

    private var hasVisiblePanel: Bool {
        panels.values.contains {
            $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible)
        }
    }

    private func syncPanels(
        enabled: Bool,
        showMemory: Bool,
        showStorage: Bool,
        showGuard: Bool,
        locked: Bool,
        appearancePreference: AppAppearancePreference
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
            if panel.frame.size != kind.panelSize {
                isRestoringFrames = true
                let resizedOrigin = clampedOrigin(panel.frame.origin, size: kind.panelSize)
                panel.setFrame(NSRect(origin: resizedOrigin, size: kind.panelSize), display: true)
                isRestoringFrames = false
            }
            panel.allowsCardDrag = !locked
            panel.isMovableByWindowBackground = false
            panel.appearance = appearancePreference.nsAppearance
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        }

        updatePanelOpacity()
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
        // Disable AppKit's window-level rectangular backing shadow; the card draws its own
        // continuous squircle shadow & halo inside `DesktopWidgetCardKind.shadowOutset`.
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.allowsCardDrag = !store.desktopWidgetLockPosition
        panel.isMovableByWindowBackground = false
        panel.delegate = self
        panel.resolveDraggedOrigin = { [weak self] rawOrigin, size, allowMagneticSnap in
            guard let self else { return rawOrigin }
            return allowMagneticSnap
                ? self.magneticallySnappedOrigin(rawOrigin, size: size, excluding: kind)
                : rawOrigin
        }
        panel.onDragStateChanged = { [weak self] isDragging in
            self?.setDragging(isDragging, for: kind)
        }
        panel.appearance = store.appearancePreference.nsAppearance

        let viewModel = DesktopWidgetHUDViewModel(
            kind: kind, snapshot: store.currentWidgetPreviewSnapshot(), diskTotalBytes: store.diskTotalBytes,
            isLocked: store.desktopWidgetLockPosition, appearancePreference: store.appearancePreference
        )
        hudViewModels[kind] = viewModel

        let rootView = DesktopWidgetHUDCardView(
            viewModel: viewModel,
            kind: kind,
            onToggleLock: { [weak store] in
                guard let store else { return }
                store.setDesktopWidgetLockPosition(!store.desktopWidgetLockPosition)
            },
            onRefreshSnapshot: { [weak store] in
                Task { await store?.refreshWidgetSnapshotNow() }
            },
            onHoverChanged: { [weak self] hovered in
                self?.setHovered(hovered, for: kind)
            },
            onOpenDestination: { [weak store] destination in
                guard let store else { return }
                store.showMainWindow(selection: destination)
            },
            onOpenSpaceAdvisor: { [weak store] in
                guard let store else { return }
                store.showMainWindow(selection: .spaceAdvisor)
                if store.spaceAdvisorReport == nil, !store.spaceAdvisorIsRunning, !store.isWorking {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
            },
            onHideCard: { [weak store] in
                store?.setDesktopWidgetCardEnabled(kind, enabled: false)
            }
        )

        let hostingView = DesktopWidgetHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        panels[kind] = panel
        return panel
    }

    private func updateViewModels(from store: AppStore) {
        guard !hudViewModels.isEmpty else { return }
        let snapshot = store.currentWidgetPreviewSnapshot()
        for model in hudViewModels.values {
            model.update(snapshot: snapshot, diskTotalBytes: store.diskTotalBytes,
                         isLocked: store.desktopWidgetLockPosition, appearancePreference: store.appearancePreference)
        }
    }

    private func removePanel(for kind: DesktopWidgetCardKind) {
        hudViewModels.removeValue(forKey: kind)
        hoveredCards.remove(kind)
        draggingCards.remove(kind)
        guard let panel = panels.removeValue(forKey: kind) else { return }
        panel.delegate = nil
        panel.resolveDraggedOrigin = nil
        panel.onDragStateChanged = nil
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
        updatePanelOpacity()
    }

    private func setDragging(_ isDragging: Bool, for kind: DesktopWidgetCardKind) {
        if isDragging {
            draggingCards.insert(kind)
            if let panel = panels[kind] {
                panel.orderFrontRegardless()
            }
        } else {
            draggingCards.remove(kind)
            if let panel = panels[kind] {
                let settled = clampedOrigin(panel.frame.origin, size: panel.frame.size)
                if settled != panel.frame.origin {
                    isRestoringFrames = true
                    panel.setFrameOrigin(settled)
                    isRestoringFrames = false
                }
                persistOrigin(settled, for: kind)
            }
        }
        updatePanelOpacity()
    }

    private func updatePanelOpacity() {
        guard let store else { return }
        let autoDim = store.desktopWidgetAutoDimWhenCovered
        switch DesktopWidgetOcclusionProbe.refresh(
            hasVisiblePanel: store.desktopWidgetsEnabled && hasVisiblePanel,
            sleeping: isSystemSleeping || screensSleeping, autoDim: autoDim, isRecheck: true
        ) {
        case .suspended:
            return
        case .showUndimmed, .sampleAndRecheck, .sampleOnce:
            break
        }
        let ownPanelNumbers = Set(panels.values.map(\.windowNumber))
        let onScreenWindowRects: [NSRect] = autoDim
            ? DesktopWidgetOcclusionProbe.visibleNormalWindowRects(excludingWindowNumbers: ownPanelNumbers)
            : []

        let outset = DesktopWidgetCardKind.shadowOutset
        for (kind, panel) in panels {
            let targetAlpha: CGFloat
            if !autoDim || hoveredCards.contains(kind) || draggingCards.contains(kind) {
                targetAlpha = 1.0
            } else {
                let visualCardRect = panel.frame.insetBy(dx: outset, dy: outset)
                let isCovered = DesktopWidgetOcclusionProbe.isCardOccluded(
                    cardRect: visualCardRect,
                    by: onScreenWindowRects,
                    minimumCoverageRatio: 0.12
                )
                targetAlpha = isCovered ? 0.56 : 1.0
            }

            if abs(panel.alphaValue - targetAlpha) < 0.01 {
                continue
            }
            panel.alphaValue = targetAlpha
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
        updatePanelOpacity()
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
              let movedPanel = notification.object as? DesktopWidgetPanel,
              let kind = panels.first(where: { $0.value === movedPanel })?.key else {
            return
        }
        persistOrigin(movedPanel.frame.origin, for: kind)
    }

    private func persistOrigin(_ origin: NSPoint, for kind: DesktopWidgetCardKind) {
        guard let store,
              !store.demoMode,
              origin.x.isFinite,
              origin.y.isFinite else {
            return
        }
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
        let visualEdgeMargin: CGFloat = 20
        let visualVerticalGap: CGFloat = 14
        let outset = DesktopWidgetCardKind.shadowOutset

        var accumulatedVisualHeight: CGFloat = 0
        for previous in DesktopWidgetCardKind.allCases.prefix(stackIndex) {
            accumulatedVisualHeight += previous.cardSize.height + visualVerticalGap
        }
        let x = visible.maxX - kind.cardSize.width - visualEdgeMargin - outset
        let y = visible.maxY - kind.cardSize.height - visualEdgeMargin - accumulatedVisualHeight - outset
        return clampedOrigin(NSPoint(x: x, y: y), size: size)
    }

    private func magneticallySnappedOrigin(
        _ raw: NSPoint,
        size: NSSize,
        excluding currentKind: DesktopWidgetCardKind
    ) -> NSPoint {
        let snapDistance: CGFloat = 8
        let visualGap: CGFloat = 14
        let outset = DesktopWidgetCardKind.shadowOutset
        let panelGap = visualGap - outset * 2 // Accounts for shadow margins on both panels

        var snappedX = raw.x
        var snappedY = raw.y

        for (otherKind, otherPanel) in panels where otherKind != currentKind && otherPanel.isVisible {
            let other = otherPanel.frame
            if abs(raw.x - other.minX) <= snapDistance {
                snappedX = other.minX
            } else if abs((raw.x + size.width) - other.maxX) <= snapDistance {
                snappedX = other.maxX - size.width
            }

            if abs(raw.y - other.minY) <= snapDistance {
                snappedY = other.minY
            } else if abs((raw.y + size.height) - (other.minY - panelGap)) <= snapDistance {
                snappedY = other.minY - panelGap - size.height
            } else if abs(raw.y - (other.maxY + panelGap)) <= snapDistance {
                snappedY = other.maxY + panelGap
            }
        }
        return NSPoint(x: snappedX, y: snappedY)
    }

    private func clampedOrigin(_ raw: NSPoint, size: NSSize) -> NSPoint {
        let screens = NSScreen.screens
        let candidateRect = NSRect(origin: raw, size: size)
        let center = NSPoint(x: candidateRect.midX, y: candidateRect.midY)
        let matchingScreen = screens.first(where: { $0.visibleFrame.contains(center) })
            ?? screens.max(by: { lhs, rhs in
                let lhsIntersection = lhs.visibleFrame.intersection(candidateRect)
                let rhsIntersection = rhs.visibleFrame.intersection(candidateRect)
                let lhsArea = lhsIntersection.isNull ? 0 : lhsIntersection.width * lhsIntersection.height
                let rhsArea = rhsIntersection.isNull ? 0 : rhsIntersection.width * rhsIntersection.height
                return lhsArea < rhsArea
            })
            ?? NSScreen.main
            ?? screens.first
        let visible = matchingScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let outset = DesktopWidgetCardKind.shadowOutset
        let minX = visible.minX + 8 - outset
        let maxX = max(minX, visible.maxX - size.width - 8 + outset)
        let minY = visible.minY + 8 - outset
        let maxY = max(minY, visible.maxY - size.height - 8 + outset)
        let clampedX = min(maxX, max(minX, raw.x.isFinite ? raw.x : maxX))
        let clampedY = min(maxY, max(minY, raw.y.isFinite ? raw.y : maxY))
        return NSPoint(x: clampedX, y: clampedY)
    }
}

// MARK: - Dual-Material Desktop HUD Card View (Obsidian Halo & Dehua Nacre Porcelain)

struct DesktopWidgetHUDCardSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    let kind: DesktopWidgetCardKind
    let snapshot: CleanNestWidgetSnapshot
    var diskTotalBytes: Int64 = 0
    var isLocked: Bool = false
    var useBehindWindowBlur: Bool = true
    var showsLockControl: Bool = true
    var onToggleLock: (() -> Void)? = nil
    var onHoverChanged: ((Bool) -> Void)? = nil
    let onOpenDestination: (SidebarItem) -> Void
    let onOpenSpaceAdvisor: () -> Void
    var onHideCard: (() -> Void)? = nil

    private var isDark: Bool {
        colorScheme == .dark
    }

    private var primaryTextColor: Color {
        isDark ? Color.white : Color(red: 0.086, green: 0.094, blue: 0.118)
    }

    private var secondaryTextColor: Color {
        isDark ? Color.white.opacity(0.68) : Color(red: 0.25, green: 0.27, blue: 0.32).opacity(0.82)
    }

    private var tertiaryTextColor: Color {
        isDark ? Color.white.opacity(0.46) : Color(red: 0.34, green: 0.35, blue: 0.39).opacity(0.72)
    }

    private var readableSuccessTint: Color {
        isDark
            ? Color(red: 0.290, green: 0.784, blue: 0.988) // Luminous Ice Cyan
            : Color(red: 0.145, green: 0.435, blue: 0.592) // Deep Celadon Ink
    }

    private var readableWarningTint: Color {
        isDark
            ? Color(red: 0.992, green: 0.769, blue: 0.220) // Luminous Amber
            : Color(red: 0.745, green: 0.412, blue: 0.075) // Kiln Amber Ink
    }

    var body: some View {
        let radius = DesktopWidgetCardKind.cornerRadius
        let cardShape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        VStack(alignment: .leading, spacing: 8) {
            cardHeader
            cardContent
            Spacer(minLength: 0)
            cardFooter
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13.5)
        .frame(width: kind.cardSize.width, height: kind.cardSize.height, alignment: .topLeading)
        .clipShape(cardShape)
        .background {
            ZStack {
                cardOuterShadowLayer(shape: cardShape)
                cardBackdrop(shape: cardShape, radius: radius)
                    .clipShape(cardShape)
            }
        }
        .overlay {
            cardRimOverlay(shape: cardShape)
        }
        .contentShape(cardShape)
        .onTapGesture {
            if kind == .spaceAndWorkspace {
                onOpenSpaceAdvisor()
            } else {
                onOpenDestination(kind.defaultDestination)
            }
        }
        .onHover { hovering in
            isHovering = hovering
            onHoverChanged?(hovering)
        }
    }

    @ViewBuilder
    private func cardOuterShadowLayer(shape: RoundedRectangle) -> some View {
        let shadowFill = isDark
            ? Color(red: 0.031, green: 0.039, blue: 0.063).opacity(0.65)
            : Color.white.opacity(0.85)
        shape.fill(shadowFill)
            .shadow(
                color: isDark
                    ? Color.black.opacity(0.46)
                    : Color(red: 0.26, green: 0.23, blue: 0.20).opacity(0.14),
                radius: 7.5,
                y: 3
            )
        if isHovering && !reduceTransparency {
            shape.fill(shadowFill)
                .shadow(
                    color: isDark
                        ? CNTheme.haloCyan.opacity(0.22)
                        : Color(red: 0.95, green: 0.67, blue: 0.63).opacity(0.22),
                    radius: 7,
                    x: 2,
                    y: 1
                )
        }
    }

    @ViewBuilder
    private func cardBackdrop(shape: RoundedRectangle, radius: CGFloat) -> some View {
        ZStack {
            if useBehindWindowBlur && !reduceTransparency {
                CNHudFrostedBackdrop(cornerRadius: radius, isDark: isDark)
            }

            if isDark {
                // Smoked Optical Obsidian Glaze — lets desktop wallpaper tones softly breathe through
                // while keeping white numerals razor-sharp, matching macOS Sonoma/Sequoia widgets.
                shape.fill(
                    LinearGradient(
                        colors: reduceTransparency
                            ? [Color(red: 0.063, green: 0.075, blue: 0.110), Color(red: 0.039, green: 0.047, blue: 0.071)]
                            : [
                                Color(red: 0.055, green: 0.067, blue: 0.106).opacity(useBehindWindowBlur ? 0.56 : 0.94),
                                Color(red: 0.031, green: 0.039, blue: 0.063).opacity(useBehindWindowBlur ? 0.68 : 0.97)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                if !reduceTransparency {
                    shape.fill(
                        RadialGradient(
                            colors: [kind.tint.opacity(isHovering ? 0.13 : 0.07), .clear],
                            center: .topLeading,
                            startRadius: 4,
                            endRadius: 190
                        )
                    )
                    shape.fill(
                        RadialGradient(
                            colors: [CNTheme.haloCoral.opacity(isHovering ? 0.08 : 0.035), .clear],
                            center: .bottomTrailing,
                            startRadius: 4,
                            endRadius: 170
                        )
                    )
                }
            } else {
                // Translucent Dehua Glazed Porcelain + Subsurface Akoya Mother-of-Pearl Blush
                shape.fill(
                    LinearGradient(
                        colors: reduceTransparency
                            ? [Color.white, Color(red: 0.961, green: 0.949, blue: 0.929)]
                            : [
                                Color.white.opacity(useBehindWindowBlur ? 0.84 : 0.98),
                                Color(red: 0.988, green: 0.980, blue: 0.969).opacity(useBehindWindowBlur ? 0.78 : 0.97),
                                Color(red: 0.953, green: 0.941, blue: 0.918).opacity(useBehindWindowBlur ? 0.82 : 0.96)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                if !reduceTransparency {
                    shape.fill(
                        RadialGradient(
                            colors: [Color(red: 0.988, green: 0.847, blue: 0.886).opacity(0.30), .clear],
                            center: UnitPoint(x: 0.08, y: 0.12),
                            startRadius: 4,
                            endRadius: 180
                        )
                    )
                    shape.fill(
                        RadialGradient(
                            colors: [Color(red: 0.784, green: 0.933, blue: 0.976).opacity(0.32), .clear],
                            center: UnitPoint(x: 0.92, y: 0.88),
                            startRadius: 4,
                            endRadius: 185
                        )
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func cardRimOverlay(shape: RoundedRectangle) -> some View {
        if isHovering && !reduceTransparency {
            shape.strokeBorder(
                CNTheme.thinFilmRimGradient(isDark: isDark),
                lineWidth: isDark ? 1.25 : 1.4
            )
        } else if isDark {
            // Crisp specular glass rim matching native macOS Sonoma/Sequoia desktop widgets
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.24),
                        Color.white.opacity(0.08),
                        kind.tint.opacity(0.20)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.95
            )
        } else {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.96),
                        Color(red: 0.949, green: 0.733, blue: 0.776).opacity(0.50),
                        Color(red: 0.522, green: 0.812, blue: 0.902).opacity(0.52)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.05
            )
        }
    }

    private var cardHeader: some View {
        HStack(spacing: 7.5) {
            ZStack {
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isDark
                                ? [kind.tint.opacity(0.22), CNTheme.haloCyan.opacity(0.14)]
                                : [Color.white.opacity(0.92), kind.tint.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: kind.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isDark ? Color.white.opacity(0.92) : kind.tint)
            }
            .frame(width: 21, height: 21)
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.95), lineWidth: 0.65)
            )

            Text(CNL10n.string(kind.headerTitle))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(primaryTextColor.opacity(0.92))
                .lineLimit(1)

            Spacer(minLength: 4)

            if showsLockControl {
                Button {
                    onToggleLock?()
                } label: {
                    Image(systemName: isLocked ? "lock.fill" : "lock.open")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isLocked ? readableSuccessTint : tertiaryTextColor)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(CNL10n.string(isLocked ? "已锁定位置（点击解锁拖动）" : "可拖动位置（点击锁定）"))
                .accessibilityLabel(CNL10n.string(isLocked ? "解锁桌面卡片位置" : "锁定桌面卡片位置"))
            }

            Button {
                if kind == .spaceAndWorkspace {
                    onOpenSpaceAdvisor()
                } else {
                    onOpenDestination(kind.defaultDestination)
                }
            } label: {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(secondaryTextColor)
                    .frame(width: 20, height: 20)
                    .background(
                        Circle().fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.045))
                    )
                    .contentShape(Circle())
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
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(CleanNestFormatting.percent(mem.usedPercent))
                    .font(.system(size: 25, weight: .light))
                    .tracking(-0.8)
                    .monospacedDigit()
                    .foregroundStyle(primaryTextColor)

                Text(CNL10n.format("安全余量 %@", CleanNestFormatting.memoryBytes(snapshot.safeModelHeadroomBytes)))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)

                Spacer(minLength: 4)

                hudCapsuleBadge(
                    text: mem.highestComfortableTier?.displayName ?? CNL10n.string("受限"),
                    tint: mem.highestComfortableTier != nil ? readableSuccessTint : readableWarningTint
                )
            }

            DesktopWidgetMemoryBar(summary: mem, isDark: isDark)

            if snapshot.activeLocalModelNames.isEmpty {
                Text(CNL10n.string("当前未检出驻留本地模型"))
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
            } else {
                Button {
                    onOpenDestination(.models)
                } label: {
                    Text(snapshot.activeLocalModelNames.joined(separator: " · "))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(secondaryTextColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var storageCardBody: some View {
        let totalBytes = max(diskTotalBytes, snapshot.storageBarBytes)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(
                    snapshot.apfsAvailableBytes > 0
                        ? CleanNestFormatting.bytes(snapshot.apfsAvailableBytes)
                        : CNL10n.string("等待读取")
                )
                .font(.system(size: 25, weight: .light))
                .tracking(-0.8)
                .monospacedDigit()
                .foregroundStyle(primaryTextColor)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

                Spacer(minLength: 4)

                Button {
                    onOpenSpaceAdvisor()
                } label: {
                    hudCapsuleBadge(
                        text: CNL10n.string("查看清理建议"),
                        tint: readableSuccessTint
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(CNL10n.string("打开清理空间复核建议，点击不会直接删除文件"))
                .accessibilityLabel(CNL10n.string("查看清理建议"))
            }

            if totalBytes > 0 {
                CNSpectrumAllocationBar(
                    totalBytes: totalBytes,
                    freeBytes: snapshot.apfsAvailableBytes,
                    candidateBytes: snapshot.reclaimableCandidateBytes,
                    showBoundaryOrb: true
                )
                .scaleEffect(y: 0.88)
                .frame(height: 16)
            }

            Text(
                snapshot.reclaimableCandidateBytes > 0
                    ? CNL10n.format("APFS 可用 · 可减负候选 %@", CleanNestFormatting.bytes(snapshot.reclaimableCandidateBytes))
                    : CNL10n.string("APFS 实时可用空间 · 点击可运行 7 维省空间诊断")
            )
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(secondaryTextColor)
            .lineLimit(1)
        }
    }

    private var guardCardBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Button {
                    onOpenDestination(.runtimeProcesses)
                } label: {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(CNL10n.string("孤儿 MCP"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(secondaryTextColor)
                        Text(verbatim: "\(snapshot.orphanMCPCount)")
                            .font(.system(size: 23, weight: .light))
                            .tracking(-0.5)
                            .monospacedDigit()
                            .foregroundStyle(snapshot.orphanMCPCount > 0 ? readableWarningTint : readableSuccessTint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
                    .frame(width: 0.75, height: 28)

                Button {
                    onOpenDestination(.portRadar)
                } label: {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(CNL10n.string("监听端口"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(secondaryTextColor)
                        Text(verbatim: "\(snapshot.listeningPortCount)")
                            .font(.system(size: 23, weight: .light))
                            .tracking(-0.5)
                            .monospacedDigit()
                            .foregroundStyle(primaryTextColor)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()
            }

            if let incident = snapshot.latestIncidentSummary {
                Text(CNL10n.format("最近黑匣子：%@", IncidentSummaryNormalizer.humanized(incident)))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(readableWarningTint)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(CNL10n.string("最近黑匣子：运行平稳，无异常抓拍"))
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
            }
        }
    }

    private func hudCapsuleBadge(text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(isDark ? tint : primaryTextColor)
            .lineLimit(1)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 3)
            .background {
                if isDark {
                    Capsule().fill(tint.opacity(0.16))
                } else {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.white, Color(red: 0.96, green: 0.95, blue: 0.98)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    isDark ? tint.opacity(0.38) : tint.opacity(0.32),
                    lineWidth: 0.7
                )
            )
    }

    private var cardFooter: some View {
        HStack(spacing: 6) {
            Text(CNL10n.format("更新于 %@", snapshot.generatedAt.formatted(date: .omitted, time: .shortened)))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(tertiaryTextColor)
            Spacer()
            HStack(spacing: 4) {
                // A graded dot keeps the small panel free of offscreen shadow passes.
                Circle()
                    .fill(LinearGradient(colors: [Color.white, kind.tint], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(kind.tint.opacity(0.55), lineWidth: 0.6))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(CNL10n.string("CleanNest · 只读"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(tertiaryTextColor)
            }
        }
    }
}

private struct DesktopWidgetHUDCardView: View {
    @ObservedObject var viewModel: DesktopWidgetHUDViewModel

    let kind: DesktopWidgetCardKind
    let onToggleLock: () -> Void
    let onRefreshSnapshot: () -> Void
    let onHoverChanged: (Bool) -> Void
    let onOpenDestination: (SidebarItem) -> Void
    let onOpenSpaceAdvisor: () -> Void
    let onHideCard: () -> Void

    var body: some View {
        DesktopWidgetHUDCardSurface(
            kind: kind,
            snapshot: viewModel.snapshot,
            diskTotalBytes: viewModel.diskTotalBytes,
            isLocked: viewModel.isLocked,
            useBehindWindowBlur: true,
            showsLockControl: true,
            onToggleLock: onToggleLock,
            onHoverChanged: onHoverChanged,
            onOpenDestination: onOpenDestination,
            onOpenSpaceAdvisor: onOpenSpaceAdvisor,
            onHideCard: onHideCard
        )
        .padding(DesktopWidgetCardKind.shadowOutset)
        .frame(width: kind.panelSize.width, height: kind.panelSize.height)
        .preferredColorScheme(viewModel.appearancePreference.preferredColorScheme)
        .contextMenu {
            Button(CNL10n.string("打开对应工作台")) {
                if kind == .spaceAndWorkspace {
                    onOpenSpaceAdvisor()
                } else {
                    onOpenDestination(kind.defaultDestination)
                }
            }
            Button(CNL10n.string(viewModel.isLocked ? "解锁桌面卡片位置" : "锁定桌面卡片位置")) {
                onToggleLock()
            }
            Button(CNL10n.string("立即刷新快照")) {
                onRefreshSnapshot()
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
}

private struct DesktopWidgetMemoryBar: View {
    let summary: WidgetMemorySandboxSummary
    let isDark: Bool

    private struct Segment: Identifiable {
        let id: MemorySandboxBucketKind
        let width: CGFloat
    }

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = isDark ? 0 : 1.0
            let totalWidth = max(0, proxy.size.width - inset * 2)
            let segments = computeSegments(totalWidth: totalWidth)
            ZStack(alignment: .leading) {
                if isDark {
                    Capsule()
                        .fill(Color.white.opacity(0.11))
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
                        )
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 0.6))
                }

                HStack(spacing: 1.5) {
                    ForEach(segments) { segment in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(segment.id.themeColor)
                            .overlay(alignment: .top) {
                                if !isDark {
                                    Capsule()
                                        .fill(Color.white.opacity(0.45))
                                        .frame(height: 2.5)
                                }
                            }
                            .frame(width: segment.width, height: isDark ? 7.5 : 7)
                    }
                }
                .clipShape(Capsule())
                .padding(.horizontal, inset)
            }
        }
        .frame(height: isDark ? 7.5 : 9)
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

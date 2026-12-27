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
    /// hover thin-film / mother-of-pearl rims decay to alpha = 0 well before the NSPanel edge.
    static let shadowOutset: CGFloat = 22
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

    /// Visible squircle card size (uniform height across all three cards for crisp horizontal row alignment).
    var cardSize: NSSize {
        switch self {
        case .memoryAndModels: return NSSize(width: 332, height: 158)
        case .spaceAndWorkspace: return NSSize(width: 332, height: 158)
        case .runtimeGuard: return NSSize(width: 332, height: 158)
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

// MARK: - Non-Activating Transparent Panel & Hit-Test Guarded Hosting View

final class DesktopWidgetHostingView<Content: View>: NSHostingView<Content> {
    var hitInset: CGFloat = DesktopWidgetCardKind.shadowOutset

    override var isOpaque: Bool { false }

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

final class DesktopWidgetPanel: NSPanel {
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
                guard CGFloat(Foundation.hypot(Double(dx), Double(dy))) >= dragThreshold else {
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
    private(set) var visualSkin: CNVisualSkin

    init(kind: DesktopWidgetCardKind, snapshot: CleanNestWidgetSnapshot, diskTotalBytes: Int64,
         isLocked: Bool, appearancePreference: AppAppearancePreference, visualSkin: CNVisualSkin = .classic) {
        self.kind = kind
        self.snapshot = snapshot
        self.diskTotalBytes = diskTotalBytes
        self.isLocked = isLocked
        self.appearancePreference = appearancePreference
        self.visualSkin = visualSkin
    }

    func update(snapshot next: CleanNestWidgetSnapshot, diskTotalBytes total: Int64,
                isLocked locked: Bool, appearancePreference appearance: AppAppearancePreference,
                visualSkin skin: CNVisualSkin? = nil) {
        let resolvedSkin = skin ?? visualSkin
        guard locked != isLocked || appearance != appearancePreference || resolvedSkin != visualSkin ||
                !matchesDisplay(next, total: total) else { return }
        diskTotalBytes = total
        isLocked = locked
        appearancePreference = appearance
        visualSkin = resolvedSkin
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

        Publishers.CombineLatest4(
            store.$preferredVisualSkin,
            store.$isCosmicPreviewActive,
            store.$proLicenseOverview,
            store.$forcedVisualSkinOverride
        )
        .receive(on: RunLoop.main)
        .sink { [weak self, weak store] _, _, _, _ in
            guard let self, let store, !self.panels.isEmpty else { return }
            self.updateViewModels(from: store)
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

    /// Deterministic benchmark entry point: mounts all three real `DesktopWidgetPanel`
    /// instances on screen without depending on persisted `UserDefaults` or `AppStore` flags.
    @discardableResult
    func mountAllPanelsForBenchmark(store: AppStore) -> [DesktopWidgetPanel] {
        disconnect()
        self.store = store
        syncPanels(
            enabled: true,
            showMemory: true,
            showStorage: true,
            showGuard: true,
            locked: false,
            appearancePreference: store.appearancePreference
        )
        for panel in panels.values {
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
        }
        return DesktopWidgetCardKind.allCases.compactMap { panels[$0] }
    }

    func unmountBenchmarkPanels() {
        disconnect()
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
            panel.appearance = CNSurfaceTokens.resolvedNSAppearance(for: appearancePreference, skin: store.effectiveVisualSkin)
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
        panel.appearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: store.effectiveVisualSkin)

        let viewModel = DesktopWidgetHUDViewModel(
            kind: kind, snapshot: store.currentWidgetPreviewSnapshot(), diskTotalBytes: store.diskTotalBytes,
            isLocked: store.desktopWidgetLockPosition, appearancePreference: store.appearancePreference,
            visualSkin: store.effectiveVisualSkin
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
        let panelAppearance = CNSurfaceTokens.resolvedNSAppearance(
            for: store.appearancePreference,
            skin: store.effectiveVisualSkin
        )
        for panel in panels.values {
            panel.appearance = panelAppearance
        }
        for model in hudViewModels.values {
            model.update(snapshot: snapshot, diskTotalBytes: store.diskTotalBytes,
                         isLocked: store.desktopWidgetLockPosition, appearancePreference: store.appearancePreference,
                         visualSkin: store.effectiveVisualSkin)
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
                store.settings.removeObject(forKey: kind.defaultsOriginKey)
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
        store.settings.set(encoded, forKey: kind.defaultsOriginKey)
    }

    private func resolvedOrigin(
        for kind: DesktopWidgetCardKind,
        stackIndex: Int,
        size: NSSize
    ) -> NSPoint {
        if let store,
           !store.demoMode,
           let saved = store.settings.array(forKey: kind.defaultsOriginKey) as? [Double],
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
    /// Demo / snapshot presentations show a relative "updated just now" footer instead of a wall-clock
    /// time, so a static demo capture never disagrees with the system menu-bar clock.
    static func usesRelativeUpdateFooter(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        environment["CLEANNEST_DEMO"] == "1" || !(environment["CLEANNEST_SNAPSHOT"] ?? "").isEmpty
    }

    static func updateFooterText(generatedAt: Date, relative: Bool) -> String {
        relative ? CNL10n.string("刚刚更新") : CNL10n.format("更新于 %@", clockText(generatedAt))
    }

    /// Zero-padded 24-hour clock (`00:55`, never `0:55`) shared by the footer and incident timestamps.
    static func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    let kind: DesktopWidgetCardKind
    let snapshot: CleanNestWidgetSnapshot
    var diskTotalBytes: Int64 = 0
    var isLocked: Bool = false
    var showsLockControl: Bool = true
    var onToggleLock: (() -> Void)? = nil
    var onHoverChanged: ((Bool) -> Void)? = nil
    let onOpenDestination: (SidebarItem) -> Void
    let onOpenSpaceAdvisor: () -> Void
    var onHideCard: (() -> Void)? = nil

    private var effectiveColorScheme: ColorScheme {
        CNSurfaceTokens.resolvedEffectiveColorScheme(colorScheme, skin: visualSkin)
    }

    private var isDark: Bool {
        effectiveColorScheme == .dark
    }

    private var primaryTextColor: Color {
        CNSurfaceTokens.primaryInk(for: effectiveColorScheme)
    }

    private var secondaryTextColor: Color {
        CNSurfaceTokens.secondaryInk(for: effectiveColorScheme)
    }

    private var tertiaryTextColor: Color {
        CNSurfaceTokens.microLabelColor(for: effectiveColorScheme)
    }

    private var readableSuccessTint: Color {
        CNSurfaceTokens.auroraEmerald(for: effectiveColorScheme)
    }

    private var readableWarningTint: Color {
        isDark
            ? Color(red: 0.992, green: 0.769, blue: 0.220) // Luminous Amber
            : Color(red: 0.745, green: 0.412, blue: 0.075) // Kiln Amber Ink
    }

    private var kindAuroraAccent: Color {
        if visualSkin == .cosmic {
            return CNSurfaceTokens.cosmicAmberGold
        }
        switch kind {
        case .memoryAndModels: return CNSurfaceTokens.auroraIce(for: effectiveColorScheme)
        case .spaceAndWorkspace: return CNSurfaceTokens.auroraEmerald(for: effectiveColorScheme)
        case .runtimeGuard: return CNSurfaceTokens.auroraIndigo(for: effectiveColorScheme)
        }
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
        .monospacedDigit()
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
        let shadowFill: Color = {
            if visualSkin == .classic {
                return isDark
                    ? Color(red: 0.082, green: 0.094, blue: 0.130).opacity(0.96)
                    : Color.white.opacity(0.97)
            }
            if visualSkin == .cosmic {
                return CNSurfaceTokens.cosmicObsidianGlass.opacity(0.78)
            }
            return isDark
                ? Color(red: 0.0235, green: 0.0275, blue: 0.0431).opacity(0.72)
                : Color(red: 0.9725, green: 0.9647, blue: 0.9451).opacity(0.88)
        }()
        shape.fill(shadowFill)
            .shadow(
                color: isDark
                    ? Color.black.opacity(isHovering ? 0.50 : 0.40)
                    : Color(red: 0.353, green: 0.290, blue: 0.188).opacity(isHovering ? 0.15 : 0.10),
                radius: isHovering ? 7.0 : 6.0,
                y: isHovering ? 3.0 : 2.5
            )
    }

    @ViewBuilder
    private func cardBackdrop(shape: RoundedRectangle, radius: CGFloat) -> some View {
        // Pure SwiftUI continuous-squircle backdrop: physically eliminates
        // macOS WindowServer `.behindWindow` CABackdropLayer rectangular leakage outside the card contour.
        if visualSkin == .classic {
            shape.fill(
                isDark
                    ? Color(red: 0.082, green: 0.094, blue: 0.130).opacity(0.965)
                    : Color.white.opacity(0.97)
            )
        } else if visualSkin == .cosmic {
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: reduceTransparency
                            ? [Color(red: 0.055, green: 0.043, blue: 0.032), CNSurfaceTokens.cosmicObsidianGlass]
                            : [
                                Color(red: 0.068, green: 0.052, blue: 0.038).opacity(0.88),
                                CNSurfaceTokens.cosmicObsidianGlass.opacity(0.92)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                if !reduceTransparency {
                    shape.fill(
                        RadialGradient(
                            colors: [CNSurfaceTokens.cosmicAmberGold.opacity(isHovering ? 0.14 : 0.08), .clear],
                            center: UnitPoint(x: 0.12, y: 0.08),
                            startRadius: 4,
                            endRadius: 175
                        )
                    )
                    shape.fill(
                        LinearGradient(
                            colors: [CNSurfaceTokens.cosmicChampagne.opacity(0.065), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
            }
        } else {
            ZStack {
                if isDark {
                    // Pure Obsidian Night Aurora Hypernova L2 glass surface (#05060A base, strictly 0.00 FPS static)
                    shape.fill(
                        LinearGradient(
                            colors: reduceTransparency
                                ? [Color(red: 0.032, green: 0.038, blue: 0.058), Color(red: 0.0196, green: 0.0235, blue: 0.0392)]
                                : [
                                    Color(red: 0.036, green: 0.044, blue: 0.070).opacity(0.95),
                                    Color(red: 0.0196, green: 0.0235, blue: 0.0392).opacity(0.97)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    if !reduceTransparency {
                        shape.fill(
                            RadialGradient(
                                colors: [CNSurfaceTokens.auroraEmerald(for: .dark).opacity(isHovering ? 0.22 : 0.14), .clear],
                                center: UnitPoint(x: 0.08, y: 0.06),
                                startRadius: 4,
                                endRadius: 190
                            )
                        )
                        shape.fill(
                            RadialGradient(
                                colors: [CNSurfaceTokens.auroraIce(for: .dark).opacity(isHovering ? 0.18 : 0.11), .clear],
                                center: UnitPoint(x: 0.88, y: 0.12),
                                startRadius: 4,
                                endRadius: 175
                            )
                        )
                        shape.fill(
                            RadialGradient(
                                colors: [CNSurfaceTokens.auroraIndigo(for: .dark).opacity(isHovering ? 0.15 : 0.09), .clear],
                                center: UnitPoint(x: 0.92, y: 0.92),
                                startRadius: 4,
                                endRadius: 175
                            )
                        )
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.085), Color.white.opacity(0.015), Color.clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    }
                } else {
                    // Warm Porcelain (#F6F4EE) Mother-of-Pearl Prism Glaze (strictly 0.00 FPS static)
                    shape.fill(
                        LinearGradient(
                            colors: reduceTransparency
                                ? [Color.white, Color(red: 0.9647, green: 0.9569, blue: 0.9333)]
                                : [
                                    Color(red: 0.996, green: 0.992, blue: 0.984).opacity(0.97),
                                    Color(red: 0.978, green: 0.972, blue: 0.958).opacity(0.96),
                                    Color(red: 0.9647, green: 0.9569, blue: 0.9333).opacity(0.97)
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    if !reduceTransparency {
                        shape.fill(
                            RadialGradient(
                                colors: [CNSurfaceTokens.auroraEmerald(for: .light).opacity(isHovering ? 0.14 : 0.09), .clear],
                                center: UnitPoint(x: 0.10, y: 0.08),
                                startRadius: 4,
                                endRadius: 185
                            )
                        )
                        shape.fill(
                            RadialGradient(
                                colors: [CNSurfaceTokens.auroraIce(for: .light).opacity(isHovering ? 0.15 : 0.10), .clear],
                                center: UnitPoint(x: 0.90, y: 0.88),
                                startRadius: 4,
                                endRadius: 185
                            )
                        )
                        shape.fill(
                            RadialGradient(
                                colors: [CNSurfaceTokens.auroraAmber(for: .light).opacity(isHovering ? 0.09 : 0.055), .clear],
                                center: UnitPoint(x: 0.86, y: 0.12),
                                startRadius: 4,
                                endRadius: 145
                            )
                        )
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.55), Color.clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cardRimOverlay(shape: RoundedRectangle) -> some View {
        if visualSkin == .classic {
            shape.strokeBorder(
                isHovering
                    ? CNSurfaceTokens.classicPrimaryAccent(for: effectiveColorScheme).opacity(0.75)
                    : CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: effectiveColorScheme),
                lineWidth: 1.0
            )
        } else if visualSkin == .cosmic {
            shape.strokeBorder(
                isHovering
                    ? CNSurfaceTokens.cosmicAmberGold.opacity(0.55)
                    : CNSurfaceTokens.cosmicCopperHairline,
                lineWidth: 0.65
            )
        } else if !reduceTransparency {
            // Permanent luminous quad-spectral squircle rim + starship L-reticles strictly inside card bounds (zero rectangular bleed)
            ZStack {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            CNSurfaceTokens.auroraEmerald(for: effectiveColorScheme).opacity(isHovering ? 0.92 : (isDark ? 0.62 : 0.50)),
                            CNSurfaceTokens.auroraIce(for: effectiveColorScheme).opacity(isHovering ? 0.96 : (isDark ? 0.68 : 0.56)),
                            CNSurfaceTokens.auroraIndigo(for: effectiveColorScheme).opacity(isHovering ? 0.84 : (isDark ? 0.48 : 0.36)),
                            CNSurfaceTokens.auroraAmber(for: effectiveColorScheme).opacity(isHovering ? 0.66 : (isDark ? 0.34 : 0.28))
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isHovering ? 1.45 : 1.15
                )
                CNStarshipCornerReticles(
                    colorScheme: effectiveColorScheme,
                    armLength: 7.5,
                    inset: 8,
                    lineWidth: 1.05
                )
            }
            .clipShape(shape)
        } else {
            shape.strokeBorder(
                CNSurfaceTokens.glassStroke(level: .l2Floating, scheme: effectiveColorScheme),
                lineWidth: 1.0
            )
        }
    }

    private var cardHeader: some View {
        HStack(spacing: 7.5) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(kindAuroraAccent.opacity(isDark ? 0.18 : 0.12))
                Image(systemName: kind.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(kindAuroraAccent)
            }
            .frame(width: 22, height: 22)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(kindAuroraAccent.opacity(isDark ? 0.34 : 0.24), lineWidth: 0.7)
            )

            Text(CNL10n.string(kind.headerTitle))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(primaryTextColor)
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
                        Circle().fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.045))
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
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(CleanNestFormatting.percent(mem.usedPercent))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .tracking(-0.7)
                    .monospacedDigit()
                    .foregroundStyle(primaryTextColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                // Headroom up to the 85% unified-memory waterline (`UnifiedMemorySandboxCalculator.safetyReserveRatio`).
                Text(CNL10n.format("85%% 水位余量 %@", CleanNestFormatting.memoryBytes(snapshot.safeModelHeadroomBytes)))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                hudStaticTag(
                    text: mem.highestComfortableTier?.displayName ?? CNL10n.string("受限"),
                    tint: mem.highestComfortableTier != nil ? readableSuccessTint : readableWarningTint
                )
                .fixedSize(horizontal: true, vertical: false)
            }

            DesktopWidgetMemoryBar(summary: mem, isDark: isDark, isCosmic: visualSkin == .cosmic)

            if snapshot.activeLocalModelNames.isEmpty {
                Text(CNL10n.string("当前未检出驻留本地模型"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
            } else {
                Button {
                    onOpenDestination(.models)
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: snapshot.activeLocalModelNames.first ?? "")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(secondaryTextColor)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if snapshot.activeLocalModelNames.count > 1 {
                            Text(verbatim: "+\(snapshot.activeLocalModelNames.count - 1)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(readableSuccessTint)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(readableSuccessTint.opacity(isDark ? 0.18 : 0.12), in: Capsule())
                                .fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var storageCardBody: some View {
        let totalBytes = max(diskTotalBytes, snapshot.storageBarBytes)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(
                    snapshot.apfsAvailableBytes > 0
                        ? CleanNestFormatting.bytes(snapshot.apfsAvailableBytes)
                        : CNL10n.string("等待读取")
                )
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .tracking(-0.7)
                .monospacedDigit()
                .foregroundStyle(primaryTextColor)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)

                Spacer(minLength: 4)

                Button {
                    onOpenSpaceAdvisor()
                } label: {
                    HStack(spacing: 4) {
                        Text(CNL10n.string("查看清理建议"))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                    }
                }
                .cnSecondaryGlassButton(size: .mini)
                .fixedSize(horizontal: true, vertical: false)
                .help(CNL10n.string("打开清理空间复核建议，点击不会直接删除文件"))
                .accessibilityLabel(CNL10n.string("查看清理建议"))
            }

            if totalBytes > 0 {
                DesktopWidgetStorageAuroraBar(
                    totalBytes: totalBytes,
                    freeBytes: snapshot.apfsAvailableBytes,
                    candidateBytes: snapshot.reclaimableCandidateBytes,
                    isDark: isDark,
                    isCosmic: visualSkin == .cosmic
                )
            }

            Text(
                snapshot.reclaimableCandidateBytes > 0
                    ? CNL10n.format("系统盘可用 · 可回收 %@", CleanNestFormatting.bytes(snapshot.reclaimableCandidateBytes))
                    : CNL10n.string("APFS 实时可用空间 · 点击可运行 7 维省空间诊断")
            )
            .font(.system(size: 10.5).monospacedDigit())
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string("孤儿 MCP"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tertiaryTextColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(verbatim: "\(snapshot.orphanMCPCount)")
                            .font(.system(size: 25, weight: .semibold, design: .rounded))
                            .tracking(-0.5)
                            .monospacedDigit()
                            .foregroundStyle(snapshot.orphanMCPCount > 0 ? readableWarningTint : readableSuccessTint)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                    .frame(width: 0.75, height: 30)

                Button {
                    onOpenDestination(.portRadar)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string("监听端口"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tertiaryTextColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(verbatim: "\(snapshot.listeningPortCount)")
                            .font(.system(size: 25, weight: .semibold, design: .rounded))
                            .tracking(-0.5)
                            .monospacedDigit()
                            .foregroundStyle(primaryTextColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()
            }

            if let incident = snapshot.latestIncidentSummary {
                // Historical capture: always show when it happened so it never reads as the live pressure state.
                Text(
                    snapshot.latestIncidentAt.map {
                        CNL10n.format("最近黑匣子（%@）：%@", Self.clockText($0), IncidentSummaryNormalizer.humanized(incident))
                    } ?? CNL10n.format("最近黑匣子：%@", IncidentSummaryNormalizer.humanized(incident))
                )
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(readableWarningTint)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(CNL10n.string("最近黑匣子：运行平稳，无异常抓拍"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
            }
        }
    }

    private func hudStaticTag(text: String, tint: Color) -> some View {
        HStack(spacing: 4.5) {
            Circle()
                .fill(tint)
                .frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isDark ? tint : primaryTextColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(isDark ? 0.13 : 0.10), in: Capsule())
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
            Text(Self.updateFooterText(generatedAt: snapshot.generatedAt, relative: Self.usesRelativeUpdateFooter()))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(tertiaryTextColor)
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(kindAuroraAccent)
                    .frame(width: 5.5, height: 5.5)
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
            showsLockControl: true,
            onToggleLock: onToggleLock,
            onHoverChanged: onHoverChanged,
            onOpenDestination: onOpenDestination,
            onOpenSpaceAdvisor: onOpenSpaceAdvisor,
            onHideCard: onHideCard
        )
        .padding(DesktopWidgetCardKind.shadowOutset)
        .frame(width: kind.panelSize.width, height: kind.panelSize.height)
        .environment(\.cnVisualSkin, viewModel.visualSkin)
        .tint(viewModel.visualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : nil)
        .preferredColorScheme(CNSurfaceTokens.resolvedColorScheme(for: viewModel.appearancePreference, skin: viewModel.visualSkin))
        // Re-identify the NSPanel root on skin change so every cached token re-resolves instantly.
        .id(viewModel.visualSkin)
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

private struct DesktopWidgetStorageAuroraBar: View {
    let totalBytes: Int64
    let freeBytes: Int64
    let candidateBytes: Int64
    let isDark: Bool
    var isCosmic: Bool = false

    var body: some View {
        let scheme: ColorScheme = isDark ? .dark : .light
        GeometryReader { proxy in
            let w = max(0, proxy.size.width)
            if w >= 12 && totalBytes > 0 {
                let clampedFree = min(totalBytes, max(0, freeBytes))
                let usedTotal = max(0, totalBytes - clampedFree)
                let clampedCandidate = min(usedTotal, max(0, candidateBytes))
                let coreUsed = max(0, usedTotal - clampedCandidate)
                let coreWidth = max(4, w * CGFloat(Double(coreUsed) / Double(totalBytes)))
                let candWidth = clampedCandidate > 0 ? max(4, w * CGFloat(Double(clampedCandidate) / Double(totalBytes))) : 0
                let tipX = min(w - 2, coreWidth + candWidth)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.065))
                        .frame(height: 5.5)

                    HStack(spacing: 1.5) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: isCosmic
                                        ? [CNSurfaceTokens.cosmicCopperGlow, CNSurfaceTokens.cosmicAmberGold]
                                        : [
                                            CNSurfaceTokens.auroraIce(for: scheme),
                                            CNSurfaceTokens.auroraIndigo(for: scheme)
                                        ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: coreWidth, height: 5.5)

                        if candWidth > 0 {
                            Capsule()
                                .fill(isCosmic ? CNSurfaceTokens.cosmicChampagne : CNSurfaceTokens.auroraEmerald(for: scheme))
                                .frame(width: min(candWidth, max(0, w - coreWidth - 1.5)), height: 5.5)
                        }
                    }

                    // Soft leading endpoint glint (strictly flat bar, zero spherical handle)
                    Capsule()
                        .fill(isCosmic ? CNSurfaceTokens.cosmicChampagne : (isDark ? Color.white.opacity(0.85) : CNSurfaceTokens.auroraEmerald(for: .light)))
                        .frame(width: 5, height: 5.5)
                        .shadow(color: (isCosmic ? CNSurfaceTokens.cosmicAmberGold : CNSurfaceTokens.auroraIce(for: scheme)).opacity(isDark ? 0.62 : 0.32), radius: 4)
                        .offset(x: max(0, tipX - 5))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}

private struct DesktopWidgetMemoryBar: View {
    let summary: WidgetMemorySandboxSummary
    let isDark: Bool
    var isCosmic: Bool = false

    private struct Segment: Identifiable {
        let id: MemorySandboxBucketKind
        let width: CGFloat
    }

    private func auroraColor(for bucket: MemorySandboxBucketKind) -> Color {
        let scheme: ColorScheme = isDark ? .dark : .light
        if isCosmic {
            switch bucket {
            case .kernelWiredAndCompressed:
                return CNSurfaceTokens.cosmicCopperGlow.opacity(0.85)
            case .localModelRuntime:
                return CNSurfaceTokens.cosmicChampagne
            case .agentAndMCPStack:
                return CNSurfaceTokens.cosmicAmberGold
            case .containersAndVMs:
                return Color(red: 0.62, green: 0.45, blue: 0.32)
            case .generalApps:
                return CNSurfaceTokens.cosmicSecondaryInk.opacity(0.45)
            case .freeAndReclaimable:
                return Color.white.opacity(0.14)
            }
        }
        switch bucket {
        case .kernelWiredAndCompressed:
            return CNSurfaceTokens.auroraIndigo(for: scheme)
        case .localModelRuntime:
            return CNSurfaceTokens.auroraEmerald(for: scheme)
        case .agentAndMCPStack:
            return CNSurfaceTokens.auroraIce(for: scheme)
        case .containersAndVMs:
            return isDark ? Color(red: 0.376, green: 0.647, blue: 0.980).cosmicWarm(Color(red: 0.980, green: 0.740, blue: 0.529)) : Color(red: 0.251, green: 0.569, blue: 0.776).cosmicWarm(Color(red: 0.776, green: 0.568, blue: 0.419))
        case .generalApps:
            return isDark ? Color.white.opacity(0.32) : Color(red: 0.48, green: 0.50, blue: 0.55).opacity(0.55)
        case .freeAndReclaimable:
            return isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
        }
    }

    var body: some View {
        let scheme: ColorScheme = isDark ? .dark : .light
        GeometryReader { proxy in
            let totalWidth = max(0, proxy.size.width)
            let segments = computeSegments(totalWidth: totalWidth)
            let consumedWidth = segments.reduce(CGFloat(0)) { $0 + $1.width } + CGFloat(max(0, segments.count - 1)) * 1.5
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.065))
                    .frame(height: 5.5)

                HStack(spacing: 1.5) {
                    ForEach(segments) { segment in
                        Capsule()
                            .fill(auroraColor(for: segment.id))
                            .frame(width: segment.width, height: 5.5)
                    }
                }
                .clipShape(Capsule())

                if consumedWidth > 6 {
                    let tipX = min(totalWidth, consumedWidth)
                    Capsule()
                        .fill(isCosmic ? CNSurfaceTokens.cosmicChampagne : (isDark ? Color.white.opacity(0.82) : CNSurfaceTokens.auroraIce(for: .light)))
                        .frame(width: 4.5, height: 5.5)
                        .shadow(color: (isCosmic ? CNSurfaceTokens.cosmicAmberGold : CNSurfaceTokens.auroraEmerald(for: scheme)).opacity(isDark ? 0.62 : 0.30), radius: 4)
                        .offset(x: max(0, tipX - 4.5))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 9)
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

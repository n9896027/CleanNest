import AppKit
import Combine
import Foundation
import SwiftUI
import CleanNestCore

// MARK: - Drag State Machine & Multi-Screen Origin Persistence (Testable, Non-Activating)

enum ProFloatingCapsuleDragStep: Equatable {
    case pendingClick
    case dragging(NSPoint)
}

enum ProFloatingCapsuleDragCompletion: Equatable {
    case didClick
    case didDrag
}

/// Deterministic dynamic sizing policy for the floating telemetry capsule `NSPanel`.
/// Eliminates fixed-width truncation across zh-Hans / zh-Hant / en long strings while
/// suppressing horizontal jitter on 1-second numeric refreshes via 8pt quantization and
/// shrink hysteresis (> 16pt).
struct ProFloatingCapsuleSizingPolicy {
    /// Generous transparent outer margin around the visible capsule so soft drop shadows
    /// and hover aurora halos decay completely to alpha = 0 well before the panel edge.
    static let shadowOutset: CGFloat = 24
    static let minimumPanelWidth: CGFloat = 420
    static let maximumPanelWidth: CGFloat = 940
    static let minimumPanelHeight: CGFloat = 94
    static let horizontalSafetyAllowance: CGFloat = 8
    static let widthQuantum: CGFloat = 8
    static let shrinkHysteresisThreshold: CGFloat = 16

    static var minimumPanelSize: NSSize {
        NSSize(width: minimumPanelWidth, height: minimumPanelHeight)
    }

    static func measureFittingSize(of hostingView: NSView) -> NSSize {
        hostingView.invalidateIntrinsicContentSize()
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let intrinsic = hostingView.intrinsicContentSize
        let measuredWidth = max(
            fitting.width.isFinite ? fitting.width : 0,
            (intrinsic.width.isFinite && intrinsic.width > 0) ? intrinsic.width : 0
        )
        let measuredHeight = max(
            fitting.height.isFinite ? fitting.height : 0,
            (intrinsic.height.isFinite && intrinsic.height > 0) ? intrinsic.height : 0
        )
        return NSSize(width: measuredWidth, height: measuredHeight)
    }

    static func quantizedSize(fittingSize: NSSize) -> NSSize {
        let safeWidth = fittingSize.width.isFinite ? fittingSize.width : minimumPanelWidth
        let safeHeight = fittingSize.height.isFinite ? fittingSize.height : minimumPanelHeight
        let rawWidth = max(minimumPanelWidth, ceil(safeWidth + horizontalSafetyAllowance))
        let quantizedWidth = min(
            maximumPanelWidth,
            ceil(rawWidth / widthQuantum) * widthQuantum
        )
        let rawHeight = max(minimumPanelHeight, ceil(safeHeight))
        let quantizedHeight = ceil(rawHeight / 2) * 2
        return NSSize(width: quantizedWidth, height: quantizedHeight)
    }

    static func stabilizedSize(
        currentSize: NSSize?,
        fittingSize: NSSize,
        forceShrink: Bool = false
    ) -> NSSize {
        let target = quantizedSize(fittingSize: fittingSize)
        guard let currentSize else {
            return target
        }
        let nextWidth: CGFloat
        if target.width > currentSize.width {
            nextWidth = target.width
        } else if forceShrink || (currentSize.width - target.width) > shrinkHysteresisThreshold {
            nextWidth = target.width
        } else {
            nextWidth = currentSize.width
        }
        let nextHeight = abs(target.height - currentSize.height) >= 2 ? target.height : currentSize.height
        return NSSize(width: nextWidth, height: nextHeight)
    }

    static func resizedFrame(
        currentFrame: NSRect,
        targetSize: NSSize,
        visibleFrames: [NSRect],
        shadowOutset: CGFloat = shadowOutset
    ) -> NSRect {
        let dw = targetSize.width - currentFrame.width
        let dh = targetSize.height - currentFrame.height
        let proposedOrigin = NSPoint(
            x: (currentFrame.origin.x - dw / 2).rounded(),
            y: (currentFrame.origin.y - dh / 2).rounded()
        )
        let clampedOrigin = ProFloatingCapsuleDragStateMachine.clampOrigin(
            proposedOrigin,
            size: targetSize,
            visibleFrames: visibleFrames,
            shadowOutset: shadowOutset
        )
        return NSRect(origin: clampedOrigin, size: targetSize)
    }
}

/// Deterministic drag-vs-click state machine for the borderless `.nonactivatingPanel` telemetry capsule.
/// Mirrors `DesktopWidgetPanel`'s verified event model so dragging works reliably even when `canBecomeKey == false`.
struct ProFloatingCapsuleDragStateMachine {
    let threshold: CGFloat
    let shadowOutset: CGFloat
    private(set) var startScreenPoint: NSPoint?
    private(set) var startWindowOrigin: NSPoint?
    private(set) var isDragging: Bool = false

    init(threshold: CGFloat = 3.5, shadowOutset: CGFloat = ProFloatingCapsuleSizingPolicy.shadowOutset) {
        self.threshold = threshold
        self.shadowOutset = shadowOutset
    }

    mutating func begin(screenPoint: NSPoint, windowOrigin: NSPoint, allowsDrag: Bool = true) {
        if allowsDrag {
            startScreenPoint = screenPoint
            startWindowOrigin = windowOrigin
            isDragging = false
        } else {
            reset()
        }
    }

    mutating func update(
        screenPoint: NSPoint,
        panelSize: NSSize,
        visibleFrames: [NSRect],
        margin: CGFloat = 8
    ) -> ProFloatingCapsuleDragStep {
        guard let startScreen = startScreenPoint,
              let startOrigin = startWindowOrigin else {
            return .pendingClick
        }
        let dx = screenPoint.x - startScreen.x
        let dy = screenPoint.y - startScreen.y

        if !isDragging {
            guard CGFloat(Foundation.hypot(Double(dx), Double(dy))) >= threshold else {
                return .pendingClick
            }
            isDragging = true
        }

        let rawOrigin = NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
        let clamped = Self.clampOrigin(
            rawOrigin,
            size: panelSize,
            visibleFrames: visibleFrames,
            margin: margin,
            shadowOutset: shadowOutset
        )
        return .dragging(clamped)
    }

    mutating func end() -> ProFloatingCapsuleDragCompletion {
        let wasDragging = isDragging
        reset()
        return wasDragging ? .didDrag : .didClick
    }

    mutating func reset() {
        startScreenPoint = nil
        startWindowOrigin = nil
        isDragging = false
    }

    /// Clamps a proposed panel origin to the visible frame of the screen that owns its center
    /// (or has the largest intersection area), enabling smooth multi-display dragging without
    /// ever losing the capsule off-screen.
    static func clampOrigin(
        _ raw: NSPoint,
        size: NSSize,
        visibleFrames: [NSRect],
        margin: CGFloat = 8,
        shadowOutset: CGFloat = ProFloatingCapsuleSizingPolicy.shadowOutset
    ) -> NSPoint {
        let fallbackFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let safeRaw = NSPoint(
            x: raw.x.isFinite ? raw.x : fallbackFrame.midX - size.width / 2,
            y: raw.y.isFinite ? raw.y : fallbackFrame.maxY - size.height - 18
        )
        let candidateRect = NSRect(origin: safeRaw, size: size)
        let center = NSPoint(x: candidateRect.midX, y: candidateRect.midY)

        let targetFrame: NSRect
        if let containing = visibleFrames.first(where: { $0.contains(center) }) {
            targetFrame = containing
        } else if let bestOverlap = visibleFrames.max(by: { lhs, rhs in
            let li = lhs.intersection(candidateRect)
            let ri = rhs.intersection(candidateRect)
            let la = li.isNull ? 0 : li.width * li.height
            let ra = ri.isNull ? 0 : ri.width * ri.height
            if la != ra { return la < ra }
            let ld = Foundation.hypot(Double(center.x - lhs.midX), Double(center.y - lhs.midY))
            let rd = Foundation.hypot(Double(center.x - rhs.midX), Double(center.y - rhs.midY))
            return ld > rd
        }) {
            targetFrame = bestOverlap
        } else {
            targetFrame = fallbackFrame
        }

        let minX = targetFrame.minX + margin - shadowOutset
        let maxX = max(minX, targetFrame.maxX - size.width - margin + shadowOutset)
        let minY = targetFrame.minY + margin - shadowOutset
        let maxY = max(minY, targetFrame.maxY - size.height - margin + shadowOutset)

        return NSPoint(
            x: min(maxX, max(minX, safeRaw.x)),
            y: min(maxY, max(minY, safeRaw.y))
        )
    }
}

/// Injectable `UserDefaults` persistence for the telemetry capsule position (zero mutation of `AppStore`).
final class ProFloatingCapsuleOriginStore {
    static let defaultOriginKey = "proFloatingHUDOrigin"

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = defaultOriginKey) {
        self.defaults = defaults
        self.key = key
    }

    func save(_ origin: NSPoint) {
        guard origin.x.isFinite, origin.y.isFinite else { return }
        defaults.set(NSStringFromPoint(origin), forKey: key)
    }

    func loadRawOrigin() -> NSPoint? {
        guard let saved = defaults.string(forKey: key), !saved.isEmpty else { return nil }
        let point = NSPointFromString(saved)
        guard point.x.isFinite, point.y.isFinite else { return nil }
        return point
    }

    func resolvedInitialOrigin(
        for size: NSSize,
        visibleFrames: [NSRect],
        primaryVisibleFrame: NSRect?,
        shadowOutset: CGFloat = ProFloatingCapsuleSizingPolicy.shadowOutset
    ) -> NSPoint {
        if let saved = loadRawOrigin(),
           visibleFrames.contains(where: { $0.insetBy(dx: -48, dy: -48).contains(saved) }) {
            return ProFloatingCapsuleDragStateMachine.clampOrigin(
                saved,
                size: size,
                visibleFrames: visibleFrames,
                shadowOutset: shadowOutset
            )
        }
        let visible = primaryVisibleFrame ?? visibleFrames.first ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 16
        )
    }
}

// MARK: - Lightweight Non-Activating Borderless Telemetry Capsule Controller

/// Lightweight borderless floating optical capsule HUD (`NSPanel`).
///
/// Strict memory & 0-FPS invariants:
/// - Never allocates an `NSPanel` until `store.proFloatingHUDEnabled` is explicitly true.
/// - Destroys panel and cancels all subscriptions immediately when disabled.
/// - Never starts high-frequency animations when hidden, occluded, or Reduce Motion is active.
@MainActor
final class ProFloatingHUDController {
    private weak var store: AppStore?
    private var panel: ProFloatingCapsulePanel?
    private var hostingView: ProFloatingCapsuleHostingView<ProFloatingCapsuleSkinHost>?
    private var cancellables = Set<AnyCancellable>()
    private var readoutCancellables = Set<AnyCancellable>()
    private var pendingResizeAfterDrag = false
    private let originStore: ProFloatingCapsuleOriginStore

    nonisolated static let shadowOutset: CGFloat = ProFloatingCapsuleSizingPolicy.shadowOutset

    init(defaults: UserDefaults = .standard) {
        self.originStore = ProFloatingCapsuleOriginStore(defaults: defaults)
    }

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

        Publishers.CombineLatest4(
            store.$preferredVisualSkin,
            store.$isCosmicPreviewActive,
            store.$proLicenseOverview,
            store.$forcedVisualSkinOverride
        )
        .receive(on: RunLoop.main)
        .sink { [weak self, weak store] _, _, _, _ in
            guard let self, let store, let panel = self.panel else { return }
            panel.appearance = CNSurfaceTokens.resolvedNSAppearance(
                for: store.appearancePreference,
                skin: store.effectiveVisualSkin
            )
        }
        .store(in: &cancellables)
    }

    func disconnect() {
        cancellables.removeAll()
        readoutCancellables.removeAll()
        destroyPanel()
        store = nil
    }

    /// Deterministic benchmark entry point: mounts the real `ProFloatingCapsulePanel`
    /// directly on screen without mutating protected `AppStore` license/HUD flags.
    @discardableResult
    func mountPanelForBenchmark(store: AppStore) -> ProFloatingCapsulePanel? {
        disconnect()
        self.store = store
        syncPanel(visible: true, appearance: store.appearancePreference)
        if let panel {
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
        }
        return panel
    }

    func unmountBenchmarkPanel() {
        disconnect()
    }

    private func syncPanel(visible: Bool, appearance: AppAppearancePreference) {
        guard visible, let store else {
            destroyPanel()
            return
        }

        if let existing = panel {
            existing.appearance = CNSurfaceTokens.resolvedNSAppearance(for: appearance, skin: store.effectiveVisualSkin)
            updatePanelSizeIfNeeded(forceShrink: false)
            existing.orderFrontRegardless()
            return
        }

        let readout = CapsuleReadoutModel(store)
        let rootView = ProFloatingCapsuleSkinHost(
            store: store,
            model: readout,
            outerPadding: Self.shadowOutset,
            onVisibilityChange: { [weak self, weak store] state in
                guard self?.panel != nil, let store, store.proFloatingHUDEnabled else { return }
                readout.updateSleep(state)
                store.updateTelemetrySurfaceVisibility(state.visibility, for: .proFloatingCapsule, sampling: state.allowsSampling)
            },
            onOpenCockpit: { [weak store] in
                store?.openProCockpit(section: .turboAndTelemetry)
            },
            onClose: { [weak store] in
                store?.setProFloatingHUDEnabled(false)
            }
        )

        let hosting = ProFloatingCapsuleHostingView(rootView: rootView)
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.hitInset = Self.shadowOutset
        hosting.wantsLayer = true
        hosting.layer?.isOpaque = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        let initialSize = ProFloatingCapsuleSizingPolicy.stabilizedSize(
            currentSize: nil,
            fittingSize: ProFloatingCapsuleSizingPolicy.measureFittingSize(of: hosting)
        )
        let visibleFrames = NSScreen.screens.map(\.visibleFrame)
        let origin = originStore.resolvedInitialOrigin(
            for: initialSize,
            visibleFrames: visibleFrames,
            primaryVisibleFrame: NSScreen.main?.visibleFrame,
            shadowOutset: Self.shadowOutset
        )
        let created = ProFloatingCapsulePanel(
            contentRect: NSRect(origin: origin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.level = .floating
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        created.isMovableByWindowBackground = false
        created.hidesOnDeactivate = false
        created.appearance = CNSurfaceTokens.resolvedNSAppearance(for: appearance, skin: store.effectiveVisualSkin)
        created.resolveVisibleFrames = {
            NSScreen.screens.map(\.visibleFrame)
        }
        created.onOriginCommitted = { [weak self] newOrigin in
            self?.originStore.save(newOrigin)
        }
        created.onDragStateChanged = { [weak self] isDragging in
            guard let self else { return }
            if !isDragging && self.pendingResizeAfterDrag {
                self.pendingResizeAfterDrag = false
                self.updatePanelSizeIfNeeded(forceShrink: false)
            }
        }

        hosting.frame = NSRect(origin: .zero, size: initialSize)
        hosting.autoresizingMask = [.width, .height]
        created.contentView = hosting
        panel = created
        hostingView = hosting

        readoutCancellables.removeAll()
        readout.$value
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.updatePanelSizeIfNeeded(forceShrink: false)
                }
            }
            .store(in: &readoutCancellables)

        created.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in
            self?.updatePanelSizeIfNeeded(forceShrink: false)
        }
    }

    private func updatePanelSizeIfNeeded(forceShrink: Bool) {
        guard let panel, let hostingView else { return }
        if panel.isCurrentlyDragging {
            pendingResizeAfterDrag = true
            return
        }
        let fitting = ProFloatingCapsuleSizingPolicy.measureFittingSize(of: hostingView)
        guard fitting.width > 0, fitting.height > 0 else { return }
        let targetSize = ProFloatingCapsuleSizingPolicy.stabilizedSize(
            currentSize: panel.frame.size,
            fittingSize: fitting,
            forceShrink: forceShrink
        )
        guard abs(targetSize.width - panel.frame.width) >= 1
            || abs(targetSize.height - panel.frame.height) >= 1 else {
            return
        }
        let frames = panel.resolveVisibleFrames?() ?? NSScreen.screens.map(\.visibleFrame)
        let nextFrame = ProFloatingCapsuleSizingPolicy.resizedFrame(
            currentFrame: panel.frame,
            targetSize: targetSize,
            visibleFrames: frames,
            shadowOutset: Self.shadowOutset
        )
        panel.setFrame(nextFrame, display: true)
        originStore.save(nextFrame.origin)
    }

    private func destroyPanel() {
        readoutCancellables.removeAll()
        pendingResizeAfterDrag = false
        if let existing = panel {
            originStore.save(existing.frame.origin)
            existing.orderOut(nil)
            existing.contentView = nil
            panel = nil
            hostingView = nil
            store?.updateTelemetrySurfaceVisibility(.closedReleased, for: .proFloatingCapsule)
        }
    }
}

final class ProFloatingCapsuleHostingView<Content: View>: NSHostingView<Content> {
    var hitInset: CGFloat = ProFloatingHUDController.shadowOutset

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
        let capsuleRect = bounds.insetBy(dx: hitInset, dy: hitInset)
        guard capsuleRect.contains(point) else {
            return nil
        }
        return super.hitTest(point)
    }
}

/// Custom non-activating borderless `NSPanel` supporting thresholded drag-vs-click separation,
/// multi-display clamping, cursor feedback, and trailing click cancellation without stealing focus.
final class ProFloatingCapsulePanel: NSPanel {
    var allowsCapsuleDrag: Bool = true
    var resolveVisibleFrames: (() -> [NSRect])?
    var onOriginCommitted: ((NSPoint) -> Void)?
    var onDragStateChanged: ((Bool) -> Void)?

    private var dragStateMachine = ProFloatingCapsuleDragStateMachine(
        threshold: 3.5,
        shadowOutset: ProFloatingHUDController.shadowOutset
    )

    var isCurrentlyDragging: Bool { dragStateMachine.isDragging }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Programmatic / test entry point driving the exact drag pipeline without hijacking hardware pointer.
    @discardableResult
    func handleSyntheticDragSequence(
        startScreenPoint: NSPoint,
        dragScreenPoints: [NSPoint],
        visibleFrames: [NSRect]
    ) -> (finalOrigin: NSPoint, didDrag: Bool) {
        dragStateMachine.begin(screenPoint: startScreenPoint, windowOrigin: frame.origin, allowsDrag: allowsCapsuleDrag)
        var engaged = false
        for pt in dragScreenPoints {
            if case .dragging(let nextOrigin) = dragStateMachine.update(
                screenPoint: pt,
                panelSize: frame.size,
                visibleFrames: visibleFrames
            ) {
                if !engaged {
                    engaged = true
                    onDragStateChanged?(true)
                }
                setFrameOrigin(nextOrigin)
            }
        }
        let completion = dragStateMachine.end()
        if completion == .didDrag {
            onDragStateChanged?(false)
            onOriginCommitted?(frame.origin)
            return (frame.origin, true)
        }
        return (frame.origin, false)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let allow = allowsCapsuleDrag && !event.modifierFlags.contains(.control)
            dragStateMachine.begin(
                screenPoint: NSEvent.mouseLocation,
                windowOrigin: frame.origin,
                allowsDrag: allow
            )
            super.sendEvent(event)

        case .leftMouseDragged:
            guard allowsCapsuleDrag else {
                super.sendEvent(event)
                return
            }
            let wasDragging = dragStateMachine.isDragging
            let frames = resolveVisibleFrames?() ?? NSScreen.screens.map(\.visibleFrame)
            let step = dragStateMachine.update(
                screenPoint: NSEvent.mouseLocation,
                panelSize: frame.size,
                visibleFrames: frames
            )
            switch step {
            case .pendingClick:
                super.sendEvent(event)
            case .dragging(let nextOrigin):
                if !wasDragging {
                    NSCursor.closedHand.push()
                    onDragStateChanged?(true)
                }
                setFrameOrigin(nextOrigin)
            }

        case .leftMouseUp:
            let completion = dragStateMachine.end()
            if completion == .didDrag {
                NSCursor.pop()
                onDragStateChanged?(false)
                onOriginCommitted?(frame.origin)
                // Cancel any pressed SwiftUI button cleanly so drag release never triggers click actions.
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

extension SurfaceVisibilityState {
    static func floatingCapsule(windowVisible: Bool, occlusionVisible: Bool) -> Self {
        guard windowVisible else { return .hidden }
        return occlusionVisible ? .visibleUnoccluded : .occluded
    }
}

private struct ProFloatingCapsuleSkinHost: View {
    @ObservedObject var store: AppStore
    let model: CapsuleReadoutModel
    let outerPadding: CGFloat
    let onVisibilityChange: (MotionEnvironment) -> Void
    let onOpenCockpit: () -> Void
    let onClose: () -> Void

    var body: some View {
        ProFloatingCapsuleHUDView(
            model: model,
            outerPadding: outerPadding,
            onVisibilityChange: onVisibilityChange,
            onOpenCockpit: onOpenCockpit,
            onClose: onClose
        )
        .environment(\.cnVisualSkin, store.effectiveVisualSkin)
        .tint(store.effectiveVisualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : nil)
        .preferredColorScheme(CNSurfaceTokens.resolvedColorScheme(for: store.appearancePreference, skin: store.effectiveVisualSkin))
        // Re-identify the NSPanel root on skin change so every cached token re-resolves instantly.
        .id(store.effectiveVisualSkin)
    }
}

private struct ProFloatingCapsuleHUDView: View {
    @ObservedObject var model: CapsuleReadoutModel
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false
    @State private var isCloseHovered = false
    var forceHoverPreview: Bool = false
    var outerPadding: CGFloat = 8
    var overrideSnapshot: CapsuleReadout? = nil
    let onVisibilityChange: (MotionEnvironment) -> Void
    let onOpenCockpit: () -> Void
    let onClose: () -> Void

    var body: some View {
        let snapshot = overrideSnapshot ?? model.value
        let alarm = snapshot.mode.alarm
        let effectiveScheme = CNSurfaceTokens.resolvedEffectiveColorScheme(colorScheme, skin: visualSkin)
        let isDark = effectiveScheme == .dark
        let hovered = isHovered || forceHoverPreview
        let statusAccent: Color = alarm
            ? CNTheme.warning
            : CNSurfaceTokens.auroraEmerald(for: effectiveScheme)
        let primaryInk = CNSurfaceTokens.primaryInk(for: effectiveScheme)
        let secondaryInk = CNSurfaceTokens.secondaryInk(for: effectiveScheme)
        let microInk = CNSurfaceTokens.microLabelColor(for: effectiveScheme)

        HStack(spacing: 10) {
            // Subtle tactile drag handle glyph + aurora spectral live beacon
            HStack(spacing: 6) {
                VStack(spacing: 2.0) {
                    HStack(spacing: 2.0) {
                        Circle().frame(width: 1.9, height: 1.9)
                        Circle().frame(width: 1.9, height: 1.9)
                    }
                    HStack(spacing: 2.0) {
                        Circle().frame(width: 1.9, height: 1.9)
                        Circle().frame(width: 1.9, height: 1.9)
                    }
                    HStack(spacing: 2.0) {
                        Circle().frame(width: 1.9, height: 1.9)
                        Circle().frame(width: 1.9, height: 1.9)
                    }
                }
                .foregroundStyle(isDark ? Color.white.opacity(hovered ? 0.44 : 0.24) : Color.black.opacity(hovered ? 0.36 : 0.20))
                .accessibilityHidden(true)

                ZStack {
                    Circle()
                        .fill(statusAccent.opacity(isDark ? 0.36 : 0.24))
                        .frame(width: 14, height: 14)
                        .blur(radius: 2.6)
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    isDark ? Color.white.opacity(0.95) : Color.white,
                                    statusAccent
                                ],
                                center: UnitPoint(x: 0.35, y: 0.30),
                                startRadius: 0.5,
                                endRadius: 4.5
                            )
                        )
                        .frame(width: 7, height: 7)
                        .overlay(
                            Circle()
                                .strokeBorder(statusAccent.opacity(isDark ? 0.72 : 0.55), lineWidth: 0.7)
                        )
                }
                .accessibilityHidden(true)
            }
            .fixedSize()

            Button(action: onOpenCockpit) {
                HStack(spacing: 10) {
                    metricChip(
                        labelKey: "功耗",
                        value: snapshot.watts,
                        tint: alarm
                            ? CNTheme.warning
                            : CNSurfaceTokens.auroraEmerald(for: effectiveScheme),
                        microInk: microInk
                    )
                    dividerBar(isDark: isDark)
                    metricChip(
                        labelKey: snapshot.label,
                        value: snapshot.secondary,
                        tint: CNSurfaceTokens.auroraIce(for: effectiveScheme),
                        microInk: microInk
                    )
                    dividerBar(isDark: isDark)
                    metricChip(
                        labelKey: "模型",
                        value: "\(snapshot.count)",
                        tint: CNSurfaceTokens.auroraIndigo(for: effectiveScheme),
                        microInk: microInk
                    )
                    dividerBar(isDark: isDark)

                    HStack(spacing: 5) {
                        Image(systemName: alarm ? "exclamationmark.triangle.fill" : (snapshot.mode == .escort ? "bolt.shield.fill" : "shield"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(alarm ? CNTheme.warning : CNSurfaceTokens.auroraIce(for: effectiveScheme))
                            .fixedSize()
                        VStack(alignment: .leading, spacing: 0.5) {
                            Text(snapshot.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            if let time = snapshot.alarmTime {
                                Text(time.formatted(date: .omitted, time: .standard))
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(secondaryInk)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityElement(children: .combine)
                }
                .fixedSize(horizontal: true, vertical: false)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(CNL10n.string("点击返回 Pro 工作台"))

            closeCapsuleButton(isDark: isDark, primaryInk: primaryInk, secondaryInk: secondaryInk)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background {
            // Pure SwiftUI capsule surface: physically eliminates
            // WindowServer `.behindWindow` rectangular CABackdropLayer bleed on borderless NSPanel.
            ZStack {
                if visualSkin == .classic {
                    Capsule()
                        .fill(
                            isDark
                                ? Color(red: 0.090, green: 0.102, blue: 0.140).opacity(0.965)
                                : Color.white.opacity(0.97)
                        )
                } else if visualSkin == .cosmic {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: reduceTransparency
                                    ? [Color(red: 0.062, green: 0.048, blue: 0.036), CNSurfaceTokens.cosmicObsidianGlass]
                                    : [
                                        Color(red: 0.072, green: 0.055, blue: 0.040).opacity(0.88),
                                        CNSurfaceTokens.cosmicObsidianGlass.opacity(0.92)
                                    ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    if !reduceTransparency {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.cosmicCopperGlow.opacity(hovered ? 0.18 : 0.09),
                                        CNSurfaceTokens.cosmicAmberGold.opacity(hovered ? 0.12 : 0.05),
                                        Color.clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [CNSurfaceTokens.cosmicChampagne.opacity(0.08), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                    }
                } else if isDark {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: reduceTransparency
                                    ? [Color(red: 0.036, green: 0.042, blue: 0.064), Color(red: 0.0196, green: 0.0235, blue: 0.0392)]
                                    : [
                                        Color(red: 0.038, green: 0.046, blue: 0.072).opacity(0.95),
                                        Color(red: 0.0196, green: 0.0235, blue: 0.0392).opacity(0.97)
                                    ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    if !reduceTransparency {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.auroraEmerald(for: .dark).opacity(hovered ? 0.20 : 0.115),
                                        CNSurfaceTokens.auroraIce(for: .dark).opacity(hovered ? 0.16 : 0.095),
                                        CNSurfaceTokens.auroraIndigo(for: .dark).opacity(hovered ? 0.13 : 0.075),
                                        CNSurfaceTokens.auroraAmber(for: .dark).opacity(hovered ? 0.10 : 0.045)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        // Subtle top optical skylight reflection inside the capsule curvature
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.11), Color.white.opacity(0.02), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                    }
                } else {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: reduceTransparency
                                    ? [Color.white, Color(red: 0.9647, green: 0.9569, blue: 0.9333)]
                                    : [
                                        Color(red: 0.996, green: 0.992, blue: 0.984).opacity(0.97),
                                        Color(red: 0.9647, green: 0.9569, blue: 0.9333).opacity(0.96)
                                    ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    if !reduceTransparency {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.auroraEmerald(for: .light).opacity(hovered ? 0.14 : 0.08),
                                        CNSurfaceTokens.auroraIce(for: .light).opacity(hovered ? 0.14 : 0.08),
                                        CNSurfaceTokens.auroraAmber(for: .light).opacity(hovered ? 0.10 : 0.055)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.58), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                    }
                }
            }
            .shadow(
                color: visualSkin == .classic
                    ? (isDark ? Color.black.opacity(0.42) : Color.black.opacity(0.11))
                    : (visualSkin == .cosmic
                        ? (hovered ? CNSurfaceTokens.cosmicAmberGold.opacity(0.24) : Color.black.opacity(0.50))
                        : (isDark
                            ? (hovered ? CNSurfaceTokens.auroraIce(for: .dark).opacity(0.26) : Color.black.opacity(0.46))
                            : Color(red: 0.353, green: 0.290, blue: 0.188).opacity(hovered ? 0.18 : 0.12))),
                radius: hovered ? 7.2 : 6.5,
                y: 2.5
            )
        }
        .overlay {
            if visualSkin == .classic {
                Capsule()
                    .strokeBorder(
                        hovered
                            ? CNSurfaceTokens.classicPrimaryAccent(for: effectiveScheme).opacity(0.78)
                            : CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: effectiveScheme),
                        lineWidth: 1.0
                    )
            } else if visualSkin == .cosmic {
                Capsule()
                    .strokeBorder(
                        hovered
                            ? CNSurfaceTokens.cosmicAmberGold.opacity(0.60)
                            : CNSurfaceTokens.cosmicCopperHairline,
                        lineWidth: 0.65
                    )
            } else if !reduceTransparency {
                ZStack {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    CNSurfaceTokens.auroraEmerald(for: effectiveScheme).opacity(hovered ? 0.94 : (isDark ? 0.72 : 0.58)),
                                    CNSurfaceTokens.auroraIce(for: effectiveScheme).opacity(hovered ? 0.96 : (isDark ? 0.78 : 0.64)),
                                    Color(red: 1.00, green: 0.72, blue: 0.02).opacity(hovered ? 0.82 : (isDark ? 0.56 : 0.42)),
                                    CNSurfaceTokens.auroraRose(for: effectiveScheme).opacity(hovered ? 0.68 : (isDark ? 0.42 : 0.32))
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: hovered ? 1.5 : 1.2
                        )
                    Capsule()
                        .inset(by: 3.5)
                        .strokeBorder(
                            Color.white.opacity(isDark ? 0.08 : 0.32),
                            style: StrokeStyle(lineWidth: 0.55, dash: [14, 6])
                        )
                }
            } else {
                Capsule()
                    .strokeBorder(
                        CNSurfaceTokens.glassStroke(level: .l2Floating, scheme: effectiveScheme),
                        lineWidth: 1.0
                    )
            }
        }
        .padding(outerPadding)
        .fixedSize(horizontal: true, vertical: false)
        .onHover { isHovered = $0 }
        .background {
            MotionSurface { state in
                onVisibilityChange(state)
            }
        }
    }

    private func closeCapsuleButton(isDark: Bool, primaryInk: Color, secondaryInk: Color) -> some View {
        let iconColor = isCloseHovered ? primaryInk : secondaryInk
        let fillColor: Color = isDark
            ? Color.white.opacity(isCloseHovered ? 0.14 : 0.06)
            : Color.black.opacity(isCloseHovered ? 0.10 : 0.045)
        let strokeColor: Color = isDark
            ? Color.white.opacity(isCloseHovered ? 0.24 : 0.08)
            : Color.black.opacity(isCloseHovered ? 0.14 : 0.05)

        return Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(iconColor)
                .frame(width: 22, height: 22)
                .background(Circle().fill(fillColor))
                .overlay(Circle().strokeBorder(strokeColor, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { isCloseHovered = $0 }
        .help(CNL10n.string("关闭桌面遥测胶囊"))
        .accessibilityLabel(CNL10n.string("关闭桌面遥测胶囊"))
    }

    private func dividerBar(isDark: Bool) -> some View {
        Rectangle()
            .fill(isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.09))
            .frame(width: 0.75, height: 22)
            .fixedSize()
    }

    private func metricChip(labelKey: String, value: String, tint: Color, microInk: Color) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(CNL10n.string(labelKey))
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(microInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text(verbatim: value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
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
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.16 : 0.11))
                        .frame(width: 24, height: 24)
                    Image(systemName: "bolt.shield")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CNSurfaceTokens.auroraIce(for: colorScheme))
                }
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(CNL10n.string("Pro 工作台 · 先预演再执行"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                    Text(
                        reclaimable > 0
                            ? CNL10n.format("预计可腾退内存 %@ · 查看性能与温控预演", CleanNestFormatting.memoryBytes(reclaimable))
                            : CNL10n.string("查看可用功能 · 性能与温控 · 模型空间")
                    )
                    .font(.system(size: 10.5))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("PRO")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CNSurfaceTokens.auroraEmerald(for: colorScheme))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.16 : 0.12),
                        in: Capsule()
                    )
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.innerBlockRadius, showsShadow: false)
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
                        .foregroundStyle(CNSurfaceTokens.auroraEmerald(for: colorScheme))
                    Text("LLM Turbo")
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .cnGhostPillButton(isActive: true, size: .mini)

            Button {
                store.setProFloatingHUDEnabled(!store.proFloatingHUDEnabled)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.proFloatingHUDEnabled ? "capsule.fill" : "capsule")
                        .font(.system(size: 10, weight: .semibold))
                    Text(CNL10n.string("遥测胶囊"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .cnGhostPillButton(isActive: store.proFloatingHUDEnabled, size: .mini)

            Spacer(minLength: 4)

            Button {
                onClosePopover()
                store.openProCockpit()
            } label: {
                HStack(spacing: 3) {
                    Text(CNL10n.string("Pro 工作台"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 9, weight: .bold))
                }
            }
            .cnGhostPillButton(size: .mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.innerBlockRadius, showsShadow: false)
    }
}

/// Offscreen preview host exposing `ProFloatingCapsuleHUDView` without altering its private signature.
struct ProFloatingCapsulePreviewHost: View {
    @StateObject private var model: CapsuleReadoutModel
    var forceHoverPreview: Bool = false
    var outerPadding: CGFloat = ProFloatingHUDController.shadowOutset
    var overrideSnapshot: CapsuleReadout? = nil

    @MainActor
    init(
        store: AppStore,
        forceHoverPreview: Bool = false,
        outerPadding: CGFloat = ProFloatingHUDController.shadowOutset,
        overrideSnapshot: CapsuleReadout? = nil
    ) {
        _model = StateObject(wrappedValue: CapsuleReadoutModel(store))
        self.forceHoverPreview = forceHoverPreview
        self.outerPadding = outerPadding
        self.overrideSnapshot = overrideSnapshot
    }

    var body: some View {
        ProFloatingCapsuleHUDView(
            model: model,
            forceHoverPreview: forceHoverPreview,
            outerPadding: outerPadding,
            overrideSnapshot: overrideSnapshot,
            onVisibilityChange: { _ in },
            onOpenCockpit: {},
            onClose: {}
        )
    }
}

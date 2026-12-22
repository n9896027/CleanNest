import AppKit
import CleanNestCore
import SwiftUI
import os

/// Weak window keys and weak clients. Only mounted clients retain the observation.
@MainActor
final class WindowMotion {
    private static let windows = NSMapTable<NSWindow, WindowMotion>.weakToWeakObjects()
    private static weak var playing: MotionHost?
    private static let signposter = OSSignposter(subsystem: "CleanNest", category: "Motion")
    private let clients = NSHashTable<MotionHost>.weakObjects()
    private var observations: [(NotificationCenter, NSObjectProtocol)] = []
    private weak var window: NSWindow?
    private var environment = MotionEnvironment()
    private var breaker = MotionCircuitBreaker()
    private var frames: Task<Void, Never>?
    private var cutoff: Task<Void, Never>?
    private var interval: OSSignpostIntervalState?
    var countRender: (MotionUnit, Double) -> Void = { _, _ in }

    static func attach(_ client: MotionHost, to window: NSWindow) -> WindowMotion {
        let owner = windows.object(forKey: window) ?? WindowMotion(window)
        windows.setObject(owner, forKey: window)
        owner.clients.add(client)
        return owner
    }

    private init(_ window: NSWindow) {
        self.window = window
        observe(.default, [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification,
            NSWindow.didChangeScreenNotification, NSWindow.willBeginSheetNotification,
            NSWindow.didEndSheetNotification, NSWindow.didBecomeKeyNotification
        ], window)
        observe(.default, [
            NSApplication.didResignActiveNotification, NSApplication.didBecomeActiveNotification,
            NSApplication.didHideNotification, NSApplication.didUnhideNotification,
            NSApplication.willTerminateNotification, .NSProcessInfoPowerStateDidChange,
            ProcessInfo.thermalStateDidChangeNotification
        ])
        observe(NSWorkspace.shared.notificationCenter, [
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.accessibilityDisplayOptionsDidChangeNotification
        ])
        refresh(nil)
    }

    private func observe(_ center: NotificationCenter, _ names: [Notification.Name], _ object: Any? = nil) {
        for name in names {
            let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(name) }
            }
            observations.append((center, token))
        }
    }

    deinit {
        frames?.cancel()
        cutoff?.cancel()
        for (center, token) in observations { center.removeObserver(token) }
    }

    private func refresh(_ name: Notification.Name?) {
        guard let window else { return }
        let wasClosed = environment.closed
        switch name {
        case NSWorkspace.willSleepNotification: environment.systemAsleep = true
        case NSWorkspace.didWakeNotification: environment.systemAsleep = false
        case NSWorkspace.screensDidSleepNotification: environment.screenAsleep = true
        case NSWorkspace.screensDidWakeNotification: environment.screenAsleep = false
        case NSApplication.willTerminateNotification: environment.terminating = true
        case NSWindow.willCloseNotification: environment.closed = true
        case NSWindow.didBecomeKeyNotification: environment.closed = false
        default: break
        }
        if wasClosed && !environment.closed { breaker.reenter() }
        environment.visible = window.isVisible && !NSApp.isHidden && name != NSApplication.didHideNotification
        environment.minimized = window.isMiniaturized
        environment.unoccluded = window.occlusionState.contains(.visible) && window.attachedSheet == nil
            && name != NSWindow.willBeginSheetNotification
        environment.active = NSApp.isActive && name != NSApplication.didResignActiveNotification
        environment.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        environment.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        environment.severeHeat = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
        for host in clients.allObjects {
            host.recheck()
            if let name { host.lifecycle?(name) }
        }
    }

    func state(_ host: MotionHost) -> MotionEnvironment {
        var e = environment
        e.mounted = window != nil && window === host.window
        e.inViewport = !host.isHiddenOrHasHiddenAncestor && !host.visibleRect.isEmpty
        e.swiftReduceMotion = host.reduce
        e.currentRoute = host.enabled
        return e
    }

    func detach(_ host: MotionHost) { stop(host); clients.remove(host) }

    func stop(_ host: MotionHost) {
        guard Self.playing === host else { return }
        frames?.cancel()
        cutoff?.cancel()
        frames = nil
        cutoff = nil
        breaker.cancel()
        Self.playing = nil
        if let interval {
            Self.signposter.endInterval("Burst", interval, "overrun \(self.breaker.tripped)")
            self.interval = nil
        }
        host.progress = 1
    }

    func play(_ host: MotionHost) {
        guard let window, host.eligible, !breaker.tripped else { stop(host); return }
        let firstDeadline = breaker.deadline
        if let old = Self.playing, old !== host {
            guard old.unit.priority <= host.unit.priority else { return }
            old.owner?.stop(old)
        }
        let decision = breaker.request(host.unit, state(host), changed: true, limit: firstDeadline)
        guard decision == .burst, let end = breaker.deadline else { stop(host); return }
        let token = breaker.generation
        let hz = window.screen?.maximumFramesPerSecond ?? 60
        let fps = min(hz > 0 ? hz : 60, host.unit.maxFPS)
        Self.playing = host
        if interval == nil {
            interval = Self.signposter.beginInterval("Burst", id: Self.signposter.makeSignpostID(),
                "unit \(host.unit.rawValue, privacy: .public) window \(window.windowNumber) generation \(token) fps \(fps)")
        }
        frames?.cancel()
        cutoff?.cancel()
        host.progress = 0
        cutoff = Task { [weak self, weak host] in
            do { try await Task.sleep(for: .seconds(max(0, end - ProcessInfo.processInfo.systemUptime))) }
            catch { return }
            guard let self, let host, self.breaker.generation == token else { return }
            self.stop(host)
        }
        frames = Task { [weak self, weak host] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1 / Double(fps))) } catch { return }
                guard let self, let host, self.breaker.generation == token else { return }
                let p = self.breaker.progress(for: token)
                guard p < 1, host.eligible else { self.stop(host); return }
                host.progress = p
            }
        }
    }

    func measured(_ host: MotionHost, milliseconds: Double) {
        guard Self.playing === host else { return }
        countRender(host.unit, milliseconds)
        breaker.record(milliseconds: milliseconds)
        if breaker.tripped { stop(host) }
    }
}

@MainActor
class MotionHost: NSView {
    fileprivate var owner: WindowMotion?
    var unit = MotionUnit.global
    var enabled = true, reduce = false
    var progress = 1.0 { didSet { needsDisplay = true } }
    var lifecycle: ((Notification.Name) -> Void)?
    var environmentChanged: ((MotionEnvironment) -> Void)?
    private var last: MotionEnvironment?
    private var clipToken: NSObjectProtocol?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    var eligible: Bool {
        guard let owner else { return false }
        return MotionCircuitBreaker.decide(owner.state(self), changed: true, expired: false, tripped: false) == .burst
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        owner?.detach(self)
        owner = window.map { WindowMotion.attach(self, to: $0) }
        if let clipToken { NotificationCenter.default.removeObserver(clipToken) }
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            clipToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                                 object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.recheck() }
            }
        }
        recheck()
    }

    deinit { if let clipToken { NotificationCenter.default.removeObserver(clipToken) } }
    override func viewDidHide() { super.viewDidHide(); recheck() }
    override func viewDidUnhide() { super.viewDidUnhide(); recheck() }
    override func layout() { super.layout(); recheck() }
    func recheck() {
        var state = owner?.state(self) ?? MotionEnvironment()
        if owner == nil { state.closed = true }
        guard last != state else { return }
        last = state
        if !eligible { owner?.stop(self) }
        environmentChanged?(state)
    }
}

struct MotionSurface: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduce
    var enabled = true
    let changed: (MotionEnvironment) -> Void
    func makeNSView(context: Context) -> MotionHost { MotionHost() }
    func updateNSView(_ host: MotionHost, context: Context) {
        host.environmentChanged = changed
        host.enabled = enabled
        host.reduce = reduce
        host.recheck()
    }
}

/// The native layer is decorative. SwiftUI owns final text, hit testing and accessibility.
struct MotionCanvas<Value: Equatable>: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduce
    let unit: MotionUnit
    let value: Value
    var animate: (Value, Value, CGSize, CGFloat) -> Bool = { _, _, _, _ in true }
    var mix: (Value, Value, Double) -> Value = { _, target, _ in target }
    let paint: (CGContext, CGSize, Value, Value, Double) -> Void

    final class Layer: MotionHost {
        var model: MotionCanvas?
        var from: Value?
        override func draw(_ dirtyRect: NSRect) {
            guard let model, let context = NSGraphicsContext.current?.cgContext else { return }
            let start = CACurrentMediaTime()
            context.clear(dirtyRect)
            model.paint(context, bounds.size, from ?? model.value, model.value, progress)
            if progress < 1 { owner?.measured(self, milliseconds: (CACurrentMediaTime() - start) * 1000) }
        }
    }

    func makeNSView(context: Context) -> Layer {
        let layer = Layer()
        layer.wantsLayer = true
        return layer
    }
    func updateNSView(_ host: Layer, context: Context) {
        if host.unit != unit {
            host.owner?.stop(host)
            host.from = nil
            host.model = nil
            host.needsDisplay = true
        }
        host.unit = unit
        host.reduce = reduce
        host.recheck()
        let previous = host.model
        host.model = self
        guard let old = previous?.value, old != value else { return }
        host.from = mix(host.from ?? old, old, host.progress)
        if animate(old, value, host.bounds.size, host.window?.backingScaleFactor ?? 1) {
            host.owner?.play(host)
        } else {
            host.owner?.stop(host)
        }
        host.needsDisplay = true
    }
    static func dismantleNSView(_ host: Layer, coordinator: ()) { host.owner?.detach(host) }
}

func staticUpdate(_ update: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, update)
}

extension View {
    func motionMark<Value: Equatable>(_ unit: MotionUnit, value: Value,
                                     when changed: @escaping (Value, Value) -> Bool = { _, _ in true }) -> some View {
        overlay {
            MotionCanvas(unit: unit, value: value, animate: { old, new, _, _ in changed(old, new) }) {
                ctx, size, _, _, p in
                guard p < 1 else { return }
                let t = MotionCircuitBreaker.damped(p)
                ctx.setFillColor(NSColor.systemTeal.withAlphaComponent(0.23 * (1-t)).cgColor)
                ctx.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 6, cornerHeight: 6, transform: nil))
                ctx.fillPath()
                ctx.setFillColor(NSColor.systemTeal.withAlphaComponent(1-p).cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: size.width*t, height: 2))
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

struct StaticBusyIndicator: View {
    var body: some View {
        Image(systemName: "hourglass").accessibilityLabel(CNL10n.string("处理中"))
    }
}

struct BusinessClock<Content: View>: View {
    @State private var ticking = false
    let enabled: Bool
    @ViewBuilder let content: (Date?) -> Content

    var body: some View {
        Group {
            if enabled && ticking {
                TimelineView(.periodic(from: .now, by: 1)) { time in content(time.date) }
            } else {
                content(nil)
            }
        }
        .background {
            MotionSurface(enabled: enabled) { state in
                let active = MotionCircuitBreaker.decide(state, changed: true, expired: false, tripped: false) == .burst
                DispatchQueue.main.async { if ticking != active { ticking = active } }
            }
        }
    }
}

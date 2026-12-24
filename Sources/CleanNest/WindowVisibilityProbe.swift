import AppKit
import CleanNestCore
import SwiftUI

/// Weak window-scoped visibility observer for telemetry sampling gates.
/// No CG drawing, no frame loop, no run-loop frame accounting.
@MainActor
final class WindowVisibilityProbe {
    private static let windows = NSMapTable<NSWindow, WindowVisibilityProbe>.weakToWeakObjects()
    private let clients = NSHashTable<MotionHost>.weakObjects()
    private var observations: [(NotificationCenter, NSObjectProtocol)] = []
    private weak var window: NSWindow?
    private var environment = MotionEnvironment()

    static func attach(_ client: MotionHost, to window: NSWindow) -> WindowVisibilityProbe {
        let owner = windows.object(forKey: window) ?? WindowVisibilityProbe(window)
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
            NSWindow.didEndSheetNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification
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
        for (center, token) in observations { center.removeObserver(token) }
    }

    private func refresh(_ name: Notification.Name?) {
        guard let window else { return }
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

    func detach(_ host: MotionHost) {
        clients.remove(host)
    }
}

@MainActor
class MotionHost: NSView {
    private var owner: WindowVisibilityProbe?
    var enabled = true
    var reduce = false
    var lifecycle: ((Notification.Name) -> Void)?
    var environmentChanged: ((MotionEnvironment) -> Void)?
    private var last: MotionEnvironment?
    private var clipToken: NSObjectProtocol?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var eligible: Bool {
        guard let owner else { return false }
        return owner.state(self).allowsSampling
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        owner?.detach(self)
        owner = window.map { WindowVisibilityProbe.attach(self, to: $0) }
        if let clipToken { NotificationCenter.default.removeObserver(clipToken) }
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            clipToken = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: clip,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.recheck() }
            }
        }
        recheck()
    }

    deinit {
        if let clipToken { NotificationCenter.default.removeObserver(clipToken) }
    }

    override func viewDidHide() { super.viewDidHide(); recheck() }
    override func viewDidUnhide() { super.viewDidUnhide(); recheck() }
    override func layout() {
        super.layout()
        recheck()
    }

    func recheck() {
        var state = owner?.state(self) ?? MotionEnvironment()
        if owner == nil { state.closed = true }
        guard last != state else { return }
        last = state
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

func staticUpdate(_ update: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, update)
}

struct StaticBusyIndicator: View {
    var body: some View {
        Image(systemName: "hourglass").accessibilityLabel(CNL10n.string("处理中"))
    }
}

import AppKit
import Combine
import SwiftUI
import UserNotifications
import CleanNestCore

/// Lightweight, lazily allocated standalone window controller for update prompts
/// and manual update checks.
///
/// Strict memory & lifecycle invariants:
/// - Never allocates an `NSWindow` until `store.showingUpdateChecker` becomes `true`.
/// - Releases the window and its hosting view immediately when closed (0 fps, 0 idle footprint).
/// - Independent of `RootView` so desktop-widget and menu-bar-only sessions can present
///   update alerts without mounting the full workspace window or trapping AppKit in a modal sheet.
@MainActor
final class AppUpdateWindowController: NSObject, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private weak var store: AppStore?
    private var window: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var notificationDelegateInstalled = false

    func connect(store: AppStore) {
        self.store = store
        cancellables.removeAll()

        if !notificationDelegateInstalled, Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
            notificationDelegateInstalled = true
        }

        store.$showingUpdateChecker
            .removeDuplicates()
            .combineLatest(store.$appearancePreference.removeDuplicates())
            .receive(on: RunLoop.main)
            .sink { [weak self] showing, appearance in
                guard let self else { return }
                self.syncWindow(visible: showing, appearance: appearance)
            }
            .store(in: &cancellables)
    }

    func disconnect() {
        cancellables.removeAll()
        destroyWindow()
        store = nil
    }

    private func syncWindow(visible: Bool, appearance: AppAppearancePreference) {
        guard visible, let store else {
            destroyWindow()
            return
        }

        if let existing = window {
            existing.appearance = appearance.nsAppearance
            presentWindow(existing, store: store)
            return
        }

        let created = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 460),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        created.isMovableByWindowBackground = true
        created.isReleasedWhenClosed = false
        created.standardWindowButton(.miniaturizeButton)?.isHidden = true
        created.standardWindowButton(.zoomButton)?.isHidden = true
        created.appearance = appearance.nsAppearance
        created.collectionBehavior = [.moveToActiveSpace]
        created.delegate = self

        let rootView = UpdateCheckView(onClose: { [weak self] in
            self?.closeFromView()
        })
        .environmentObject(store)
        .cnModalAppearance(store.appearancePreference)

        let hosting = NSHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        created.contentView = hosting
        created.setContentSize(hosting.fittingSize)
        created.center()
        window = created
        presentWindow(created, store: store)
    }

    private func presentWindow(_ target: NSWindow, store: AppStore) {
        if case .updateAvailable(_, let release) = store.appUpdateState {
            store.markAutomaticUpdatePromptPresented(for: release)
        }
        target.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeFromView() {
        store?.showingUpdateChecker = false
        destroyWindow()
    }

    private func destroyWindow() {
        guard let existing = window else { return }
        existing.delegate = nil
        existing.orderOut(nil)
        existing.contentView = nil
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        window?.delegate = nil
        window?.contentView = nil
        window = nil
        if store?.showingUpdateChecker == true {
            store?.showingUpdateChecker = false
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identifier = response.notification.request.identifier
        Task { @MainActor [weak self] in
            if identifier.hasPrefix("com.zone.cleannest.update.") {
                self?.store?.openUpdateCheckerFromMenuBar()
            }
            completionHandler()
        }
    }
}

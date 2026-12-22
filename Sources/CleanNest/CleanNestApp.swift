import AppKit
import CleanNestCore
import Darwin
import Quartz
import SwiftUI

enum CleanNestLaunchContext {
    static let menuBarOnly = ProcessInfo.processInfo.arguments.contains("--menubar-only")
    static var isSnapshotOrDemoRun: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["CLEANNEST_SNAPSHOT"]?.isEmpty == false || env["CLEANNEST_DEMO"] == "1"
    }
}

private struct MainWindowVisibilityObserver: NSViewRepresentable {
    let store: AppStore

    final class Coordinator: NSObject {
        weak var store: AppStore?
        private weak var observedWindow: NSWindow?
        private var tokens: [NSObjectProtocol] = []

        init(store: AppStore) {
            self.store = store
        }

        deinit {
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
        }

        @MainActor
        func attach(to window: NSWindow?) {
            guard let window, window !== observedWindow else { return }
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
            tokens.removeAll()
            observedWindow = window

            let center = NotificationCenter.default
            let weakStore = store
            tokens.append(
                center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak weakStore] _ in
                    Task { @MainActor in
                        weakStore?.setMainWindowVisible(false)
                    }
                }
            )
            tokens.append(
                center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main) { [weak weakStore] _ in
                    Task { @MainActor in
                        weakStore?.setMainWindowVisible(false)
                    }
                }
            )
            tokens.append(
                center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { [weak weakStore] _ in
                    Task { @MainActor in
                        guard let weakStore, weakStore.acceptsImplicitMainWindowPresentation else { return }
                        weakStore.setMainWindowVisible(true)
                    }
                }
            )
            tokens.append(
                center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak weakStore] _ in
                    Task { @MainActor in
                        guard let weakStore, weakStore.acceptsImplicitMainWindowPresentation else { return }
                        weakStore.setMainWindowVisible(true)
                    }
                }
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            context.coordinator.attach(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.store = store
        DispatchQueue.main.async {
            context.coordinator.attach(to: nsView.window)
        }
    }
}

@main
enum CleanNestEntryPoint {
    @MainActor
    static func main() {
        if case .reject(let rejection) = GUILaunchArgumentGuard.evaluate(arguments: CommandLine.arguments) {
            fputs(rejection.stderrMessage, stderr)
            fflush(stderr)
            Darwin.exit(rejection.exitCode)
        }
        relaunchMenuBarOnlyForCompactAllocatorIfNeeded()
        CleanNestApp.main()
    }

    /// libmalloc reads this before `main`. A `--menubar-only` process re-execs
    /// once so free small-zone pages are returned instead of staying dirty.
    private static func relaunchMenuBarOnlyForCompactAllocatorIfNeeded() {
        guard CleanNestLaunchContext.menuBarOnly,
              let path = Bundle.main.executableURL?.path else { return }
        var environment = ProcessInfo.processInfo.environment
        guard environment.updateValue("1", forKey: "MallocSpaceEfficient") != "1" else { return }
        var argPointers = CommandLine.arguments.map { strdup($0) }
        var envPointers = environment.map { key, value in strdup("\(key)=\(value)") }
        defer {
            argPointers.forEach { free($0) }
            envPointers.forEach { free($0) }
        }
        guard argPointers.allSatisfy({ $0 != nil }), envPointers.allSatisfy({ $0 != nil }) else { return }
        argPointers.append(nil)
        envPointers.append(nil)
        _ = argPointers.withUnsafeBufferPointer { args in
            envPointers.withUnsafeBufferPointer { env in
                execve(path, args.baseAddress, env.baseAddress)
            }
        }
    }
}

struct CleanNestApp: App {
    @NSApplicationDelegateAdaptor(CleanNestAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var store = AppStore()

    var body: some Scene {
        Window("CleanNest", id: "main") {
            Group {
                if store.isMainWindowVisible {
                    RootView()
                        .environmentObject(store)
                } else {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(MainWindowVisibilityObserver(store: store))
            .frame(
                minWidth: store.isMainWindowVisible ? 900 : 1,
                idealWidth: store.isMainWindowVisible ? 1120 : 1,
                maxWidth: store.isMainWindowVisible ? .infinity : 1,
                minHeight: store.isMainWindowVisible ? 640 : 1,
                idealHeight: store.isMainWindowVisible ? 760 : 1,
                maxHeight: store.isMainWindowVisible ? .infinity : 1
            )
            .tint(CNTheme.accentStrong)
            .preferredColorScheme(store.appearancePreference.preferredColorScheme)
            .onAppear {
                store.openMainWindowHandler = { [openWindow] in
                    openWindow(id: "main")
                }
                appDelegate.connect(store: store)
                appDelegate.onWillTerminate = { store.shutdownForTermination() }
                appDelegate.onDidResignActive = { store.applicationDidResignActive() }
                appDelegate.onDidBecomeActive = {
                    Task { await store.applicationDidBecomeActive() }
                }
                appDelegate.onSystemWillSleep = { store.systemWillSleep() }
                appDelegate.onSystemDidWake = {
                    Task { await store.systemDidWake() }
                }
                SnapshotCapture.captureIfRequested(store: store)
                MemoryBudgetCapture.runIfRequested(store: store)
                if CleanNestLaunchContext.menuBarOnly {
                    NSApp.setActivationPolicy(.accessory)
                    store.setMainWindowVisible(false)
                    DispatchQueue.main.async {
                        store.fitMainWindowToVisibility()
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(6))
                        guard !store.isMainWindowVisible else { return }
                        _ = await store.relieveAllocatorPressure()
                    }
                } else {
                    store.setMainWindowVisible(true)
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    store.presentUpdateChecker()
                }
                .disabled(store.appUpdateState.isChecking)
                Divider()
            }
            CommandMenu("操作") {
                Button("重新扫描") {
                    Task {
                        switch store.selection {
                        case .overview:
                            await store.refreshSystemStatus()
                            await store.refreshUnifiedMemorySandbox(force: true)
                        case .runtimeProcesses: await store.refreshAgentProcessTopology()
                        case .portRadar: await store.refreshLocalPortRadar()
                        case .cleanup: await store.scanCleanup()
                        case .spaceAdvisor: await store.runSpaceSavingAdvisorScan()
                        case .containersAndSimulators: await store.refreshContainerSimulatorGovernance()
                        case .applications: await store.scanApplications()
                        case .analyze: await store.analyze()
                        case .devDoctor: await store.refreshMacDevDoctor()
                        case .status:
                            await store.refreshSystemStatus()
                            await store.refreshHardwareLongevity(force: true)
                        case .agentWorkspace: await store.refreshAgentWorkspace()
                        case .models:
                            await store.refreshLocalModelRuntimes(force: true)
                            await store.refreshLocalModelStorageLedger()
                        case .desktopWidgets:
                            await store.refreshWidgetSnapshotNow()
                        case .proCockpit:
                            await store.refreshProCockpit()
                        default: break
                        }
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(store.isWorking)
            }
        }
    }
}

@MainActor
final class CleanNestAppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (() -> Void)?
    var onDidResignActive: (() -> Void)?
    var onDidBecomeActive: (() -> Void)?
    var onSystemWillSleep: (() -> Void)?
    var onSystemDidWake: (() -> Void)?
    private weak var connectedStore: AppStore?
    private var menuBarMonitorController: MenuBarMonitorController?
    private var localModelMenuBarController: LocalModelMenuBarController?
    private var desktopWidgetHUDController: DesktopWidgetHUDController?
    private var proFloatingHUDController: ProFloatingHUDController?
    private var workspaceNotificationsConnected = false
    private var sigtermSource: DispatchSourceSignal?
    private var terminationRequestedBySignal = false
    private var systemIsPoweringOff = false

    func connect(store: AppStore) {
        connectedStore = store
        installSIGTERMHandlerIfNeeded()
        let isSnapshotRun = ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT"]?.hasSuffix(".png") == true
        if !isSnapshotRun {
            if menuBarMonitorController == nil {
                menuBarMonitorController = MenuBarMonitorController()
            }
            if localModelMenuBarController == nil {
                localModelMenuBarController = LocalModelMenuBarController()
            }
            if desktopWidgetHUDController == nil {
                desktopWidgetHUDController = DesktopWidgetHUDController()
            }
            if proFloatingHUDController == nil {
                proFloatingHUDController = ProFloatingHUDController()
            }
            menuBarMonitorController?.connect(store: store)
            localModelMenuBarController?.connect(store: store)
            desktopWidgetHUDController?.connect(store: store)
            proFloatingHUDController?.connect(store: store)
        }
        if !workspaceNotificationsConnected {
            let notifications = NSWorkspace.shared.notificationCenter
            notifications.addObserver(
                self,
                selector: #selector(workspaceWillSleep(_:)),
                name: NSWorkspace.willSleepNotification,
                object: nil
            )
            notifications.addObserver(
                self,
                selector: #selector(workspaceDidWake(_:)),
                name: NSWorkspace.didWakeNotification,
                object: nil
            )
            notifications.addObserver(
                self,
                selector: #selector(workspaceWillPowerOff(_:)),
                name: NSWorkspace.willPowerOffNotification,
                object: nil
            )
            workspaceNotificationsConnected = true
        }
    }

    private func installSIGTERMHandlerIfNeeded() {
        guard sigtermSource == nil else { return }
        Darwin.signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.handleSIGTERM()
            }
        }
        source.resume()
        sigtermSource = source
    }

    private func handleSIGTERM() {
        terminationRequestedBySignal = true
        connectedStore?.shutdownForTermination()
        desktopWidgetHUDController?.disconnect()
        proFloatingHUDController?.disconnect()
        NSApp.terminate(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            Darwin.exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSIGTERMHandlerIfNeeded()
        guard !CleanNestLaunchContext.menuBarOnly else {
            NSApp.setActivationPolicy(.accessory)
            DispatchQueue.main.async { [weak self] in
                self?.connectedStore?.fitMainWindowToVisibility()
            }
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            NSApp.windows
                .first(where: { $0.canBecomeMain && !($0 is NSPanel) })?
                .makeKeyAndOrderFront(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        connectedStore?.acceptsImplicitMainWindowPresentation = true
        connectedStore?.setMainWindowVisible(true)
        sender.setActivationPolicy(.regular)
        if let mainWin = sender.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) {
            if mainWin.isMiniaturized {
                mainWin.deminiaturize(nil)
            }
            mainWin.makeKeyAndOrderFront(nil)
        } else {
            connectedStore?.openMainWindowHandler?()
        }
        sender.activate(ignoringOtherApps: true)
        return true
    }

    // Opening Installer doesn't mean preinstall has started. A later ⌘Q is still a manual quit.
    static func requiresTerminationConfirmation(
        store: AppStore, terminationRequestedBySignal: Bool, systemIsPoweringOff: Bool
    ) -> Bool {
        !terminationRequestedBySignal && !systemIsPoweringOff
            && !store.demoMode && !CleanNestLaunchContext.isSnapshotOrDemoRun
            && store.hasActiveDestructiveOrWriteOperation
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store = connectedStore else {
            return .terminateNow
        }
        if !Self.requiresTerminationConfirmation(
            store: store, terminationRequestedBySignal: terminationRequestedBySignal,
            systemIsPoweringOff: systemIsPoweringOff
        ) {
            store.shutdownForTermination()
            return .terminateNow
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = CNL10n.string("当前有正在执行的任务，确认现在退出 CleanNest 吗？")
        alert.informativeText = CNL10n.string("检测到清理、卸载、恢复或系统维护任务尚未完成。立即退出可能中断正在执行的操作。")
        alert.addButton(withTitle: CNL10n.string("继续等待"))
        alert.addButton(withTitle: CNL10n.string("仍然退出"))
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            store.shutdownForTermination()
            return .terminateNow
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        sigtermSource?.cancel()
        sigtermSource = nil
        desktopWidgetHUDController?.disconnect()
        proFloatingHUDController?.disconnect()
        let notifications = NSWorkspace.shared.notificationCenter
        notifications.removeObserver(self)
        workspaceNotificationsConnected = false
        onWillTerminate?()
    }

    @objc private func workspaceWillPowerOff(_ notification: Notification) {
        systemIsPoweringOff = true
    }

    @objc private func workspaceWillSleep(_ notification: Notification) {
        onSystemWillSleep?()
    }

    @objc private func workspaceDidWake(_ notification: Notification) {
        onSystemDidWake?()
    }

    func applicationDidResignActive(_ notification: Notification) {
        onDidResignActive?()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        onDidBecomeActive?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldSaveApplicationState(_ app: NSApplication) -> Bool {
        !CleanNestLaunchContext.isSnapshotOrDemoRun
    }
    func applicationShouldRestoreApplicationState(_ app: NSApplication) -> Bool {
        !CleanNestLaunchContext.isSnapshotOrDemoRun
    }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    @objc override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        QuickLookPreviewController.shared.hasActiveItems
    }

    @objc override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookPreviewController.shared.attach(to: panel)
    }

    @objc override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookPreviewController.shared.detach(from: panel)
    }
}

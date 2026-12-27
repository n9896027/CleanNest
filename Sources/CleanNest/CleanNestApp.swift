import AppKit
import CleanNestCore
import Combine
import Darwin
import Quartz
import SwiftUI

enum CleanNestLaunchContext {
    static let menuBarOnly = ProcessInfo.processInfo.arguments.contains("--menubar-only")
    static var isSurfaceBenchmarkRun: Bool {
        LiveSurfaceBenchmarkRunner.requestedMode() != nil
    }
    static var isSnapshotOrDemoRun: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["CLEANNEST_SNAPSHOT"]?.isEmpty == false
            || env["CLEANNEST_DEMO"] == "1"
            || env["CLEANNEST_MEMORY_BUDGET"]?.isEmpty == false
            || isSurfaceBenchmarkRun
    }
}

private struct MainWindowVisibilityObserver: NSViewRepresentable {
    let store: AppStore

    // The launch placeholder needs lifecycle events only. No drawing layer or frame task.
    func makeNSView(context: Context) -> MotionHost { MotionHost() }

    func updateNSView(_ view: MotionHost, context: Context) {
        if CleanNestLaunchContext.isSnapshotOrDemoRun, let window = view.window {
            window.setFrameAutosaveName("")
            window.isRestorable = false
        }
        view.lifecycle = { [weak store] name in
            let show: Bool
            switch name {
            case NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification: show = false
            case NSWindow.didDeminiaturizeNotification, NSWindow.didBecomeKeyNotification: show = true
            default: return
            }
            Task { @MainActor [weak store] in
                guard let store, !show || store.acceptsImplicitMainWindowPresentation else { return }
                store.setMainWindowVisible(show)
            }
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

/// Keep scene layout and command availability independent of dashboard updates.
/// RootView still observes the entire store while the main window is shown.
final class CleanNestSceneState: ObservableObject {
    let store: AppStore
    let objectWillChange = ObservableObjectPublisher()
    private var subscription: AnyCancellable?

    @MainActor
    init(store: AppStore) {
        self.store = store
        let skinChange = Publishers.CombineLatest4(
            store.$preferredVisualSkin.removeDuplicates(),
            store.$isCosmicPreviewActive.removeDuplicates(),
            store.$proLicenseOverview.map(\.isProUnlocked).removeDuplicates(),
            Publishers.CombineLatest(
                store.$forcedVisualSkinOverride.removeDuplicates(),
                store.$kunpengRoamMode.removeDuplicates()
            )
        )
        .map { _ in () }

        subscription = Publishers.CombineLatest4(
            store.$isMainWindowVisible.removeDuplicates(),
            store.$appearancePreference.removeDuplicates(),
            store.$appUpdateState.map(\.isChecking).removeDuplicates(),
            Publishers.CombineLatest(
                store.$phase.map(\.isBusy).removeDuplicates(),
                skinChange
            )
        )
        .dropFirst()
        .sink { [weak self] _ in self?.objectWillChange.send() }
    }
}

struct CleanNestApp: App {
    @NSApplicationDelegateAdaptor(CleanNestAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var sceneState = CleanNestSceneState(store: AppStore())
    @State private var liveSurfaceGate: LiveSurfaceGate = LiveSurfaceGate(observeSystem: true)
    @State private var surfaceState: SurfaceInteractionState = SurfaceInteractionState()

    var body: some Scene {
        let store = sceneState.store
        Window("CleanNest", id: "main") {
            Group {
                if store.isMainWindowVisible && !CleanNestLaunchContext.isSurfaceBenchmarkRun {
                    RootView()
                        .environmentObject(store)
                        .environment(\.cnVisualSkin, store.effectiveVisualSkin)
                        .environment(\.cnAuroraMotionTier, store.auroraMotionTier)
                        .environment(\.cnKunpengRoamMode, store.kunpengRoamMode)
                        .environment(liveSurfaceGate)
                        .environment(surfaceState)
                } else {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(MainWindowVisibilityObserver(store: store))
            .background(
                LiveSurfaceGateBridge(
                    gate: liveSurfaceGate,
                    menuBarOnly: CleanNestLaunchContext.menuBarOnly || !store.isMainWindowVisible,
                    classicSkinStatic: store.effectiveVisualSkin == .classic
                )
            )
            .frame(
                minWidth: store.isMainWindowVisible ? 900 : 1,
                idealWidth: store.isMainWindowVisible ? 1160 : 1,
                maxWidth: store.isMainWindowVisible ? .infinity : 1,
                minHeight: store.isMainWindowVisible ? 660 : 1,
                idealHeight: store.isMainWindowVisible ? 780 : 1,
                maxHeight: store.isMainWindowVisible ? .infinity : 1
            )
            .tint(CNTheme.accentStrong)
            .preferredColorScheme(store.appearancePreference.preferredColorScheme)
            .onAppear {
                if CleanNestLaunchContext.isSnapshotOrDemoRun {
                    for window in NSApp.windows {
                        window.setFrameAutosaveName("")
                        window.isRestorable = false
                    }
                }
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
                if CleanNestLaunchContext.isSurfaceBenchmarkRun {
                    NSApp.setActivationPolicy(.accessory)
                    store.setMainWindowVisible(false)
                    store.shutdownForTermination()
                    LiveSurfaceBenchmarkRunner.runIfRequested()
                    return
                }
                SnapshotCapture.applySyntheticState(to: surfaceState, gate: liveSurfaceGate)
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
            CommandMenu("视图") {
                Button("切换外观") {
                    let next: AppAppearancePreference = (store.appearancePreference == .light) ? .dark : .light
                    store.setAppearancePreference(next)
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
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
    private var appUpdateWindowController: AppUpdateWindowController?
    private var workspaceNotificationsConnected = false
    private var sigtermSource: DispatchSourceSignal?
    private var terminationRequestedBySignal = false
    private var terminationRequestedByUpdateHandoff = false
    private var finishingTermination = false
    private var flushedForTermination = false
    private var systemIsPoweringOff = false

    func connect(store: AppStore) {
        connectedStore = store
        installSIGTERMHandlerIfNeeded()
        store.onRequestUpdateHandoffTermination = { [weak self] in
            self?.scheduleUpdateHandoffTermination()
        }
        let isSnapshotRun = ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT"]?.hasSuffix(".png") == true
            || CleanNestLaunchContext.isSurfaceBenchmarkRun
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
                proFloatingHUDController = ProFloatingHUDController(defaults: store.settings)
            }
            if appUpdateWindowController == nil {
                appUpdateWindowController = AppUpdateWindowController()
            }
            menuBarMonitorController?.connect(store: store)
            localModelMenuBarController?.connect(store: store)
            desktopWidgetHUDController?.connect(store: store)
            proFloatingHUDController?.connect(store: store)
            appUpdateWindowController?.connect(store: store)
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
            for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
                notifications.addObserver(self, selector: #selector(screenSleepChanged(_:)), name: name, object: nil)
            }
            workspaceNotificationsConnected = true
        }
    }

    private func installSIGTERMHandlerIfNeeded() {
        guard sigtermSource == nil else { return }
        Darwin.signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, !self.finishingTermination,
                  self.connectedStore?.hasActiveDestructiveOrWriteOperation != true else { return }
            self.terminationRequestedBySignal = true
            self.initiateGracefulForcedExit()
        }
        source.resume()
        sigtermSource = source
    }

    private func scheduleUpdateHandoffTermination() {
        guard !finishingTermination,
              connectedStore?.hasActiveDestructiveOrWriteOperation != true else { return }
        terminationRequestedByUpdateHandoff = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !self.finishingTermination else { return }
            guard self.connectedStore?.hasActiveDestructiveOrWriteOperation != true else {
                self.terminationRequestedByUpdateHandoff = false
                return
            }
            self.initiateGracefulForcedExit()
        }
    }

    private func dismissBlockingSheetsAndAuxiliaryWindows() {
        appUpdateWindowController?.disconnect()
        for window in NSApp.windows {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
                sheet.orderOut(nil)
            }
        }
        if NSApp.modalWindow != nil {
            NSApp.abortModal()
        }
    }

    private func initiateGracefulForcedExit() {
        dismissBlockingSheetsAndAuxiliaryWindows()
        connectedStore?.shutdownForTermination()
        NSApp.terminate(nil)
        // Bounded safety net in case an AppKit sheet or modal loop still delays termination.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.connectedStore?.shutdownForTermination()
            Darwin.exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSIGTERMHandlerIfNeeded()
        guard !CleanNestLaunchContext.menuBarOnly,
              !CleanNestLaunchContext.isSurfaceBenchmarkRun else {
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
        store: AppStore,
        systemIsPoweringOff: Bool,
        terminationRequestedBySignal: Bool = false,
        terminationRequestedByUpdateHandoff: Bool = false
    ) -> Bool {
        !systemIsPoweringOff
            && !terminationRequestedBySignal
            && !terminationRequestedByUpdateHandoff
            && !store.demoMode && !CleanNestLaunchContext.isSnapshotOrDemoRun
            && store.hasActiveDestructiveOrWriteOperation
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !flushedForTermination, let store = connectedStore else {
            return .terminateNow
        }
        if finishingTermination { return .terminateLater }
        if !Self.requiresTerminationConfirmation(
            store: store,
            systemIsPoweringOff: systemIsPoweringOff,
            terminationRequestedBySignal: terminationRequestedBySignal,
            terminationRequestedByUpdateHandoff: terminationRequestedByUpdateHandoff
        ) {
            return finishTermination(store, sender: sender)
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = CNL10n.string("当前有正在执行的任务，确认现在退出 CleanNest 吗？")
        alert.informativeText = CNL10n.format("立即退出可能中断以下操作：%@", store.activeOperationDescription)
        alert.addButton(withTitle: CNL10n.string("继续等待"))
        alert.addButton(withTitle: CNL10n.string("仍然退出"))
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            return finishTermination(store, sender: sender)
        }
        return .terminateCancel
    }

    private func finishTermination(_ store: AppStore, sender: NSApplication) -> NSApplication.TerminateReply {
        finishingTermination = true
        store.shutdownForTermination()
        let reply: @MainActor @Sendable () -> Void = { [weak self] in
            self?.flushedForTermination = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        store.afterFinalReceiptWrite(reply)
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        sigtermSource?.cancel()
        sigtermSource = nil
        appUpdateWindowController?.disconnect()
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

    @objc private func screenSleepChanged(_ notification: Notification) {
        connectedStore?.setMonitorSleep(display: notification.name == NSWorkspace.screensDidSleepNotification)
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

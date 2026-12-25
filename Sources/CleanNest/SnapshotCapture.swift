import AppKit
import Foundation
import SwiftUI
import CleanNestCore

enum SnapshotCapture {
    @MainActor
    static func captureIfRequested(store: AppStore) {
        let environment = ProcessInfo.processInfo.environment
        let isDemo = environment["CLEANNEST_DEMO"] == "1"
        let isLive = environment["CLEANNEST_SNAPSHOT_LIVE"] == "1"
        guard (isDemo || isLive),
              let requestedPath = environment["CLEANNEST_SNAPSHOT"],
              requestedPath.hasSuffix(".png") else {
            return
        }

        let outputURL = URL(fileURLWithPath: requestedPath).standardizedFileURL
        let rawPage = environment["CLEANNEST_SNAPSHOT_PAGE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let rawPage, !rawPage.isEmpty,
           NavigationRouteResolver.resolveExplicitSnapshotPage(rawPage) == nil {
            let message = "CleanNest snapshot error: unrecognized CLEANNEST_SNAPSHOT_PAGE='\(rawPage)'\n"
            FileHandle.standardError.write(Data(message.utf8))
            Darwin.exit(64)
        }
        let resolved = NavigationRouteResolver.resolveSnapshotParameters(
            page: rawPage,
            settingsSection: environment["CLEANNEST_SNAPSHOT_SETTINGS_SECTION"],
            proTab: environment["CLEANNEST_SNAPSHOT_PRO_TAB"],
            agent: environment["CLEANNEST_SNAPSHOT_AGENT"],
            subtab: environment["CLEANNEST_SNAPSHOT_SUBTAB"],
            coldFilter: environment["CLEANNEST_SNAPSHOT_COLD_FILTER"] == "1",
            cleanupTiers: environment["CLEANNEST_SNAPSHOT_CLEANUP_TIERS"] == "1",
            scrollTo: environment["CLEANNEST_SNAPSHOT_SCROLL_TO"]
        )
        store.snapshotHostsMenuBarPopover = resolved.hostsMenuBarPopover
        store.selection = SidebarItem(surface: resolved.legacySurface)
        if let parsedSection = resolved.legacySettingsSection {
            store.selectedSettingsSection = parsedSection
        }
        if let proSegment = resolved.proSegment {
            store.selectedProSection = ProCockpitSection(workbenchSegment: proSegment)
        }
        if resolved.route.destination == .developerTools,
           case .developerTools(let devSegment) = resolved.route.segment {
            store.selection = .containersAndSimulators
            store.developerToolsMode = devSegment
        }
        if store.selection == .agentWorkspace {
            if let provider = resolved.agentProvider {
                store.agentWorkspaceState.selectedProvider = provider
            }
        }
        if resolved.coldCachesOnly {
            store.cleanupFilterColdCachesOnly = true
        } else if resolved.focusedCleanupKindRawValue != nil {
            store.cleanupFilterColdCachesOnly = false
        }
        if let kindRaw = resolved.focusedCleanupKindRawValue,
           let kind = CleanupKind(rawValue: kindRaw) {
            store.snapshotFocusedCleanupKind = kind
        }
        if let scrollTarget = resolved.scrollTarget, !scrollTarget.isEmpty {
            store.requestedSnapshotScrollTarget = scrollTarget
        }
        if let skinRaw = environment["CLEANNEST_SNAPSHOT_SKIN"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
           let skin = CNVisualSkin(rawValue: skinRaw) {
            store.forcedVisualSkinOverride = skin
        }
        if let bannerRaw = environment["CLEANNEST_SNAPSHOT_BANNER"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() {
            switch bannerRaw {
            case "tryon":
                store.proLicenseOverview = .unlicensed
                store.forcedVisualSkinOverride = nil
                store.showingUpgradeClassicDefaultNotice = false
                store.isAuroraPreviewActive = true
            case "upgrade":
                store.proLicenseOverview = .unlicensed
                store.forcedVisualSkinOverride = nil
                store.isAuroraPreviewActive = false
                store.showingUpgradeClassicDefaultNotice = true
            default:
                break
            }
        }
        if environment["CLEANNEST_SNAPSHOT_PRO_TAB"] == "model_vault" {
            store.selectedProSection = .modelVaultLens
        }

        let size = snapshotSize(environment: environment)
        let appearanceName: NSAppearance.Name =
            environment["CLEANNEST_SNAPSHOT_APPEARANCE"]?.lowercased() == "dark" ? .darkAqua : .aqua
        store.appearancePreference = (appearanceName == .darkAqua) ? .dark : .light
        let initialDelay = environment["CLEANNEST_SNAPSHOT_WAIT"]
            .flatMap(Double.init)
            .map { min(12.0, max(0.4, $0)) } ?? (isLive ? 2.4 : 0.8)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if let window = mainSnapshotWindow() {
                window.setFrameAutosaveName("")
                window.isRestorable = false
                window.appearance = NSAppearance(named: appearanceName)
                window.setContentSize(size)
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + initialDelay) {
            guard let window = mainSnapshotWindow() else {
                fputs("CleanNest snapshot failed: no visible app window\n", stderr)
                fflush(stderr)
                exit(1)
            }

            NSApp.activate(ignoringOtherApps: true)
            let appearance = NSAppearance(named: appearanceName)
            window.setFrameAutosaveName("")
            window.isRestorable = false
            window.appearance = appearance
            window.attachedSheet?.appearance = appearance
            window.setContentSize(size)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            window.layoutIfNeeded()
            window.contentView?.layoutSubtreeIfNeeded()
            window.attachedSheet?.layoutIfNeeded()
            window.attachedSheet?.contentView?.layoutSubtreeIfNeeded()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                do {
                    try FileManager.default.createDirectory(
                        at: outputURL.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = ["-l", String(window.windowNumber), "-o", outputURL.path]
                    capture.standardOutput = FileHandle.nullDevice
                    capture.standardError = FileHandle.nullDevice
                    try capture.run()
                    capture.waitUntilExit()
                    if capture.terminationStatus != 0
                        || !FileManager.default.fileExists(atPath: outputURL.path) {
                        try renderRealWindowBitmapFallback(window: window, to: outputURL)
                    }
                    print("CleanNest snapshot: \(outputURL.path)")
                    if let panelsDir = environment["CLEANNEST_SNAPSHOT_PANELS_DIR"], !panelsDir.isEmpty {
                        captureTransparentPanels(
                            store: store,
                            appearanceName: appearanceName,
                            outputDirectory: URL(fileURLWithPath: panelsDir, isDirectory: true)
                        )
                    }
                } catch {
                    fputs("CleanNest snapshot failed: \(error.localizedDescription)\n", stderr)
                }
                if let sheet = window.attachedSheet {
                    window.endSheet(sheet)
                }
                fflush(stdout)
                fflush(stderr)
                NSApp.terminate(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    exit(0)
                }
            }
        }
    }

    @MainActor
    private static func captureTransparentPanels(
        store: AppStore,
        appearanceName: NSAppearance.Name,
        outputDirectory: URL
    ) {
        do {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            return
        }

        let skin = store.effectiveVisualSkin
        let colorScheme: ColorScheme = (appearanceName == .darkAqua) ? .dark : .light
        let appearance = NSAppearance(named: appearanceName)

        func captureWindow(_ win: NSWindow, name: String) {
            win.setFrameAutosaveName("")
            win.isRestorable = false
            win.appearance = appearance
            win.layoutIfNeeded()
            win.contentView?.layoutSubtreeIfNeeded()
            CATransaction.flush()
            RunLoop.main.run(until: Date().addingTimeInterval(0.30))
            let target = outputDirectory.appendingPathComponent(name)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-l", String(win.windowNumber), "-o", target.path]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
        }

        // 1. Real DesktopWidgetPanel ×3 (transparent borderless NSPanel)
        let widgetController = DesktopWidgetHUDController()
        let widgetPanels = widgetController.mountAllPanelsForBenchmark(store: store)
        for (idx, panel) in widgetPanels.enumerated() {
            panel.level = .floating
            panel.orderFrontRegardless()
            captureWindow(panel, name: "widget-\(idx + 1).png")
        }
        widgetController.unmountBenchmarkPanels()

        // 2. Real ProFloatingCapsulePanel ×1 (transparent borderless NSPanel with adaptive 420–940pt sizing)
        let capsuleController = ProFloatingHUDController(defaults: EphemeralSnapshotDefaults())
        if let capsulePanel = capsuleController.mountPanelForBenchmark(store: store) {
            capsulePanel.orderFrontRegardless()
            captureWindow(capsulePanel, name: "capsule.png")
        }
        capsuleController.unmountBenchmarkPanel()

        // 3. Real MenuBarMonitorPopover in rounded window
        let monitorVM = MenuBarPopoverViewModel()
        let monitorHost = NSHostingView(
            rootView: MenuBarMonitorPopover(viewModel: monitorVM, onClosePopover: {})
                .environmentObject(store)
                .environment(\.cnVisualSkin, skin)
                .environment(\.colorScheme, colorScheme)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            skin == .classic
                                ? CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: colorScheme)
                                : Color.white.opacity(colorScheme == .dark ? 0.16 : 0.72),
                            lineWidth: 1.0
                        )
                )
        )
        let monitorSize = NSSize(width: 400, height: 736)
        let monitorWin = NSPanel(
            contentRect: NSRect(origin: NSPoint(x: 120, y: 120), size: monitorSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        monitorWin.isOpaque = false
        monitorWin.backgroundColor = .clear
        monitorWin.hasShadow = false
        monitorWin.level = .floating
        monitorHost.frame = NSRect(origin: .zero, size: monitorSize)
        monitorWin.contentView = monitorHost
        monitorWin.orderFrontRegardless()
        captureWindow(monitorWin, name: "menubar-monitor.png")
        monitorWin.orderOut(nil)
        monitorWin.contentView = nil

        // 4. Real LocalModelMenuBarPopover in rounded window
        let modelHeight: CGFloat = store.localModelRuntimeSnapshot.primaryInstance == nil ? 216 : 306
        let modelSize = NSSize(width: 380, height: modelHeight)
        let modelHost = NSHostingView(
            rootView: LocalModelMenuBarPopover()
                .environmentObject(store)
                .environment(\.cnVisualSkin, skin)
                .environment(\.colorScheme, colorScheme)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            skin == .classic
                                ? CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: colorScheme)
                                : Color.white.opacity(colorScheme == .dark ? 0.16 : 0.72),
                            lineWidth: 1.0
                        )
                )
        )
        let modelWin = NSPanel(
            contentRect: NSRect(origin: NSPoint(x: 140, y: 140), size: modelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        modelWin.isOpaque = false
        modelWin.backgroundColor = .clear
        modelWin.hasShadow = false
        modelWin.level = .floating
        modelHost.frame = NSRect(origin: .zero, size: modelSize)
        modelWin.contentView = modelHost
        modelWin.orderFrontRegardless()
        captureWindow(modelWin, name: "menubar-model.png")
        modelWin.orderOut(nil)
        modelWin.contentView = nil
    }

    @MainActor
    private static func renderRealWindowBitmapFallback(window: NSWindow, to outputURL: URL) throws {
        guard let frameView = window.contentView?.superview ?? window.contentView else {
            throw CocoaError(.fileWriteNoPermission)
        }
        frameView.layoutSubtreeIfNeeded()
        CATransaction.flush()
        let bounds = frameView.bounds
        let scale = max(2.0, window.backingScaleFactor)
        let pixelW = max(1, Int((bounds.width * scale).rounded()))
        let pixelH = max(1, Int((bounds.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        rep.size = bounds.size
        frameView.cacheDisplay(in: bounds, to: rep)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try pngData.write(to: outputURL, options: .atomic)
    }

    @MainActor
    private static func mainSnapshotWindow() -> NSWindow? {
        NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) && $0.canBecomeMain })
            ?? NSApp.windows.first(where: { !($0 is NSPanel) && $0.canBecomeMain })
            ?? NSApp.windows.first(where: { !($0 is NSPanel) && $0.contentView != nil })
            ?? NSApp.windows.first(where: \.isVisible)
    }

    private static func snapshotSize(environment: [String: String]) -> NSSize {
        let width = environment["CLEANNEST_SNAPSHOT_WIDTH"]
            .flatMap(Double.init)
            .map { min(2_000, max(820, $0)) } ?? 1_280
        let height = environment["CLEANNEST_SNAPSHOT_HEIGHT"]
            .flatMap(Double.init)
            .map { min(1_400, max(600, $0)) } ?? 800
        return NSSize(width: width, height: height)
    }
}

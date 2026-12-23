import AppKit
import Foundation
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
        let resolved = NavigationRouteResolver.resolveSnapshotParameters(
            page: environment["CLEANNEST_SNAPSHOT_PAGE"],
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

        let size = snapshotSize(environment: environment)
        let appearanceName: NSAppearance.Name =
            environment["CLEANNEST_SNAPSHOT_APPEARANCE"]?.lowercased() == "dark" ? .darkAqua : .aqua
        store.appearancePreference = (appearanceName == .darkAqua) ? .dark : .light
        let initialDelay = environment["CLEANNEST_SNAPSHOT_WAIT"]
            .flatMap(Double.init)
            .map { min(12.0, max(0.4, $0)) } ?? (isLive ? 2.4 : 0.8)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if let window = mainSnapshotWindow() {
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
                    guard capture.terminationStatus == 0,
                          FileManager.default.fileExists(atPath: outputURL.path) else {
                        throw CocoaError(.fileWriteNoPermission)
                    }
                    print("CleanNest snapshot: \(outputURL.path)")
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

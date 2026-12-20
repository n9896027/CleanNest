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
        store.snapshotHostsMenuBarPopover = environment["CLEANNEST_SNAPSHOT_PAGE"]?.lowercased() == "menubar"
        store.selection = snapshotPage(environment["CLEANNEST_SNAPSHOT_PAGE"])
        if store.selection == .settings,
           let rawSection = environment["CLEANNEST_SNAPSHOT_SETTINGS_SECTION"],
           let parsedSection = CleanNestSettingsSection(rawValue: rawSection) {
            store.selectedSettingsSection = parsedSection
        }
        if store.selection == .proCockpit,
           let rawProTab = environment["CLEANNEST_SNAPSHOT_PRO_TAB"]?.lowercased() {
            if rawProTab == "report_policy" || rawProTab == "policy" || rawProTab == "weekly" {
                store.selectedProSection = .rigCardAndPolicy
                store.requestedSnapshotScrollTarget = "pro-weekly-report-and-policy"
            } else if rawProTab == "vault_duplicates" || rawProTab == "model_vault_duplicates" || rawProTab == "duplicates" {
                store.selectedProSection = .modelVaultLens
                store.requestedSnapshotScrollTarget = "pro-model-vault-duplicates"
            } else if let parsedTab = ProCockpitSection(rawValue: rawProTab) {
                store.selectedProSection = parsedTab
            }
        }
        if store.selection == .agentWorkspace {
            if let rawProvider = environment["CLEANNEST_SNAPSHOT_AGENT"],
               let provider = AgentWorkspaceProvider(rawValue: rawProvider) {
                store.agentWorkspaceState.selectedProvider = provider
            }
            if environment["CLEANNEST_SNAPSHOT_SUBTAB"]?.lowercased() == "nativetools" {
                store.agentWorkspaceState.selectedProvider = nil
                store.agentWorkspaceState.showingNativeTools = true
            }
        }
        if environment["CLEANNEST_SNAPSHOT_COLD_FILTER"] == "1" {
            store.cleanupFilterColdCachesOnly = true
        }
        if environment["CLEANNEST_SNAPSHOT_PAGE"]?.lowercased() == "cleanup_tiers"
            || environment["CLEANNEST_SNAPSHOT_CLEANUP_TIERS"] == "1" {
            store.selection = .cleanup
            store.cleanupFilterColdCachesOnly = false
            store.snapshotFocusedCleanupKind = .projectArtifact
            store.requestedSnapshotScrollTarget = "cleanup-group-\(CleanupKind.projectArtifact.rawValue)"
        }
        if let scrollTarget = environment["CLEANNEST_SNAPSHOT_SCROLL_TO"], !scrollTarget.isEmpty {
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

    private static func snapshotPage(_ rawValue: String?) -> SidebarItem {
        switch rawValue?.lowercased() {
        case "runtime", "processes", "orphans": return .runtimeProcesses
        case "ports", "radar", "worktrees": return .portRadar
        case "cleanup", "cleanup_tiers": return .cleanup
        case "space", "advisor", "spaceadvisor": return .spaceAdvisor
        case "containers", "simulators", "docker": return .containersAndSimulators
        case "applications": return .applications
        case "disk", "analyze": return .analyze
        case "doctor", "devdoctor": return .devDoctor
        case "status": return .status
        case "maintenance": return .maintenance
        case "models", "model": return .models
        case "agents", "agent", "workspace": return .agentWorkspace
        case "evolution", "learning": return .evolution
        case "activity": return .activity
        case "widgets", "desktopwidgets": return .desktopWidgets
        case "pro", "procockpit", "pro_cockpit": return .proCockpit
        case "settings": return .settings
        default: return .overview
        }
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

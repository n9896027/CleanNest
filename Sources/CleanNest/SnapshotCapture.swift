import AppKit
import Foundation
import ScreenCaptureKit
import SwiftUI
import CleanNestCore

enum SnapshotCapture {
    @MainActor
    static func applySyntheticState(
        to surfaceState: SurfaceInteractionState,
        gate: LiveSurfaceGate,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        if let rawTime = environment["CLEANNEST_SNAPSHOT_TIME"], let t = Double(rawTime) {
            surfaceState.syntheticTime = t
        }
        if let rawSim = environment["CLEANNEST_SNAPSHOT_SIM_TIME"], let st = Double(rawSim) {
            surfaceState.syntheticSimTime = CosmicPlateCatalog.wrapLoopTime(st)
        }
        if environment["CLEANNEST_SNAPSHOT_STAGE_ONLY"] == "1" {
            surfaceState.syntheticStageOnly = true
        }
        if let rawWave = environment["CLEANNEST_SNAPSHOT_SHOCKWAVE"], let p = Double(rawWave) {
            surfaceState.syntheticShockwaveProgress = min(1.0, max(0.0, p))
            surfaceState.syntheticShockwaveOrigin = CGPoint(x: 0.5, y: 0.48)
            surfaceState.syntheticShockwaveTargetSkin = .aurora
            gate.setOverrideMode(.live120)
        }
        if let rawHold = environment["CLEANNEST_SNAPSHOT_HOLD_PROGRESS"], let h = Double(rawHold) {
            surfaceState.syntheticHoldProgress = min(1.0, max(0.0, h))
            surfaceState.syntheticHoldPressing = true
            gate.setOverrideMode(.live120)
        }
        if let rawBurst = environment["CLEANNEST_SNAPSHOT_CLEANUP_BURST"], let b = Double(rawBurst) {
            surfaceState.syntheticCleanupBurstProgress = min(1.0, max(0.0, b))
            gate.setOverrideMode(.live120)
        }
        if let rawSonar = environment["CLEANNEST_SNAPSHOT_SONAR"], let s = Double(rawSonar) {
            surfaceState.syntheticSonarPulseProgress = min(1.0, max(0.0, s))
            surfaceState.islandOverride = .scanning(
                progress: 0.64,
                examinedCount: 14820,
                currentPath: "~/Library/Caches/DerivedData/CleanNest"
            )
            gate.setOverrideMode(.live120)
        }
        if let rawCursor = environment["CLEANNEST_SNAPSHOT_CURSOR"] {
            let parts = rawCursor.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2 {
                surfaceState.syntheticCursorPoint = CGPoint(x: parts[0], y: parts[1])
                gate.setOverrideMode(.live120)
            }
        }
        if let rawGlint = environment["CLEANNEST_SNAPSHOT_GLINT"], let g = Double(rawGlint) {
            surfaceState.syntheticGlintPhase = min(1.0, max(0.0, g))
            gate.setOverrideMode(.live120)
        }
        if let rawWarp = environment["CLEANNEST_SNAPSHOT_WARP"], let w = Double(rawWarp) {
            surfaceState.syntheticWarpProgress = min(1.0, max(0.0, w))
            gate.setOverrideMode(.live120)
        }
        if let rawJet = environment["CLEANNEST_SNAPSHOT_JET_BURST"], let j = Double(rawJet) {
            surfaceState.syntheticJetBurstProgress = min(1.0, max(0.0, j))
            gate.setOverrideMode(.live120)
        }
        if environment["CLEANNEST_SNAPSHOT_FOLLOW_KUNPENG"] == "1" {
            surfaceState.cosmicFollowKunpeng = true
            surfaceState.cosmicCameraYaw = 0.0
            surfaceState.cosmicCameraPitch = 0.0
            surfaceState.cosmicCameraDist = 5.95
            gate.setOverrideMode(.live120)
        }
        if let rawKpPhase = environment["CLEANNEST_SNAPSHOT_KUNPENG_PHASE"], let kp = Double(rawKpPhase) {
            surfaceState.syntheticKunpengPhase = kp
            gate.setOverrideMode(.live120)
        }
        if let rawSurge = environment["CLEANNEST_SNAPSHOT_KUNPENG_SURGE"], let sg = Double(rawSurge) {
            surfaceState.syntheticKunpengSurge = min(1.0, max(0.0, sg))
            gate.setOverrideMode(.live120)
        }
        if let rawCollapse = environment["CLEANNEST_SNAPSHOT_KUNPENG_COLLAPSE"], let cl = Double(rawCollapse) {
            surfaceState.syntheticKunpengCollapse = min(1.0, max(0.0, cl))
            gate.setOverrideMode(.live120)
        }
        if let rawScanR = environment["CLEANNEST_SNAPSHOT_KUNPENG_SCAN"], let sr = Double(rawScanR) {
            surfaceState.syntheticKunpengScanRadius = sr
            surfaceState.syntheticSonarPulseProgress = min(1.0, max(0.0, sr))
            gate.setOverrideMode(.live120)
        }
        if let rawYaw = environment["CLEANNEST_SNAPSHOT_CAM_YAW"], let cy = Double(rawYaw) {
            surfaceState.cosmicCameraYaw = cy
        }
        if let rawPitch = environment["CLEANNEST_SNAPSHOT_CAM_PITCH"], let cp = Double(rawPitch) {
            surfaceState.cosmicCameraPitch = cp
        }
        if let rawDist = environment["CLEANNEST_SNAPSHOT_CAM_DIST"], let cd = Double(rawDist) {
            surfaceState.cosmicCameraDist = cd
        }
    }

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
                store.isCosmicPreviewActive = true
            case "upgrade":
                store.proLicenseOverview = .unlicensed
                store.forcedVisualSkinOverride = nil
                store.isCosmicPreviewActive = false
                store.showingUpgradeClassicDefaultNotice = true
            default:
                break
            }
        }
        if environment["CLEANNEST_SNAPSHOT_PRO_TAB"] == "model_vault" {
            store.selectedProSection = .modelVaultLens
        }
        let normalizedRawPage = rawPage?.lowercased()
        let wantsAgentApprovalSheet = normalizedRawPage == "agent-approval"
            || normalizedRawPage == "agent_approval"
            || environment["CLEANNEST_SNAPSHOT_AGENT_APPROVAL"] == "1"
        let wantsAgentAutopilotPanel = normalizedRawPage == "agent-autopilot"
            || normalizedRawPage == "agent_autopilot"
        if isDemo && (wantsAgentApprovalSheet || wantsAgentAutopilotPanel) {
            let demoPlan = AppStore.makeDemoPendingAgentOptimizationPlan()
            store.pendingAgentOptimizationPlans = [demoPlan]
            if wantsAgentApprovalSheet {
                store.activeAgentApprovalPlanID = demoPlan.id
            }
        }

        let size = snapshotSize(environment: environment)
        let appearanceName: NSAppearance.Name =
            environment["CLEANNEST_SNAPSHOT_APPEARANCE"]?.lowercased() == "dark" ? .darkAqua : .aqua
        store.appearancePreference = (appearanceName == .darkAqua) ? .dark : .light
        let initialDelay = environment["CLEANNEST_SNAPSHOT_WAIT"]
            .flatMap(Double.init)
            .map { min(12.0, max(0.4, $0)) } ?? (isLive ? 2.4 : 0.8)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.setActivationPolicy(.regular)
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate(ignoringOtherApps: true)
            if let window = mainSnapshotWindow() {
                window.setFrameAutosaveName("")
                window.isRestorable = false
                window.appearance = NSAppearance(named: appearanceName)
                window.setContentSize(size)
                window.makeMain()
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

            NSApp.setActivationPolicy(.regular)
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate(ignoringOtherApps: true)
            let appearance = NSAppearance(named: appearanceName)
            window.setFrameAutosaveName("")
            window.isRestorable = false
            window.appearance = appearance
            window.attachedSheet?.appearance = appearance
            window.setContentSize(size)
            window.makeMain()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            window.layoutIfNeeded()
            window.contentView?.layoutSubtreeIfNeeded()
            window.attachedSheet?.layoutIfNeeded()
            window.attachedSheet?.contentView?.layoutSubtreeIfNeeded()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                for _ in 0..<6 {
                    if window.isKeyWindow && NSApp.isActive {
                        break
                    }
                    NSRunningApplication.current.activate(options: [.activateAllWindows])
                    NSApp.activate(ignoringOtherApps: true)
                    window.makeMain()
                    window.makeKeyAndOrderFront(nil)
                    window.orderFrontRegardless()
                    window.displayIfNeeded()
                    CATransaction.flush()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.08))
                }
                if let recordRaw = environment["CLEANNEST_SNAPSHOT_RECORD_SECONDS"],
                   let seconds = Double(recordRaw), seconds > 0 {
                    recordLiveWindow(window: window, seconds: min(30.0, seconds), outputURL: outputURL)
                }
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

    /// Records the real, live `NSWindow` (60 fps `MTKView`) to `<snapshot>.mov`.
    ///
    /// macOS 15+: ScreenCaptureKit single-window capture (`SCContentFilter(desktopIndependentWindow:)` matched by
    /// the exact `windowNumber`, `showsCursor = false`), so other apps' overlays (desktop pets, HUDs) and the
    /// mouse pointer can never enter the recording. macOS 14 falls back to the legacy region recorder.
    @MainActor
    private static func recordLiveWindow(window: NSWindow, seconds: Double, outputURL: URL) {
        let movieURL = outputURL.deletingPathExtension().appendingPathExtension("mov")
        if #available(macOS 15.0, *) {
            if recordSingleWindowWithScreenCaptureKit(window: window, seconds: seconds, movieURL: movieURL) {
                print("CleanNest live recording (single window \(window.windowNumber)): \(movieURL.path)")
                return
            }
            fputs("CleanNest live recording: ScreenCaptureKit single-window capture unavailable, using region fallback\n", stderr)
        }
        recordLiveWindowRegion(window: window, seconds: seconds, outputURL: outputURL)
    }

    @available(macOS 15.0, *)
    @MainActor
    private static func recordSingleWindowWithScreenCaptureKit(window: NSWindow, seconds: Double, movieURL: URL) -> Bool {
        try? FileManager.default.removeItem(at: movieURL)
        let windowID = CGWindowID(window.windowNumber)
        let scale = window.backingScaleFactor
        let pixelSize = CGSize(width: window.frame.width * scale, height: window.frame.height * scale)
        final class Box: @unchecked Sendable {
            var stream: SCStream?
            var output: SCRecordingOutput?
            var started = false
            var failed = false
            var stopped = false
        }
        let box = Box()
        Task.detached {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let scWindow = content.windows.first(where: { $0.windowID == windowID }) else {
                    box.failed = true
                    return
                }
                let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                let config = SCStreamConfiguration()
                config.width = Int(pixelSize.width)
                config.height = Int(pixelSize.height)
                config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                config.showsCursor = false
                config.capturesAudio = false
                config.ignoreShadowsSingleWindow = true
                config.queueDepth = 6
                let recConfig = SCRecordingOutputConfiguration()
                recConfig.outputURL = movieURL
                recConfig.outputFileType = .mov
                recConfig.videoCodecType = .hevc
                let output = SCRecordingOutput(configuration: recConfig, delegate: SingleWindowRecordingDelegate.shared)
                let stream = SCStream(filter: filter, configuration: config, delegate: nil)
                try stream.addRecordingOutput(output)
                try await stream.startCapture()
                box.stream = stream
                box.output = output
                box.started = true
            } catch {
                box.failed = true
            }
        }
        let startDeadline = Date().addingTimeInterval(5.0)
        while !box.started && !box.failed && Date() < startDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard box.started, let stream = box.stream else { return false }
        let stopAt = Date().addingTimeInterval(seconds.rounded(.up))
        while Date() < stopAt {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        Task.detached {
            try? await stream.stopCapture()
            box.stopped = true
        }
        let stopDeadline = Date().addingTimeInterval(6.0)
        while !box.stopped && Date() < stopDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        // Give AVFoundation a moment to finalize the movie atom.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        return FileManager.default.fileExists(atPath: movieURL.path)
    }

    /// Legacy macOS 14 region recorder (`screencapture -v -R`): may include overlapping windows / pointer.
    @MainActor
    private static func recordLiveWindowRegion(window: NSWindow, seconds: Double, outputURL: URL) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        let frame = window.frame
        let flippedY = screen.frame.maxY - frame.maxY
        let rect = "\(Int(frame.minX)),\(Int(flippedY)),\(Int(frame.width)),\(Int(frame.height))"
        let movieURL = outputURL.deletingPathExtension().appendingPathExtension("mov")
        try? FileManager.default.removeItem(at: movieURL)
        let recorder = Process()
        recorder.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        recorder.arguments = ["-v", "-V\(Int(seconds.rounded(.up)))", "-R\(rect)", movieURL.path]
        recorder.standardOutput = FileHandle.nullDevice
        recorder.standardError = FileHandle.nullDevice
        do {
            try recorder.run()
        } catch {
            return
        }
        let deadline = Date().addingTimeInterval(seconds + 6.0)
        while recorder.isRunning && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        if recorder.isRunning { recorder.terminate() }
        print("CleanNest live recording: \(movieURL.path)")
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

        func captureWindow(_ win: NSWindow, name: String, overrideAppearance: NSAppearance? = nil) {
            win.setFrameAutosaveName("")
            win.isRestorable = false
            if let overrideAppearance {
                win.appearance = overrideAppearance
            }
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
        // Refresh demo sample timestamp right before capturing so popover never prints "样本已过期"
        if let existingSample = store.nativeMonitorSample {
            let freshSample = NativeMonitorSample(
                sampledAt: Date(),
                cpuUsage: existingSample.cpuUsage,
                cpuUserPercent: existingSample.cpuUserPercent,
                cpuSystemPercent: existingSample.cpuSystemPercent,
                cpuIdlePercent: existingSample.cpuIdlePercent,
                memoryUsedPercent: existingSample.memoryUsedPercent,
                memoryUsedBytes: existingSample.memoryUsedBytes,
                memoryTotalBytes: existingSample.memoryTotalBytes,
                memoryPressureLevel: existingSample.memoryPressureLevel,
                diskUsedPercent: existingSample.diskUsedPercent,
                diskFreeBytes: existingSample.diskFreeBytes,
                diskReadBytesPerSecond: existingSample.diskReadBytesPerSecond,
                diskWriteBytesPerSecond: existingSample.diskWriteBytesPerSecond,
                networkDownloadBytesPerSecond: existingSample.networkDownloadBytesPerSecond,
                networkUploadBytesPerSecond: existingSample.networkUploadBytesPerSecond,
                networkInterfaceName: existingSample.networkInterfaceName,
                availableNetworkInterfaces: existingSample.availableNetworkInterfaces,
                gpuUsage: existingSample.gpuUsage,
                gpuRendererUsage: existingSample.gpuRendererUsage,
                gpuTilerUsage: existingSample.gpuTilerUsage,
                temperatureCelsius: existingSample.temperatureCelsius,
                temperatureSource: existingSample.temperatureSource,
                batteryTemperatureCelsius: existingSample.batteryTemperatureCelsius,
                batteryTemperatureSource: existingSample.batteryTemperatureSource,
                fanRPM: existingSample.fanRPM,
                fanCount: existingSample.fanCount,
                fanSpeedsRPM: existingSample.fanSpeedsRPM,
                fanLoadPercent: existingSample.fanLoadPercent,
                fanLimits: existingSample.fanLimits,
                batteryLevel: existingSample.batteryLevel,
                batteryStatus: existingSample.batteryStatus,
                batteryIsCharging: existingSample.batteryIsCharging,
                batteryTimeRemainingMinutes: existingSample.batteryTimeRemainingMinutes,
                thermalState: existingSample.thermalState,
                powerFlow: existingSample.powerFlow,
                clusterFrequencies: existingSample.clusterFrequencies
            )
            store.nativeMonitorSample = freshSample
        }
        let monitorVM = MenuBarPopoverViewModel()
        let effectiveAppearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: skin) ?? appearance
        let effectiveScheme = CNSurfaceTokens.resolvedEffectiveColorScheme(colorScheme, skin: skin)
        let popoverBorder: AnyShapeStyle = {
            switch skin {
            case .classic:
                return AnyShapeStyle(CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: effectiveScheme))
            case .cosmic:
                return AnyShapeStyle(CNSurfaceTokens.cosmicCopperHairline)
            case .aurora:
                return AnyShapeStyle(
                    LinearGradient(
                        colors: [
                            CNSurfaceTokens.auroraEmerald(for: effectiveScheme).opacity(effectiveScheme == .dark ? 0.68 : 0.56),
                            CNSurfaceTokens.auroraIce(for: effectiveScheme).opacity(effectiveScheme == .dark ? 0.74 : 0.62),
                            CNSurfaceTokens.auroraIndigo(for: effectiveScheme).opacity(effectiveScheme == .dark ? 0.54 : 0.44),
                            CNSurfaceTokens.auroraAmber(for: effectiveScheme).opacity(effectiveScheme == .dark ? 0.36 : 0.30)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }()
        let monitorHost = NSHostingView(
            rootView: MenuBarMonitorPopover(viewModel: monitorVM, onClosePopover: {})
                .environmentObject(store)
                .environment(\.cnVisualSkin, skin)
                .environment(\.colorScheme, effectiveScheme)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(popoverBorder, lineWidth: skin == .cosmic ? 0.5 : (skin == .classic ? 1.0 : 1.2))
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
        captureWindow(monitorWin, name: "menubar-monitor.png", overrideAppearance: effectiveAppearance)
        monitorWin.orderOut(nil)
        monitorWin.contentView = nil

        // 4. Real LocalModelMenuBarPopover in rounded window
        let modelHeight: CGFloat = store.localModelRuntimeSnapshot.primaryInstance == nil ? 216 : 306
        let modelSize = NSSize(width: 380, height: modelHeight)
        let modelHost = NSHostingView(
            rootView: LocalModelMenuBarPopover()
                .environmentObject(store)
                .environment(\.cnVisualSkin, skin)
                .environment(\.colorScheme, effectiveScheme)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(popoverBorder, lineWidth: skin == .cosmic ? 0.5 : (skin == .classic ? 1.0 : 1.2))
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
        captureWindow(modelWin, name: "menubar-model.png", overrideAppearance: effectiveAppearance)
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

@available(macOS 15.0, *)
private final class SingleWindowRecordingDelegate: NSObject, SCRecordingOutputDelegate, @unchecked Sendable {
    static let shared = SingleWindowRecordingDelegate()

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        fputs("CleanNest live recording failed: \(error.localizedDescription)\n", stderr)
    }
}

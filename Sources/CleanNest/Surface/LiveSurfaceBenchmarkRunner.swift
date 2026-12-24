import AppKit
import CleanNestCore
import CoreGraphics
import Darwin
import Foundation
import QuartzCore
import SwiftUI

/// Headless `.accessory` surface benchmark runner for deterministic verification of
/// `LiveSurfaceGate` foreground live rendering, post-resign 2-second grace freeze (0 FPS),
/// preserved last-frame non-blank verification, real on-screen `DesktopWidgetPanel` (3 cards)
/// and `ProFloatingCapsulePanel` mounting, and floating capsule hidden-state dormancy.
@MainActor
enum LiveSurfaceBenchmarkRunner {
    enum Mode: String {
        case desktopWidgetsVisible = "desktop-widgets-visible"
        case capsuleVisible = "capsule-visible"
        case mtkviewLive = "mtkview-live"
        case mtkviewFrozen = "mtkview-frozen"
        case capsuleHidden = "capsule-hidden"
    }

    struct Report: Codable {
        let mode: String
        let durationSeconds: Double
        let metalShaderLoaded: Bool
        let startRenderedFrames: Int
        let endRenderedFrames: Int
        let renderedFrameDelta: Int
        let measuredFPS: Double
        let averageCPUPercent: Double
        let peakCPUPercent: Double
        let averageFootprintMiB: Double
        let peakFootprintMiB: Double
        let steadyEndFootprintMiB: Double
        let lifetimeMaxFootprintMiB: Double
        let onscreenPanelCount: Int?
        let onscreenPanelWindowNumbers: [Int]?
        let resignGraceVerified: Bool?
        let lastFrameNonBlank: Bool?
        let nonDarkPixelRatio: Double?
        let meanLuminance: Double?
    }

    private static let canvasSize = CGSize(width: 1280, height: 800)

    nonisolated static func requestedMode() -> Mode? {
        guard let raw = argumentValue(flag: "--run-surface-benchmark") else { return nil }
        return Mode(rawValue: raw)
    }

    nonisolated static func requestedOutputPath() -> URL? {
        argumentValue(flag: "--benchmark-output").map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    nonisolated static func requestedDurationSeconds() -> Int {
        guard let raw = argumentValue(flag: "--benchmark-seconds"),
              let parsed = Int(raw), parsed >= 1 else {
            return 60
        }
        return min(parsed, 600)
    }

    static func runIfRequested() {
        guard let mode = requestedMode() else { return }
        let outputURL = requestedOutputPath()
        let seconds = requestedDurationSeconds()
        Task { @MainActor in
            let report = await execute(mode: mode, durationSeconds: seconds)
            if let outputURL {
                try? FileManager.default.createDirectory(
                    at: outputURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(report) {
                    try? data.write(to: outputURL, options: .atomic)
                }
            }
            fputs("SURFACE_BENCHMARK_DONE mode=\(mode.rawValue) fps=\(report.measuredFPS) cpu=\(report.averageCPUPercent)\n", stdout)
            fflush(stdout)
            Darwin.exit(0)
        }
    }

    private static func execute(mode: Mode, durationSeconds: Int) async -> Report {
        let demoStore = AppStore(
            settings: BenchmarkMemoryDefaults(),
            demoModeOverride: true,
            startBackgroundTasks: false
        )
        demoStore.appearancePreference = .dark
        demoStore.selection = .overview

        let gate = LiveSurfaceGate(resignGraceDuration: 2.0, observeSystem: false)
        let surfaceState = SurfaceInteractionState()
        surfaceState.healthCoreEngine = .metal
        surfaceState.syntheticTime = nil

        switch mode {
        case .desktopWidgetsVisible:
            let controller = DesktopWidgetHUDController()
            let mountedPanels = controller.mountAllPanelsForBenchmark(store: demoStore)
            for panel in mountedPanels {
                panel.layoutIfNeeded()
                panel.contentView?.layoutSubtreeIfNeeded()
            }
            CATransaction.flush()
            try? await Task.sleep(for: .milliseconds(2000))
            CATransaction.flush()

            let expectedNumbers = Set(mountedPanels.map(\.windowNumber))
            // DesktopWidgetPanel sits at kCGDesktopIconWindowLevel + 1 (desktop-attached HUD layer),
            // so WindowServer on-screen presence is queried with `.optionOnScreenOnly` filtered strictly
            // by owner PID and the exact mounted panel windowNumbers.
            let onscreen = countOnscreenOwnedPanels(
                expectedWindowNumbers: expectedNumbers,
                includeDesktopLevel: true
            )
            guard onscreen.count >= 3 else {
                fputs(
                    "SURFACE_BENCHMARK_ERROR mode=\(mode.rawValue) expected_onscreen_panels>=3 actual=\(onscreen.count) mounted=\(mountedPanels.count)\n",
                    stderr
                )
                fflush(stderr)
                controller.unmountBenchmarkPanels()
                demoStore.shutdownForTermination()
                Darwin.exit(2)
            }

            emitWindowStart(mode: mode, onscreenPanelCount: onscreen.count)
            let sample = await sampleLoop(durationSeconds: durationSeconds)
            let postOnscreen = countOnscreenOwnedPanels(
                expectedWindowNumbers: expectedNumbers,
                includeDesktopLevel: true
            )
            let verifiedCount = min(onscreen.count, postOnscreen.count)

            controller.unmountBenchmarkPanels()
            demoStore.shutdownForTermination()
            guard verifiedCount >= 3 else {
                fputs(
                    "SURFACE_BENCHMARK_ERROR mode=\(mode.rawValue) post_sample_onscreen_panels=\(postOnscreen.count)\n",
                    stderr
                )
                fflush(stderr)
                Darwin.exit(2)
            }
            return makeReport(
                mode: mode,
                durationSeconds: durationSeconds,
                sample: sample,
                onscreenPanelCount: verifiedCount,
                onscreenPanelWindowNumbers: onscreen.windowNumbers,
                resignGraceVerified: nil,
                frameAudit: nil
            )

        case .capsuleVisible:
            let controller = ProFloatingHUDController(defaults: BenchmarkMemoryDefaults())
            guard let panel = controller.mountPanelForBenchmark(store: demoStore) else {
                fputs("SURFACE_BENCHMARK_ERROR mode=\(mode.rawValue) failed_to_mount_capsule_panel\n", stderr)
                fflush(stderr)
                demoStore.shutdownForTermination()
                Darwin.exit(2)
            }
            panel.layoutIfNeeded()
            panel.contentView?.layoutSubtreeIfNeeded()
            CATransaction.flush()
            try? await Task.sleep(for: .milliseconds(2000))
            CATransaction.flush()

            let expectedNumbers: Set<Int> = [panel.windowNumber]
            let onscreen = countOnscreenOwnedPanels(
                expectedWindowNumbers: expectedNumbers,
                includeDesktopLevel: false
            )
            guard onscreen.count >= 1 else {
                fputs(
                    "SURFACE_BENCHMARK_ERROR mode=\(mode.rawValue) expected_onscreen_panels>=1 actual=\(onscreen.count)\n",
                    stderr
                )
                fflush(stderr)
                controller.unmountBenchmarkPanel()
                demoStore.shutdownForTermination()
                Darwin.exit(2)
            }

            emitWindowStart(mode: mode, onscreenPanelCount: onscreen.count)
            let sample = await sampleLoop(durationSeconds: durationSeconds)
            let postOnscreen = countOnscreenOwnedPanels(
                expectedWindowNumbers: expectedNumbers,
                includeDesktopLevel: false
            )
            let verifiedCount = min(onscreen.count, postOnscreen.count)

            controller.unmountBenchmarkPanel()
            demoStore.shutdownForTermination()
            guard verifiedCount >= 1 else {
                fputs(
                    "SURFACE_BENCHMARK_ERROR mode=\(mode.rawValue) post_sample_onscreen_panels=\(postOnscreen.count)\n",
                    stderr
                )
                fflush(stderr)
                Darwin.exit(2)
            }
            return makeReport(
                mode: mode,
                durationSeconds: durationSeconds,
                sample: sample,
                onscreenPanelCount: verifiedCount,
                onscreenPanelWindowNumbers: onscreen.windowNumbers,
                resignGraceVerified: nil,
                frameAudit: nil
            )

        case .mtkviewLive:
            let rootView = RootView()
                .environmentObject(demoStore)
                .environment(gate)
                .environment(surfaceState)
                .frame(width: canvasSize.width, height: canvasSize.height)
            let (win, host) = makeOffscreenWindow(rootView: rootView, dark: true, size: canvasSize)
            gate.apply(inputs: activeLiveInputs(appActive: true))
            await settle(host: host, milliseconds: 1500)

            emitWindowStart(mode: mode)
            let sample = await sampleLoop(durationSeconds: durationSeconds)
            let frameAudit = inspectRenderedFrame(window: win, host: host)

            win.orderOut(nil)
            win.contentView = nil
            demoStore.shutdownForTermination()
            return makeReport(
                mode: mode,
                durationSeconds: durationSeconds,
                sample: sample,
                onscreenPanelCount: nil,
                onscreenPanelWindowNumbers: nil,
                resignGraceVerified: nil,
                frameAudit: frameAudit
            )

        case .mtkviewFrozen:
            let rootView = RootView()
                .environmentObject(demoStore)
                .environment(gate)
                .environment(surfaceState)
                .frame(width: canvasSize.width, height: canvasSize.height)
            let (win, host) = makeOffscreenWindow(rootView: rootView, dark: true, size: canvasSize)

            // Warm up live rendering first so CAMetalLayer holds a real rendered aurora frame.
            gate.apply(inputs: activeLiveInputs(appActive: true))
            await settle(host: host, milliseconds: 1500)
            let preFreezeFrames = CNMetalShaderCatalog.renderedFrameCount

            // Resign active and exercise the full 2.0s grace period before freezing.
            gate.apply(inputs: activeLiveInputs(appActive: false))
            let enteredGrace = gate.isInResignGracePeriod && gate.isLive
            try? await Task.sleep(for: .milliseconds(2400))
            let frozeAfterGrace = !gate.isLive && !gate.isInResignGracePeriod && gate.mode == .frozen
            let resignGraceVerified = preFreezeFrames > 0 && enteredGrace && frozeAfterGrace

            // Allow one brief settle tick after entering frozen state before sampling 60s.
            try? await Task.sleep(for: .milliseconds(500))

            emitWindowStart(mode: mode)
            let sample = await sampleLoop(durationSeconds: durationSeconds)
            let frameAudit = inspectRenderedFrame(window: win, host: host)

            win.orderOut(nil)
            win.contentView = nil
            demoStore.shutdownForTermination()
            return makeReport(
                mode: mode,
                durationSeconds: durationSeconds,
                sample: sample,
                onscreenPanelCount: nil,
                onscreenPanelWindowNumbers: nil,
                resignGraceVerified: resignGraceVerified,
                frameAudit: frameAudit
            )

        case .capsuleHidden:
            let capsuleRoot = ProFloatingCapsulePreviewHost(store: demoStore)
                .preferredColorScheme(.dark)
            let sizingHost = NSHostingView(rootView: capsuleRoot)
            sizingHost.layoutSubtreeIfNeeded()
            let capsuleSize = ProFloatingCapsuleSizingPolicy.stabilizedSize(
                currentSize: nil,
                fittingSize: sizingHost.fittingSize
            )
            let (panel, host) = makeOffscreenWindow(rootView: capsuleRoot, dark: true, size: capsuleSize)
            await settle(host: host, milliseconds: 800)

            // Transition capsule into hidden state and verify zero rendering & minimal idle CPU.
            panel.orderOut(nil)
            panel.contentView = nil
            try? await Task.sleep(for: .milliseconds(500))

            emitWindowStart(mode: mode)
            let sample = await sampleLoop(durationSeconds: durationSeconds)
            demoStore.shutdownForTermination()
            return makeReport(
                mode: mode,
                durationSeconds: durationSeconds,
                sample: sample,
                onscreenPanelCount: 0,
                onscreenPanelWindowNumbers: [],
                resignGraceVerified: nil,
                frameAudit: nil
            )
        }
    }

    private struct SampleSummary {
        let startFrames: Int
        let endFrames: Int
        let avgCPU: Double
        let peakCPU: Double
        let avgFootprintMiB: Double
        let peakFootprintMiB: Double
        let endFootprintMiB: Double
        let lifetimeMaxFootprintMiB: Double
    }

    private struct FrameAudit {
        let nonBlank: Bool
        let nonDarkPixelRatio: Double
        let meanLuminance: Double
    }

    private static func emitWindowStart(mode: Mode, onscreenPanelCount: Int? = nil) {
        if let onscreenPanelCount {
            fputs("SURFACE_BENCHMARK_WINDOW_START mode=\(mode.rawValue) pid=\(getpid()) onscreen_panels=\(onscreenPanelCount)\n", stdout)
        } else {
            fputs("SURFACE_BENCHMARK_WINDOW_START mode=\(mode.rawValue) pid=\(getpid())\n", stdout)
        }
        fflush(stdout)
    }

    private static func countOnscreenOwnedPanels(
        expectedWindowNumbers: Set<Int>,
        includeDesktopLevel: Bool
    ) -> (count: Int, windowNumbers: [Int]) {
        let myPID = getpid()
        let options: CGWindowListOption = includeDesktopLevel
            ? [.optionOnScreenOnly]
            : [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(
            options,
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return (0, [])
        }
        var matched: [Int] = []
        for info in infoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? Int32,
                  ownerPID == myPID,
                  let windowNumber = info[kCGWindowNumber as String] as? Int,
                  expectedWindowNumbers.contains(windowNumber) else {
                continue
            }
            matched.append(windowNumber)
        }
        return (matched.count, matched.sorted())
    }

    private static func sampleLoop(durationSeconds: Int) async -> SampleSummary {
        let startFrames = CNMetalShaderCatalog.renderedFrameCount
        var cpuSamples: [Double] = []
        var memSamples: [Double] = []
        var prevCPU = currentProcessCPUTimeSeconds()
        var prevWall = ProcessInfo.processInfo.systemUptime

        for _ in 0..<durationSeconds {
            try? await Task.sleep(for: .seconds(1))
            let nowCPU = currentProcessCPUTimeSeconds()
            let nowWall = ProcessInfo.processInfo.systemUptime
            let dtWall = max(0.001, nowWall - prevWall)
            let dtCPU = max(0, nowCPU - prevCPU)
            cpuSamples.append((dtCPU / dtWall) * 100.0)
            memSamples.append(currentFootprintMiB().current)
            prevCPU = nowCPU
            prevWall = nowWall
        }

        let endFrames = CNMetalShaderCatalog.renderedFrameCount
        let avgCPU = cpuSamples.reduce(0, +) / Double(max(1, cpuSamples.count))
        let peakCPU = cpuSamples.max() ?? 0
        let avgMem = memSamples.reduce(0, +) / Double(max(1, memSamples.count))
        let peakMem = memSamples.max() ?? 0
        let endMem = memSamples.last ?? 0
        let lifetimeMax = currentFootprintMiB().lifetimeMax
        return SampleSummary(
            startFrames: startFrames,
            endFrames: endFrames,
            avgCPU: avgCPU,
            peakCPU: peakCPU,
            avgFootprintMiB: avgMem,
            peakFootprintMiB: peakMem,
            endFootprintMiB: endMem,
            lifetimeMaxFootprintMiB: lifetimeMax
        )
    }

    private static func makeReport(
        mode: Mode,
        durationSeconds: Int,
        sample: SampleSummary,
        onscreenPanelCount: Int?,
        onscreenPanelWindowNumbers: [Int]?,
        resignGraceVerified: Bool?,
        frameAudit: FrameAudit?
    ) -> Report {
        let delta = max(0, sample.endFrames - sample.startFrames)
        let fps = Double(delta) / Double(max(1, durationSeconds))
        return Report(
            mode: mode.rawValue,
            durationSeconds: Double(durationSeconds),
            metalShaderLoaded: CNMetalShaderCatalog.isAvailable,
            startRenderedFrames: sample.startFrames,
            endRenderedFrames: sample.endFrames,
            renderedFrameDelta: delta,
            measuredFPS: (fps * 100).rounded() / 100,
            averageCPUPercent: (sample.avgCPU * 1000).rounded() / 1000,
            peakCPUPercent: (sample.peakCPU * 1000).rounded() / 1000,
            averageFootprintMiB: (sample.avgFootprintMiB * 100).rounded() / 100,
            peakFootprintMiB: (sample.peakFootprintMiB * 100).rounded() / 100,
            steadyEndFootprintMiB: (sample.endFootprintMiB * 100).rounded() / 100,
            lifetimeMaxFootprintMiB: (sample.lifetimeMaxFootprintMiB * 100).rounded() / 100,
            onscreenPanelCount: onscreenPanelCount,
            onscreenPanelWindowNumbers: onscreenPanelWindowNumbers,
            resignGraceVerified: resignGraceVerified,
            lastFrameNonBlank: frameAudit?.nonBlank,
            nonDarkPixelRatio: frameAudit.map { ($0.nonDarkPixelRatio * 10000).rounded() / 10000 },
            meanLuminance: frameAudit.map { ($0.meanLuminance * 10000).rounded() / 10000 }
        )
    }

    private static func activeLiveInputs(appActive: Bool) -> LiveSurfaceGate.Inputs {
        LiveSurfaceGate.Inputs(
            windowVisible: true,
            unoccluded: true,
            minimized: false,
            windowClosed: false,
            appActive: appActive,
            menuBarOnly: false,
            lowPowerMode: false,
            thermalState: .nominal,
            reduceMotion: false,
            systemAsleep: false,
            screenAsleep: false,
            onACPower: true,
            screenMaxFPS: 60
        )
    }

    private static func makeOffscreenWindow<V: View>(
        rootView: V,
        dark: Bool,
        size: CGSize
    ) -> (NSWindow, NSHostingView<V>) {
        let origin = CGPoint(x: -2400, y: 80)
        let rect = CGRect(origin: origin, size: size)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.backgroundColor = dark
            ? NSColor(srgbRed: 0.0235, green: 0.0275, blue: 0.0431, alpha: 1.0)
            : NSColor(srgbRed: 0.9725, green: 0.9647, blue: 0.9451, alpha: 1.0)
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.stationary, .ignoresCycle]
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)

        let host = NSHostingView(rootView: rootView)
        host.frame = CGRect(origin: .zero, size: size)
        host.wantsLayer = true
        window.contentView = host
        window.setFrame(rect, display: true)
        window.orderBack(nil)
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        CATransaction.flush()
        return (window, host)
    }

    private static func settle(host: NSView, milliseconds: Int) async {
        host.needsLayout = true
        host.layoutSubtreeIfNeeded()
        CATransaction.flush()
        try? await Task.sleep(for: .milliseconds(milliseconds))
        host.layoutSubtreeIfNeeded()
        CATransaction.flush()
    }

    private static func inspectRenderedFrame(window: NSWindow, host: NSView) -> FrameAudit {
        guard let layer = host.layer else {
            return FrameAudit(nonBlank: false, nonDarkPixelRatio: 0, meanLuminance: 0)
        }
        let width = max(1, Int(host.bounds.width))
        let height = max(1, Int(host.bounds.height))
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return FrameAudit(nonBlank: false, nonDarkPixelRatio: 0, meanLuminance: 0)
        }
        layer.render(in: ctx)
        var nonDark = 0
        var lumSum = 0.0
        let step = 4
        var sampled = 0
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                let idx = y * bytesPerRow + x * 4
                let r = Double(buffer[idx]) / 255.0
                let g = Double(buffer[idx + 1]) / 255.0
                let b = Double(buffer[idx + 2]) / 255.0
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                lumSum += lum
                if lum > 0.05 {
                    nonDark += 1
                }
                sampled += 1
            }
        }
        let ratio = sampled > 0 ? Double(nonDark) / Double(sampled) : 0
        let meanLum = sampled > 0 ? lumSum / Double(sampled) : 0
        return FrameAudit(nonBlank: ratio > 0.02 && meanLum > 0.015, nonDarkPixelRatio: ratio, meanLuminance: meanLum)
    }

    private static func currentProcessCPUTimeSeconds() -> Double {
        var usage = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &usage) { ptr in
            ptr.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard rc == 0 else { return 0 }
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        let denom = max(1, UInt64(info.denom))
        let totalMach = usage.ri_user_time &+ usage.ri_system_time
        let nanos = (Double(totalMach) * Double(info.numer)) / Double(denom)
        return nanos / 1_000_000_000.0
    }

    private static func currentFootprintMiB() -> (current: Double, lifetimeMax: Double) {
        var usage = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &usage) { ptr in
            ptr.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard rc == 0 else { return (0, 0) }
        let mib = 1024.0 * 1024.0
        return (Double(usage.ri_phys_footprint) / mib, Double(usage.ri_lifetime_max_phys_footprint) / mib)
    }

    nonisolated private static func argumentValue(flag: String) -> String? {
        let args = CommandLine.arguments
        let prefix = flag + "="
        for (idx, arg) in args.enumerated() {
            if arg.hasPrefix(prefix) {
                let value = String(arg.dropFirst(prefix.count))
                return value.isEmpty ? nil : value
            }
            if arg == flag, idx + 1 < args.count {
                return args[idx + 1]
            }
        }
        return nil
    }
}

private final class BenchmarkMemoryDefaults: UserDefaults {
    private var storage: [String: Any] = [:]

    override init?(suiteName suitename: String?) {
        super.init(suiteName: suitename)
    }

    override func object(forKey defaultName: String) -> Any? { storage[defaultName] }
    override func set(_ value: Any?, forKey defaultName: String) { storage[defaultName] = value }
    override func removeObject(forKey defaultName: String) { storage.removeValue(forKey: defaultName) }
    override func bool(forKey defaultName: String) -> Bool { storage[defaultName] as? Bool ?? false }
    override func set(_ value: Bool, forKey defaultName: String) { storage[defaultName] = value }
    override func integer(forKey defaultName: String) -> Int { storage[defaultName] as? Int ?? 0 }
    override func set(_ value: Int, forKey defaultName: String) { storage[defaultName] = value }
    override func double(forKey defaultName: String) -> Double { storage[defaultName] as? Double ?? 0 }
    override func set(_ value: Double, forKey defaultName: String) { storage[defaultName] = value }
    override func string(forKey defaultName: String) -> String? { storage[defaultName] as? String }
    override func data(forKey defaultName: String) -> Data? { storage[defaultName] as? Data }
    override func array(forKey defaultName: String) -> [Any]? { storage[defaultName] as? [Any] }
    override func stringArray(forKey defaultName: String) -> [String]? { storage[defaultName] as? [String] }
    override func dictionaryRepresentation() -> [String: Any] { storage }
}

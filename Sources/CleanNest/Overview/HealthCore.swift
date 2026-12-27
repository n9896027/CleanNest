import AppKit
import Foundation
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import simd

/// Loads `CNShaders.metallib` once from the app bundle (with dev-build fallbacks)
/// and pre-compiles both:
/// 1. Native `MTLComputePipelineState` (`healthFieldCompute`): primary zero-tiler-overhead
///    GPU kernel writing directly into `MTKView`'s `CAMetalLayer` drawable texture.
/// 2. Native `MTLRenderPipelineState` (`healthFieldVertex` + `healthFieldFragment`): fallback render pipeline.
/// Never crashes or renders blank if Metal or the metallib is absent — callers
/// seamlessly fall back to the Core Animation multi-spectral aurora layer.
@MainActor
enum CNMetalShaderCatalog {
    private static var hasAttemptedInitialization = false
    private static var _metallibURL: URL?
    private static var _device: MTLDevice?
    private static var _commandQueue: MTLCommandQueue?
    private static var _metalLibrary: MTLLibrary?
    private static var _computePipelineState: MTLComputePipelineState?
    private static var _pipelineState: MTLRenderPipelineState?
    private static var _backdropComputePipelineState: MTLComputePipelineState?
    private static var _backdropPipelineState: MTLRenderPipelineState?
    private static var _cosmicAerialAvailable = false
    private static var _swiftUIShaderLibrary: ShaderLibrary?
    static var renderedFrameCount: Int {
        get { _renderedFrameCountLock.withLock { _renderedFrameCountStorage } }
        set { _renderedFrameCountLock.withLock { _renderedFrameCountStorage = newValue } }
    }
    static var backdropRenderedFrameCount: Int {
        get { _renderedFrameCountLock.withLock { _backdropRenderedFrameCountStorage } }
        set { _renderedFrameCountLock.withLock { _backdropRenderedFrameCountStorage = newValue } }
    }
    nonisolated private static let _renderedFrameCountLock = NSLock()
    nonisolated(unsafe) private static var _renderedFrameCountStorage: Int = 0
    nonisolated(unsafe) private static var _backdropRenderedFrameCountStorage: Int = 0
    nonisolated(unsafe) private static var _swiftUIShaderLibraryAccessCountStorage: Int = 0

    /// Read-only diagnostic counter tracking how many times `swiftUIShaderLibrary` was requested
    /// (incremented before `initializeIfNeeded()` so zero-Metal tests remain exact within a shared process).
    nonisolated static var _swiftUIShaderLibraryAccessCount: Int {
        get { _renderedFrameCountLock.withLock { _swiftUIShaderLibraryAccessCountStorage } }
        set { _renderedFrameCountLock.withLock { _swiftUIShaderLibraryAccessCountStorage = newValue } }
    }

    nonisolated static func incrementRenderedFrameCount() {
        _renderedFrameCountLock.withLock {
            _renderedFrameCountStorage &+= 1
        }
    }

    nonisolated static func incrementBackdropRenderedFrameCount() {
        _renderedFrameCountLock.withLock {
            _backdropRenderedFrameCountStorage &+= 1
        }
    }

    /// Strictly read-only diagnostic flag for zero-Metal Classic verification.
    /// NEVER calls `MTLCreateSystemDefaultDevice()` or loads `CNShaders.metallib`.
    static var hasInitializedMetalDevice: Bool {
        hasAttemptedInitialization && _device != nil
    }

    /// Read-only check reflecting whether Metal pipelines have already been initialized.
    static var isLoadedWithoutInitializing: Bool {
        hasAttemptedInitialization
            && _device != nil
            && _commandQueue != nil
            && (_computePipelineState != nil || _pipelineState != nil)
    }

    private static func initializeIfNeeded() {
        guard !hasAttemptedInitialization else { return }
        hasAttemptedInitialization = true
        _metallibURL = resolveURL()
        _device = MTLCreateSystemDefaultDevice()
        _commandQueue = _device?.makeCommandQueue(maxCommandBufferCount: 3)
        if let device = _device, let url = _metallibURL {
            _metalLibrary = try? device.makeLibrary(URL: url)
            _swiftUIShaderLibrary = ShaderLibrary(url: url)
        }
        _computePipelineState = buildComputePipelineState()
        _pipelineState = buildPipelineState()
        _backdropComputePipelineState = nil
        _backdropPipelineState = nil
        _cosmicAerialAvailable = resolveCosmicAerialAvailability()
    }

    static var metallibURL: URL? {
        initializeIfNeeded()
        return _metallibURL
    }

    static var device: MTLDevice? {
        initializeIfNeeded()
        return _device
    }

    static var commandQueue: MTLCommandQueue? {
        initializeIfNeeded()
        return _commandQueue
    }

    static var metalLibrary: MTLLibrary? {
        initializeIfNeeded()
        return _metalLibrary
    }

    static var computePipelineState: MTLComputePipelineState? {
        initializeIfNeeded()
        return _computePipelineState
    }

    static var pipelineState: MTLRenderPipelineState? {
        initializeIfNeeded()
        return _pipelineState
    }

    static var backdropComputePipelineState: MTLComputePipelineState? {
        initializeIfNeeded()
        return _backdropComputePipelineState
    }

    static var backdropPipelineState: MTLRenderPipelineState? {
        initializeIfNeeded()
        return _backdropPipelineState
    }

    /// Pro `.cosmic` Cosmic Sovereign availability: device, queue, and Aerial composite shaders present.
    static var isCosmicAerialAvailable: Bool {
        initializeIfNeeded()
        return _cosmicAerialAvailable
    }

    static var swiftUIShaderLibrary: ShaderLibrary? {
        _renderedFrameCountLock.withLock { _swiftUIShaderLibraryAccessCountStorage &+= 1 }
        initializeIfNeeded()
        return _swiftUIShaderLibrary
    }

    static var isAvailable: Bool {
        initializeIfNeeded()
        return _device != nil && _commandQueue != nil && (_computePipelineState != nil || _pipelineState != nil)
    }

    static var isBackdropAvailable: Bool {
        initializeIfNeeded()
        return _device != nil && _commandQueue != nil && (_backdropComputePipelineState != nil || _backdropPipelineState != nil)
    }

    private static func buildComputePipelineState() -> MTLComputePipelineState? {
        guard let device = _device,
              let lib = _metalLibrary,
              let kernelFn = lib.makeFunction(name: "healthFieldCompute") else {
            return nil
        }
        return try? device.makeComputePipelineState(function: kernelFn)
    }

    private static func buildPipelineState() -> MTLRenderPipelineState? {
        guard let device = _device,
              let lib = _metalLibrary,
              let vertexFn = lib.makeFunction(name: "healthFieldVertex"),
              let fragmentFn = lib.makeFunction(name: "healthFieldFragment") else {
            return nil
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "CleanNest.HealthCore.AuroraPipeline"
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.colorAttachments[0].isBlendingEnabled = false
        return try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    static let cosmicAerialFunctionNames: [String] = [
        "cosmicAerialVertex", "cosmicAerialFragment",
        "cosmicAerialCompute", "cosmicAerialLatchCompute"
    ]

    private static func resolveCosmicAerialAvailability() -> Bool {
        guard _device != nil, _commandQueue != nil, let lib = _metalLibrary else { return false }
        let names = Set(lib.functionNames)
        return cosmicAerialFunctionNames.allSatisfy { names.contains($0) }
    }

    private static func buildBackdropComputePipelineState() -> MTLComputePipelineState? {
        guard let device = _device,
              let lib = _metalLibrary,
              let kernelFn = lib.makeFunction(name: "auroraBackdropCompute") else {
            return nil
        }
        return try? device.makeComputePipelineState(function: kernelFn)
    }

    private static func buildBackdropPipelineState() -> MTLRenderPipelineState? {
        guard let device = _device,
              let lib = _metalLibrary,
              let vertexFn = lib.makeFunction(name: "auroraBackdropVertex"),
              let fragmentFn = lib.makeFunction(name: "auroraBackdropFragment") else {
            return nil
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "CleanNest.Backdrop.AuroraPipeline"
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.colorAttachments[0].isBlendingEnabled = false
        return try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func resolveURL() -> URL? {
        if let bundleURL = Bundle.main.url(forResource: "CNShaders", withExtension: "metallib"),
           FileManager.default.fileExists(atPath: bundleURL.path) {
            return bundleURL
        }
        let executableDir = Bundle.main.executableURL?.deletingLastPathComponent()
        let candidates: [URL?] = [
            executableDir?.appendingPathComponent("CNShaders.metallib"),
            executableDir?.appendingPathComponent("../Resources/CNShaders.metallib").standardizedFileURL
        ]
        for candidate in candidates.compactMap({ $0 }) {
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }
}

/// Overview's sole living hero component (250pt circular optical stage):
/// - Primary engine (locked): Native `MTKView` + pre-compiled Metal compute/render pipeline
///   rendering the Obsidian Night Aurora multi-spectral fluid field directly on GPU.
///   Uses a `LiveSurfaceGate`-gated 20fps timer with `MTKView.isPaused = true` and
///   `enableSetNeedsDisplay = true` to avoid 120Hz `CVDisplayLink` wakeups and TBDR tiler heap bloat,
///   delivering silky slow-flow aurora at `<= 1.5%` CPU.
/// - Silent fallback: Pure Core Animation 3-blob multi-spectral aurora field only when
///   Metal device or `CNShaders.metallib` pipeline is unavailable.
/// - Accessibility: Reduce Motion renders a calm static multi-spectral radial aurora gradient.
/// - Freeze contract: `LiveSurfaceGate == .frozen` immediately halts timer & submissions
///   (`0 fps / < 0.2% CPU`) while preserving the exact last rendered `CAMetalLayer` frame.
struct HealthCore: View {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.cnAuroraMotionTier) private var motionTier
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    let primaryNumber: String
    let primaryUnit: String
    let microLabel: String
    let subtitle: String
    /// 0.0 (critical pressure / heavy clutter) ... 1.0 (calm healthy system).
    let healthScore: Double
    /// 0.0 ... 1.0 ring trim fraction.
    let ringFraction: Double
    /// Optional danger emphasis when critical alert is active.
    var isCritical: Bool = false
    /// Active scan boost enriches corona plasma velocity & triggers full-stage sonar pulses.
    var isScanning: Bool = false
    /// Real-time thermal / memory pressure load in [0, 1] shifting plasma color temperature.
    var thermalLoad: Double = 0.0
    /// Deterministic clock injection for offscreen capture; nil uses live gated clock.
    var syntheticTime: Double? = nil

    private let coreDiameter: CGFloat = 250
    private let ringWidth: CGFloat = 6

    private var isReduced: Bool {
        (surfaceState.syntheticReduceMotion ?? envReduceMotion) || gate.reduceMotionActive
    }

    private var accent: Color {
        isCritical ? CNSurfaceTokens.danger(for: colorScheme) : CNSurfaceTokens.accent(for: colorScheme)
    }

    private var clampedRingFraction: Double {
        min(0.98, max(0.06, ringFraction))
    }

    private var resolvedSyntheticTime: Double? {
        syntheticTime ?? surfaceState.syntheticTime
    }

    private var activeSonarProgress: Double? {
        surfaceState.syntheticSonarPulseProgress
    }

    private var effectiveTargetFPS: Int {
        guard gate.isLive else { return 0 }
        // Free default `.aurora` restores the exact original v0.20 gentle ~20fps Metal aurora core
        // (ultra-low CPU <= 1.2%, zero thermal bloat, freezes cleanly to 0.00 FPS on resign).
        return 20
    }

    var body: some View {
        ZStack {
            if visualSkin == .classic {
                classicPrecisionDial
            } else {
                v20AuroraCoreStage
            }

            centralReadoutOverlay
        }
        .frame(width: coreDiameter + 18, height: coreDiameter + 18)
        .onAppear {
            if visualSkin != .classic {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isAvailable
            } else {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isLoadedWithoutInitializing
            }
        }
        .onChange(of: visualSkin) { _, nextSkin in
            if nextSkin != .classic {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isAvailable
            } else {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isLoadedWithoutInitializing
            }
        }
    }

    /// Original v0.20 / v0.21 Obsidian Night & Warm Porcelain Aurora optical glass circular core
    /// (preserved intact as the free default `.aurora` skin).
    private var v20AuroraCoreStage: some View {
        let isDark = (colorScheme == .dark)
        return ZStack {
            fieldLayer(isReduced: isReduced)
                .frame(width: coreDiameter - 20, height: coreDiameter - 20)
                .overlay {
                    Circle()
                        .strokeBorder(
                            CNSurfaceTokens.glassStroke(
                                top: isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.95),
                                bottom: isDark ? CNSurfaceTokens.auroraIce(for: .dark).opacity(0.18) : Color.black.opacity(0.07)
                            ),
                            lineWidth: 1.0
                        )
                }

            ringLayer(isReduced: isReduced)
                .frame(width: coreDiameter, height: coreDiameter)
        }
    }

    private func syncSingularityCenter(frame: CGRect) {
        let winSize = surfaceState.recordedAnchors["window.size"] ?? CGPoint(x: 1280, y: 800)
        guard winSize.x > 100, winSize.y > 100, frame.width > 10 else { return }
        let nx = min(0.85, max(0.15, frame.midX / winSize.x))
        let ny = min(0.85, max(0.15, frame.midY / winSize.y))
        let current = surfaceState.singularityNormalizedCenter
        if abs(current.x - nx) > 0.002 || abs(current.y - ny) > 0.002 {
            surfaceState.singularityNormalizedCenter = CGPoint(x: nx, y: ny)
        }
    }

    /// Cosmic Sovereign Astrolabe Tactical Console Core:
    /// Concentric with the 20,480-particle GPU Black Hole Singularity:
    /// - Deep opaque Event Horizon sphere (`#010206` dark / porcelain astrolabe light) ensuring >= 14:1 contrast
    /// - Einstein incandescent gold-white photon ring (`#FFF8E7 -> #FFB703 -> #00F5D4`)
    /// - 3 counter-rotating 0.5pt-0.75pt precision astronomical gyro & azimuth dial rings (`000°–360°`, `INC 56.0°`)
    /// - 4 holographic sub-attractor lock reticles resonating on gravitational-wave scan
    private var cosmicSovereignAstrolabeStage: some View {
        let isDark = (colorScheme == .dark)
        let scanningNow = isScanning || activeSonarProgress != nil
        let showSonar = scanningNow && !isReduced
        let innerDiameter = coreDiameter - 22

        return ZStack {
            // Gravitational-wave resonance rings when scanning
            if showSonar {
                HealthCoreSonarPulseLayer(
                    colorScheme: colorScheme,
                    coreDiameter: coreDiameter,
                    isLive: gate.isLive,
                    syntheticProgress: activeSonarProgress,
                    syntheticTime: resolvedSyntheticTime
                )
                .allowsHitTesting(false)
            }

            // 3 counter-rotating 0.5pt-0.75pt precision astrolabe gyro rings + 4 sub-attractor lock reticles
            CosmicAstrolabeGyroLayer(
                colorScheme: colorScheme,
                coreDiameter: coreDiameter,
                isScanning: scanningNow,
                isReduced: isReduced,
                isLive: gate.isLive,
                syntheticTime: resolvedSyntheticTime,
                scanProgress: activeSonarProgress,
                pitchOffset: surfaceState.cosmicDragPitchOffset
            )
            .allowsHitTesting(false)

            // Deep high-contrast Event Horizon sphere (#010206 dark / Celestial Porcelain light)
            Circle()
                .fill(
                    RadialGradient(
                        colors: isDark
                            ? [
                                Color(red: 0.004, green: 0.008, blue: 0.024).opacity(0.98),
                                Color(red: 0.006, green: 0.012, blue: 0.032).opacity(0.95),
                                Color(red: 0.016, green: 0.026, blue: 0.060).opacity(0.90)
                            ]
                            : [
                                Color(red: 0.992, green: 0.988, blue: 0.976).opacity(0.96),
                                Color(red: 0.968, green: 0.960, blue: 0.940).opacity(0.92),
                                Color(red: 0.935, green: 0.945, blue: 0.965).opacity(0.84)
                            ],
                        center: .center,
                        startRadius: 8,
                        endRadius: innerDiameter * 0.52
                    )
                )
                .frame(width: innerDiameter, height: innerDiameter)
                .overlay {
                    // Einstein Photon Ring tightly hugging the Event Horizon rim
                    Circle()
                        .strokeBorder(
                            AngularGradient(
                                colors: isDark
                                    ? [
                                        Color(red: 1.00, green: 0.97, blue: 0.90).opacity(0.96),
                                        Color(red: 1.00, green: 0.72, blue: 0.01).opacity(0.92),
                                        CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.76),
                                        CNSurfaceTokens.auroraIce(for: .dark).opacity(0.68),
                                        Color(red: 1.00, green: 0.72, blue: 0.01).opacity(0.88),
                                        Color(red: 1.00, green: 0.97, blue: 0.90).opacity(0.96)
                                    ]
                                    : [
                                        Color(red: 0.80, green: 0.52, blue: 0.06).opacity(0.88),
                                        Color(red: 0.06, green: 0.36, blue: 0.68).cosmicWarm(Color(red: 0.680, green: 0.498, blue: 0.367)).opacity(0.75),
                                        Color(red: 0.05, green: 0.54, blue: 0.46).cosmicWarm(Color(red: 0.540, green: 0.383, blue: 0.270)).opacity(0.75),
                                        Color(red: 0.80, green: 0.52, blue: 0.06).opacity(0.88)
                                    ],
                                center: .center
                            ),
                            lineWidth: isDark ? 1.85 : 1.5
                        )
                        .shadow(
                            color: isDark
                                ? Color(red: 1.00, green: 0.72, blue: 0.01).opacity(0.68)
                                : Color(red: 0.80, green: 0.52, blue: 0.06).opacity(0.28),
                            radius: isDark ? 10 : 4
                        )
                }

            // Ratio arc hugging the Einstein horizon ring
            ringLayer(isReduced: isReduced)
                .frame(width: coreDiameter, height: coreDiameter)
        }
    }

    private var auroraCoronaReactorStage: some View {
        let isDark = colorScheme == .dark
        let showSonar = (isScanning || activeSonarProgress != nil) && !isReduced
        return ZStack {
            // Outer multi-spectral corona atmospheric halo behind the reactor.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraIce(for: colorScheme).opacity(isDark ? 0.24 : 0.14),
                            CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(isDark ? 0.14 : 0.08),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: coreDiameter * 0.36,
                        endRadius: coreDiameter * 0.78
                    )
                )
                .frame(width: coreDiameter + 124, height: coreDiameter + 124)
                .allowsHitTesting(false)

            // Full-stage quad-spectral sonar scan pulse rings when scanning or frozen on sonar frame.
            if showSonar {
                HealthCoreSonarPulseLayer(
                    colorScheme: colorScheme,
                    coreDiameter: coreDiameter,
                    isLive: gate.isLive,
                    syntheticProgress: activeSonarProgress,
                    syntheticTime: resolvedSyntheticTime
                )
                .allowsHitTesting(false)
            }

            // Precision outer orbital ring + counter-rotating corona arcs & differential orbital particles.
            HealthCoreOrbitalCoronaLayer(
                colorScheme: colorScheme,
                coreDiameter: coreDiameter,
                isDark: isDark,
                isCritical: isCritical,
                isScanning: isScanning || activeSonarProgress != nil,
                isReduced: isReduced,
                isLive: gate.isLive,
                motionTier: motionTier,
                syntheticTime: resolvedSyntheticTime
            )
            .allowsHitTesting(false)

            // Interior living volumetric plasma corona reactor (native MTKView Metal primary, silent CA fallback).
            fieldLayer(isReduced: isReduced)
                .frame(width: coreDiameter - 20, height: coreDiameter - 20)
                .overlay {
                    Circle()
                        .strokeBorder(
                            CNSurfaceTokens.glassStroke(
                                top: isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.95),
                                bottom: isDark ? CNSurfaceTokens.auroraIce(for: .dark).opacity(0.24) : Color.black.opacity(0.08)
                            ),
                            lineWidth: 1.1
                        )
                }

            // Multi-spectral aurora ratio ring + luminous leading comet tip.
            ringLayer(isReduced: isReduced)
                .frame(width: coreDiameter, height: coreDiameter)
        }
    }

    private var centralReadoutOverlay: some View {
        // Central 5:1 typographic anchor (64pt hero readout vs 10pt uppercase tracked micro-label).
        VStack(spacing: 4) {
            Text(microLabel)
                .cnMicroLabel(colorScheme)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(primaryNumber)
                    .font(CNSurfaceTokens.heroMetricFont)
                    .monospacedDigit()
                    .tracking(-2.0)
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)

                if !primaryUnit.isEmpty {
                    Text(primaryUnit)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                }
            }
            .padding(.horizontal, 18)

            Text(subtitle)
                .font(.system(size: 11.0, weight: .medium))
                .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .allowsTightening(true)
                .padding(.horizontal, 10)
                .frame(maxWidth: coreDiameter - 56)
                .padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .shadow(
            color: (visualSkin == .aurora && colorScheme == .dark)
                ? Color(red: 0.0196, green: 0.0235, blue: 0.0392).opacity(0.85)
                : .clear,
            radius: 10
        )
    }

    /// Classic skin strictly static 2D precision dual-ring gauge (0 Metal device calls, 0.00 FPS).
    private var classicPrecisionDial: some View {
        let isDark = colorScheme == .dark
        let ringColor = isCritical
            ? CNSurfaceTokens.danger(for: colorScheme)
            : CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
        let trackColor = isDark
            ? Color(red: 0.145, green: 0.165, blue: 0.220).cosmicWarm(Color(red: 0.220, green: 0.176, blue: 0.145))
            : Color(red: 0.895, green: 0.882, blue: 0.851)
        let innerDiameter = coreDiameter - 24
        let radius = coreDiameter * 0.5
        let endAngle = Angle.degrees(-90 + clampedRingFraction * 360)
        let tipX = radius + CGFloat(Foundation.cos(Double(endAngle.radians))) * (radius - ringWidth * 0.5)
        let tipY = radius + CGFloat(Foundation.sin(Double(endAngle.radians))) * (radius - ringWidth * 0.5)

        return ZStack {
            // Outer precision 60-tick dial ring (pure static 2D vector Canvas, 0.00 FPS).
            Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let outerR = min(size.width, size.height) * 0.5 - 1
                let majorColor = isDark
                    ? Color(red: 0.255, green: 0.290, blue: 0.376).cosmicWarm(Color(red: 0.376, green: 0.305, blue: 0.255))
                    : Color(red: 0.725, green: 0.706, blue: 0.659)
                let minorColor = isDark
                    ? Color(red: 0.165, green: 0.188, blue: 0.247).cosmicWarm(Color(red: 0.247, green: 0.199, blue: 0.165))
                    : Color(red: 0.847, green: 0.835, blue: 0.804)
                var majorPath = Path()
                var minorPath = Path()
                for idx in 0..<60 {
                    let angle = (Double(idx) / 60.0) * Double.pi * 2.0 - Double.pi * 0.5
                    let isMajor = (idx % 5 == 0)
                    let tickLen: CGFloat = isMajor ? 5.5 : 3.0
                    let r1 = outerR
                    let r0 = outerR - tickLen
                    let cosA = CGFloat(Foundation.cos(angle))
                    let sinA = CGFloat(Foundation.sin(angle))
                    let p0 = CGPoint(x: center.x + cosA * r0, y: center.y + sinA * r0)
                    let p1 = CGPoint(x: center.x + cosA * r1, y: center.y + sinA * r1)
                    if isMajor {
                        majorPath.move(to: p0)
                        majorPath.addLine(to: p1)
                    } else {
                        minorPath.move(to: p0)
                        minorPath.addLine(to: p1)
                    }
                }
                context.stroke(minorPath, with: .color(minorColor), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                context.stroke(majorPath, with: .color(majorColor), style: StrokeStyle(lineWidth: 1.35, lineCap: .round))
            }
            .frame(width: coreDiameter + 18, height: coreDiameter + 18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            // Inner solid matte dial face with crisp 1pt border.
            Circle()
                .fill(CNSurfaceTokens.classicSurfaceFill(level: .l1Stage, scheme: colorScheme))
                .frame(width: innerDiameter, height: innerDiameter)
                .overlay {
                    Circle()
                        .strokeBorder(
                            CNSurfaceTokens.classicBorder(level: .l1Stage, scheme: colorScheme),
                            lineWidth: 1
                        )
                }

            // Secondary inner hairline ring.
            Circle()
                .strokeBorder(
                    CNSurfaceTokens.classicBorder(level: .l1Stage, scheme: colorScheme).opacity(0.65),
                    lineWidth: 0.85
                )
                .frame(width: innerDiameter - 14, height: innerDiameter - 14)

            // Crisp single-color ratio track & progress arc.
            ZStack {
                Circle()
                    .stroke(trackColor, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))

                Circle()
                    .trim(from: 0, to: clampedRingFraction)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                Circle()
                    .fill(isDark ? Color.white : ringColor)
                    .frame(width: 6.5, height: 6.5)
                    .overlay(
                        Circle()
                            .strokeBorder(ringColor, lineWidth: 1.5)
                    )
                    .position(x: tipX, y: tipY)
            }
            .frame(width: coreDiameter, height: coreDiameter)
        }
    }

    @ViewBuilder
    private func fieldLayer(isReduced: Bool) -> some View {
        if isReduced {
            // Reduce Motion fallback: calm static multi-spectral aurora optical gradient over obsidian / porcelain.
            ZStack {
                Circle()
                    .fill(
                        colorScheme == .dark
                            ? CNSurfaceTokens.sceneBase(for: .dark).opacity(0.92)
                            : Color.white.opacity(0.72)
                    )
                RadialGradient(
                    colors: [
                        CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.30 : 0.22),
                        CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.20 : 0.14),
                        CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(colorScheme == .dark ? 0.12 : 0.08),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.42, y: 0.38),
                    startRadius: 8,
                    endRadius: (coreDiameter - 20) * 0.52
                )
            }
            .clipShape(Circle())
        } else if CNMetalShaderCatalog.isAvailable {
            NativeMetalAuroraView(
                diameter: coreDiameter - 20,
                healthScore: healthScore,
                accent: accent,
                isDark: colorScheme == .dark,
                isPaused: gate.mode == .frozen,
                targetFPS: effectiveTargetFPS,
                scanBoost: (isScanning || activeSonarProgress != nil) ? 1.0 : 0.0,
                thermalLoad: thermalLoad,
                syntheticTime: resolvedSyntheticTime
            )
        } else {
            // Silent automatic fallback when Metal device or CNShaders.metallib is unavailable.
            CoreAnimationAuroraFallbackView(
                isDark: colorScheme == .dark,
                isCritical: isCritical,
                isPaused: gate.mode == .frozen,
                syntheticTime: resolvedSyntheticTime
            )
            .clipShape(Circle())
        }
    }

    private func ringLayer(isReduced: Bool) -> some View {
        let radius = coreDiameter * 0.5
        let endAngle = Angle.degrees(-90 + clampedRingFraction * 360)
        let tipX = radius + CGFloat(Foundation.cos(Double(endAngle.radians))) * (radius - ringWidth * 0.5)
        let tipY = radius + CGFloat(Foundation.sin(Double(endAngle.radians))) * (radius - ringWidth * 0.5)

        let ringGradientColors: [Color] = isCritical
            ? [
                CNSurfaceTokens.danger(for: colorScheme).opacity(0.35),
                CNSurfaceTokens.danger(for: colorScheme),
                CNSurfaceTokens.danger(for: colorScheme).opacity(0.9)
            ]
            : [
                CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.45),
                CNSurfaceTokens.auroraEmerald(for: colorScheme),
                CNSurfaceTokens.auroraIce(for: colorScheme),
                CNSurfaceTokens.auroraIndigo(for: colorScheme),
                CNSurfaceTokens.auroraViolet(for: colorScheme).opacity(0.92)
            ]

        let tipGlowColor = isCritical
            ? CNSurfaceTokens.danger(for: colorScheme)
            : CNSurfaceTokens.auroraIce(for: colorScheme)

        return ZStack {
            // Track
            Circle()
                .stroke(
                    colorScheme == .dark
                        ? Color.white.opacity(0.065)
                        : Color(red: 0.25, green: 0.22, blue: 0.18).opacity(0.09),
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )

            // Active aurora ratio arc
            Circle()
                .trim(from: 0, to: clampedRingFraction)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: ringGradientColors),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(max(36, clampedRingFraction * 360))
                    ),
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(
                    isReduced ? .easeInOut(duration: 0.2) : CNMotion.resolved(CNMotion.glide, gate: gate),
                    value: clampedRingFraction
                )

            // Luminous leading endpoint glow
            Circle()
                .fill(colorScheme == .dark ? Color.white : tipGlowColor)
                .frame(width: 7, height: 7)
                .shadow(color: tipGlowColor.opacity(0.75), radius: 8)
                .shadow(color: CNSurfaceTokens.auroraViolet(for: colorScheme).opacity(0.40), radius: 4)
                .position(x: tipX, y: tipY)
        }
    }
}

// MARK: - Primary Production Engine: Native MTKView + Pre-Compiled Metal Compute/Render Pipeline

private struct HealthFieldUniformsCPU {
    var viewportSize: SIMD2<Float>
    var time: Float
    var health: Float
    var accent: SIMD4<Float>
    var isDark: Float
    var scanBoost: Float
    var thermalLoad: Float
    var padding: Float
}

private struct NativeMetalAuroraView: NSViewRepresentable {
    let diameter: CGFloat
    let healthScore: Double
    let accent: Color
    let isDark: Bool
    let isPaused: Bool
    let targetFPS: Int
    let scanBoost: Double
    let thermalLoad: Double
    let syntheticTime: Double?

    func makeCoordinator() -> DirectMetalAuroraCoordinator {
        DirectMetalAuroraCoordinator()
    }

    func makeNSView(context: Context) -> DirectMetalAuroraHostView {
        let host = DirectMetalAuroraHostView(
            frame: CGRect(x: 0, y: 0, width: diameter, height: diameter),
            device: CNMetalShaderCatalog.device
        )
        host.configureLayer(diameter: diameter, presentsWithTransaction: syntheticTime != nil)
        if let metalLayer = host.metalLayer {
            context.coordinator.attach(metalLayer: metalLayer)
        }
        applyConfiguration(to: host, coordinator: context.coordinator)
        return host
    }

    func updateNSView(_ host: DirectMetalAuroraHostView, context: Context) {
        host.configureLayer(diameter: diameter, presentsWithTransaction: syntheticTime != nil)
        applyConfiguration(to: host, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ host: DirectMetalAuroraHostView, coordinator: DirectMetalAuroraCoordinator) {
        coordinator.detach()
        host.isPaused = true
        host.enableSetNeedsDisplay = true
        host.releaseDrawables()
    }

    private func applyConfiguration(to host: DirectMetalAuroraHostView, coordinator: DirectMetalAuroraCoordinator) {
        let srgb = NSColor(accent).usingColorSpace(.sRGB) ?? NSColor.systemCyan
        coordinator.updateParameters(
            health: Float(min(1.0, max(0.0, healthScore))),
            accent: SIMD4<Float>(
                Float(srgb.redComponent),
                Float(srgb.greenComponent),
                Float(srgb.blueComponent),
                1.0
            ),
            isDark: isDark ? 1.0 : 0.0,
            scanBoost: Float(min(1.0, max(0.0, scanBoost))),
            thermalLoad: Float(min(1.0, max(0.0, thermalLoad))),
            isPaused: isPaused,
            targetFPS: targetFPS,
            syntheticTime: syntheticTime
        )
    }
}

/// Native `MTKView` host with permanently paused `CVDisplayLink` (`isPaused = true`, `enableSetNeedsDisplay = true`)
/// whose backing `CAMetalLayer` is driven directly by `CNMetalFrameHub` off the main thread for ultra-low CPU.
@MainActor
private final class DirectMetalAuroraHostView: MTKView {
    var metalLayer: CAMetalLayer? {
        layer as? CAMetalLayer
    }

    override init(frame frameRect: CGRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0.0196, green: 0.0235, blue: 0.0392, alpha: 1.0)
        autoResizeDrawable = false
        isPaused = true
        enableSetNeedsDisplay = true
        wantsLayer = true
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configureLayer(diameter: CGFloat, presentsWithTransaction: Bool) {
        let usesCompute = (CNMetalShaderCatalog.computePipelineState != nil)
        isPaused = true
        enableSetNeedsDisplay = true
        framebufferOnly = !usesCompute
        drawableSize = CGSize(width: 160, height: 160)
        layer?.isOpaque = true
        layer?.cornerRadius = diameter * 0.5
        layer?.masksToBounds = true
        if let metalLayer {
            metalLayer.isOpaque = true
            metalLayer.framebufferOnly = !usesCompute
            metalLayer.drawableSize = CGSize(width: 160, height: 160)
            // Triple-buffering prevents high-FPS nextDrawable() spin-waits.
            metalLayer.maximumDrawableCount = 3
            metalLayer.displaySyncEnabled = false
            metalLayer.presentsWithTransaction = presentsWithTransaction
            metalLayer.cornerRadius = diameter * 0.5
            metalLayer.masksToBounds = true
        }
    }
}

/// Unified single-queue, zero-allocation Metal frame hub shared by `HealthCore` and `SceneBackdrop`.
/// Eliminates dual timer wakeups, dual IOKit `commit()` syscalls, heap allocations, and cross-thread
/// contention so 120fps ProMotion Hypernova stays under 3.8% CPU while freezing cleanly to 0.00 FPS.
final class CNMetalFrameHub: @unchecked Sendable {
    static let shared = CNMetalFrameHub()

    struct Client {
        let id: UUID
        var targetFPS: Int
        var isActive: Bool
        var strideDivisor: Int
        var cachedDivisor: UInt64 = 1
        var encode: (MTLCommandBuffer, Bool) -> MTLDrawable?
        /// Optional dirty-driven gate: when it returns `false` the tick neither creates nor commits a
        /// command buffer and never acquires a drawable for this client.
        var needsDraw: (() -> Bool)? = nil
    }

    private let queue = DispatchQueue(label: "com.zone.cleannest.metal.framehub", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var activeTimerFPS: Int = 0
    private var tickCounter: UInt64 = 0
    private var clients: [Client] = []
    private var commandQueue: MTLCommandQueue?

    func register(
        id: UUID,
        commandQueue: MTLCommandQueue?,
        targetFPS: Int,
        isActive: Bool,
        strideDivisor: Int = 1,
        needsDraw: (() -> Bool)? = nil,
        encode: @escaping (MTLCommandBuffer, Bool) -> MTLDrawable?
    ) {
        queue.sync {
            if let commandQueue {
                self.commandQueue = commandQueue
            }
            let client = Client(
                id: id,
                targetFPS: targetFPS,
                isActive: isActive,
                strideDivisor: max(1, strideDivisor),
                encode: encode,
                needsDraw: needsDraw
            )
            if let idx = self.clients.firstIndex(where: { $0.id == id }) {
                self.clients[idx] = client
            } else {
                self.clients.append(client)
            }
            self.reconcileTimerLocked()
        }
    }

    func update(id: UUID, targetFPS: Int, isActive: Bool, strideDivisor: Int = 1) {
        queue.async {
            guard let idx = self.clients.firstIndex(where: { $0.id == id }) else { return }
            self.clients[idx].targetFPS = targetFPS
            self.clients[idx].isActive = isActive
            self.clients[idx].strideDivisor = max(1, strideDivisor)
            self.reconcileTimerLocked()
        }
    }

    func unregister(id: UUID) {
        queue.sync {
            self.clients.removeAll { $0.id == id }
            self.reconcileTimerLocked()
        }
    }

    func renderOnce(id: UUID, presentsWithTransaction: Bool, synchronous: Bool) {
        let work = {
            guard let commandQueue = self.commandQueue,
                  let client = self.clients.first(where: { $0.id == id }) else { return }
            autoreleasepool {
                guard let cb = commandQueue.makeCommandBufferWithUnretainedReferences() else { return }
                if let drawable = client.encode(cb, presentsWithTransaction) {
                    if presentsWithTransaction {
                        cb.commit()
                        cb.waitUntilScheduled()
                        drawable.present()
                    } else {
                        cb.present(drawable)
                        cb.commit()
                    }
                }
            }
        }
        if synchronous {
            queue.sync(execute: work)
        } else {
            queue.async(execute: work)
        }
    }

    /// Runs `body` on the hub queue after `delay` seconds (used for deferred deep-freeze teardown).
    func performLocked(after delay: TimeInterval, _ body: @escaping () -> Void) {
        queue.asyncAfter(deadline: .now() + max(0, delay), execute: body)
    }

    func performLocked(_ body: @escaping () -> Void, synchronous: Bool = false) {
        if synchronous {
            queue.sync(execute: body)
        } else {
            queue.async(execute: body)
        }
    }

    private func reconcileTimerLocked() {
        var maxFPS = 0
        for client in clients where client.isActive && client.targetFPS > maxFPS {
            maxFPS = client.targetFPS
        }
        guard maxFPS > 0 else {
            timer?.cancel()
            timer = nil
            activeTimerFPS = 0
            return
        }
        let clampedFPS = max(1, min(120, maxFPS))
        for idx in clients.indices {
            let clientFPS = max(1, clients[idx].targetFPS)
            let ratio = clampedFPS > clientFPS ? Int((Double(clampedFPS) / Double(clientFPS)).rounded()) : 1
            clients[idx].cachedDivisor = UInt64(max(clients[idx].strideDivisor, ratio))
        }
        if timer != nil && activeTimerFPS == clampedFPS {
            return
        }
        timer?.cancel()
        let intervalMicros = max(8_333, Int((1_000_000.0 / Double(clampedFPS)).rounded()))
        let leewayMicros = clampedFPS >= 90 ? 1_400 : 3_000
        let newTimer = DispatchSource.makeTimerSource(queue: queue)
        newTimer.schedule(
            deadline: .now(),
            repeating: .microseconds(intervalMicros),
            leeway: .microseconds(leewayMicros)
        )
        newTimer.setEventHandler { [weak self] in
            self?.tickLocked()
        }
        newTimer.resume()
        timer = newTimer
        activeTimerFPS = clampedFPS
    }

    private func tickLocked() {
        autoreleasepool {
            guard let commandQueue else { return }
            let count = clients.count
            guard count > 0 else { return }
            tickCounter &+= 1

            var cb: MTLCommandBuffer?
            var presentedAny = false
            for idx in 0..<count {
                let client = clients[idx]
                guard client.isActive && client.targetFPS > 0 else { continue }
                if tickCounter % client.cachedDivisor != 0 {
                    continue
                }
                if let needsDraw = client.needsDraw, !needsDraw() {
                    continue
                }
                if cb == nil {
                    cb = commandQueue.makeCommandBufferWithUnretainedReferences()
                }
                guard let activeCB = cb else { return }
                if let drawable = client.encode(activeCB, false) {
                    activeCB.present(drawable)
                    presentedAny = true
                }
            }

            if let activeCB = cb, presentedAny {
                activeCB.commit()
            }
        }
    }
}

/// Dedicated Metal compute encoder driving HealthCore at 60/120fps ProMotion via `CNMetalFrameHub`.
private final class DirectMetalAuroraCoordinator: @unchecked Sendable {
    private let clientID = UUID()
    private weak var metalLayer: CAMetalLayer?
    private var computePSO: MTLComputePipelineState?
    private var renderPSO: MTLRenderPipelineState?
    private var cachedThreadsPerThreadgroup = MTLSize(width: 16, height: 16, depth: 1)

    private var health: Float = 0.88
    private var accent = SIMD4<Float>(0.000, 0.800, 0.980, 1.0)
    private var isDark: Float = 1.0
    private var scanBoost: Float = 0.0
    private var thermalLoad: Float = 0.0
    private var accumulatedTime: Double = 0.8
    private var lastFrameTimestamp: CFTimeInterval?
    private var syntheticTime: Double?
    private var hasRenderedAtLeastOneFrame = false
    private var isFrozen = true

    @MainActor
    func attach(metalLayer: CAMetalLayer) {
        let queue = CNMetalShaderCatalog.commandQueue
        let compute = CNMetalShaderCatalog.computePipelineState
        let render = CNMetalShaderCatalog.pipelineState
        CNMetalFrameHub.shared.performLocked({
            self.metalLayer = metalLayer
            self.computePSO = compute
            self.renderPSO = render
            if let compute {
                let w = compute.threadExecutionWidth
                let h = max(1, compute.maxTotalThreadsPerThreadgroup / w)
                self.cachedThreadsPerThreadgroup = MTLSize(width: w, height: h, depth: 1)
            }
        }, synchronous: true)
        CNMetalFrameHub.shared.register(
            id: clientID,
            commandQueue: queue,
            targetFPS: 0,
            isActive: false
        ) { [weak self] cb, _ in
            self?.encodeInto(commandBuffer: cb)
        }
    }

    func detach() {
        CNMetalFrameHub.shared.unregister(id: clientID)
        CNMetalFrameHub.shared.performLocked({
            self.metalLayer = nil
            self.lastFrameTimestamp = nil
            self.isFrozen = true
        }, synchronous: true)
    }

    @MainActor
    func updateParameters(
        health: Float,
        accent: SIMD4<Float>,
        isDark: Float,
        scanBoost: Float,
        thermalLoad: Float,
        isPaused: Bool,
        targetFPS: Int,
        syntheticTime: Double?
    ) {
        let shouldSyncDraw = (syntheticTime != nil)
        var triggerSingleDraw = false
        var shouldBeActive = false
        var resolvedFPS = 0

        CNMetalFrameHub.shared.performLocked({
            let appearanceChanged = (self.isDark != isDark)
                || (self.accent != accent)
                || (self.health != health)
                || (abs(self.thermalLoad - thermalLoad) > 0.02)
            let syntheticChanged = self.syntheticTime != syntheticTime

            self.health = health
            self.accent = accent
            self.isDark = isDark
            self.scanBoost = scanBoost
            self.thermalLoad = thermalLoad
            self.syntheticTime = syntheticTime

            if let syntheticTime {
                self.accumulatedTime = syntheticTime
                self.lastFrameTimestamp = nil
                self.isFrozen = true
                shouldBeActive = false
                resolvedFPS = 0
                triggerSingleDraw = (!self.hasRenderedAtLeastOneFrame || syntheticChanged || appearanceChanged)
                return
            }

            if isPaused || targetFPS <= 0 {
                if !self.isFrozen {
                    if let last = self.lastFrameTimestamp {
                        let now = CACurrentMediaTime()
                        self.accumulatedTime += min(0.1, max(0, now - last))
                    }
                    self.lastFrameTimestamp = nil
                    self.isFrozen = true
                }
                shouldBeActive = false
                resolvedFPS = 0
                triggerSingleDraw = (!self.hasRenderedAtLeastOneFrame || appearanceChanged)
            } else {
                if self.isFrozen {
                    self.isFrozen = false
                    self.lastFrameTimestamp = CACurrentMediaTime()
                }
                shouldBeActive = true
                resolvedFPS = targetFPS
            }
        }, synchronous: true)

        CNMetalFrameHub.shared.update(id: clientID, targetFPS: resolvedFPS, isActive: shouldBeActive)
        if triggerSingleDraw {
            CNMetalFrameHub.shared.renderOnce(
                id: clientID,
                presentsWithTransaction: shouldSyncDraw,
                synchronous: shouldSyncDraw
            )
        }
    }

    private func encodeInto(commandBuffer: MTLCommandBuffer) -> MTLDrawable? {
        guard let layer = metalLayer,
              let drawable = layer.nextDrawable() else {
            return nil
        }

        let effectiveTime: Double
        if let synthetic = syntheticTime {
            effectiveTime = synthetic
        } else if isFrozen {
            effectiveTime = accumulatedTime
        } else {
            let now = CACurrentMediaTime()
            if let last = lastFrameTimestamp {
                accumulatedTime += min(0.1, max(0, now - last))
            }
            lastFrameTimestamp = now
            effectiveTime = accumulatedTime
        }

        let tex = drawable.texture
        var uniforms = HealthFieldUniformsCPU(
            viewportSize: SIMD2<Float>(Float(tex.width), Float(tex.height)),
            time: Float(effectiveTime),
            health: health,
            accent: accent,
            isDark: isDark,
            scanBoost: scanBoost,
            thermalLoad: thermalLoad,
            padding: 0
        )

        if let computePSO,
           let encoder = commandBuffer.makeComputeCommandEncoder() {
            encoder.setComputePipelineState(computePSO)
            encoder.setTexture(tex, index: 0)
            encoder.setBytes(&uniforms, length: MemoryLayout<HealthFieldUniformsCPU>.stride, index: 0)
            encoder.dispatchThreads(
                MTLSize(width: tex.width, height: tex.height, depth: 1),
                threadsPerThreadgroup: cachedThreadsPerThreadgroup
            )
            encoder.endEncoding()
        } else if let renderPSO {
            let renderPass = MTLRenderPassDescriptor()
            renderPass.colorAttachments[0].texture = tex
            renderPass.colorAttachments[0].loadAction = .dontCare
            renderPass.colorAttachments[0].storeAction = .store
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return nil }
            encoder.setRenderPipelineState(renderPSO)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<HealthFieldUniformsCPU>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        } else {
            return nil
        }

        hasRenderedAtLeastOneFrame = true
        CNMetalShaderCatalog.incrementRenderedFrameCount()
        return drawable
    }
}

// MARK: - Aurora Corona Static Orbital Frame & Sonar Pulse Rings

private struct HealthCoreOrbitalCoronaLayer: View {
    let colorScheme: ColorScheme
    let coreDiameter: CGFloat
    let isDark: Bool
    let isCritical: Bool
    let isScanning: Bool
    let isReduced: Bool
    let isLive: Bool
    let motionTier: AuroraMotionTier
    let syntheticTime: Double?

    var body: some View {
        let stageSize = coreDiameter + 56
        // Dynamic plasma corona arcs and orbital particle streams run natively at 60/120fps
        // inside the GPU Metal shader (`evaluateHealthField`), leaving this SwiftUI layer strictly
        // static (0% continuous CPU overhead, zero per-frame Canvas rasterization).
        Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = coreDiameter * 0.5 + 9
            let coronaR = coreDiameter * 0.5 + 17
            let phase = syntheticTime ?? 1.6

            let emerald = isCritical ? CNSurfaceTokens.danger(for: colorScheme) : CNSurfaceTokens.auroraEmerald(for: colorScheme)
            let ice = isCritical ? CNSurfaceTokens.auroraAmber(for: colorScheme) : CNSurfaceTokens.auroraIce(for: colorScheme)
            let indigo = CNSurfaceTokens.auroraIndigo(for: colorScheme)
            let amber = CNSurfaceTokens.auroraAmber(for: colorScheme)

            let trackRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
            context.stroke(
                Path(ellipseIn: trackRect),
                with: .color(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)),
                lineWidth: 0.9
            )

            guard !isReduced else { return }

            let arcConfigs: [(radius: CGFloat, start: Double, span: Double, color: Color, width: CGFloat)] = [
                (outerR, phase * 0.62, 1.32, emerald, 1.8),
                (outerR, phase * 0.62 + .pi, 1.02, ice, 1.6),
                (coronaR, -phase * 0.44 + 0.8, 1.15, indigo, 1.4),
                (coronaR, -phase * 0.44 + 3.9, 0.72, amber, 1.3)
            ]
            for cfg in arcConfigs {
                var arc = Path()
                arc.addArc(
                    center: center,
                    radius: cfg.radius,
                    startAngle: .radians(cfg.start),
                    endAngle: .radians(cfg.start + cfg.span),
                    clockwise: false
                )
                context.stroke(
                    arc,
                    with: .color(cfg.color.opacity(isDark ? 0.68 : 0.50)),
                    style: StrokeStyle(lineWidth: cfg.width, lineCap: .round)
                )
            }
        }
        .frame(width: stageSize, height: stageSize)
        .accessibilityHidden(true)
    }
}

private struct CosmicAstrolabeGyroLayer: View {
    let colorScheme: ColorScheme
    let coreDiameter: CGFloat
    let isScanning: Bool
    let isReduced: Bool
    let isLive: Bool
    let syntheticTime: Double?
    let scanProgress: Double?
    let pitchOffset: Double

    var body: some View {
        let stageSize = coreDiameter + 164
        let staticAngle = (syntheticTime ?? 2.8) * 0.14
        if isReduced || syntheticTime != nil {
            astrolabeCanvas(angle: staticAngle, stageSize: stageSize)
        } else {
            // Ultra-low-frequency smooth astrolabe tick drift (15fps Canvas while GPU runs 80/120fps)
            TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !isLive)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                astrolabeCanvas(angle: t * (isScanning ? 0.32 : 0.12), stageSize: stageSize)
            }
        }
    }

    private func astrolabeCanvas(angle: Double, stageSize: CGFloat) -> some View {
        let isDark = (colorScheme == .dark)
        let ringTint = isDark
            ? CNSurfaceTokens.auroraIce(for: .dark)
            : Color(red: 0.06, green: 0.34, blue: 0.66).cosmicWarm(Color(red: 0.660, green: 0.483, blue: 0.356))
        let goldTint = isDark
            ? Color(red: 1.00, green: 0.72, blue: 0.02)
            : Color(red: 0.76, green: 0.48, blue: 0.06)
        let emeraldTint = isDark
            ? CNSurfaceTokens.auroraEmerald(for: .dark)
            : Color(red: 0.05, green: 0.54, blue: 0.46).cosmicWarm(Color(red: 0.540, green: 0.383, blue: 0.270))
        let roseTint = isDark
            ? CNSurfaceTokens.auroraRose(for: .dark)
            : Color(red: 0.76, green: 0.24, blue: 0.36)

        return Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let baseR = coreDiameter * 0.5

            // Layer 1: Outer 0.55pt precision 72-tick azimuth dial (000°-360° RA scale)
            let rOuter = baseR + 34
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - rOuter, y: center.y - rOuter, width: rOuter * 2, height: rOuter * 2)),
                with: .color(ringTint.opacity(isDark ? 0.28 : 0.24)),
                lineWidth: 0.55
            )
            var minorTicks = Path()
            var majorTicks = Path()
            for idx in 0..<72 {
                let a = (Double(idx) / 72.0) * Double.pi * 2.0 + angle * 0.35
                let isMajor = (idx % 6 == 0)
                let len: CGFloat = isMajor ? 7.5 : 3.5
                let cA = CGFloat(Foundation.cos(a))
                let sA = CGFloat(Foundation.sin(a))
                let p0 = CGPoint(x: center.x + cA * (rOuter - len), y: center.y + sA * (rOuter - len))
                let p1 = CGPoint(x: center.x + cA * rOuter, y: center.y + sA * rOuter)
                if isMajor {
                    majorTicks.move(to: p0)
                    majorTicks.addLine(to: p1)
                } else {
                    minorTicks.move(to: p0)
                    minorTicks.addLine(to: p1)
                }
            }
            context.stroke(minorTicks, with: .color(ringTint.opacity(isDark ? 0.26 : 0.22)), lineWidth: 0.5)
            context.stroke(majorTicks, with: .color(goldTint.opacity(isDark ? 0.68 : 0.56)), lineWidth: 0.85)

            // Layer 2: Counter-rotating 0.65pt gimbal caliper arcs (middle celestial ring)
            let rMid = baseR + 18
            let arcSpecs: [(Double, Double, Color)] = [
                (-angle * 0.65, 1.05, emeraldTint),
                (-angle * 0.65 + Double.pi, 1.05, goldTint),
                (angle * 0.90 + 0.8, 0.72, ringTint),
                (angle * 0.90 + Double.pi + 0.8, 0.72, roseTint)
            ]
            for spec in arcSpecs {
                var p = Path()
                p.addArc(
                    center: center,
                    radius: rMid,
                    startAngle: .radians(spec.0),
                    endAngle: .radians(spec.0 + spec.1),
                    clockwise: false
                )
                context.stroke(p, with: .color(spec.2.opacity(isDark ? 0.62 : 0.48)), lineWidth: 0.7)
            }

            // Layer 3: Inner 0.55pt photon horizon Vernier reticle ring
            let rInner = baseR + 8
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - rInner, y: center.y - rInner, width: rInner * 2, height: rInner * 2)),
                with: .color(goldTint.opacity(isDark ? 0.36 : 0.30)),
                style: StrokeStyle(lineWidth: 0.55, dash: [3, 5])
            )

            // 4 Sub-Attractor Holographic Lock Reticles (Models / MCP / Containers / Caches)
            let subRadii: [CGFloat] = [baseR + 50, baseR + 60, baseR + 54, baseR + 66]
            let subSpeeds: [Double] = [0.70, -0.52, 0.44, -0.36]
            let subBaseAngles: [Double] = [-0.45, 0.92, 2.52, -2.18]
            let subColors: [Color] = [emeraldTint, ringTint, goldTint, roseTint]
            let lockPulse = isScanning ? 1.0 : 0.55

            for slot in 0..<4 {
                let orbitA = subBaseAngles[slot] + angle * subSpeeds[slot]
                let rx = subRadii[slot]
                let ry = subRadii[slot] * 0.64 // Foreshortened 56° orbital plane projection
                let sx = center.x + CGFloat(Foundation.cos(orbitA)) * rx
                let sy = center.y + CGFloat(Foundation.sin(orbitA)) * ry
                let nodeCenter = CGPoint(x: sx, y: sy)
                let c = subColors[slot]

                // Precision crosshair reticle around sub-attractor moon
                let retR: CGFloat = isScanning ? 9.5 : 6.5
                context.stroke(
                    Path(ellipseIn: CGRect(x: sx - retR, y: sy - retR, width: retR * 2, height: retR * 2)),
                    with: .color(c.opacity((isDark ? 0.85 : 0.72) * lockPulse)),
                    lineWidth: isScanning ? 1.0 : 0.7
                )
                var cross = Path()
                let tickIn = retR - 2.5
                let tickOut = retR + 3.5
                cross.move(to: CGPoint(x: sx - tickOut, y: sy))
                cross.addLine(to: CGPoint(x: sx - tickIn, y: sy))
                cross.move(to: CGPoint(x: sx + tickIn, y: sy))
                cross.addLine(to: CGPoint(x: sx + tickOut, y: sy))
                cross.move(to: CGPoint(x: sx, y: sy - tickOut))
                cross.addLine(to: CGPoint(x: sx, y: sy - tickIn))
                cross.move(to: CGPoint(x: sx, y: sy + tickIn))
                cross.addLine(to: CGPoint(x: sx, y: sy + tickOut))
                context.stroke(cross, with: .color(c.opacity((isDark ? 0.90 : 0.75) * lockPulse)), lineWidth: 0.85)

                // Luminous companion star core
                let coreR: CGFloat = isScanning ? 2.8 : 2.1
                context.fill(
                    Path(ellipseIn: CGRect(x: sx - coreR, y: sy - coreR, width: coreR * 2, height: coreR * 2)),
                    with: .color(isDark ? Color.white.opacity(0.95) : c)
                )

                // Faint holographic tether line from outer astrolabe dial to locked sub-attractor during scan
                if isScanning {
                    var tether = Path()
                    let edgePt = CGPoint(
                        x: center.x + CGFloat(Foundation.cos(orbitA)) * rOuter,
                        y: center.y + CGFloat(Foundation.sin(orbitA)) * rOuter
                    )
                    tether.move(to: edgePt)
                    tether.addLine(to: nodeCenter)
                    context.stroke(
                        tether,
                        with: .color(c.opacity(isDark ? 0.42 : 0.34)),
                        style: StrokeStyle(lineWidth: 0.65, dash: [2, 3])
                    )
                }
            }

            // Precision astronomical cardinal degree readouts (000° / 090° / 180° / 270° + INC 56.0°)
            let degColor = isDark ? Color.white.opacity(0.50) : Color(red: 0.16, green: 0.22, blue: 0.34).cosmicWarm(Color(red: 0.340, green: 0.241, blue: 0.170)).opacity(0.62)
            let labelFont = Font.system(size: 8.5, weight: .medium, design: .monospaced)
            let cardinals: [(String, CGPoint)] = [
                ("000°", CGPoint(x: center.x, y: center.y - rOuter - 9)),
                ("090°", CGPoint(x: center.x + rOuter + 14, y: center.y)),
                ("180°", CGPoint(x: center.x, y: center.y + rOuter + 9)),
                ("270°", CGPoint(x: center.x - rOuter - 14, y: center.y))
            ]
            for (lbl, pt) in cardinals {
                context.draw(
                    Text(lbl).font(labelFont).foregroundStyle(degColor),
                    at: pt,
                    anchor: .center
                )
            }

            let incDeg = 56.0 + pitchOffset * (180.0 / Double.pi)
            let incLabel = String(format: "INC %.1f°", incDeg)
            context.draw(
                Text(incLabel).font(Font.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(goldTint.opacity(isDark ? 0.78 : 0.72)),
                at: CGPoint(x: center.x + rOuter + 6, y: center.y - rOuter + 12),
                anchor: .leading
            )
            _ = scanProgress
        }
        .frame(width: stageSize, height: stageSize)
        .accessibilityHidden(true)
    }
}

private struct HealthCoreSonarPulseLayer: View {
    let colorScheme: ColorScheme
    let coreDiameter: CGFloat
    let isLive: Bool
    let syntheticProgress: Double?
    let syntheticTime: Double?

    var body: some View {
        // Bounded cleanly within the Overview hero stage (402pt diameter) so all 360° sonar rings
        // remain completely unclipped by the top ScrollView header boundary.
        let maxDiameter = coreDiameter + 152
        if let syntheticProgress {
            sonarCanvas(baseProgress: syntheticProgress, stageSize: maxDiameter)
        } else if let syntheticTime {
            let p = (syntheticTime * 0.45).truncatingRemainder(dividingBy: 1.0)
            sonarCanvas(baseProgress: p, stageSize: maxDiameter)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isLive)) { timeline in
                let p = (timeline.date.timeIntervalSinceReferenceDate * 0.48).truncatingRemainder(dividingBy: 1.0)
                sonarCanvas(baseProgress: p, stageSize: maxDiameter)
            }
        }
    }

    private func sonarCanvas(baseProgress: Double, stageSize: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        return Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let startR = coreDiameter * 0.52
            let maxR = size.width * 0.49
            let colors: [Color] = [
                CNSurfaceTokens.auroraEmerald(for: colorScheme),
                CNSurfaceTokens.auroraIce(for: colorScheme),
                CNSurfaceTokens.auroraIndigo(for: colorScheme),
                CNSurfaceTokens.auroraAmber(for: colorScheme)
            ]

            // 3 staggered expanding quad-spectral sonar rings with luminous radial wake
            for waveIdx in 0..<3 {
                let raw = (baseProgress + Double(waveIdx) / 3.0).truncatingRemainder(dividingBy: 1.0)
                let eased = 1.0 - Foundation.pow(1.0 - raw, 1.65)
                let r = startR + (maxR - startR) * CGFloat(eased)
                let fade = Foundation.pow(1.0 - raw, 1.15)
                let ringAlpha = fade * (isDark ? 0.92 : 0.62)
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                let ringColor = colors[waveIdx % colors.count]

                // Soft wide atmospheric sonar glow wake
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(ringColor.opacity(ringAlpha * (isDark ? 0.34 : 0.22))),
                    lineWidth: CGFloat(18.0 * (1.0 - raw * 0.35))
                )
                // Medium luminous energy sheath
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(ringColor.opacity(ringAlpha * 0.58)),
                    lineWidth: CGFloat(6.5 * (1.0 - raw * 0.30))
                )
                // Crisp inner optical sonar wavefront
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color((isDark ? Color.white : ringColor).opacity(ringAlpha * 0.92)),
                    lineWidth: CGFloat(2.2 * (1.0 - raw * 0.25))
                )
            }
        }
        .frame(width: stageSize, height: stageSize)
        .accessibilityHidden(true)
    }
}

// MARK: - Silent Automatic Fallback: Core Animation Multi-Spectral Aurora Field

/// Only engaged if `MTLCreateSystemDefaultDevice() == nil` or `CNShaders.metallib` pipeline fails.
/// Mirrors the Obsidian Night Aurora multi-spectral palette (Emerald -> Ice Blue -> Nebula Violet).
private struct CoreAnimationAuroraFallbackView: NSViewRepresentable {
    let isDark: Bool
    let isCritical: Bool
    let isPaused: Bool
    let syntheticTime: Double?

    func makeNSView(context: Context) -> CoreAnimationFieldHostView {
        CoreAnimationFieldHostView()
    }

    func updateNSView(_ view: CoreAnimationFieldHostView, context: Context) {
        view.configure(
            isDark: isDark,
            isCritical: isCritical,
            isPaused: isPaused,
            syntheticTime: syntheticTime
        )
    }
}

@MainActor
private final class CoreAnimationFieldHostView: NSView {
    private let backdropLayer = CALayer()
    private var blobLayers: [CAGradientLayer] = []
    private var animationsInstalled = false
    private var currentlyFrozen = false
    private var lastConfigKey: Int = -1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        guard let root = layer else { return }
        root.addSublayer(backdropLayer)

        for _ in 0..<3 {
            let blob = CAGradientLayer()
            blob.type = .radial
            blob.startPoint = CGPoint(x: 0.5, y: 0.5)
            blob.endPoint = CGPoint(x: 1.0, y: 1.0)
            blob.locations = [0.0, 0.55, 1.0]
            root.addSublayer(blob)
            blobLayers.append(blob)
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropLayer.frame = bounds
        let side = min(bounds.width, bounds.height)
        let blobSpecs: [(CGFloat, CGPoint)] = [
            (side * 0.90, CGPoint(x: bounds.midX - side * 0.16, y: bounds.midY + side * 0.14)),
            (side * 0.82, CGPoint(x: bounds.midX + side * 0.16, y: bounds.midY - side * 0.10)),
            (side * 0.74, CGPoint(x: bounds.midX + side * 0.06, y: bounds.midY + side * 0.16))
        ]
        for (idx, spec) in blobSpecs.enumerated() where idx < blobLayers.count {
            let blob = blobLayers[idx]
            blob.bounds = CGRect(x: 0, y: 0, width: spec.0, height: spec.0)
            blob.position = spec.1
        }
        CATransaction.commit()

        if !animationsInstalled && side > 10 {
            installCoprimeAnimations(side: side)
            animationsInstalled = true
            if currentlyFrozen {
                applyFreezeState(true)
            }
        }
    }

    func configure(
        isDark: Bool,
        isCritical: Bool,
        isPaused: Bool,
        syntheticTime: Double?
    ) {
        let isCosmic = CNThemeSkinContext.isCosmic
        let configKey = (isDark ? 1 : 0) | (isCritical ? 2 : 0) | (isCosmic ? 4 : 0)
        if lastConfigKey != configKey {
            lastConfigKey = configKey
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backdropLayer.backgroundColor = isDark
                ? NSColor(srgbRed: 0.0235, green: 0.0275, blue: 0.0431, alpha: 0.92).cgColor
                : NSColor(srgbRed: 0.9725, green: 0.9647, blue: 0.9451, alpha: 0.72).cgColor

            let colors: [NSColor]
            if isCritical {
                let coral = NSColor(srgbRed: 0.973, green: 0.443, blue: 0.443, alpha: 1.0)
                let rose = NSColor(srgbRed: 0.957, green: 0.447, blue: 0.714, alpha: 1.0)
                colors = [coral, rose, coral]
            } else if isCosmic {
                colors = [
                    NSColor(srgbRed: 0.722, green: 0.490, blue: 0.322, alpha: 1.0), // Copper Glow #B87D52
                    NSColor(srgbRed: 0.875, green: 0.659, blue: 0.498, alpha: 1.0), // Amber Gold #DFA87F
                    NSColor(srgbRed: 0.957, green: 0.863, blue: 0.737, alpha: 1.0)  // Champagne #F4DCBC
                ]
            } else if isDark {
                colors = [
                    NSColor(srgbRed: 0.176, green: 0.831, blue: 0.749, alpha: 1.0), // Emerald #2DD4BF
                    NSColor(srgbRed: 0.220, green: 0.741, blue: 0.973, alpha: 1.0), // Ice Blue #38BDF8
                    NSColor(srgbRed: 0.655, green: 0.545, blue: 0.980, alpha: 1.0)  // Nebula Violet #A78BFA
                ]
            } else {
                colors = [
                    NSColor(srgbRed: 0.149, green: 0.561, blue: 0.533, alpha: 1.0),
                    NSColor(srgbRed: 0.243, green: 0.596, blue: 0.871, alpha: 1.0),
                    NSColor(srgbRed: 0.557, green: 0.478, blue: 0.839, alpha: 1.0)
                ]
            }

            let peakAlphas: [CGFloat] = isDark ? [0.46, 0.42, 0.38] : [0.28, 0.24, 0.20]
            let midAlphas: [CGFloat] = isDark ? [0.18, 0.16, 0.14] : [0.10, 0.09, 0.07]

            for idx in 0..<blobLayers.count {
                let c = colors[idx]
                blobLayers[idx].colors = [
                    c.withAlphaComponent(peakAlphas[idx]).cgColor,
                    c.withAlphaComponent(midAlphas[idx]).cgColor,
                    c.withAlphaComponent(0.0).cgColor
                ]
            }
            CATransaction.commit()
        }

        if let syntheticTime {
            let side = max(1, min(bounds.width, bounds.height))
            if !animationsInstalled && side > 10 {
                installCoprimeAnimations(side: side)
                animationsInstalled = true
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.speed = 0
            layer?.timeOffset = syntheticTime
            CATransaction.commit()
            currentlyFrozen = true
            return
        }

        if isPaused != currentlyFrozen {
            applyFreezeState(isPaused)
        }
    }

    private func installCoprimeAnimations(side: CGFloat) {
        let periods: [CFTimeInterval] = [7.0, 9.0, 11.0]
        let drifts: [(CGFloat, CGFloat)] = [
            (side * 0.24, -side * 0.18),
            (-side * 0.24, side * 0.18),
            (side * 0.16, -side * 0.22)
        ]
        let scales: [(CGFloat, CGFloat)] = [
            (0.92, 1.15),
            (1.12, 0.88),
            (0.94, 1.14)
        ]

        for idx in 0..<blobLayers.count {
            let blob = blobLayers[idx]
            blob.removeAllAnimations()

            let move = CABasicAnimation(keyPath: "transform.translation")
            move.fromValue = NSValue(size: NSSize(width: -drifts[idx].0 * 0.5, height: -drifts[idx].1 * 0.5))
            move.toValue = NSValue(size: NSSize(width: drifts[idx].0 * 0.5, height: drifts[idx].1 * 0.5))
            move.duration = periods[idx]
            move.autoreverses = true
            move.repeatCount = .greatestFiniteMagnitude
            move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            move.isRemovedOnCompletion = false
            blob.add(move, forKey: "cn.ca.drift.\(idx)")

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = scales[idx].0
            scale.toValue = scales[idx].1
            scale.duration = periods[idx] * 0.85
            scale.autoreverses = true
            scale.repeatCount = .greatestFiniteMagnitude
            scale.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            scale.isRemovedOnCompletion = false
            blob.add(scale, forKey: "cn.ca.scale.\(idx)")
        }
    }

    private func applyFreezeState(_ freeze: Bool) {
        guard let root = layer else { return }
        currentlyFrozen = freeze
        if freeze {
            guard root.speed != 0 else { return }
            let pausedTime = root.convertTime(CACurrentMediaTime(), from: nil)
            root.speed = 0
            root.timeOffset = pausedTime
        } else {
            guard root.speed == 0 else { return }
            let pausedTime = root.timeOffset
            root.speed = 1
            root.timeOffset = 0
            root.beginTime = 0
            let timeSincePause = root.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
            root.beginTime = timeSincePause
        }
    }
}

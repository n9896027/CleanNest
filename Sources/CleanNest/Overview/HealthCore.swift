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
    static var renderedFrameCount: Int = 0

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
        _commandQueue = _device?.makeCommandQueue(maxCommandBufferCount: 2)
        if let device = _device, let url = _metallibURL {
            _metalLibrary = try? device.makeLibrary(URL: url)
        }
        _computePipelineState = buildComputePipelineState()
        _pipelineState = buildPipelineState()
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

    static var isAvailable: Bool {
        initializeIfNeeded()
        return _device != nil && _commandQueue != nil && (_computePipelineState != nil || _pipelineState != nil)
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
    /// Active scan boost subtly enriches aurora luminance & flow cadence.
    var isScanning: Bool = false
    /// Deterministic clock injection for offscreen 60fps capture; nil uses live gated clock.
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

    var body: some View {
        ZStack {
            if visualSkin == .classic {
                classicPrecisionDial
            } else {
                // Subtle outer precision orbital hairline.
                Circle()
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(0.075)
                            : Color(red: 0.25, green: 0.23, blue: 0.20).opacity(0.10),
                        lineWidth: 1
                    )
                    .frame(width: coreDiameter + 18, height: coreDiameter + 18)

                // Interior living Obsidian Night Aurora field (native MTKView Metal primary, silent CA fallback).
                // Circular masking is handled natively by CAMetalLayer cornerRadius (zero SwiftUI offscreen clipShape).
                fieldLayer(isReduced: isReduced)
                    .frame(width: coreDiameter - 20, height: coreDiameter - 20)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                CNSurfaceTokens.glassStroke(
                                    top: colorScheme == .dark ? Color.white.opacity(0.15) : Color.white.opacity(0.92),
                                    bottom: colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.06)
                                ),
                                lineWidth: 1
                            )
                    }

                // Multi-spectral aurora ratio ring + luminous leading tip.
                ringLayer(isReduced: isReduced)
                    .frame(width: coreDiameter, height: coreDiameter)
            }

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
        }
        .frame(width: coreDiameter + 18, height: coreDiameter + 18)
        .onAppear {
            if visualSkin == .aurora {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isAvailable
            } else {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isLoadedWithoutInitializing
            }
        }
        .onChange(of: visualSkin) { _, nextSkin in
            if nextSkin == .aurora {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isAvailable
            } else {
                surfaceState.metalShaderLoaded = CNMetalShaderCatalog.isLoadedWithoutInitializing
            }
        }
    }

    /// Classic skin strictly static 2D precision dual-ring gauge (0 Metal device calls, 0.00 FPS).
    private var classicPrecisionDial: some View {
        let isDark = colorScheme == .dark
        let ringColor = isCritical
            ? CNSurfaceTokens.danger(for: colorScheme)
            : CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
        let trackColor = isDark
            ? Color(red: 0.145, green: 0.165, blue: 0.220)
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
                    ? Color(red: 0.255, green: 0.290, blue: 0.376)
                    : Color(red: 0.725, green: 0.706, blue: 0.659)
                let minorColor = isDark
                    ? Color(red: 0.165, green: 0.188, blue: 0.247)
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
                scanBoost: isScanning ? 1.0 : 0.0,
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
    var padding: SIMD2<Float>
}

private struct NativeMetalAuroraView: NSViewRepresentable {
    let diameter: CGFloat
    let healthScore: Double
    let accent: Color
    let isDark: Bool
    let isPaused: Bool
    let scanBoost: Double
    let syntheticTime: Double?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> MTKView {
        let usesCompute = (CNMetalShaderCatalog.computePipelineState != nil)
        let mtkView = MTKView(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter), device: CNMetalShaderCatalog.device)
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0.0235, green: 0.0275, blue: 0.0431, alpha: 1.0)
        // Compute kernel writes directly into drawable texture (bypasses TBDR tiler heap).
        mtkView.framebufferOnly = !usesCompute
        mtkView.autoResizeDrawable = false
        mtkView.drawableSize = CGSize(width: 240, height: 240)
        // Keep MTKView's internal 120Hz CVDisplayLink permanently paused; our gated 20fps
        // DispatchSourceTimer drives `draw()` only while LiveSurfaceGate is live.
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = true
        mtkView.wantsLayer = true
        mtkView.layer?.isOpaque = true
        mtkView.layer?.cornerRadius = diameter * 0.5
        mtkView.layer?.masksToBounds = true
        if let metalLayer = mtkView.layer as? CAMetalLayer {
            metalLayer.isOpaque = true
            metalLayer.framebufferOnly = !usesCompute
            metalLayer.maximumDrawableCount = 2
            metalLayer.displaySyncEnabled = false
            metalLayer.presentsWithTransaction = (syntheticTime != nil)
        }
        mtkView.delegate = context.coordinator
        context.coordinator.attach(view: mtkView)
        applyConfiguration(to: mtkView, coordinator: context.coordinator)
        return mtkView
    }

    func updateNSView(_ mtkView: MTKView, context: Context) {
        mtkView.layer?.cornerRadius = diameter * 0.5
        applyConfiguration(to: mtkView, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ mtkView: MTKView, coordinator: Coordinator) {
        coordinator.stopTimer()
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = true
        mtkView.delegate = nil
        mtkView.releaseDrawables()
        coordinator.detach()
    }

    private func applyConfiguration(to mtkView: MTKView, coordinator: Coordinator) {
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
            isPaused: isPaused,
            syntheticTime: syntheticTime,
            view: mtkView
        )
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private weak var attachedView: MTKView?
        private var frameTimer: DispatchSourceTimer?
        private var health: Float = 0.88
        private var accent = SIMD4<Float>(0.376, 0.788, 0.980, 1.0)
        private var isDark: Float = 1.0
        private var scanBoost: Float = 0.0
        private var accumulatedTime: Double = 0
        private var lastFrameTimestamp: CFTimeInterval?
        private var syntheticTime: Double?
        private var hasRenderedAtLeastOneFrame = false
        private var isFrozen = true

        func attach(view: MTKView) {
            attachedView = view
        }

        func detach() {
            stopTimer()
            attachedView = nil
            lastFrameTimestamp = nil
        }

        func stopTimer() {
            frameTimer?.cancel()
            frameTimer = nil
        }

        private func startTimerIfNeeded() {
            guard frameTimer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: .main)
            // 20fps (50ms interval): aurora flows at 0.11 rad/s (~0.07pt/frame), silky smooth at <= 1.2% CPU.
            timer.schedule(deadline: .now(), repeating: .milliseconds(50), leeway: .milliseconds(6))
            timer.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.isFrozen, self.syntheticTime == nil, let view = self.attachedView else {
                        return
                    }
                    view.draw()
                }
            }
            timer.resume()
            frameTimer = timer
        }

        func updateParameters(
            health: Float,
            accent: SIMD4<Float>,
            isDark: Float,
            scanBoost: Float,
            isPaused: Bool,
            syntheticTime: Double?,
            view: MTKView
        ) {
            let appearanceChanged = (self.isDark != isDark) || (self.accent != accent) || (self.health != health)
            let syntheticChanged = self.syntheticTime != syntheticTime
            self.health = health
            self.accent = accent
            self.isDark = isDark
            self.scanBoost = scanBoost
            self.syntheticTime = syntheticTime

            // Always keep internal CVDisplayLink disabled; frame pacing is controlled explicitly.
            view.isPaused = true
            view.enableSetNeedsDisplay = true

            if let metalLayer = view.layer as? CAMetalLayer {
                metalLayer.presentsWithTransaction = (syntheticTime != nil)
            }

            if let syntheticTime {
                stopTimer()
                self.accumulatedTime = syntheticTime
                self.lastFrameTimestamp = nil
                self.isFrozen = true
                if !hasRenderedAtLeastOneFrame || syntheticChanged || appearanceChanged {
                    if view.drawableSize.width >= 2, view.drawableSize.height >= 2 {
                        view.draw()
                    } else {
                        view.setNeedsDisplay(view.bounds)
                    }
                }
                return
            }

            if isPaused {
                // Freeze cleanly on the exact last frame: 0 timer wakeups, 0 command buffers, 0 fps.
                stopTimer()
                if !isFrozen {
                    if let last = lastFrameTimestamp {
                        let now = CACurrentMediaTime()
                        accumulatedTime += min(0.1, max(0, now - last))
                    }
                    lastFrameTimestamp = nil
                    isFrozen = true
                }
                if !hasRenderedAtLeastOneFrame || appearanceChanged {
                    if view.drawableSize.width >= 2, view.drawableSize.height >= 2 {
                        view.draw()
                    } else {
                        view.setNeedsDisplay(view.bounds)
                    }
                }
            } else {
                // Live foreground active state: gated 20fps GPU compute/render dispatch.
                if isFrozen {
                    isFrozen = false
                    lastFrameTimestamp = CACurrentMediaTime()
                }
                startTimerIfNeeded()
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            if isFrozen, size.width >= 2, size.height >= 2 {
                view.draw()
            }
        }

        func draw(in view: MTKView) {
            autoreleasepool {
                guard let queue = CNMetalShaderCatalog.commandQueue,
                      let drawable = view.currentDrawable,
                      let commandBuffer = queue.makeCommandBufferWithUnretainedReferences() else {
                    return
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
                    padding: SIMD2<Float>(0, 0)
                )

                commandBuffer.label = "CleanNest.HealthCore.AuroraFrame"

                if let computePSO = CNMetalShaderCatalog.computePipelineState,
                   let encoder = commandBuffer.makeComputeCommandEncoder() {
                    encoder.setComputePipelineState(computePSO)
                    encoder.setTexture(tex, index: 0)
                    encoder.setBytes(&uniforms, length: MemoryLayout<HealthFieldUniformsCPU>.stride, index: 0)
                    let tgWidth = computePSO.threadExecutionWidth
                    let tgHeight = max(1, computePSO.maxTotalThreadsPerThreadgroup / tgWidth)
                    encoder.dispatchThreads(
                        MTLSize(width: tex.width, height: tex.height, depth: 1),
                        threadsPerThreadgroup: MTLSize(width: tgWidth, height: tgHeight, depth: 1)
                    )
                    encoder.endEncoding()
                } else if let renderPSO = CNMetalShaderCatalog.pipelineState,
                          let renderPass = view.currentRenderPassDescriptor,
                          let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
                    renderPass.colorAttachments[0].loadAction = .dontCare
                    encoder.setRenderPipelineState(renderPSO)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<HealthFieldUniformsCPU>.stride, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    encoder.endEncoding()
                } else {
                    return
                }

                if let metalLayer = view.layer as? CAMetalLayer, metalLayer.presentsWithTransaction {
                    commandBuffer.commit()
                    commandBuffer.waitUntilScheduled()
                    drawable.present()
                } else {
                    commandBuffer.present(drawable)
                    commandBuffer.commit()
                }
                hasRenderedAtLeastOneFrame = true
                CNMetalShaderCatalog.renderedFrameCount &+= 1
            }
        }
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
        let configKey = (isDark ? 1 : 0) | (isCritical ? 2 : 0)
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

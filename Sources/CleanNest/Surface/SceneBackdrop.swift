import AppKit
import Foundation
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import simd

// MARK: - L0 Scene Backdrop (Three-Tier Skin Architecture)

/// L0 Scene backdrop honoring CleanNest's three-tier skin architecture:
/// - `.classic` (Free Tier 1): Crisp 18.1 flat high-contrast solid canvas (`metalDeviceInitialized == false`, 0.00 FPS).
/// - `.aurora` (Free Default Tier 2): 100% restored original v0.20 Obsidian Night / Warm Porcelain static optical backdrop + dot matrix.
/// - `.cosmic` (Pro Flagship Tier 3): Cosmic Sovereign — Apple Aerial-style zero-copy `1600p` 10-bit HEVC
///   Gargantua plate (`AVAssetReader` + `VTDecompressionSession` + `CVMetalTextureCache`) with real-time Metal interaction
///   (Focal-Aware Aspect-Fill, gravitational-lens scan ripple & stardust; zero cursor parallax sway).
struct SceneBackdrop: View {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    var cursorPoint: CGPoint? = nil
    var thermalLoad: Double = 0.0
    var scanBoost: Double = 0.0

    private static let dotSpacing: CGFloat = 18

    private var isReduced: Bool {
        (surfaceState.syntheticReduceMotion ?? envReduceMotion) || gate.reduceMotionActive
    }

    private var cosmicTargetFPS: Int {
        guard gate.isLive else { return 0 }
        if gate.mode == .live120 {
            let activeBurst = scanBoost > 0.05
                || surfaceState.liveHoldChargeProgress > 0.02
                || surfaceState.liveKunpengSurgeStart != nil
                || surfaceState.liveKunpengCollapseStart != nil
                || surfaceState.liveKunpengScanStart != nil
                || surfaceState.cosmicFollowKunpeng
            return activeBurst ? min(120, gate.effectiveRenderFPS) : 60
        }
        return gate.effectiveRenderFPS
    }

    var body: some View {
        switch visualSkin {
        case .classic:
            CNSurfaceTokens.classicCanvas(for: colorScheme)
                .ignoresSafeArea()
        case .aurora:
            v20AuroraBackdrop
        case .cosmic:
            cosmicWhaleBackdrop
        }
    }

    /// 100% restored original v0.20 / v0.21 Obsidian Night & Warm Porcelain optical backdrop (zero full-screen Metal cost).
    private var v20AuroraBackdrop: some View {
        GeometryReader { geo in
            let size = geo.size
            let liftRadius = max(size.width * 0.60, 320)

            ZStack {
                CNSurfaceTokens.sceneBase(for: colorScheme)

                RadialGradient(
                    colors: [
                        CNSurfaceTokens.sceneRadialLift(for: colorScheme),
                        CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0)
                    ],
                    center: UnitPoint(x: 0.5, y: 0.22),
                    startRadius: 10,
                    endRadius: liftRadius
                )

                Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                    let dotColor = CNSurfaceTokens.dotColor(for: colorScheme)
                    let cols = Int(canvasSize.width / Self.dotSpacing) + 1
                    let rows = Int(canvasSize.height / Self.dotSpacing) + 1
                    var basePath = Path()
                    for row in 0...rows {
                        let y = CGFloat(row) * Self.dotSpacing
                        for col in 0...cols {
                            let x = CGFloat(col) * Self.dotSpacing
                            basePath.addRect(CGRect(x: x, y: y, width: 1.25, height: 1.25))
                        }
                    }
                    context.fill(basePath, with: .color(dotColor))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                if colorScheme == .dark {
                    RadialGradient(
                        colors: [
                            Color.clear,
                            Color.black.opacity(0.42)
                        ],
                        center: .center,
                        startRadius: min(size.width, size.height) * 0.36,
                        endRadius: max(size.width, size.height) * 0.78
                    )
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
    }

    private var cosmicRippleState: (progress: Float, active: Bool) {
        if let s = surfaceState.syntheticSonarPulseProgress {
            return (Float(min(1.0, max(0.0, s))), true)
        }
        if let b = surfaceState.syntheticCleanupBurstProgress {
            return (Float(min(1.0, max(0.0, b))), true)
        }
        if let start = surfaceState.liveKunpengScanStart {
            let dt = Date().timeIntervalSince(start)
            if dt >= 0 && dt < 2.2 {
                return (Float(dt / 2.2), true)
            }
        }
        if scanBoost > 0.05 {
            let cyclic = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2
            return (Float(cyclic), true)
        }
        return (0.0, false)
    }

    /// Pro `.cosmic` Cosmic Sovereign: Apple Aerial zero-copy 10-bit HEVC Gargantua plate + Metal interaction.
    private var cosmicWhaleBackdrop: some View {
        GeometryReader { geo in
            let size = geo.size
            let ripple = cosmicRippleState
            if CNMetalShaderCatalog.isCosmicAerialAvailable {
                CosmicAerialBackdropView(
                    viewportSize: size,
                    isPaused: isReduced || gate.mode == .frozen,
                    targetFPS: isReduced ? 0 : cosmicTargetFPS,
                    stageDim: surfaceState.isOverviewActive || surfaceState.syntheticStageOnly ? 1.0 : 0.56,
                    cursorNormalized: nil,
                    rippleProgress: ripple.progress,
                    rippleActive: ripple.active,
                    syntheticSimTime: surfaceState.syntheticSimTime
                        ?? surfaceState.syntheticTime.map { CosmicPlateCatalog.wrapLoopTime($0) }
                )
            } else {
                CNSurfaceTokens.resolvedSceneBase(for: colorScheme, skin: .cosmic)
            }
        }
        .ignoresSafeArea()
    }
}

import SwiftUI

/// Pointer-driven optical spotlight border for L1 glass cards.
/// - Follows local hover coordinates smoothly via `spring(duration: 0.3, bounce: 0)`.
/// - Illuminates a 1px strokeBorder with `RadialGradient(accent α0.55 -> white α0.10, radius: 160)`
///   plus a subtle surface wash `RadialGradient(accent α0.06, radius: 220)`.
/// - Fades back to the default overhead-skylight border over 250ms on exit.
/// - Inactive when `gate.mode == .frozen`; under Reduce Motion softly lifts uniform border without pointer tracking.
struct SpotlightBorderModifier: ViewModifier {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    let cornerRadius: CGFloat
    let accentOverride: Color?

    @State private var localHoverPoint: CGPoint?
    @State private var isHovering = false
    @State private var smoothedPoint: CGPoint = .zero
    @State private var spotlightOpacity: Double = 0
    @State private var cardFrameInWindow: CGRect = .zero

    private var accent: Color {
        accentOverride ?? CNSurfaceTokens.accent(for: colorScheme)
    }

    private var isGateLive: Bool {
        gate?.isLive ?? true
    }

    private var isReduceMotionActive: Bool {
        (surfaceState?.syntheticReduceMotion ?? reduceMotion) || (gate?.reduceMotionActive ?? false)
    }

    private var activePoint: CGPoint? {
        guard isGateLive else { return nil }
        if let synthetic = surfaceState?.syntheticCursorPoint, cardFrameInWindow.width > 0 {
            let expanded = cardFrameInWindow.insetBy(dx: -42, dy: -42)
            if expanded.contains(synthetic) {
                return CGPoint(
                    x: synthetic.x - cardFrameInWindow.minX,
                    y: synthetic.y - cardFrameInWindow.minY
                )
            }
            return nil
        }
        return isHovering ? localHoverPoint : nil
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if visualSkin == .classic {
            content
        } else {
            auroraSpotlightBody(content: content)
        }
    }

    @ViewBuilder
    private func auroraSpotlightBody(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isReduced = isReduceMotionActive

        content
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("cn.window"))
                    Color.clear
                        .onAppear { cardFrameInWindow = frame }
                        .onChange(of: frame) { _, newFrame in
                            cardFrameInWindow = newFrame
                        }
                }
            }
            .overlay {
                if isGateLive && spotlightOpacity > 0.005 {
                    if isReduced {
                        shape
                            .strokeBorder(accent.opacity(0.24 * spotlightOpacity), lineWidth: 1)
                            .allowsHitTesting(false)
                    } else {
                        ZStack {
                            // Subtle aurora surface specular wash around cursor (Emerald -> Ice Blue -> Nebula Indigo)
                            shape
                                .fill(
                                    RadialGradient(
                                        colors: [
                                            CNSurfaceTokens.auroraIce(for: colorScheme)
                                                .opacity((colorScheme == .dark ? 0.085 : 0.095) * spotlightOpacity),
                                            CNSurfaceTokens.auroraIndigo(for: colorScheme)
                                                .opacity((colorScheme == .dark ? 0.050 : 0.055) * spotlightOpacity),
                                            Color.clear
                                        ],
                                        center: normalizedCenter,
                                        startRadius: 2,
                                        endRadius: 235
                                    )
                                )
                            // 1px pointer-tracking optical aurora rim highlight
                            shape
                                .strokeBorder(
                                    RadialGradient(
                                        colors: [
                                            CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.68 * spotlightOpacity),
                                            CNSurfaceTokens.auroraIce(for: colorScheme).opacity(0.76 * spotlightOpacity),
                                            CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(0.46 * spotlightOpacity),
                                            Color.clear
                                        ],
                                        center: normalizedCenter,
                                        startRadius: 2,
                                        endRadius: 195
                                    ),
                                    lineWidth: 1.2
                                )
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard isGateLive, surfaceState?.syntheticCursorPoint == nil else {
                    if isHovering {
                        isHovering = false
                        localHoverPoint = nil
                        updateSpotlightState()
                    }
                    return
                }
                switch phase {
                case .active(let location):
                    localHoverPoint = location
                    isHovering = true
                    updateSpotlightState()
                case .ended:
                    isHovering = false
                    updateSpotlightState()
                }
            }
            .onChange(of: surfaceState?.syntheticCursorPoint) { _, _ in
                updateSpotlightState()
            }
            .onChange(of: gate?.mode) { _, newMode in
                if newMode == .frozen {
                    spotlightOpacity = 0
                } else {
                    updateSpotlightState()
                }
            }
    }

    private var normalizedCenter: UnitPoint {
        guard cardFrameInWindow.width > 1, cardFrameInWindow.height > 1 else {
            return .center
        }
        return UnitPoint(
            x: smoothedPoint.x / cardFrameInWindow.width,
            y: smoothedPoint.y / cardFrameInWindow.height
        )
    }

    private func updateSpotlightState() {
        guard isGateLive else {
            spotlightOpacity = 0
            return
        }
        if let point = activePoint {
            let anim: Animation? = {
                if let gate {
                    return CNMotion.resolved(CNMotion.spotlight, gate: gate, reduceMotion: reduceMotion)
                }
                return isReduceMotionActive ? nil : CNMotion.spotlight
            }()
            if let anim {
                withAnimation(anim) {
                    smoothedPoint = point
                    spotlightOpacity = 1.0
                }
            } else {
                smoothedPoint = point
                spotlightOpacity = 1.0
            }
        } else {
            if isGateLive && !isReduceMotionActive {
                withAnimation(.easeOut(duration: 0.25)) {
                    spotlightOpacity = 0.0
                }
            } else {
                spotlightOpacity = 0.0
            }
        }
    }
}

extension View {
    func cnSpotlightBorder(
        cornerRadius: CGFloat = CNSurfaceTokens.cardRadius,
        accent: Color? = nil
    ) -> some View {
        modifier(SpotlightBorderModifier(cornerRadius: cornerRadius, accentOverride: accent))
    }
}

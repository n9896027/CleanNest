import SwiftUI

/// Restrained static hover border for L1 glass cards.
/// - Replaces pointer-chasing spotlight washes and diagonal glint sweeps with a calm, in-place
///   uniform border highlight so moving the cursor across cards never sways or flashes the stage.
/// - Zero geometric offset and zero 3D tilt across all pointer coordinates.
/// - Inactive when `gate.mode == .frozen` or under `.classic`.
struct SpotlightBorderModifier: ViewModifier {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    let cornerRadius: CGFloat
    let accentOverride: Color?

    @State private var isHovering = false
    @State private var hoverOpacity: Double = 0
    @State private var cardFrameInWindow: CGRect = .zero

    /// Cards never translate when the pointer moves across them.
    static func hoverGeometryOffset(for point: CGPoint?, in size: CGSize) -> CGSize {
        _ = point
        _ = size
        return .zero
    }

    /// Cards never apply 3D tilt angles on pointer hover.
    static func hoverTiltDegrees(for point: CGPoint?, in size: CGSize) -> (x: Double, y: Double) {
        _ = point
        _ = size
        return (0.0, 0.0)
    }

    private var borderTint: Color {
        if let accentOverride {
            return accentOverride
        }
        if visualSkin == .cosmic {
            return CNSurfaceTokens.cosmicAmberGold
        }
        return CNSurfaceTokens.accent(for: colorScheme)
    }

    private var isGateLive: Bool {
        gate?.isLive ?? true
    }

    private var isReduceMotionActive: Bool {
        (surfaceState?.syntheticReduceMotion ?? reduceMotion) || (gate?.reduceMotionActive ?? false)
    }

    private var isEffectiveHovered: Bool {
        guard isGateLive else { return false }
        if let synthetic = surfaceState?.syntheticCursorPoint, cardFrameInWindow.width > 0 {
            return cardFrameInWindow.contains(synthetic)
        }
        return isHovering
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if visualSkin == .classic {
            content
        } else {
            staticHoverBorderBody(content: content)
        }
    }

    @ViewBuilder
    private func staticHoverBorderBody(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let strokeAlpha: Double = visualSkin == .cosmic ? 0.30 : (colorScheme == .dark ? 0.28 : 0.24)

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
                if isGateLive && hoverOpacity > 0.005 {
                    shape
                        .strokeBorder(borderTint.opacity(strokeAlpha * hoverOpacity), lineWidth: 1.0)
                        .allowsHitTesting(false)
                }
            }
            .onHover { hovering in
                guard isGateLive, surfaceState?.syntheticCursorPoint == nil else {
                    if isHovering {
                        isHovering = false
                        updateHoverState()
                    }
                    return
                }
                isHovering = hovering
                updateHoverState()
            }
            .onChange(of: surfaceState?.syntheticCursorPoint) { _, _ in
                updateHoverState()
            }
            .onChange(of: gate?.mode) { _, newMode in
                if newMode == .frozen {
                    hoverOpacity = 0
                } else {
                    updateHoverState()
                }
            }
    }

    private func updateHoverState() {
        guard isGateLive else {
            hoverOpacity = 0
            return
        }
        let target: Double = isEffectiveHovered ? 1.0 : 0.0
        if isReduceMotionActive {
            hoverOpacity = target
        } else {
            withAnimation(.easeOut(duration: 0.18)) {
                hoverOpacity = target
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

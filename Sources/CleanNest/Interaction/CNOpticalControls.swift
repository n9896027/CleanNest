import SwiftUI

// MARK: - Optical Control Sizing & Accessibility Helpers

enum CNOpticalButtonSize {
    case mini
    case small
    case regular
    case prominent

    var horizontalPadding: CGFloat {
        switch self {
        case .mini: return 9
        case .small: return 12
        case .regular: return 15
        case .prominent: return 18
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .mini: return 4.5
        case .small: return 6
        case .regular: return 7.5
        case .prominent: return 9
        }
    }

    var minHeight: CGFloat {
        switch self {
        case .mini: return 28
        case .small: return 28
        case .regular: return 32
        case .prominent: return 36
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .mini: return 11.5
        case .small: return 12
        case .regular: return 12.5
        case .prominent: return 13.5
        }
    }
}

enum CNOpticalVisualOverride {
    case automatic
    case hover
    case pressed
}

@MainActor
private func cnOpticalAnimation(
    _ animation: Animation,
    gate: LiveSurfaceGate?,
    surfaceState: SurfaceInteractionState?,
    reduceMotion: Bool
) -> Animation? {
    let reduced = (surfaceState?.syntheticReduceMotion ?? reduceMotion) || (gate?.reduceMotionActive ?? false)
    if reduced || gate?.mode == .frozen {
        return nil
    }
    return animation
}

@MainActor
private func cnOpticalEffectiveReduceTransparency(
    env: Bool,
    surfaceState: SurfaceInteractionState?
) -> Bool {
    surfaceState?.syntheticReduceTransparency ?? env
}

@MainActor
private func cnOpticalEffectiveIncreasedContrast(
    env: ColorSchemeContrast,
    surfaceState: SurfaceInteractionState?
) -> Bool {
    if let override = surfaceState?.syntheticIncreaseContrast {
        return override
    }
    return env == .increased
}

/// Safe Aurora gradient staying strictly within Emerald (172°) -> Ice Blue (199°) -> Nebula Indigo (235°)
/// so visual output remains obsidian-aurora luminous without crossing into oversaturated purple hues.
private func cnOpticalAuroraRimGradient(for scheme: ColorScheme, intensity: Double = 1.0) -> LinearGradient {
    LinearGradient(
        colors: [
            CNSurfaceTokens.auroraEmerald(for: scheme).opacity(min(1.0, 0.88 * intensity)),
            CNSurfaceTokens.auroraIce(for: scheme).opacity(min(1.0, 0.94 * intensity)),
            CNSurfaceTokens.auroraIndigo(for: scheme).opacity(min(1.0, 0.86 * intensity))
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

private func cnOpticalCosmicRimGradient(intensity: Double = 1.0) -> LinearGradient {
    LinearGradient(
        colors: [
            CNSurfaceTokens.cosmicCopperGlow.opacity(min(1.0, 0.72 * intensity)),
            CNSurfaceTokens.cosmicAmberGold.opacity(min(1.0, 0.92 * intensity)),
            CNSurfaceTokens.cosmicChampagne.opacity(min(1.0, 0.80 * intensity))
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Unified High-Readability Disabled Palette

private struct CNOpticalDisabledSpec {
    let fill: Color
    let stroke: Color
    let ink: Color

    static func resolve(
        scheme: ColorScheme,
        increasedContrast: Bool,
        destructiveHint: Bool = false
    ) -> CNOpticalDisabledSpec {
        // Unified disabled ink and neutral optical stroke across Primary, Secondary, and Destructive
        // (dark ink white@0.50, light ink 0.62) so disabled rows align cleanly without tint mismatch.
        _ = destructiveHint
        if scheme == .dark {
            return CNOpticalDisabledSpec(
                fill: Color(red: 0.036, green: 0.041, blue: 0.058).opacity(increasedContrast ? 0.96 : 0.72),
                stroke: Color.white.opacity(increasedContrast ? 0.28 : 0.14),
                ink: Color.white.opacity(increasedContrast ? 0.64 : 0.50)
            )
        } else {
            return CNOpticalDisabledSpec(
                fill: Color(red: 0.18, green: 0.17, blue: 0.15).opacity(increasedContrast ? 0.095 : 0.068),
                stroke: Color(red: 0.20, green: 0.19, blue: 0.17).opacity(increasedContrast ? 0.40 : 0.26),
                ink: Color(red: 0.10, green: 0.11, blue: 0.14).opacity(increasedContrast ? 0.72 : 0.62)
            )
        }
    }
}

// MARK: - 1. Primary Aurora CTA ButtonStyle

/// Primary optical CTA:
/// - Dark: Obsidian L2 glass fill + Emerald->Ice->Indigo 1px aurora optical rim + hover shimmer lift + 0.97 press damping.
/// - Light: Warm Porcelain pearl L2 glass fill + crisp iridescent rim + soft warm shadow + 0.97 press damping.
/// - Disabled: Unified high-readability disabled state via `@Environment(\.isEnabled)`.
struct CNPrimaryAuroraButtonStyle: ButtonStyle {
    var size: CNOpticalButtonSize = .regular
    var visualOverride: CNOpticalVisualOverride = .automatic

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, size: size, visualOverride: visualOverride)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let size: CNOpticalButtonSize
        let visualOverride: CNOpticalVisualOverride

        @Environment(\.cnVisualSkin) private var visualSkin
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
        @Environment(\.colorSchemeContrast) private var envContrast
        @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
        @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
        @State private var isHovering = false

        private var effectiveHover: Bool {
            guard isEnabled else { return false }
            if visualOverride == .hover { return true }
            if visualOverride == .pressed { return false }
            return isHovering
        }

        private var effectivePressed: Bool {
            guard isEnabled else { return false }
            if visualOverride == .pressed { return true }
            return configuration.isPressed
        }

        var body: some View {
            let isDark = (colorScheme == .dark)
            let isClassic = (visualSkin == .classic)
            let isCosmic = (visualSkin == .cosmic)
            let reduceTransparency = cnOpticalEffectiveReduceTransparency(
                env: envReduceTransparency,
                surfaceState: surfaceState
            )
            let increasedContrast = cnOpticalEffectiveIncreasedContrast(
                env: envContrast,
                surfaceState: surfaceState
            )
            let disabledSpec = CNOpticalDisabledSpec.resolve(
                scheme: colorScheme,
                increasedContrast: increasedContrast
            )

            configuration.label
                .font(.system(size: size.fontSize, weight: .semibold))
                .foregroundStyle(
                    isEnabled
                        ? (isClassic
                            ? Color.white
                            : (isCosmic
                                ? (effectivePressed ? CNSurfaceTokens.cosmicChampagne : CNSurfaceTokens.cosmicPrimaryInk)
                                : (isDark
                                    ? (effectivePressed
                                        ? (reduceTransparency ? Color(red: 0.03, green: 0.04, blue: 0.06) : Color(red: 0.76, green: 0.94, blue: 1.0))
                                        : Color(red: 0.97, green: 0.98, blue: 1.0))
                                    : (effectivePressed ? Color(red: 0.04, green: 0.24, blue: 0.34).cosmicWarm(Color(red: 0.340, green: 0.241, blue: 0.170)) : Color(red: 0.08, green: 0.10, blue: 0.14)))))
                        : disabledSpec.ink
                )
                .lineLimit(1)
                .padding(.horizontal, size.horizontalPadding)
                .padding(.vertical, size.verticalPadding)
                .frame(minHeight: size.minHeight)
                .background {
                    if !isEnabled {
                        Capsule().fill(disabledSpec.fill)
                    } else if isClassic {
                        Capsule().fill(
                            effectivePressed
                                ? CNSurfaceTokens.classicPrimaryAccentPressed(for: colorScheme)
                                : (effectiveHover
                                    ? CNSurfaceTokens.classicPrimaryAccentHover(for: colorScheme)
                                    : CNSurfaceTokens.classicPrimaryAccent(for: colorScheme))
                        )
                    } else if isCosmic {
                        ZStack {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: effectivePressed
                                            ? [Color(red: 0.075, green: 0.056, blue: 0.040), Color(red: 0.115, green: 0.082, blue: 0.056)]
                                            : (effectiveHover
                                                ? [Color(red: 0.175, green: 0.128, blue: 0.090), Color(red: 0.105, green: 0.078, blue: 0.056)]
                                                : [Color(red: 0.115, green: 0.086, blue: 0.062), Color(red: 0.068, green: 0.052, blue: 0.039)]),
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            CNSurfaceTokens.cosmicCopperGlow.opacity(effectivePressed ? 0.16 : (effectiveHover ? 0.28 : 0.14)),
                                            CNSurfaceTokens.cosmicAmberGold.opacity(effectivePressed ? 0.20 : (effectiveHover ? 0.26 : 0.12)),
                                            CNSurfaceTokens.cosmicChampagne.opacity(effectivePressed ? 0.10 : (effectiveHover ? 0.18 : 0.07))
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        }
                    } else if reduceTransparency {
                        Capsule().fill(
                            isDark
                                ? (effectivePressed
                                    ? Color(red: 0.32, green: 0.80, blue: 0.96).cosmicWarm(Color(red: 0.960, green: 0.724, blue: 0.518))
                                    : (effectiveHover ? Color(red: 0.145, green: 0.205, blue: 0.310).cosmicWarm(Color(red: 0.310, green: 0.220, blue: 0.155)) : Color(red: 0.058, green: 0.068, blue: 0.104)))
                                : (effectivePressed
                                    ? Color(red: 0.800, green: 0.915, blue: 0.955)
                                    : (effectiveHover ? Color.white : Color(red: 0.985, green: 0.982, blue: 0.974)))
                        )
                    } else if isDark {
                        ZStack {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: effectivePressed
                                            ? [Color(red: 0.032, green: 0.045, blue: 0.072), Color(red: 0.056, green: 0.088, blue: 0.132)]
                                            : (effectiveHover
                                                ? [Color(red: 0.118, green: 0.156, blue: 0.232).cosmicWarm(Color(red: 0.232, green: 0.166, blue: 0.118)), Color(red: 0.068, green: 0.090, blue: 0.142)]
                                                : [Color(red: 0.068, green: 0.084, blue: 0.124), Color(red: 0.041, green: 0.049, blue: 0.075)]),
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            // Subtle aurora internal sheen amplified on hover, depressed into core glow on press
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            CNSurfaceTokens.auroraEmerald(for: .dark).opacity(effectivePressed ? 0.08 : (effectiveHover ? 0.24 : 0.10)),
                                            CNSurfaceTokens.auroraIce(for: .dark).opacity(effectivePressed ? 0.14 : (effectiveHover ? 0.28 : 0.12)),
                                            CNSurfaceTokens.auroraIndigo(for: .dark).opacity(effectivePressed ? 0.10 : (effectiveHover ? 0.20 : 0.08))
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            if effectivePressed {
                                Capsule()
                                    .fill(Color.black.opacity(0.28))
                            }
                        }
                    } else {
                        ZStack {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: effectivePressed
                                            ? [Color(red: 0.875, green: 0.935, blue: 0.955), Color(red: 0.925, green: 0.962, blue: 0.976)]
                                            : (effectiveHover
                                                ? [Color(red: 0.985, green: 0.998, blue: 1.000), Color(red: 0.898, green: 0.962, blue: 0.984)]
                                                : [Color.white.opacity(0.96), Color(red: 0.965, green: 0.960, blue: 0.949)]),
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            CNSurfaceTokens.auroraEmerald(for: .light).opacity(effectivePressed ? 0.22 : (effectiveHover ? 0.22 : 0.06)),
                                            CNSurfaceTokens.auroraIce(for: .light).opacity(effectivePressed ? 0.24 : (effectiveHover ? 0.24 : 0.065)),
                                            CNSurfaceTokens.auroraIndigo(for: .light).opacity(effectivePressed ? 0.14 : (effectiveHover ? 0.14 : 0.04))
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        }
                    }
                }
                .overlay {
                    if !isEnabled {
                        Capsule()
                            .strokeBorder(disabledSpec.stroke, lineWidth: increasedContrast ? 1.25 : 1.0)
                    } else if isClassic {
                        if increasedContrast {
                            Capsule()
                                .strokeBorder(
                                    isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.32),
                                    lineWidth: 1.4
                                )
                        }
                    } else {
                        let rimWidth: CGFloat = {
                            if increasedContrast {
                                return effectivePressed ? 2.8 : (effectiveHover ? 2.1 : 1.5)
                            }
                            return effectivePressed ? 1.65 : (effectiveHover ? (isDark ? 1.45 : 1.60) : (isDark ? 1.1 : 1.15))
                        }()
                        Capsule()
                            .strokeBorder(
                                isCosmic
                                    ? cnOpticalCosmicRimGradient(
                                        intensity: effectivePressed ? 1.18 : (effectiveHover ? 1.12 : (increasedContrast ? 1.05 : 0.82))
                                    )
                                    : cnOpticalAuroraRimGradient(
                                        for: colorScheme,
                                        intensity: effectivePressed ? 1.25 : (effectiveHover ? (isDark ? 1.18 : 1.32) : (increasedContrast ? 1.1 : 0.88))
                                    ),
                                lineWidth: rimWidth
                            )
                    }
                }
                .shadow(
                    color: (!isEnabled || reduceTransparency || effectivePressed || isClassic)
                        ? .clear
                        : (isCosmic
                            ? CNSurfaceTokens.cosmicAmberGold.opacity(effectiveHover ? 0.28 : 0.12)
                            : (isDark
                                ? CNSurfaceTokens.auroraIce(for: .dark).opacity(effectiveHover ? 0.36 : 0.14)
                                : CNSurfaceTokens.auroraIce(for: .light).opacity(effectiveHover ? 0.30 : 0.10))),
                    radius: effectiveHover ? 14 : 7,
                    y: effectiveHover ? 4.5 : 2.5
                )
                .cnLiquidGlassLens(
                    isCapsule: true,
                    intensity: isEnabled ? (effectiveHover ? 1.15 : 0.90) : 0.0
                )
                .scaleEffect(effectivePressed ? 0.955 : 1.0)
                .contentShape(Capsule())
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.15), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectiveHover
                )
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.16), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectivePressed
                )
                .onHover { hovering in
                    isHovering = isEnabled ? hovering : false
                }
                .onChange(of: isEnabled) { _, enabled in
                    if !enabled { isHovering = false }
                }
        }
    }
}

// MARK: - 2. Secondary Glass ButtonStyle

/// Secondary frosted obsidian / warm porcelain optical button with 1px overhead skylight stroke.
struct CNSecondaryGlassButtonStyle: ButtonStyle {
    var size: CNOpticalButtonSize = .regular
    var visualOverride: CNOpticalVisualOverride = .automatic

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, size: size, visualOverride: visualOverride)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let size: CNOpticalButtonSize
        let visualOverride: CNOpticalVisualOverride

        @Environment(\.cnVisualSkin) private var visualSkin
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
        @Environment(\.colorSchemeContrast) private var envContrast
        @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
        @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
        @State private var isHovering = false

        private var effectiveHover: Bool {
            guard isEnabled else { return false }
            if visualOverride == .hover { return true }
            if visualOverride == .pressed { return false }
            return isHovering
        }

        private var effectivePressed: Bool {
            guard isEnabled else { return false }
            if visualOverride == .pressed { return true }
            return configuration.isPressed
        }

        private func labelForegroundColor(isDark: Bool, disabledSpec: CNOpticalDisabledSpec) -> Color {
            guard isEnabled else { return disabledSpec.ink }
            if visualSkin == .cosmic {
                if effectivePressed {
                    return CNSurfaceTokens.cosmicChampagne
                }
                return CNSurfaceTokens.cosmicPrimaryInk.opacity(effectiveHover ? 1.0 : 0.92)
            }
            if isDark {
                if effectivePressed {
                    return Color(red: 0.72, green: 0.88, blue: 0.98).cosmicWarm(Color(red: 0.980, green: 0.841, blue: 0.720))
                }
                return Color.white.opacity(effectiveHover ? 0.99 : 0.92)
            }
            return Color(red: 0.10, green: 0.11, blue: 0.15).opacity(effectivePressed ? 0.82 : 1.0)
        }

        private func solidBackgroundColor(isDark: Bool) -> Color {
            if isDark {
                if effectivePressed {
                    return Color(red: 0.024, green: 0.028, blue: 0.042)
                }
                return effectiveHover
                    ? Color(red: 0.162, green: 0.180, blue: 0.232).cosmicWarm(Color(red: 0.232, green: 0.191, blue: 0.162))
                    : Color(red: 0.092, green: 0.102, blue: 0.136)
            }
            if effectivePressed {
                return Color(red: 0.865, green: 0.855, blue: 0.838)
            }
            return effectiveHover ? Color.white : Color(red: 0.964, green: 0.958, blue: 0.946)
        }

        private func gradientBackgroundColors(isDark: Bool) -> [Color] {
            if isDark {
                if effectivePressed {
                    return [
                        Color(red: 0.018, green: 0.021, blue: 0.032).opacity(0.98),
                        Color(red: 0.032, green: 0.042, blue: 0.064).opacity(0.98)
                    ]
                }
                if effectiveHover {
                    return [
                        Color(red: 0.152, green: 0.174, blue: 0.232).cosmicWarm(Color(red: 0.232, green: 0.185, blue: 0.152)).opacity(0.96),
                        Color(red: 0.102, green: 0.118, blue: 0.162).opacity(0.96)
                    ]
                }
                return [
                    Color(red: 0.084, green: 0.096, blue: 0.132).opacity(0.86),
                    Color(red: 0.056, green: 0.064, blue: 0.092).opacity(0.90)
                ]
            }
            if effectivePressed {
                return [
                    Color(red: 0.878, green: 0.868, blue: 0.852),
                    Color(red: 0.928, green: 0.920, blue: 0.908)
                ]
            }
            if effectiveHover {
                return [Color.white, Color(red: 0.988, green: 0.984, blue: 0.976)]
            }
            return [
                Color.white.opacity(0.86),
                Color(red: 0.970, green: 0.963, blue: 0.950).opacity(0.82)
            ]
        }

        @ViewBuilder
        private func backgroundLayer(
            isDark: Bool,
            reduceTransparency: Bool,
            disabledSpec: CNOpticalDisabledSpec
        ) -> some View {
            if !isEnabled {
                Capsule().fill(disabledSpec.fill)
            } else if visualSkin == .classic {
                Capsule().fill(
                    isDark
                        ? (effectivePressed
                            ? Color(red: 0.082, green: 0.094, blue: 0.130)
                            : (effectiveHover ? Color(red: 0.145, green: 0.165, blue: 0.220).cosmicWarm(Color(red: 0.220, green: 0.176, blue: 0.145)) : Color(red: 0.102, green: 0.118, blue: 0.165)))
                        : (effectivePressed
                            ? Color(red: 0.910, green: 0.902, blue: 0.882)
                            : (effectiveHover ? Color(red: 0.968, green: 0.962, blue: 0.948) : Color.white))
                )
            } else if reduceTransparency {
                Capsule().fill(solidBackgroundColor(isDark: isDark))
            } else {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: gradientBackgroundColors(isDark: isDark),
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
        }

        private func activeBorderWidth(increasedContrast: Bool) -> CGFloat {
            if increasedContrast {
                return effectivePressed ? 2.5 : (effectiveHover ? 2.0 : 1.35)
            }
            return effectivePressed ? 1.45 : (effectiveHover ? 1.25 : 1.0)
        }

        private func activeBorderColors(isDark: Bool, increasedContrast: Bool) -> [Color] {
            if isDark {
                if effectivePressed {
                    return [
                        Color.white.opacity(increasedContrast ? 0.40 : 0.08),
                        (visualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : CNSurfaceTokens.auroraIce(for: .dark))
                            .opacity(increasedContrast ? 0.90 : 0.56)
                    ]
                }
                let topAlpha: Double = increasedContrast
                    ? (effectiveHover ? 0.62 : 0.38)
                    : (effectiveHover ? 0.42 : 0.21)
                let bottomAlpha: Double = increasedContrast ? 0.24 : (effectiveHover ? 0.16 : 0.06)
                return [Color.white.opacity(topAlpha), Color.white.opacity(bottomAlpha)]
            }

            let topColor: Color
            if increasedContrast {
                topColor = Color.black.opacity(effectivePressed ? 0.56 : (effectiveHover ? 0.44 : 0.30))
            } else {
                let alpha: Double = effectivePressed ? 0.32 : (effectiveHover ? 0.20 : 0.17)
                topColor = Color(red: 0.24, green: 0.22, blue: 0.19).opacity(alpha)
            }
            let bottomAlpha: Double = increasedContrast
                ? (effectivePressed ? 0.48 : 0.34)
                : (effectivePressed ? 0.36 : (effectiveHover ? 0.30 : 0.25))
            let bottomColor = Color(red: 0.24, green: 0.21, blue: 0.18).opacity(bottomAlpha)
            return [topColor, bottomColor]
        }

        @ViewBuilder
        private func overlayLayer(
            isDark: Bool,
            increasedContrast: Bool,
            disabledSpec: CNOpticalDisabledSpec
        ) -> some View {
            if !isEnabled {
                Capsule()
                    .strokeBorder(disabledSpec.stroke, lineWidth: increasedContrast ? 1.25 : 1.0)
            } else if visualSkin == .classic {
                Capsule()
                    .strokeBorder(
                        CNSurfaceTokens.classicBorder(
                            level: .l2Floating,
                            scheme: colorScheme,
                            increasedContrast: increasedContrast
                        ),
                        lineWidth: increasedContrast ? 1.35 : 1.0
                    )
            } else {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: activeBorderColors(isDark: isDark, increasedContrast: increasedContrast),
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: activeBorderWidth(increasedContrast: increasedContrast)
                    )
            }
        }

        private func resolvedShadowColor(isDark: Bool, reduceTransparency: Bool) -> Color {
            guard isEnabled, !reduceTransparency, !effectivePressed, visualSkin != .classic else { return .clear }
            if isDark {
                return Color.black.opacity(effectiveHover ? 0.46 : 0.26)
            }
            return Color(red: 0.30, green: 0.26, blue: 0.20).opacity(effectiveHover ? 0.13 : 0.06)
        }

        var body: some View {
            let isDark = (colorScheme == .dark)
            let reduceTransparency = cnOpticalEffectiveReduceTransparency(
                env: envReduceTransparency,
                surfaceState: surfaceState
            )
            let increasedContrast = cnOpticalEffectiveIncreasedContrast(
                env: envContrast,
                surfaceState: surfaceState
            )
            let disabledSpec = CNOpticalDisabledSpec.resolve(
                scheme: colorScheme,
                increasedContrast: increasedContrast
            )

            configuration.label
                .font(.system(size: size.fontSize, weight: .medium))
                .foregroundStyle(labelForegroundColor(isDark: isDark, disabledSpec: disabledSpec))
                .lineLimit(1)
                .padding(.horizontal, size.horizontalPadding)
                .padding(.vertical, size.verticalPadding)
                .frame(minHeight: size.minHeight)
                .background {
                    backgroundLayer(
                        isDark: isDark,
                        reduceTransparency: reduceTransparency,
                        disabledSpec: disabledSpec
                    )
                }
                .overlay {
                    overlayLayer(
                        isDark: isDark,
                        increasedContrast: increasedContrast,
                        disabledSpec: disabledSpec
                    )
                }
                .shadow(
                    color: resolvedShadowColor(isDark: isDark, reduceTransparency: reduceTransparency),
                    radius: effectiveHover ? 10 : 5,
                    y: effectiveHover ? 3 : 2
                )
                .scaleEffect(effectivePressed ? 0.935 : 1.0)
                .contentShape(Capsule())
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.15), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectiveHover
                )
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.16), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectivePressed
                )
                .onHover { hovering in
                    isHovering = isEnabled ? hovering : false
                }
                .onChange(of: isEnabled) { _, enabled in
                    if !enabled { isHovering = false }
                }
        }
    }
}

// MARK: - 3. Destructive Coral Glass ButtonStyle

/// Restrained coral-red optical glass button for irreversible or secondary destructive actions.
struct CNDestructiveGlassButtonStyle: ButtonStyle {
    var size: CNOpticalButtonSize = .regular
    var visualOverride: CNOpticalVisualOverride = .automatic

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, size: size, visualOverride: visualOverride)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let size: CNOpticalButtonSize
        let visualOverride: CNOpticalVisualOverride

        @Environment(\.cnVisualSkin) private var visualSkin
        @Environment(\.isEnabled) private var isEnabled
            @Environment(\.colorScheme) private var colorScheme
            @Environment(\.accessibilityReduceMotion) private var reduceMotion
            @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
            @Environment(\.colorSchemeContrast) private var envContrast
            @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
            @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
            @State private var isHovering = false

            private var effectiveHover: Bool {
                guard isEnabled else { return false }
                if visualOverride == .hover { return true }
                if visualOverride == .pressed { return false }
                return isHovering
            }

            private var effectivePressed: Bool {
                guard isEnabled else { return false }
                if visualOverride == .pressed { return true }
                return configuration.isPressed
            }

            var body: some View {
                let isDark = (colorScheme == .dark)
                let isClassic = (visualSkin == .classic)
                let coral = CNSurfaceTokens.danger(for: colorScheme)
                let reduceTransparency = cnOpticalEffectiveReduceTransparency(
                    env: envReduceTransparency,
                    surfaceState: surfaceState
                )
                let increasedContrast = cnOpticalEffectiveIncreasedContrast(
                    env: envContrast,
                    surfaceState: surfaceState
                )
                let disabledSpec = CNOpticalDisabledSpec.resolve(
                    scheme: colorScheme,
                    increasedContrast: increasedContrast,
                    destructiveHint: true
                )

                configuration.label
                    .font(.system(size: size.fontSize, weight: .semibold))
                    .foregroundStyle(
                        isEnabled
                            ? (isDark
                                ? (effectivePressed
                                    ? (reduceTransparency || isClassic ? Color.white : Color(red: 1.0, green: 0.92, blue: 0.92))
                                    : Color(red: 1.0, green: 0.86, blue: 0.86))
                                : (effectivePressed ? Color(red: 0.56, green: 0.10, blue: 0.09) : Color(red: 0.72, green: 0.16, blue: 0.14)))
                            : disabledSpec.ink
                    )
                    .lineLimit(1)
                    .padding(.horizontal, size.horizontalPadding)
                    .padding(.vertical, size.verticalPadding)
                    .frame(minHeight: size.minHeight)
                    .background {
                        if !isEnabled {
                            Capsule().fill(disabledSpec.fill)
                        } else if reduceTransparency || isClassic {
                            Capsule().fill(
                                isDark
                                    ? (effectivePressed
                                        ? Color(red: 0.78, green: 0.20, blue: 0.20)
                                        : (effectiveHover ? Color(red: 0.30, green: 0.11, blue: 0.125) : Color(red: 0.18, green: 0.075, blue: 0.088)))
                                    : (effectivePressed
                                        ? Color(red: 0.968, green: 0.858, blue: 0.854)
                                        : (effectiveHover ? Color(red: 0.996, green: 0.914, blue: 0.910) : Color(red: 0.988, green: 0.945, blue: 0.941)))
                            )
                        } else if isDark {
                        ZStack {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: effectivePressed
                                            ? [Color(red: 0.28, green: 0.055, blue: 0.068).opacity(0.98), Color(red: 0.19, green: 0.042, blue: 0.052).opacity(0.98)]
                                            : [Color(red: 0.145, green: 0.062, blue: 0.076).opacity(0.90), Color(red: 0.095, green: 0.043, blue: 0.055).opacity(0.94)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            Capsule()
                                .fill(coral.opacity(effectivePressed ? 0.34 : (effectiveHover ? 0.28 : 0.13)))
                        }
                    } else {
                        ZStack {
                            Capsule()
                                .fill(Color.white.opacity(effectivePressed ? 0.72 : 0.88))
                            Capsule()
                                .fill(coral.opacity(effectivePressed ? 0.24 : (effectiveHover ? 0.17 : 0.095)))
                        }
                    }
                }
                .overlay {
                    if !isEnabled {
                        Capsule()
                            .strokeBorder(disabledSpec.stroke, lineWidth: increasedContrast ? 1.25 : 1.0)
                    } else {
                        let rimWidth: CGFloat = {
                            if increasedContrast {
                                return effectivePressed ? 2.5 : (effectiveHover ? 2.1 : 1.45)
                            }
                            return effectivePressed ? 1.55 : (effectiveHover ? 1.35 : 1.0)
                        }()
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: isDark
                                        ? [
                                            Color(red: 0.99, green: 0.65, blue: 0.65).opacity(increasedContrast ? (effectivePressed ? 0.95 : 0.82) : (effectivePressed ? 0.42 : (effectiveHover ? 0.80 : 0.50))),
                                            coral.opacity(increasedContrast ? (effectivePressed ? 0.78 : 0.52) : (effectivePressed ? 0.58 : (effectiveHover ? 0.44 : 0.22)))
                                        ]
                                        : [
                                            coral.opacity(increasedContrast ? (effectivePressed ? 0.80 : 0.64) : (effectivePressed ? 0.62 : (effectiveHover ? 0.54 : 0.34))),
                                            coral.opacity(increasedContrast ? 0.48 : (effectivePressed ? 0.45 : (effectiveHover ? 0.32 : 0.18)))
                                        ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: rimWidth
                            )
                    }
                }
                .shadow(
                    color: (!isEnabled || reduceTransparency || effectivePressed || isClassic)
                        ? .clear
                        : coral.opacity(isDark ? (effectiveHover ? 0.34 : 0.12) : (effectiveHover ? 0.18 : 0.07)),
                    radius: effectiveHover ? 12 : 6,
                    y: effectiveHover ? 3 : 2
                )
                .scaleEffect(effectivePressed ? 0.955 : 1.0)
                .contentShape(Capsule())
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.15), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectiveHover
                )
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.16), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectivePressed
                )
                .onHover { hovering in
                    isHovering = isEnabled ? hovering : false
                }
                .onChange(of: isEnabled) { _, enabled in
                    if !enabled { isHovering = false }
                }
        }
    }
}

// MARK: - 4. Ghost / Toolbar / Icon Pill ButtonStyle

/// Ghost / toolbar / icon button style guaranteeing >= 28x28pt hit target, crisp optical hover mist,
/// and unified high-readability disabled state.
struct CNGhostPillButtonStyle: ButtonStyle {
    var iconOnly: Bool = false
    var isActive: Bool = false
    var size: CNOpticalButtonSize = .small
    var visualOverride: CNOpticalVisualOverride = .automatic

    func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            iconOnly: iconOnly,
            isActive: isActive,
            size: size,
            visualOverride: visualOverride
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let iconOnly: Bool
        let isActive: Bool
        let size: CNOpticalButtonSize
        let visualOverride: CNOpticalVisualOverride

        @Environment(\.cnVisualSkin) private var visualSkin
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
        @Environment(\.colorSchemeContrast) private var envContrast
        @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
        @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
        @State private var isHovering = false

        private var effectiveHover: Bool {
            guard isEnabled else { return false }
            if visualOverride == .hover || visualOverride == .pressed { return true }
            return isHovering
        }

        private var effectivePressed: Bool {
            guard isEnabled else { return false }
            if visualOverride == .pressed { return true }
            return configuration.isPressed
        }

        var body: some View {
            let isDark = (colorScheme == .dark)
            let reduceTransparency = cnOpticalEffectiveReduceTransparency(
                env: envReduceTransparency,
                surfaceState: surfaceState
            )
            let increasedContrast = cnOpticalEffectiveIncreasedContrast(
                env: envContrast,
                surfaceState: surfaceState
            )
            let disabledSpec = CNOpticalDisabledSpec.resolve(
                scheme: colorScheme,
                increasedContrast: increasedContrast
            )

            let foreground: Color = {
                if !isEnabled {
                    return isDark
                        ? Color.white.opacity(increasedContrast ? 0.46 : 0.38)
                        : disabledSpec.ink
                }
                if isActive {
                    if visualSkin == .cosmic {
                        return CNSurfaceTokens.cosmicAmberGold
                    }
                    return isDark ? CNSurfaceTokens.auroraIce(for: .dark) : CNSurfaceTokens.accent(for: .light)
                }
                if effectiveHover || increasedContrast {
                    return CNSurfaceTokens.primaryInk(for: colorScheme)
                }
                return isDark
                    ? Color.white.opacity(0.84)
                    : CNSurfaceTokens.secondaryInk(for: colorScheme, increasedContrast: increasedContrast)
            }()

            configuration.label
                .font(.system(size: size.fontSize, weight: isActive ? .semibold : .medium))
                .foregroundStyle(foreground)
                .padding(.horizontal, iconOnly ? 0 : max(8, size.horizontalPadding - 3))
                .padding(.vertical, iconOnly ? 0 : max(4, size.verticalPadding - 1))
                .frame(minWidth: 28, minHeight: max(28, size.minHeight))
                .background {
                    if !isEnabled {
                        Capsule().fill(Color.clear)
                    } else if isActive {
                        Capsule().fill(
                            visualSkin == .cosmic
                                ? CNSurfaceTokens.cosmicAmberGold.opacity(reduceTransparency ? 0.24 : 0.14)
                                : (isDark
                                    ? CNSurfaceTokens.auroraIce(for: .dark).opacity(reduceTransparency ? 0.24 : 0.15)
                                    : CNSurfaceTokens.accent(for: .light).opacity(reduceTransparency ? 0.18 : 0.11))
                        )
                    } else if effectiveHover {
                        Capsule().fill(
                            isDark
                                ? Color.white.opacity(reduceTransparency ? 0.15 : 0.095)
                                : Color(red: 0.16, green: 0.15, blue: 0.13).opacity(reduceTransparency ? 0.11 : 0.07)
                        )
                    } else if increasedContrast {
                        Capsule().fill(
                            isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.04)
                        )
                    } else {
                        Capsule().fill(
                            isDark ? Color.white.opacity(0.035) : Color.black.opacity(0.025)
                        )
                    }
                }
                .overlay {
                    if !isEnabled {
                        if increasedContrast {
                            Capsule()
                                .strokeBorder(
                                    disabledSpec.stroke.opacity(0.85),
                                    style: StrokeStyle(lineWidth: 1.1, dash: [4, 3])
                                )
                        }
                    } else if isActive {
                        Capsule().strokeBorder(
                            visualSkin == .classic
                                ? LinearGradient(
                                    colors: [CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                : (visualSkin == .cosmic
                                    ? cnOpticalCosmicRimGradient(intensity: 0.78)
                                    : cnOpticalAuroraRimGradient(for: colorScheme, intensity: 0.78)),
                            lineWidth: increasedContrast ? 1.5 : 1.0
                        )
                    } else if effectiveHover || increasedContrast {
                        Capsule().strokeBorder(
                            isDark
                                ? Color.white.opacity(increasedContrast ? (effectiveHover ? 0.56 : 0.36) : 0.16)
                                : Color.black.opacity(increasedContrast ? (effectiveHover ? 0.44 : 0.28) : 0.12),
                            lineWidth: increasedContrast ? 1.35 : 0.85
                        )
                    }
                }
                .scaleEffect(effectivePressed ? 0.96 : 1.0)
                .contentShape(Capsule())
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.14), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectiveHover
                )
                .animation(
                    cnOpticalAnimation(.easeOut(duration: 0.15), gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion),
                    value: effectivePressed
                )
                .onHover { hovering in
                    isHovering = isEnabled ? hovering : false
                }
                .onChange(of: isEnabled) { _, enabled in
                    if !enabled { isHovering = false }
                }
        }
    }
}

// MARK: - 5. Aurora Segmented Control & Filter Tag Pill

struct CNAuroraSegmentItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var symbol: String? = nil
    var badgeCount: Int? = nil
    var isAlert: Bool = false
    var isVerbatim: Bool = false
}

/// Unified optical segmented control replacing legacy system-gray `.pickerStyle(.segmented)`.
struct CNAuroraSegmentedControl<ID: Hashable>: View {
    let items: [CNAuroraSegmentItem<ID>]
    @Binding var selection: ID
    var compact: Bool = false
    var fillWidth: Bool = false
    var scrollsHorizontally: Bool = true

    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
    @State private var hoveredID: ID?

    init(
        items: [CNAuroraSegmentItem<ID>],
        selection: Binding<ID>,
        compact: Bool = false,
        fillWidth: Bool = false,
        scrollsHorizontally: Bool = true
    ) {
        self.items = items
        self._selection = selection
        self.compact = compact
        self.fillWidth = fillWidth
        self.scrollsHorizontally = scrollsHorizontally
    }

    init(
        options: [ID],
        selection: Binding<ID>,
        compact: Bool = false,
        fillWidth: Bool = false,
        scrollsHorizontally: Bool = true,
        title: (ID) -> String
    ) {
        self.items = options.map { CNAuroraSegmentItem(id: $0, title: title($0), isVerbatim: true) }
        self._selection = selection
        self.compact = compact
        self.fillWidth = fillWidth
        self.scrollsHorizontally = scrollsHorizontally
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        let reduceTransparency = cnOpticalEffectiveReduceTransparency(
            env: envReduceTransparency,
            surfaceState: surfaceState
        )
        let increasedContrast = cnOpticalEffectiveIncreasedContrast(
            env: envContrast,
            surfaceState: surfaceState
        )

        let stack = HStack(spacing: 3) {
            ForEach(items) { item in
                let isSelected = selection == item.id
                let isHover = hoveredID == item.id && isEnabled && !isSelected

                Button {
                    guard isEnabled else { return }
                    let anim = cnOpticalAnimation(CNMotion.snap, gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion)
                    if let anim {
                        withAnimation(anim) { selection = item.id }
                    } else {
                        selection = item.id
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let symbol = item.symbol {
                            Image(systemName: symbol)
                                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                        }
                        Group {
                            if item.isVerbatim {
                                Text(verbatim: item.title)
                            } else {
                                Text(CNL10n.string(item.title))
                            }
                        }
                        .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)

                        if let count = item.badgeCount {
                            Text(verbatim: "\(count)")
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(
                                    item.isAlert && count > 0
                                        ? CNTheme.warning
                                        : (isSelected
                                            ? (visualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : CNSurfaceTokens.accent(for: colorScheme))
                                            : CNSurfaceTokens.secondaryInk(for: colorScheme, increasedContrast: increasedContrast))
                                )
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(
                                    (item.isAlert && count > 0)
                                        ? CNTheme.warning.opacity(0.14)
                                        : (isDark ? Color.white.opacity(isSelected ? 0.10 : 0.05) : Color.black.opacity(isSelected ? 0.07 : 0.04)),
                                    in: Capsule()
                                )
                        }
                    }
                    .foregroundStyle(
                        !isEnabled
                            ? CNOpticalDisabledSpec.resolve(scheme: colorScheme, increasedContrast: increasedContrast).ink
                            : (isSelected
                                ? CNSurfaceTokens.primaryInk(for: colorScheme)
                                : (isHover
                                    ? CNSurfaceTokens.primaryInk(for: colorScheme).opacity(0.88)
                                    : CNSurfaceTokens.secondaryInk(for: colorScheme, increasedContrast: increasedContrast)))
                    )
                    .padding(.horizontal, compact ? 10 : 12)
                    .padding(.vertical, compact ? 4.5 : 5.5)
                    .frame(minHeight: 28)
                    .frame(maxWidth: fillWidth ? .infinity : nil)
                    .background {
                        if isSelected {
                            if visualSkin == .classic {
                                Capsule().fill(
                                    isDark
                                        ? Color(red: 0.133, green: 0.153, blue: 0.212).cosmicWarm(Color(red: 0.212, green: 0.166, blue: 0.133))
                                        : Color.white
                                )
                                .shadow(
                                    color: isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.06),
                                    radius: 3,
                                    y: 1
                                )
                            } else if reduceTransparency {
                                Capsule().fill(
                                    isDark
                                        ? Color(red: 0.135, green: 0.155, blue: 0.215).cosmicWarm(Color(red: 0.215, green: 0.168, blue: 0.135))
                                        : Color.white
                                )
                            } else if visualSkin == .cosmic {
                                ZStack {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    Color(red: 0.125, green: 0.095, blue: 0.070),
                                                    Color(red: 0.075, green: 0.056, blue: 0.042)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    CNSurfaceTokens.cosmicCopperGlow.opacity(0.18),
                                                    CNSurfaceTokens.cosmicAmberGold.opacity(0.16),
                                                    CNSurfaceTokens.cosmicChampagne.opacity(0.10)
                                                ],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                }
                                .shadow(color: Color.black.opacity(0.42), radius: 5, y: 2)
                            } else if isDark {
                                ZStack {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    Color(red: 0.102, green: 0.120, blue: 0.172),
                                                    Color(red: 0.068, green: 0.080, blue: 0.118)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.12),
                                                    CNSurfaceTokens.auroraIce(for: .dark).opacity(0.14),
                                                    CNSurfaceTokens.auroraIndigo(for: .dark).opacity(0.10)
                                                ],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                }
                                .shadow(color: Color.black.opacity(0.38), radius: 5, y: 2)
                            } else {
                                ZStack {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.white, Color(red: 0.980, green: 0.976, blue: 0.968)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    CNSurfaceTokens.auroraEmerald(for: .light).opacity(0.06),
                                                    CNSurfaceTokens.auroraIce(for: .light).opacity(0.075),
                                                    CNSurfaceTokens.auroraIndigo(for: .light).opacity(0.05)
                                                ],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                }
                                .shadow(color: Color(red: 0.28, green: 0.25, blue: 0.21).opacity(0.10), radius: 5, y: 2)
                            }
                        } else if isHover {
                            Capsule().fill(
                                isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)
                            )
                        }
                    }
                    .overlay {
                        if isSelected {
                            if visualSkin == .classic {
                                Capsule()
                                    .strokeBorder(
                                        isEnabled
                                            ? CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: colorScheme, increasedContrast: increasedContrast)
                                            : CNOpticalDisabledSpec.resolve(scheme: colorScheme, increasedContrast: increasedContrast).stroke,
                                        lineWidth: increasedContrast ? 1.35 : 1.0
                                    )
                            } else {
                                Capsule()
                                    .strokeBorder(
                                        isEnabled
                                            ? (visualSkin == .cosmic
                                                ? cnOpticalCosmicRimGradient(intensity: increasedContrast ? 1.0 : 0.78)
                                                : cnOpticalAuroraRimGradient(for: colorScheme, intensity: increasedContrast ? 1.05 : 0.78))
                                            : LinearGradient(
                                                colors: [CNOpticalDisabledSpec.resolve(scheme: colorScheme, increasedContrast: increasedContrast).stroke],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            ),
                                        lineWidth: increasedContrast ? 1.35 : 1.0
                                    )
                            }
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID)
                }
                .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3.5)
        .background {
            Capsule()
                .fill(
                    visualSkin == .classic
                        ? CNSurfaceTokens.classicInnerBlockFill(for: colorScheme)
                        : (visualSkin == .cosmic
                            ? CNSurfaceTokens.cosmicObsidianGlass.opacity(reduceTransparency ? 1.0 : 0.88)
                            : (isDark
                                ? Color(red: 0.045, green: 0.052, blue: 0.076).opacity(reduceTransparency ? 1.0 : 0.90)
                                : Color(red: 0.916, green: 0.906, blue: 0.886).opacity(reduceTransparency ? 1.0 : 0.86)))
                )
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    visualSkin == .classic
                        ? CNSurfaceTokens.classicInnerBlockBorder(for: colorScheme, increasedContrast: increasedContrast)
                        : (isDark
                            ? Color.white.opacity(increasedContrast ? 0.26 : 0.09)
                            : Color(red: 0.30, green: 0.27, blue: 0.22).opacity(increasedContrast ? 0.28 : 0.11)),
                    lineWidth: increasedContrast ? 1.2 : 0.85
                )
        }

        Group {
            if fillWidth || !scrollsHorizontally {
                stack
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    stack
                }
            }
        }
        .onMoveCommand { direction in
            guard isEnabled,
                  let currentIndex = items.firstIndex(where: { $0.id == selection }),
                  !items.isEmpty else { return }
            let nextIndex: Int?
            switch direction {
            case .left:
                nextIndex = max(0, currentIndex - 1)
            case .right:
                nextIndex = min(items.count - 1, currentIndex + 1)
            default:
                nextIndex = nil
            }
            if let nextIndex, nextIndex != currentIndex {
                let targetID = items[nextIndex].id
                let anim = cnOpticalAnimation(CNMotion.snap, gate: gate, surfaceState: surfaceState, reduceMotion: reduceMotion)
                if let anim {
                    withAnimation(anim) { selection = targetID }
                } else {
                    selection = targetID
                }
            }
        }
    }
}

/// Interactive filter tag pill with aurora selected state & >= 28pt height.
struct CNFilterTagPill: View {
    let title: String
    var symbol: String? = nil
    var count: Int? = nil
    var isSelected: Bool
    var isVerbatim: Bool = false
    let action: () -> Void

    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
    @State private var isHovering = false

    var body: some View {
        let isDark = (colorScheme == .dark)
        let reduceTransparency = cnOpticalEffectiveReduceTransparency(
            env: envReduceTransparency,
            surfaceState: surfaceState
        )
        let increasedContrast = cnOpticalEffectiveIncreasedContrast(
            env: envContrast,
            surfaceState: surfaceState
        )
        let disabledSpec = CNOpticalDisabledSpec.resolve(scheme: colorScheme, increasedContrast: increasedContrast)

        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Group {
                    if isVerbatim {
                        Text(verbatim: title)
                    } else {
                        Text(CNL10n.string(title))
                    }
                }
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .lineLimit(1)
                if let count {
                    Text(verbatim: "\(count)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isSelected ? (visualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : CNSurfaceTokens.accent(for: colorScheme)) : CNSurfaceTokens.secondaryInk(for: colorScheme))
                }
            }
            .foregroundStyle(
                !isEnabled
                    ? disabledSpec.ink
                    : (isSelected
                        ? CNSurfaceTokens.primaryInk(for: colorScheme)
                        : CNSurfaceTokens.secondaryInk(for: colorScheme, increasedContrast: increasedContrast))
            )
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .frame(minHeight: 28)
            .background {
                if !isEnabled {
                    Capsule().fill(disabledSpec.fill)
                } else if isSelected {
                    Capsule().fill(
                        visualSkin == .cosmic
                            ? CNSurfaceTokens.cosmicAmberGold.opacity(reduceTransparency ? 0.22 : 0.14)
                            : (isDark
                                ? CNSurfaceTokens.auroraIce(for: .dark).opacity(reduceTransparency ? 0.22 : 0.14)
                                : CNSurfaceTokens.accent(for: .light).opacity(reduceTransparency ? 0.16 : 0.10))
                    )
                } else {
                    Capsule().fill(
                        isDark
                            ? Color.white.opacity(isHovering ? 0.08 : 0.04)
                            : Color(red: 0.22, green: 0.20, blue: 0.18).opacity(isHovering ? 0.075 : 0.042)
                    )
                }
            }
            .overlay {
                if !isEnabled {
                    Capsule().strokeBorder(disabledSpec.stroke, lineWidth: 1.0)
                } else if isSelected {
                    Capsule().strokeBorder(
                        visualSkin == .classic
                            ? LinearGradient(
                                colors: [CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            : (visualSkin == .cosmic
                                ? cnOpticalCosmicRimGradient(intensity: 0.85)
                                : cnOpticalAuroraRimGradient(for: colorScheme, intensity: 0.85)),
                        lineWidth: increasedContrast ? 1.35 : 1.0
                    )
                } else {
                    Capsule().strokeBorder(
                        isDark
                            ? Color.white.opacity(increasedContrast ? 0.26 : (isHovering ? 0.16 : 0.09))
                            : Color.black.opacity(increasedContrast ? 0.24 : (isHovering ? 0.14 : 0.08)),
                        lineWidth: increasedContrast ? 1.2 : 0.85
                    )
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = isEnabled ? $0 : false }
        .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Flat Inner Block & Hairline Divider (Eliminates L1-inside-L1 nested cages)

struct CNOpticalInnerBlockModifier: ViewModifier {
    var cornerRadius: CGFloat = CNSurfaceTokens.innerBlockRadius
    var padding: CGFloat? = nil
    var tint: Color? = nil

    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    func body(content: Content) -> some View {
        let isDark = (colorScheme == .dark)
        let isClassic = (visualSkin == .classic)
        let increasedContrast = cnOpticalEffectiveIncreasedContrast(env: envContrast, surfaceState: surfaceState)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        let padded = Group {
            if let padding {
                content.padding(padding)
            } else {
                content
            }
        }

        padded
            .background {
                if let tint {
                    shape.fill(tint.opacity(isDark ? (increasedContrast ? 0.18 : 0.10) : (increasedContrast ? 0.14 : 0.08)))
                } else if isClassic {
                    shape.fill(CNSurfaceTokens.classicInnerBlockFill(for: colorScheme))
                } else {
                    shape.fill(
                        isDark
                            ? Color.white.opacity(increasedContrast ? 0.065 : 0.032)
                            : Color(red: 0.22, green: 0.20, blue: 0.18).opacity(increasedContrast ? 0.07 : 0.034)
                    )
                }
            }
            .overlay {
                if isClassic {
                    shape.strokeBorder(
                        tint?.opacity(increasedContrast ? 0.45 : 0.28)
                            ?? CNSurfaceTokens.classicInnerBlockBorder(for: colorScheme, increasedContrast: increasedContrast),
                        lineWidth: 1.0
                    )
                } else if increasedContrast {
                    shape.strokeBorder(
                        (tint ?? (isDark ? Color.white : Color.black)).opacity(0.28),
                        lineWidth: 1.0
                    )
                }
            }
    }
}

struct CNOpticalDivider: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    var body: some View {
        let increasedContrast = cnOpticalEffectiveIncreasedContrast(env: envContrast, surfaceState: surfaceState)
        Rectangle()
            .fill(
                colorScheme == .dark
                    ? Color.white.opacity(increasedContrast ? 0.18 : 0.06)
                    : Color.black.opacity(increasedContrast ? 0.18 : 0.06)
            )
            .frame(height: 1)
    }
}

/// Custom optical glass stepper replacing raw macOS gray Stepper rectangles.
struct CNOpticalStepper: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let displayText: String

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    var body: some View {
        let isDark = (colorScheme == .dark)
        let increasedContrast = cnOpticalEffectiveIncreasedContrast(env: envContrast, surfaceState: surfaceState)
        HStack(spacing: 2) {
            Button {
                if value > range.lowerBound { value -= 1 }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .cnGhostPillButton(iconOnly: true, size: .mini)
            .disabled(!isEnabled || value <= range.lowerBound)
            .accessibilityLabel(CNL10n.string(label))

            Text(verbatim: displayText)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isEnabled ? CNSurfaceTokens.accent(for: colorScheme) : CNSurfaceTokens.secondaryInk(for: colorScheme))
                .padding(.horizontal, 6)
                .frame(minWidth: 44)

            Button {
                if value < range.upperBound { value += 1 }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .cnGhostPillButton(iconOnly: true, size: .mini)
            .disabled(!isEnabled || value >= range.upperBound)
            .accessibilityLabel(CNL10n.string(label))
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 2)
        .background(
            Capsule().fill(
                isDark
                    ? Color(red: 0.045, green: 0.052, blue: 0.076).opacity(0.90)
                    : Color(red: 0.916, green: 0.906, blue: 0.886).opacity(0.86)
            )
        )
        .overlay(
            Capsule().strokeBorder(
                isDark
                    ? Color.white.opacity(increasedContrast ? 0.28 : 0.11)
                    : Color.black.opacity(increasedContrast ? 0.28 : 0.12),
                lineWidth: increasedContrast ? 1.2 : 0.85
            )
        )
    }
}

// MARK: - View Convenience Extensions

extension View {
    func cnPrimaryAuroraButton(
        size: CNOpticalButtonSize = .regular,
        visualOverride: CNOpticalVisualOverride = .automatic
    ) -> some View {
        buttonStyle(CNPrimaryAuroraButtonStyle(size: size, visualOverride: visualOverride))
    }

    func cnSecondaryGlassButton(
        size: CNOpticalButtonSize = .regular,
        visualOverride: CNOpticalVisualOverride = .automatic
    ) -> some View {
        buttonStyle(CNSecondaryGlassButtonStyle(size: size, visualOverride: visualOverride))
    }

    func cnDestructiveGlassButton(
        size: CNOpticalButtonSize = .regular,
        visualOverride: CNOpticalVisualOverride = .automatic
    ) -> some View {
        buttonStyle(CNDestructiveGlassButtonStyle(size: size, visualOverride: visualOverride))
    }

    func cnGhostPillButton(
        iconOnly: Bool = false,
        isActive: Bool = false,
        size: CNOpticalButtonSize = .small,
        visualOverride: CNOpticalVisualOverride = .automatic
    ) -> some View {
        buttonStyle(
            CNGhostPillButtonStyle(
                iconOnly: iconOnly,
                isActive: isActive,
                size: size,
                visualOverride: visualOverride
            )
        )
    }

    func cnOpticalInnerBlock(
        cornerRadius: CGFloat = CNSurfaceTokens.innerBlockRadius,
        padding: CGFloat? = nil,
        tint: Color? = nil
    ) -> some View {
        modifier(CNOpticalInnerBlockModifier(cornerRadius: cornerRadius, padding: padding, tint: tint))
    }
}

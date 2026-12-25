import AppKit
import SwiftUI

/// Orthogonal visual skin architecture (`CNVisualSkin` × `AppAppearancePreference`).
/// - `.classic`: Crisp flat high-contrast solid surfaces, zero Metal / 0.00 FPS, default for all free users.
/// - `.aurora`: Obsidian Night Aurora / Warm Porcelain optical glass + lazy native Metal `HealthCore` (Pro / try-on).
public enum CNVisualSkin: String, Codable, CaseIterable, Sendable, Identifiable {
    case classic
    case aurora

    public var id: String { rawValue }
}

private struct CNVisualSkinEnvironmentKey: EnvironmentKey {
    static let defaultValue: CNVisualSkin = .classic
}

extension EnvironmentValues {
    var cnVisualSkin: CNVisualSkin {
        get { self[CNVisualSkinEnvironmentKey.self] }
        set { self[CNVisualSkinEnvironmentKey.self] = newValue }
    }
}

/// CleanNest v0.21.0 dual-skin surface system three-layer Z-axis token catalog (L0 / L1 / L2).
/// Supports orthogonal `CNVisualSkin` (`.classic` high-contrast flat vs `.aurora` optical glass)
/// across Light, Dark, and System appearance modes.
enum CNSurfaceLevel {
    case l0Scene
    case l1Stage
    case l2Floating
}

enum CNSurfaceTokens {
    // MARK: - Radii (nested radius: inner = outer - padding)
    static let stageRadius: CGFloat = 24
    static let cardRadius: CGFloat = 16
    static let innerBlockRadius: CGFloat = 10

    static func nestedRadius(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(6, outer - padding)
    }

    // MARK: - Obsidian Night Aurora Multi-Spectral Optical Palette
    static func auroraEmerald(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.176, green: 0.831, blue: 0.749) // #2DD4BF Emerald Aurora Teal
            : Color(red: 0.149, green: 0.561, blue: 0.533) // #268F88 Celadon Glaze
    }

    static func auroraIce(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.220, green: 0.741, blue: 0.973) // #38BDF8 Ice Aurora Blue
            : Color(red: 0.180, green: 0.541, blue: 0.788) // #2E8AC9 Clear Sky Glaze
    }

    static func auroraIndigo(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.506, green: 0.549, blue: 0.973) // #818CF8 Nebula Indigo
            : Color(red: 0.451, green: 0.431, blue: 0.824) // #736ED2 Soft Pearl Indigo
    }

    static func auroraViolet(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.655, green: 0.545, blue: 0.980) // #A78BFA Nebula Violet
            : Color(red: 0.557, green: 0.478, blue: 0.839) // #8E7AD6 Pearl Lavender
    }

    static func auroraRose(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.957, green: 0.447, blue: 0.714) // #F472B6 Twilight Rose Glint
            : Color(red: 0.784, green: 0.447, blue: 0.604) // #C8729A Warm Pearl Rose
    }

    static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.376, green: 0.788, blue: 0.980) // #60C9FA Luminous Aurora Cyan-Blue
            : Color(red: 0.165, green: 0.545, blue: 0.667) // #2A8BAA Deep Celadon Blue
    }

    static func scanHighlight(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.569, green: 0.933, blue: 0.953) // #91EEF3 Crystal Aurora Mint-Cyan
            : Color(red: 0.231, green: 0.690, blue: 0.898) // #3BB0E5 Clear Sky Highlight
    }

    static func auroraStops(for scheme: ColorScheme) -> [Color] {
        [
            auroraEmerald(for: scheme),
            auroraIce(for: scheme),
            auroraIndigo(for: scheme),
            auroraViolet(for: scheme)
        ]
    }

    static func auroraFullStops(for scheme: ColorScheme) -> [Color] {
        [
            auroraEmerald(for: scheme),
            auroraIce(for: scheme),
            auroraIndigo(for: scheme),
            auroraViolet(for: scheme),
            auroraRose(for: scheme).opacity(scheme == .dark ? 0.85 : 0.72)
        ]
    }

    static func scanGradient(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [
                auroraEmerald(for: scheme),
                auroraIce(for: scheme),
                auroraIndigo(for: scheme)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    static func auroraChartLineGradient(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [
                auroraEmerald(for: scheme),
                auroraIce(for: scheme),
                auroraIndigo(for: scheme),
                auroraViolet(for: scheme)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    static func danger(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.973, green: 0.443, blue: 0.443) // #F87171
            : Color(red: 0.780, green: 0.220, blue: 0.196) // #C73832
    }

    // MARK: - Classic Skin High-Contrast Flat Tokens (Zero Purple H ∈ [260°, 310°])
    static func classicCanvas(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0431, green: 0.0510, blue: 0.0706) // #0B0D12 Graphite Black
            : Color(red: 0.9725, green: 0.9647, blue: 0.9451) // #F8F6F1 Warm Paper White
    }

    static func classicSurfaceFill(level: CNSurfaceLevel, scheme: ColorScheme) -> Color {
        switch (level, scheme) {
        case (.l2Floating, .dark):
            return Color(red: 0.1020, green: 0.1176, blue: 0.1647) // #1A1E2A
        case (.l2Floating, .light):
            return Color.white // #FFFFFF
        case (.l1Stage, .dark):
            return Color(red: 0.0784, green: 0.0902, blue: 0.1255) // #141720
        case (.l1Stage, .light):
            return Color.white // #FFFFFF
        case (.l0Scene, _):
            return classicCanvas(for: scheme)
        @unknown default:
            return Color(red: 0.0784, green: 0.0902, blue: 0.1255)
        }
    }

    static func classicBorder(
        level: CNSurfaceLevel,
        scheme: ColorScheme,
        increasedContrast: Bool = false
    ) -> Color {
        if increasedContrast {
            return scheme == .dark
                ? Color.white.opacity(level == .l2Floating ? 0.42 : 0.34)
                : Color.black.opacity(level == .l2Floating ? 0.34 : 0.28)
        }
        switch (level, scheme) {
        case (.l2Floating, .dark):
            return Color(red: 0.1804, green: 0.2039, blue: 0.2745) // #2E3446
        case (.l2Floating, .light):
            return Color(red: 0.8471, green: 0.8314, blue: 0.7922) // #D8D4CA
        case (_, .dark):
            return Color(red: 0.1451, green: 0.1647, blue: 0.2196) // #252A38
        case (_, .light):
            return Color(red: 0.8863, green: 0.8745, blue: 0.8431) // #E2DFD7
        @unknown default:
            return Color(red: 0.1451, green: 0.1647, blue: 0.2196)
        }
    }

    static func classicInnerBlockFill(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0588, green: 0.0667, blue: 0.0941) // #0F1118
            : Color(red: 0.9569, green: 0.9490, blue: 0.9294) // #F4F2ED
    }

    static func classicInnerBlockBorder(for scheme: ColorScheme, increasedContrast: Bool = false) -> Color {
        if increasedContrast {
            return scheme == .dark ? Color.white.opacity(0.30) : Color.black.opacity(0.26)
        }
        return scheme == .dark
            ? Color(red: 0.1255, green: 0.1412, blue: 0.1961) // #202432
            : Color(red: 0.9020, green: 0.8902, blue: 0.8627) // #E6E3DC
    }

    static func classicPrimaryAccent(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0549, green: 0.6471, blue: 0.9137) // #0EA5E9 Crisp Cyan-Blue
            : Color(red: 0.0078, green: 0.5176, blue: 0.7804) // #0284C7 Deep Professional Blue
    }

    static func classicPrimaryAccentHover(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.2196, green: 0.7412, blue: 0.9725) // #38BDF8
            : Color(red: 0.0118, green: 0.4118, blue: 0.6314) // #0369A1
    }

    static func classicPrimaryAccentPressed(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0078, green: 0.5176, blue: 0.7804) // #0284C7
            : Color(red: 0.0275, green: 0.3490, blue: 0.5216) // #075985
    }

    static func classicSoftShadow(level: CNSurfaceLevel, scheme: ColorScheme) -> ShadowSpec {
        switch (level, scheme) {
        case (.l2Floating, .dark):
            return ShadowSpec(color: Color.black.opacity(0.42), radius: 12, y: 6)
        case (.l2Floating, .light):
            return ShadowSpec(color: Color.black.opacity(0.08), radius: 10, y: 4)
        case (.l1Stage, .dark):
            return ShadowSpec(color: Color.black.opacity(0.26), radius: 6, y: 2)
        case (.l1Stage, .light):
            return ShadowSpec(color: Color(red: 0.25, green: 0.22, blue: 0.18).opacity(0.05), radius: 5, y: 2)
        case (.l0Scene, _):
            return ShadowSpec(color: .clear, radius: 0, y: 0)
        @unknown default:
            return ShadowSpec(color: .clear, radius: 0, y: 0)
        }
    }

    static func resolvedSceneBase(for scheme: ColorScheme, skin: CNVisualSkin) -> Color {
        skin == .classic ? classicCanvas(for: scheme) : sceneBase(for: scheme)
    }

    // MARK: - L0 Scene Backdrop Colors (Pure Obsidian #06070B/#08090D & Warm Porcelain #F8F6F1)
    static func sceneBase(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0235, green: 0.0275, blue: 0.0431) // #06070B Pure Obsidian
            : Color(red: 0.9725, green: 0.9647, blue: 0.9451) // #F8F6F1 Warm Porcelain White
    }

    static func sceneRadialLift(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0314, green: 0.0353, blue: 0.0510) // #08090D Deep Obsidian Zenith
            : Color(red: 0.9922, green: 0.9882, blue: 0.9765) // #FDFCF9 Porcelain Glow
    }

    static func dotColor(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.024)
            : Color(red: 0.353, green: 0.290, blue: 0.188).opacity(0.036)
    }

    // MARK: - 1px Overhead-Skylight Optical Glass Stroke (Supports Increase Contrast)
    static func glassStroke(
        level: CNSurfaceLevel,
        scheme: ColorScheme,
        increasedContrast: Bool = false
    ) -> LinearGradient {
        if increasedContrast {
            switch scheme {
            case .dark:
                return glassStroke(
                    top: Color.white.opacity(level == .l2Floating ? 0.44 : 0.36),
                    bottom: Color.white.opacity(level == .l2Floating ? 0.22 : 0.16)
                )
            default:
                return glassStroke(
                    top: Color.black.opacity(level == .l2Floating ? 0.34 : 0.28),
                    bottom: Color.black.opacity(level == .l2Floating ? 0.24 : 0.20)
                )
            }
        }
        switch (level, scheme) {
        case (.l2Floating, .dark):
            return glassStroke(top: Color.white.opacity(0.17), bottom: Color.white.opacity(0.045))
        case (.l2Floating, .light):
            return glassStroke(top: Color.white.opacity(0.96), bottom: Color.black.opacity(0.08))
        case (_, .dark):
            return glassStroke(top: Color.white.opacity(0.13), bottom: Color.white.opacity(0.035))
        case (_, .light):
            return glassStroke(top: Color.white.opacity(0.92), bottom: Color.black.opacity(0.06))
        @unknown default:
            return glassStroke(top: Color.white.opacity(0.13), bottom: Color.white.opacity(0.035))
        }
    }

    static func glassStroke(top: Color, bottom: Color) -> LinearGradient {
        LinearGradient(
            colors: [top, bottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Lift Shadow
    struct ShadowSpec {
        let color: Color
        let radius: CGFloat
        let y: CGFloat
    }

    static func liftShadow(level: CNSurfaceLevel, scheme: ColorScheme) -> ShadowSpec {
        switch (level, scheme) {
        case (.l2Floating, .dark):
            return ShadowSpec(color: Color.black.opacity(0.68), radius: 24, y: 14)
        case (.l2Floating, .light):
            return ShadowSpec(
                color: Color(red: 0.353, green: 0.290, blue: 0.188).opacity(0.09),
                radius: 20,
                y: 12
            )
        case (.l1Stage, .dark):
            return ShadowSpec(color: Color.black.opacity(0.56), radius: 20, y: 12)
        case (.l1Stage, .light):
            return ShadowSpec(
                color: Color(red: 0.353, green: 0.290, blue: 0.188).opacity(0.07),
                radius: 16,
                y: 10
            )
        case (.l0Scene, _):
            return ShadowSpec(color: .clear, radius: 0, y: 0)
        @unknown default:
            return ShadowSpec(color: Color.black.opacity(0.50), radius: 18, y: 10)
        }
    }

    // MARK: - Typography Scale (~5:1 hero vs micro-label ratio)
    static let heroMetricFont = Font.system(size: 64, weight: .semibold, design: .rounded)
    static let secondaryMetricFont = Font.system(size: 22, weight: .medium, design: .rounded)
    static let microLabelFont = Font.system(size: 10, weight: .semibold, design: .monospaced)

    static func microLabelColor(for scheme: ColorScheme, increasedContrast: Bool = false) -> Color {
        if increasedContrast {
            return scheme == .dark
                ? Color.white.opacity(0.76)
                : Color(red: 0.10, green: 0.11, blue: 0.14).opacity(0.78)
        }
        return scheme == .dark
            ? Color.white.opacity(0.48)
            : Color(red: 0.15, green: 0.16, blue: 0.19).opacity(0.52)
    }

    static func primaryInk(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.96, green: 0.97, blue: 0.99)
            : Color(red: 0.09, green: 0.10, blue: 0.13)
    }

    static func secondaryInk(for scheme: ColorScheme, increasedContrast: Bool = false) -> Color {
        if increasedContrast {
            return scheme == .dark
                ? Color.white.opacity(0.84)
                : Color(red: 0.12, green: 0.13, blue: 0.16).opacity(0.84)
        }
        return scheme == .dark
            ? Color.white.opacity(0.64)
            : Color(red: 0.18, green: 0.19, blue: 0.22).opacity(0.66)
    }
}

/// Reusable L1/L2 obsidian/porcelain glass surface container with overhead 1px optical stroke,
/// elevation shadow, and full Reduce Transparency + Increase Contrast accessibility support.
struct CNGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envColorSchemeContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    let level: CNSurfaceLevel
    let shape: S
    var showsStroke: Bool = true
    var showsShadow: Bool = true

    private var reduceTransparency: Bool {
        surfaceState?.syntheticReduceTransparency ?? envReduceTransparency
    }

    private var increasedContrast: Bool {
        if let override = surfaceState?.syntheticIncreaseContrast {
            return override
        }
        return envColorSchemeContrast == .increased
    }

    func body(content: Content) -> some View {
        if visualSkin == .classic {
            let shadow = CNSurfaceTokens.classicSoftShadow(level: level, scheme: colorScheme)
            content
                .background {
                    shape
                        .fill(CNSurfaceTokens.classicSurfaceFill(level: level, scheme: colorScheme))
                        .shadow(
                            color: showsShadow && !reduceTransparency ? shadow.color : .clear,
                            radius: shadow.radius,
                            x: 0,
                            y: shadow.y
                        )
                }
                .overlay {
                    if showsStroke {
                        shape
                            .strokeBorder(
                                CNSurfaceTokens.classicBorder(
                                    level: level,
                                    scheme: colorScheme,
                                    increasedContrast: increasedContrast
                                ),
                                lineWidth: increasedContrast ? 1.4 : 1.0
                            )
                    }
                }
        } else {
            let shadow = CNSurfaceTokens.liftShadow(level: level, scheme: colorScheme)
            content
                .background {
                    ZStack {
                        if !reduceTransparency {
                            materialLayer
                                .clipShape(shape)
                        }
                        fillLayer
                    }
                    .shadow(
                        color: showsShadow && !reduceTransparency ? shadow.color : .clear,
                        radius: shadow.radius,
                        x: 0,
                        y: shadow.y
                    )
                }
                .overlay {
                    if showsStroke {
                        shape
                            .strokeBorder(
                                CNSurfaceTokens.glassStroke(
                                    level: level,
                                    scheme: colorScheme,
                                    increasedContrast: increasedContrast
                                ),
                                lineWidth: increasedContrast ? 1.4 : 1.0
                            )
                    }
                }
        }
    }

    @ViewBuilder
    private var materialLayer: some View {
        switch (level, colorScheme) {
        case (.l2Floating, .dark):
            CNVisualEffectBackground(material: .popover, blendingMode: .withinWindow)
                .opacity(0.52)
        case (.l2Floating, .light):
            CNVisualEffectBackground(material: .popover, blendingMode: .withinWindow)
                .opacity(0.74)
        case (.l1Stage, .dark):
            CNVisualEffectBackground(material: .hudWindow, blendingMode: .withinWindow)
                .opacity(0.42)
        case (.l1Stage, .light):
            CNVisualEffectBackground(material: .underWindowBackground, blendingMode: .withinWindow)
                .opacity(0.64)
        default:
            Color.clear
        }
    }

    @ViewBuilder
    private var fillLayer: some View {
        if reduceTransparency {
            shape.fill(
                colorScheme == .dark
                    ? (level == .l2Floating
                        ? Color(red: 0.068, green: 0.075, blue: 0.098)
                        : Color(red: 0.047, green: 0.052, blue: 0.072))
                    : (level == .l2Floating
                        ? Color.white
                        : Color(red: 0.992, green: 0.988, blue: 0.980))
            )
        } else {
            switch (level, colorScheme) {
            case (.l2Floating, .dark):
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.058, green: 0.065, blue: 0.090).opacity(increasedContrast ? 0.96 : 0.90),
                            Color(red: 0.036, green: 0.041, blue: 0.060).opacity(increasedContrast ? 0.98 : 0.94)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(shape.fill(Color.white.opacity(0.045)))
            case (.l2Floating, .light):
                shape.fill(Color.white.opacity(increasedContrast ? 0.96 : 0.86))
            case (.l1Stage, .dark):
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.052, green: 0.058, blue: 0.082).opacity(increasedContrast ? 0.92 : 0.82),
                            Color(red: 0.035, green: 0.040, blue: 0.058).opacity(increasedContrast ? 0.95 : 0.86)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(shape.fill(Color.white.opacity(0.03)))
            case (.l1Stage, .light):
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(increasedContrast ? 0.94 : 0.80),
                            Color(red: 0.988, green: 0.984, blue: 0.974).opacity(increasedContrast ? 0.90 : 0.72)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            default:
                shape.fill(Color.clear)
            }
        }
    }
}

/// Applies soft top & bottom alpha fade masks so scrolling content dissolves gracefully
/// beneath fixed top sub-tab bars / chrome and well above `FloatingPillNav`.
struct CNFloatingNavScrollMaskModifier: ViewModifier {
    var topFadeHeight: CGFloat = 14
    var clearZoneHeight: CGFloat = 84
    var fadeHeight: CGFloat = 54

    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                if topFadeHeight > 0 {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black.opacity(0.68), location: 0.45),
                            .init(color: .black, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: topFadeHeight)
                }
                Color.black
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black.opacity(0.62), location: 0.36),
                        .init(color: .black.opacity(0.16), location: 0.74),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: fadeHeight)
                Color.clear
                    .frame(height: clearZoneHeight)
            }
        }
    }
}

extension View {
    func cnGlassSurface(
        _ level: CNSurfaceLevel,
        cornerRadius: CGFloat = CNSurfaceTokens.cardRadius,
        showsStroke: Bool = true,
        showsShadow: Bool = true
    ) -> some View {
        modifier(
            CNGlassSurfaceModifier(
                level: level,
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                showsStroke: showsStroke,
                showsShadow: showsShadow
            )
        )
    }

    func cnGlassCapsule(
        _ level: CNSurfaceLevel = .l2Floating,
        showsStroke: Bool = true,
        showsShadow: Bool = true
    ) -> some View {
        modifier(
            CNGlassSurfaceModifier(
                level: level,
                shape: Capsule(),
                showsStroke: showsStroke,
                showsShadow: showsShadow
            )
        )
    }

    /// Standard uppercase tracked micro-label (10pt monospaced, α0.48) achieving ~5:1 ratio against 64pt hero readouts.
    func cnMicroLabel(_ scheme: ColorScheme) -> some View {
        self
            .font(CNSurfaceTokens.microLabelFont)
            .textCase(.uppercase)
            .tracking(1.2)
            .foregroundStyle(CNSurfaceTokens.microLabelColor(for: scheme))
    }

    /// Smoothly fades scrolling viewports below top chrome/sub-tabs and above `FloatingPillNav`.
    func cnFloatingNavScrollMask(
        topFadeHeight: CGFloat = 14,
        clearZoneHeight: CGFloat = 78,
        fadeHeight: CGFloat = 54
    ) -> some View {
        modifier(
            CNFloatingNavScrollMaskModifier(
                topFadeHeight: topFadeHeight,
                clearZoneHeight: clearZoneHeight,
                fadeHeight: fadeHeight
            )
        )
    }
}

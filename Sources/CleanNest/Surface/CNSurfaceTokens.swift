import AppKit
import SwiftUI

/// Orthogonal three-tier visual skin architecture (`CNVisualSkin` × `AppAppearancePreference`):
/// - `.classic`: Free Tier 1 — Crisp flat 18.1 high-contrast solid surfaces, zero Metal / 0.00 FPS.
/// - `.aurora`: Free Default Tier 2 — Original v0.20 Obsidian Night / Warm Porcelain optical glass + gentle ~20fps Metal core.
/// - `.cosmic`: Pro Flagship Tier 3 (CN1 $19/$79, free in-memory try-on) — Cosmic Sovereign: built-in 1600p
///              volumetric Gargantua accretion plate rendered zero-copy via Metal, under warm-obsidian minimal glass.
public enum CNVisualSkin: String, Codable, CaseIterable, Sendable, Identifiable {
    case classic
    case aurora
    case cosmic

    public var id: String { rawValue }

    var shortSwitcherKey: String {
        switch self {
        case .classic: return "经典"
        case .aurora: return "极光"
    case .cosmic: return "星海鲲鹏"
        }
    }

    var displayTitleKey: String {
        switch self {
        case .classic: return "经典清晰"
        case .aurora: return "极光玻璃"
        case .cosmic: return "星海鲲鹏"
        }
    }
}

/// Astral Kunpeng roaming behavior under `.cosmic` flagship skin.
public enum KunpengRoamMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case always
    case idleOnly
    case off

    public var id: String { rawValue }

    var displayTitleKey: String {
        switch self {
        case .always: return "常驻巡游"
        case .idleOnly: return "仅静置现身"
        case .off: return "关闭"
        }
    }
}

/// Motion cadence tier retained for backward compatibility with existing preferences & benchmarks.
public enum AuroraMotionTier: String, Codable, CaseIterable, Sendable, Identifiable {
    case cosmicSovereign
    case hypernova
    case serene

    public var id: String { rawValue }

    var displayTitleKey: String {
        switch self {
        case .cosmicSovereign: return "宇宙主宰 Cosmic Sovereign"
        case .hypernova: return "极光超新星 Hypernova"
        case .serene: return "静谧星云 Serene"
        }
    }

    var shortBadgeTitle: String {
        switch self {
        case .cosmicSovereign: return "COSMIC SOVEREIGN · 65K GPU"
        case .hypernova: return "METAL AURORA"
        case .serene: return "METAL SERENE"
        }
    }

    var motionIntensity: Float {
        switch self {
        case .cosmicSovereign: return 1.0
        case .hypernova: return 1.0
        case .serene: return 0.48
        }
    }
}

private struct CNVisualSkinEnvironmentKey: EnvironmentKey {
    static let defaultValue: CNVisualSkin = .aurora
}

private struct CNAuroraMotionTierEnvironmentKey: EnvironmentKey {
    static let defaultValue: AuroraMotionTier = .cosmicSovereign
}

private struct CNKunpengRoamModeEnvironmentKey: EnvironmentKey {
    static let defaultValue: KunpengRoamMode = .always
}

extension EnvironmentValues {
    var cnVisualSkin: CNVisualSkin {
        get { self[CNVisualSkinEnvironmentKey.self] }
        set { self[CNVisualSkinEnvironmentKey.self] = newValue }
    }

    var cnAuroraMotionTier: AuroraMotionTier {
        get { self[CNAuroraMotionTierEnvironmentKey.self] }
        set { self[CNAuroraMotionTierEnvironmentKey.self] = newValue }
    }

    var cnKunpengRoamMode: KunpengRoamMode {
        get { self[CNKunpengRoamModeEnvironmentKey.self] }
        set { self[CNKunpengRoamModeEnvironmentKey.self] = newValue }
    }
}

/// CleanNest v0.22.0 dual-skin surface system three-layer Z-axis token catalog (L0 / L1 / L2).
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

    // MARK: - Cosmic Sovereign warm remap for legacy cool aurora tokens
    // While `.cosmic` is the active skin (`CNThemeSkinContext`), every cool aurora stop below resolves
    // to the warm copper / amber / champagne family so no glacial cyan leaks into the warm-obsidian skin.
    static func cosmicWarmAmber(for scheme: ColorScheme) -> Color {
        scheme == .dark ? cosmicAmberGold : Color(red: 0.627, green: 0.400, blue: 0.227) // #DFA87F / #A0663A
    }

    static func cosmicWarmChampagne(for scheme: ColorScheme) -> Color {
        scheme == .dark ? cosmicChampagne : Color(red: 0.584, green: 0.420, blue: 0.239) // #F4DCBC / #956B3D
    }

    static func cosmicWarmCopper(for scheme: ColorScheme) -> Color {
        scheme == .dark ? cosmicCopperGlow : Color(red: 0.533, green: 0.329, blue: 0.184) // #B87D52 / #88542F
    }

    /// Resolves AppKit window / panel / popover appearance (`cosmic` is always deep-space dark).
    static func resolvedNSAppearance(for preference: AppAppearancePreference, skin: CNVisualSkin) -> NSAppearance? {
        skin == .cosmic ? NSAppearance(named: .darkAqua) : preference.nsAppearance
    }

    /// Resolves SwiftUI `.preferredColorScheme` (`cosmic` is always `.dark`).
    static func resolvedColorScheme(for preference: AppAppearancePreference, skin: CNVisualSkin) -> ColorScheme? {
        skin == .cosmic ? .dark : preference.preferredColorScheme
    }

    /// Resolves effective ink/surface scheme inside views (`cosmic` always resolves to `.dark`).
    static func resolvedEffectiveColorScheme(_ colorScheme: ColorScheme, skin: CNVisualSkin) -> ColorScheme {
        skin == .cosmic ? .dark : colorScheme
    }

    // MARK: - Obsidian Night Aurora Hypernova Quad-Spectral Optical Palette
    // Every stop stays strictly outside the HSV purple zone H in [260°, 310°] with S > 0.55.
    static func auroraEmerald(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmChampagne(for: scheme) }
        return scheme == .dark
            ? Color(red: 0.000, green: 0.961, blue: 0.831) // #00F5D4 Emerald Aurora Teal
            : Color(red: 0.059, green: 0.616, blue: 0.549) // #0F9D8C Clear Celadon Prism
    }

    static func auroraIce(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmAmber(for: scheme) }
        return scheme == .dark
            ? Color(red: 0.000, green: 0.733, blue: 0.976) // #00BBF9 Electric Ice Blue
            : Color(red: 0.055, green: 0.525, blue: 0.780) // #0E86C7 Luminous Sky Prism
    }

    static func auroraIndigo(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmCopper(for: scheme) }
        return scheme == .dark
            ? Color(red: 0.357, green: 0.424, blue: 1.000) // #5B6CFF Deep Space Nebula Indigo (H=233°)
            : Color(red: 0.294, green: 0.361, blue: 0.839) // #4B5CD6 Clear Pearl Indigo (H=233°)
    }

    static func auroraViolet(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmCopper(for: scheme) }
        // Safely anchored in luminous nebula indigo-blue (H=236°) so no gradient interpolates into muddy purple.
        return scheme == .dark
            ? Color(red: 0.420, green: 0.482, blue: 1.000) // #6B7BFF Luminous Nebula Glow
            : Color(red: 0.349, green: 0.412, blue: 0.855) // #5969DA Soft Pearl Indigo
    }

    static func auroraAmber(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B Molten Amber Gold
            : Color(red: 0.851, green: 0.467, blue: 0.024) // #D97706 Warm Nacre Gold
    }

    static func auroraRose(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.957, green: 0.247, blue: 0.369) // #F43F5E Aurora Rose (H=350°)
            : Color(red: 0.839, green: 0.271, blue: 0.420) // #D6456B Pearl Rose Prism (H=344°)
    }

    static func accent(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmAmber(for: scheme) }
        return scheme == .dark
            ? Color(red: 0.000, green: 0.800, blue: 0.980) // #00CCFA Hypernova Aurora Cyan-Blue
            : Color(red: 0.055, green: 0.533, blue: 0.722) // #0E88B8 Deep Celadon-Sky
    }

    static func scanHighlight(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmChampagne(for: scheme) }
        return scheme == .dark
            ? Color(red: 0.451, green: 0.984, blue: 0.925) // #73FBEC Crystal Plasma Mint-Cyan
            : Color(red: 0.118, green: 0.686, blue: 0.902) // #1EAFE6 Clear Sky Highlight
    }

    static func auroraStops(for scheme: ColorScheme) -> [Color] {
        [
            auroraEmerald(for: scheme),
            auroraIce(for: scheme),
            auroraIndigo(for: scheme)
        ]
    }

    /// Full quad-spectral stops routed through warm white/amber so adjacent stops never cross the HSV purple band.
    static func auroraFullStops(for scheme: ColorScheme) -> [Color] {
        [
            auroraEmerald(for: scheme),
            auroraIce(for: scheme),
            auroraIndigo(for: scheme),
            auroraIce(for: scheme),
            auroraAmber(for: scheme),
            auroraRose(for: scheme).opacity(scheme == .dark ? 0.90 : 0.78)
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
        if CNThemeSkinContext.isCosmic { return cosmicWarmAmber(for: scheme) }
        return scheme == .dark
            ? Color(red: 0.0549, green: 0.6471, blue: 0.9137) // #0EA5E9 Crisp Cyan-Blue
            : Color(red: 0.0078, green: 0.5176, blue: 0.7804) // #0284C7 Deep Professional Blue
    }

    static func classicPrimaryAccentHover(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmAmber(for: scheme) }
        return scheme == .dark
            ? Color(red: 0.2196, green: 0.7412, blue: 0.9725) // #38BDF8
            : Color(red: 0.0118, green: 0.4118, blue: 0.6314) // #0369A1
    }

    static func classicPrimaryAccentPressed(for scheme: ColorScheme) -> Color {
        if CNThemeSkinContext.isCosmic { return cosmicWarmAmber(for: scheme) }
        return scheme == .dark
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

    // MARK: - Cosmic Sovereign warm-obsidian & amber-gold tokens
    static let cosmicObsidianGlass = Color(red: 10.0 / 255.0, green: 8.0 / 255.0, blue: 6.0 / 255.0)
    static let cosmicAmberGold = Color(red: 223.0 / 255.0, green: 168.0 / 255.0, blue: 127.0 / 255.0)   // #DFA87F
    static let cosmicChampagne = Color(red: 244.0 / 255.0, green: 220.0 / 255.0, blue: 188.0 / 255.0)   // #F4DCBC
    static let cosmicCopperGlow = Color(red: 184.0 / 255.0, green: 125.0 / 255.0, blue: 82.0 / 255.0)   // #B87D52
    static let cosmicPrimaryInk = Color(red: 243.0 / 255.0, green: 237.0 / 255.0, blue: 228.0 / 255.0)  // #F3EDE4
    static let cosmicSecondaryInk = Color(red: 201.0 / 255.0, green: 191.0 / 255.0, blue: 178.0 / 255.0) // #C9BFB2
    static let cosmicCopperHairline = cosmicAmberGold.opacity(0.24)

    static func resolvedSceneBase(for scheme: ColorScheme, skin: CNVisualSkin) -> Color {
        switch skin {
        case .classic:
            return classicCanvas(for: scheme)
        case .aurora:
            return sceneBase(for: scheme)
        case .cosmic:
            return Color.black // #000000 OLED deep space (the Cosmic scene is always dark)
        }
    }

    // MARK: - L0 Scene Backdrop Colors (Pure Obsidian #05060A & Warm Porcelain #F6F4EE)
    static func sceneBase(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0196, green: 0.0235, blue: 0.0392) // #05060A Pure Obsidian Deep Space
            : Color(red: 0.9647, green: 0.9569, blue: 0.9333) // #F6F4EE Warm Porcelain White
    }

    static func sceneRadialLift(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.0314, green: 0.0392, blue: 0.0627) // #080A10 Deep Obsidian Zenith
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
            ? Color.white.opacity(0.74)
            : Color(red: 0.15, green: 0.16, blue: 0.20).opacity(0.74)
    }
}

/// Reusable L1/L2 obsidian/porcelain glass surface container with overhead 1px optical stroke,
/// elevation shadow, and full Reduce Transparency + Increase Contrast accessibility support.
struct CNGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.cnAuroraMotionTier) private var motionTier
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envColorSchemeContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    let level: CNSurfaceLevel
    let shape: S
    var showsStroke: Bool = true
    var showsShadow: Bool = true
    var showsStarshipReticles: Bool = false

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
                    // Pure GPU-composited optical glass fill without full-window NSVisualEffectView
                    // CABackdropLayer re-sampling overhead over live 60/120fps Metal aurora backdrops.
                    fillLayer
                        .shadow(
                            color: showsShadow && !reduceTransparency ? shadow.color : .clear,
                            radius: shadow.radius,
                            x: 0,
                            y: shadow.y
                        )
                }
                .overlay {
                    if showsStroke {
                        if visualSkin == .cosmic && !increasedContrast {
                            shape.strokeBorder(CNSurfaceTokens.cosmicCopperHairline, lineWidth: 0.5)
                        } else {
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
                .overlay {
                    if showsStarshipReticles && visualSkin == .cosmic {
                        CNStarshipCornerReticles(
                            colorScheme: colorScheme,
                            armLength: 8.5,
                            inset: 4.5,
                            lineWidth: 0.72
                        )
                        .allowsHitTesting(false)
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
            if visualSkin == .cosmic {
                // Warm-obsidian glass rgba(10, 8, 6, 0.68) for every Cosmic surface level / appearance.
                shape.fill(CNSurfaceTokens.cosmicObsidianGlass.opacity(increasedContrast ? 0.92 : (level == .l2Floating ? 0.80 : 0.68)))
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
                let isCosmic = (visualSkin == .cosmic)
                shape.fill(
                    LinearGradient(
                        colors: isCosmic
                            ? [
                                Color(red: 0.024, green: 0.034, blue: 0.066).opacity(increasedContrast ? 0.96 : 0.90),
                                Color(red: 0.012, green: 0.018, blue: 0.038).opacity(increasedContrast ? 0.98 : 0.94)
                            ]
                            : [
                                Color(red: 0.052, green: 0.058, blue: 0.082).opacity(increasedContrast ? 0.92 : 0.82),
                                Color(red: 0.035, green: 0.040, blue: 0.058).opacity(increasedContrast ? 0.95 : 0.86)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(shape.fill(Color.white.opacity(isCosmic ? 0.022 : 0.03)))
            case (.l1Stage, .light):
                let isCosmic = (visualSkin == .cosmic)
                shape.fill(
                    LinearGradient(
                        colors: isCosmic
                            ? [
                                Color.white.opacity(increasedContrast ? 0.96 : 0.90),
                                Color(red: 0.978, green: 0.974, blue: 0.962).opacity(increasedContrast ? 0.94 : 0.85)
                            ]
                            : [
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
}

/// Applies soft top & bottom alpha fade masks so scrolling content dissolves gracefully
/// beneath fixed top sub-tab bars / chrome and well above `FloatingPillNav`.
struct CNFloatingNavScrollMaskModifier: ViewModifier {
    var topFadeHeight: CGFloat = 14
    var clearZoneHeight: CGFloat = 76
    var fadeHeight: CGFloat = 46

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
                        .init(color: .black.opacity(0.54), location: 0.28),
                        .init(color: .black.opacity(0.14), location: 0.58),
                        .init(color: .black.opacity(0.02), location: 0.80),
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

/// Liquid Glass optical lens, scoped per skin:
/// - free default `.aurora`: the original Aurora Hypernova `liquidGlassLensAurora` layer effect (parabolic bezel
///   refraction + micro RGB prism rim), unless Reduce Transparency is on or the shader library is missing;
/// - `.cosmic`: pass-through (warm-obsidian UI must never show green / purple chromatic fringes);
/// - `.classic`: pass-through (zero Metal).
struct CNLiquidGlassLensModifier: ViewModifier {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    let cornerRadius: CGFloat
    var isCapsule: Bool = false
    var intensity: Float = 1.0
    var lightDirection: CGPoint = CGPoint(x: -0.45, y: -0.85)

    private var reduceTransparency: Bool {
        surfaceState?.syntheticReduceTransparency ?? envReduceTransparency
    }

    /// Only the free default `.aurora` skin refracts; `.cosmic` and `.classic` always pass through
    /// without evaluating `shaderAvailable` (preserving Classic's zero-Metal guarantee).
    static func appliesRefraction(
        skin: CNVisualSkin,
        reduceTransparency: Bool,
        shaderAvailable: @autoclosure () -> Bool
    ) -> Bool {
        skin == .aurora && !reduceTransparency && shaderAvailable()
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if visualSkin == .aurora, !reduceTransparency,
           Self.appliesRefraction(
               skin: visualSkin,
               reduceTransparency: reduceTransparency,
               shaderAvailable: CNMetalShaderCatalog.swiftUIShaderLibrary != nil
           ),
           let library = CNMetalShaderCatalog.swiftUIShaderLibrary {
            let darkFlag: Float = (colorScheme == .dark) ? 1.0 : 0.0
            let lightX = Float(lightDirection.x)
            let lightY = Float(lightDirection.y)
            let requestedRadius = Float(cornerRadius)
            let useCapsule = isCapsule
            let clampedIntensity = intensity

            content.visualEffect { effect, proxy in
                let sz = proxy.size
                let resolvedR: Float = useCapsule ? Float(min(sz.width, sz.height) * 0.5) : requestedRadius
                let shader = ShaderFunction(library: library, name: "liquidGlassLensAurora")(
                    .float2(Float(sz.width), Float(sz.height)),
                    .float(resolvedR),
                    .float2(lightX, lightY),
                    .float(clampedIntensity),
                    .float(darkFlag)
                )
                return effect.layerEffect(shader, maxSampleOffset: CGSize(width: 4, height: 4))
            }
        } else {
            content
        }
    }
}

extension View {
    func cnLiquidGlassLens(
        cornerRadius: CGFloat = CNSurfaceTokens.cardRadius,
        isCapsule: Bool = false,
        intensity: Float = 1.0,
        lightDirection: CGPoint = CGPoint(x: -0.45, y: -0.85)
    ) -> some View {
        modifier(
            CNLiquidGlassLensModifier(
                cornerRadius: cornerRadius,
                isCapsule: isCapsule,
                intensity: intensity,
                lightDirection: lightDirection
            )
        )
    }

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
                showsShadow: showsShadow,
                showsStarshipReticles: (level == .l1Stage)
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
        clearZoneHeight: CGFloat = 76,
        fadeHeight: CGFloat = 46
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

/// Precision 4-corner L-shaped starship HUD reticle brackets (kept as an inert, layout-neutral type
/// so existing call sites stay source-stable under warm-obsidian minimal glass).
struct CNStarshipCornerReticles: View {
    let colorScheme: ColorScheme
    var armLength: CGFloat = 9
    var inset: CGFloat = 4
    var lineWidth: CGFloat = 1.15

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

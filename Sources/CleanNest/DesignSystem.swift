import AppKit
import SwiftUI
import CleanNestCore
import os

/// Process-wide active visual skin used by legacy static `CNTheme` / `CNSurfaceTokens` cool accents.
///
/// `.cosmic` is a warm-obsidian skin, so every legacy cool token (`cyan`, `mint`, `accent`, `success`,
/// aurora ice / emerald / indigo …) resolves to the warm copper-amber family while it is active.
/// `.aurora` and `.classic` keep their original values byte-for-byte. Views that can read
/// `@Environment(\\.cnVisualSkin)` should prefer the explicit `CNTheme.accent(for:)` APIs.
enum CNThemeSkinContext {
    private static let storage = OSAllocatedUnfairLock<CNVisualSkin>(initialState: .aurora)

    static var active: CNVisualSkin { storage.withLock { $0 } }
    static var isCosmic: Bool { active == .cosmic }

    static func activate(_ skin: CNVisualSkin) {
        storage.withLock { $0 = skin }
    }
}

extension Color {
    /// Under the `.cosmic` warm-obsidian skin, swaps a cool cyan / ice / indigo tint for its warm copper-amber
    /// counterpart (same luminance band). `.aurora` / `.classic` keep the original color untouched.
    func cosmicWarm(_ warm: Color) -> Color {
        CNThemeSkinContext.isCosmic ? warm : self
    }
}

extension NSColor {
    /// AppKit counterpart of `Color.cosmicWarm(_:)`.
    func cosmicWarm(_ warm: NSColor) -> NSColor {
        CNThemeSkinContext.isCosmic ? warm : self
    }
}

enum CNTheme {
    private static func dynamicColor(
        light: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let rgba = isDark ? dark : light
                return NSColor(srgbRed: rgba.0, green: rgba.1, blue: rgba.2, alpha: rgba.3)
            }
        )
    }

    // MARK: - Primary Semantic Brand & Optical / Nacre Accents

    private static let legacyAccent = dynamicColor(
        light: (0.165, 0.545, 0.667, 1.0), // #2A8BAA Deep Celadon Blue
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Aurora Ice Blue
    )
    private static let legacyAccentStrong = dynamicColor(
        light: (0.129, 0.365, 0.514, 1.0), // #215D83 Celadon Cobalt
        dark: (0.506, 0.549, 0.973, 1.0)   // #818CF8 Aurora Nebula Indigo
    )
    static var accent: Color { CNThemeSkinContext.isCosmic ? cosmicAccent : legacyAccent }
    static var accentStrong: Color { CNThemeSkinContext.isCosmic ? cosmicAccentStrong : legacyAccentStrong }
    static let forestInk = dynamicColor(
        light: (0.094, 0.102, 0.125, 1.0), // #181A20 Deep Kiln Ink
        dark: (0.957, 0.965, 0.984, 1.0)   // #F4F6FB Pearl White Ink
    )
    static let forestInkForeground = dynamicColor(
        light: (0.988, 0.984, 0.976, 1.0), // #FCFBF9 Warm Porcelain White
        dark: (0.035, 0.043, 0.067, 1.0)   // #090B11 Obsidian Ink
    )

    // MARK: - Cosmic Sovereign Warm Copper-Amber Semantic Accents
    // Dark: #DFA87F warm copper amber / #F4DCBC champagne gold (matching `CNSurfaceTokens.cosmicAmberGold`).
    // Light: deepened copper so text keeps WCAG contrast on porcelain surfaces (menu bar / desktop panel).
    static let cosmicAccent = dynamicColor(
        light: (0.627, 0.400, 0.227, 1.0), // #A0663A Kiln Copper
        dark: (0.875, 0.659, 0.498, 1.0)   // #DFA87F Warm Copper Amber
    )
    static let cosmicAccentSecondary = dynamicColor(
        light: (0.584, 0.420, 0.239, 1.0), // #956B3D Burnished Champagne
        dark: (0.957, 0.863, 0.737, 1.0)   // #F4DCBC Champagne Gold
    )
    static let cosmicAccentStrong = dynamicColor(
        light: (0.533, 0.329, 0.184, 1.0), // #88542F Deep Copper
        dark: (0.722, 0.490, 0.322, 1.0)   // #B87D52 Copper Glow
    )

    /// Skin-aware primary accent. `.cosmic` → #DFA87F warm copper amber; `.aurora` / `.classic` → original glacial cyan.
    static func accent(for skin: CNVisualSkin) -> Color {
        skin == .cosmic ? cosmicAccent : legacyCyan
    }

    /// Skin-aware secondary accent. `.cosmic` → #F4DCBC champagne gold; `.aurora` / `.classic` → original ice cyan.
    static func accentSecondary(for skin: CNVisualSkin) -> Color {
        skin == .cosmic ? cosmicAccentSecondary : legacyMint
    }

    /// Skin-aware success state. `.cosmic` → champagne gold; `.aurora` / `.classic` → original glacial cyan.
    static func success(for skin: CNVisualSkin) -> Color {
        skin == .cosmic ? cosmicAccentSecondary : legacySuccess
    }

    // Categorical Optical / Nacre Palette
    private static let legacyCyan = dynamicColor(
        light: (0.196, 0.545, 0.682, 1.0), // #328BAE Celadon Cyan
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Glacial Cyan
    )
    private static let legacyMint = dynamicColor(
        light: (0.235, 0.588, 0.647, 1.0), // #3C96A5 Qingbai Glaze
        dark: (0.490, 0.827, 0.988, 1.0)   // #7DD3FC Ice Cyan
    )
    static var cyan: Color { CNThemeSkinContext.isCosmic ? cosmicAccent : legacyCyan }
    static var mint: Color { CNThemeSkinContext.isCosmic ? cosmicAccentSecondary : legacyMint }

    // Thin-Film Interference (Dark) & Akoya Mother-of-Pearl Nacre (Light) Tokens
    static let haloCoral = dynamicColor(
        light: (0.953, 0.667, 0.627, 1.0), // #F3AAA0 Akoya Rose-Champagne
        dark: (1.000, 0.478, 0.349, 1.0)   // #FF7A59 Thin-Film Coral
    )
    static let haloAmber = dynamicColor(
        light: (0.965, 0.808, 0.651, 1.0), // #F6CEA6 Warm Champagne Gold
        dark: (0.984, 0.749, 0.141, 1.0)   // #FBBF24 Prism Amber
    )
    private static let legacyHaloCyan = dynamicColor(
        light: (0.522, 0.812, 0.902, 1.0), // #85CFE6 Celadon Ice Nacre
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Thin-Film Ice Cyan
    )
    static var haloCyan: Color { CNThemeSkinContext.isCosmic ? cosmicAccentSecondary : legacyHaloCyan }

    // Semantic States
    private static let legacySuccess = dynamicColor(
        light: (0.165, 0.490, 0.620, 1.0), // #2A7D9E Calm Celadon
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Glacial Cyan
    )
    static var success: Color { CNThemeSkinContext.isCosmic ? cosmicAccentSecondary : legacySuccess }
    static let warning = dynamicColor(
        light: (0.612, 0.341, 0.043, 1.0), // #9C570B High-Contrast Kiln Amber
        dark: (0.984, 0.749, 0.141, 1.0)   // #FBBF24 Luminous Amber
    )
    static let danger = dynamicColor(
        light: (0.780, 0.220, 0.196, 1.0), // #C73832 Cinnabar Red
        dark: (0.973, 0.443, 0.443, 1.0)   // #F87171 Soft Coral Red
    )

    // MARK: - Dual-Material Chassis & Surface Architecture
    // Light: Dehua Glazed Bone China (`#F8F6F1` stage, `#FFFFFF` thick glaze tile, `#EAE5DD` bisque groove)
    // Dark:  Anodized Matte Obsidian (`#07080C` stage, `#0D1017` matte obsidian card, `#050609` outer shell)

    static let shellBackdrop = dynamicColor(
        light: (0.922, 0.906, 0.878, 1.0), // #EBE7E0 Matte Bisque Porcelain Chassis
        dark: (0.024, 0.027, 0.043, 1.0)   // #06070B Pure Obsidian Chassis
    )
    static let stage = dynamicColor(
        light: (0.9725, 0.9647, 0.9451, 1.0), // #F8F6F1 Warm Porcelain White
        dark: (0.0235, 0.0275, 0.0431, 1.0)   // #06070B Pure Obsidian Stage
    )
    static let canvas = stage
    static let sidebar = Color.clear

    static let ceramicHeroStart = dynamicColor(
        light: (1.000, 1.000, 1.000, 1.0), // #FFFFFF Pure Glaze Top
        dark: (0.059, 0.071, 0.102, 1.0)   // #0F121A Obsidian Hero Top
    )
    static let ceramicHeroEnd = dynamicColor(
        light: (0.961, 0.949, 0.929, 1.0), // #F5F2ED Creamy Bone China Base
        dark: (0.039, 0.047, 0.067, 1.0)   // #0A0C11 Deep Obsidian Base
    )

    static let surface = dynamicColor(
        light: (0.992, 0.988, 0.980, 0.88), // Warm Porcelain Glass Tile
        dark: (0.047, 0.055, 0.078, 0.84)   // Pure Obsidian L1 Glass
    )
    static let surfaceElevated = dynamicColor(
        light: (1.000, 0.998, 0.994, 0.94), // Elevated Warm Porcelain L2
        dark: (0.067, 0.078, 0.110, 0.92)   // Elevated Obsidian L2
    )
    static let surfaceSubtle = dynamicColor(
        light: (0.220, 0.200, 0.180, 0.040), // Whisper Warm Porcelain Inner Tint (No heavy mud box)
        dark: (1.000, 1.000, 1.000, 0.036)   // Whisper Obsidian Inner Tint
    )
    private static let legacyRowHover = dynamicColor(
        light: (0.165, 0.545, 0.667, 0.065), // Subtle Celadon Hover
        dark: (0.220, 0.741, 0.973, 0.065)
    )
    private static let cosmicRowHover = dynamicColor(
        light: (0.627, 0.400, 0.227, 0.065),
        dark: (0.875, 0.659, 0.498, 0.065)
    )
    static var rowHover: Color { CNThemeSkinContext.isCosmic ? cosmicRowHover : legacyRowHover }
    static let divider = dynamicColor(
        light: (0.000, 0.000, 0.000, 0.06), // Crisp 1px Warm Divider
        dark: (1.000, 1.000, 1.000, 0.06)   // Crisp 1px Obsidian Divider
    )
    static let hairline = dynamicColor(
        light: (0.000, 0.000, 0.000, 0.085),
        dark: (1.000, 1.000, 1.000, 0.095)
    )

    static let glassFill = dynamicColor(
        light: (1.000, 0.996, 0.990, 0.84), // Translucent Glazed Porcelain
        dark: (0.055, 0.063, 0.088, 0.84)   // Smoked Obsidian Glass
    )
    static let glassActiveFill = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.96), // Raised White Porcelain Pill
        dark: (0.086, 0.102, 0.145, 0.94)   // Active Obsidian L2 Pill
    )
    static let glassRimTop = dynamicColor(
        light: (1.000, 1.000, 1.000, 1.00), // Thick White Porcelain Glaze Lip
        dark: (0.920, 0.960, 1.000, 0.18)   // Specular Obsidian Micro-Bevel
    )
    private static let legacyGlassRimBottom = dynamicColor(
        light: (0.720, 0.690, 0.650, 0.22), // Bisque Base Thickness
        dark: (0.220, 0.741, 0.973, 0.14)   // Glacial Cyan Edge Hint
    )
    private static let cosmicGlassRimBottom = dynamicColor(
        light: (0.720, 0.690, 0.650, 0.22),
        dark: (0.875, 0.659, 0.498, 0.14)   // Warm Copper Edge Hint
    )
    static var glassRimBottom: Color { CNThemeSkinContext.isCosmic ? cosmicGlassRimBottom : legacyGlassRimBottom }
    static var specularHighlight: Color { glassRimTop }
    static let secondaryText = Color(nsColor: .secondaryLabelColor)

    static let pagePadding: CGFloat = 30
    static let cardPadding: CGFloat = 20
    static let cardRadius: CGFloat = CNSurfaceTokens.cardRadius
    static let controlRadius: CGFloat = CNSurfaceTokens.innerBlockRadius
    static let contentMaxWidth: CGFloat = 1_160

    static func isAlert(_ color: Color) -> Bool {
        color == warning || color == danger || color == .orange || color == .red
    }

    // MARK: - Canonical Optical / Nacre Gradient Builders

    static func thinFilmRimGradient(isDark: Bool, angleOffset: Double = 0) -> AngularGradient {
        if CNThemeSkinContext.isCosmic {
            // Cosmic Sovereign warm copper → champagne → amber rim (zero cool cyan / indigo stops).
            return AngularGradient(
                stops: [
                    .init(color: CNSurfaceTokens.cosmicCopperGlow, location: 0.00),
                    .init(color: CNSurfaceTokens.cosmicAmberGold, location: 0.18),
                    .init(color: Color.white.opacity(isDark ? 0.12 : 0.60), location: 0.34),
                    .init(color: CNSurfaceTokens.cosmicChampagne, location: 0.52),
                    .init(color: CNSurfaceTokens.cosmicAmberGold.opacity(0.80), location: 0.72),
                    .init(color: Color.white.opacity(isDark ? 0.12 : 0.60), location: 0.88),
                    .init(color: CNSurfaceTokens.cosmicCopperGlow, location: 1.00)
                ],
                center: .center,
                angle: .degrees(150 + angleOffset)
            )
        }
        if isDark {
            return AngularGradient(
                stops: [
                    .init(color: Color(red: 1.00, green: 0.47, blue: 0.31), location: 0.00),
                    .init(color: Color(red: 0.98, green: 0.72, blue: 0.18), location: 0.11),
                    .init(color: Color.white.opacity(0.14), location: 0.26),
                    .init(color: Color(red: 0.22, green: 0.74, blue: 0.97), location: 0.48),
                    .init(color: Color(red: 0.51, green: 0.55, blue: 0.97), location: 0.66),
                    .init(color: Color(red: 0.47, green: 0.91, blue: 0.98), location: 0.80),
                    .init(color: Color.white.opacity(0.14), location: 0.91),
                    .init(color: Color(red: 1.00, green: 0.47, blue: 0.31), location: 1.00)
                ],
                center: .center,
                angle: .degrees(152 + angleOffset)
            )
        } else {
            // Natural Akoya Mother-of-Pearl Nacre Rim (Rose Champagne -> Pure White Glaze -> Celadon -> Opal Lavender)
            return AngularGradient(
                stops: [
                    .init(color: Color(red: 0.953, green: 0.667, blue: 0.627), location: 0.00),
                    .init(color: Color(red: 0.969, green: 0.808, blue: 0.651), location: 0.11),
                    .init(color: Color.white, location: 0.25),
                    .init(color: Color(red: 0.522, green: 0.812, blue: 0.902), location: 0.47),
                    .init(color: Color(red: 0.694, green: 0.765, blue: 0.941), location: 0.66),
                    .init(color: Color(red: 0.953, green: 0.741, blue: 0.820), location: 0.81),
                    .init(color: Color.white, location: 0.92),
                    .init(color: Color(red: 0.953, green: 0.667, blue: 0.627), location: 1.00)
                ],
                center: .center,
                angle: .degrees(148 + angleOffset)
            )
        }
    }
}

enum AppAppearancePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "珠光白瓷"
        case .dark: return "黑曜薄膜"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum AppMetadata {
    static var shortVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    static var build: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }

    static var displayVersion: String {
        guard let shortVersion, !shortVersion.isEmpty else {
            return CNL10n.string("CleanNest · 开发构建")
        }
        guard let build, !build.isEmpty else {
            return "CleanNest \(shortVersion)"
        }
        return CNL10n.format("CleanNest %@ · 构建 %@", shortVersion, build)
    }

    static var compactDisplayVersion: String {
        guard let shortVersion, !shortVersion.isEmpty else {
            return CNL10n.string("CleanNest · 开发构建")
        }
        guard let build, !build.isEmpty else {
            return "CleanNest \(shortVersion)"
        }
        return "v\(shortVersion) (\(build))"
    }
}

/// Glazed Alabaster-Nacre (Light) & Matte Optical Obsidian (Dark) Stage Backdrop.
struct AppCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            CNTheme.stage

            if !reduceTransparency {
                if colorScheme == .dark {
                    RadialGradient(
                        colors: [
                            Color(red: 0.35, green: 0.51, blue: 0.98).opacity(0.055),
                            Color.clear
                        ],
                        center: .top,
                        startRadius: 12,
                        endRadius: 520
                    )
                } else {
                    // Subtle subsurface rose-champagne & celadon-ice porcelain ambient light
                    RadialGradient(
                        colors: [
                            Color(red: 1.00, green: 0.91, blue: 0.94).opacity(0.52),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.25, y: 0.0),
                        startRadius: 10,
                        endRadius: 520
                    )
                    RadialGradient(
                        colors: [
                            Color(red: 0.85, green: 0.95, blue: 0.99).opacity(0.48),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.82, y: 0.06),
                        startRadius: 10,
                        endRadius: 520
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// Matte Bisque Porcelain (Light) & Pure Anodized Obsidian (Dark) Outer Chassis Backdrop.
struct CNShellBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            CNTheme.shellBackdrop

            if !reduceTransparency {
                if colorScheme == .dark {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.018),
                            Color.clear,
                            CNTheme.haloCyan.opacity(0.022)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                } else {
                    RadialGradient(
                        colors: [
                            Color(red: 1.00, green: 0.95, blue: 0.96).opacity(0.55),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 8,
                        endRadius: 380
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct CNVisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.state = .active
        view.isEmphasized = false
        view.material = material
        view.blendingMode = blendingMode
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
    }
}

struct CNWindowChromeConfigurator: NSViewRepresentable {
    var appearanceOverride: NSAppearance? = nil

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { configure(view.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.styleMask.insert(.fullSizeContentView)
        if CleanNestLaunchContext.isSnapshotOrDemoRun {
            // Prevent AppKit from writing `NSWindow Frame main` into host `com.zone.cleannest`.
            window.setFrameAutosaveName("")
            window.isRestorable = false
        }
        if ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT"] == nil {
            window.appearance = appearanceOverride
        }
    }
}

struct CNModalAppearanceConfigurator: NSViewRepresentable {
    var appearanceOverride: NSAppearance?

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT"] == nil {
                view.window?.appearance = appearanceOverride
            }
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            if ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT"] == nil {
                view.window?.appearance = appearanceOverride
            }
        }
    }
}

struct CNIconTile: View {
    let symbol: String
    var tint: Color = CNTheme.accent
    var size: CGFloat = 28
    @Environment(\.colorScheme) private var colorScheme

    private var isAlertTint: Bool {
        CNTheme.isAlert(tint)
    }

    var body: some View {
        let radius = max(7.0, size * 0.28)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    isAlertTint
                        ? AnyShapeStyle(tint.opacity(colorScheme == .dark ? 0.14 : 0.11))
                        : AnyShapeStyle(CNTheme.surfaceSubtle)
                )
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .medium))
                .foregroundStyle(isAlertTint ? tint : .secondary)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    isAlertTint
                        ? tint.opacity(0.26)
                        : (colorScheme == .dark ? CNTheme.hairline : Color.white.opacity(0.9)),
                    lineWidth: 0.75
                )
        )
    }
}

// MARK: - Optical Capsule & Carved Porcelain Surface Primitives

private struct CNLiquidGlassModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isCapsule: Bool
    let interactive: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        if isCapsule {
            content
                .overlay {
                    if let tint {
                        Capsule().fill(tint.opacity(0.08)).allowsHitTesting(false)
                    }
                }
                .cnGlassCapsule(.l2Floating, showsStroke: true, showsShadow: true)
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .overlay {
                    if let tint {
                        shape.fill(tint.opacity(0.08)).allowsHitTesting(false)
                    }
                }
                .cnGlassSurface(.l2Floating, cornerRadius: cornerRadius, showsStroke: true, showsShadow: true)
        }
    }
}

enum CNSurfaceProminence {
    case standard
    case prominent
    case quiet
}

/// v0.14.5 Dual-Material Surface Modifier:
/// - `.prominent` (04 Rim Card):
///   - Dark: Matte Obsidian Focal Card + 1.35pt Thin-Film Interference Rim + Static Border
///   - Light: Dehua Thick-Glazed Bone China Vessel + Subsurface Akoya Mother-of-Pearl Blush + 2.2pt Pure White Glaze Lip
/// - `.standard`:
///   - Dark: Whisper-quiet Matte Obsidian (`#0D1017`) — zero rainbow clutter
///   - Light: Sculpted Glazed White Porcelain Tile (`2pt` white glaze top lip + warm bisque contact shadow)
/// - `.quiet`:
///   - Dark: Recessed Obsidian Well (`#0B0D13`)
///   - Light: Carved Concave Bisque Porcelain Groove (`.shadow(.inner(...))`)
private struct CNCeramicSurfaceModifier: ViewModifier {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let prominence: CNSurfaceProminence
    let tint: Color

    @Environment(\.colorSchemeContrast) private var envColorSchemeContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    private var effectiveReduceTransparency: Bool {
        surfaceState?.syntheticReduceTransparency ?? reduceTransparency
    }

    private var effectiveIncreasedContrast: Bool {
        if let override = surfaceState?.syntheticIncreaseContrast {
            return override
        }
        return envColorSchemeContrast == .increased
    }

    private var radius: CGFloat {
        switch prominence {
        case .prominent: return CNSurfaceTokens.cardRadius
        case .standard: return CNSurfaceTokens.cardRadius
        case .quiet: return CNSurfaceTokens.innerBlockRadius
        }
    }

    private var paddingAmount: CGFloat {
        switch prominence {
        case .prominent: return 22
        case .standard: return 18
        case .quiet: return 14
        }
    }

    private var isAlertTint: Bool {
        CNTheme.isAlert(tint)
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let isDark = (colorScheme == .dark)

        content
            .padding(paddingAmount)
            .background {
                surfaceBackground(shape: shape, isDark: isDark)
            }
            .overlay {
                surfaceBorderOverlay(shape: shape, isDark: isDark)
            }
    }

    @ViewBuilder
    private func surfaceBackground(shape: RoundedRectangle, isDark: Bool) -> some View {
        if visualSkin == .classic {
            switch prominence {
            case .prominent, .standard:
                let shadow = CNSurfaceTokens.classicSoftShadow(level: .l1Stage, scheme: colorScheme)
                shape
                    .fill(CNSurfaceTokens.classicSurfaceFill(level: .l1Stage, scheme: colorScheme))
                    .shadow(
                        color: effectiveReduceTransparency ? .clear : shadow.color,
                        radius: prominence == .prominent ? shadow.radius : shadow.radius * 0.8,
                        y: shadow.y
                    )
            case .quiet:
                shape.fill(CNSurfaceTokens.classicInnerBlockFill(for: colorScheme))
            }
        } else {
            let shadow = CNSurfaceTokens.liftShadow(level: .l1Stage, scheme: colorScheme)
            switch prominence {
            case .prominent, .standard:
                ZStack {
                    if !effectiveReduceTransparency {
                        CNVisualEffectBackground(
                            material: isDark ? .hudWindow : .underWindowBackground,
                            blendingMode: .withinWindow
                        )
                        .opacity(isDark ? 0.40 : 0.62)
                        .clipShape(shape)
                    }
                    if effectiveReduceTransparency {
                        shape.fill(
                            isDark
                                ? Color(red: 0.048, green: 0.054, blue: 0.074)
                                : Color(red: 0.992, green: 0.988, blue: 0.980)
                        )
                    } else if isDark {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.052, green: 0.058, blue: 0.082).opacity(effectiveIncreasedContrast ? 0.92 : 0.80),
                                    Color(red: 0.034, green: 0.039, blue: 0.056).opacity(effectiveIncreasedContrast ? 0.95 : 0.85)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(shape.fill(Color.white.opacity(prominence == .prominent ? 0.035 : 0.025)))
                    } else {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(effectiveIncreasedContrast ? 0.94 : 0.80),
                                    Color(red: 0.988, green: 0.984, blue: 0.974).opacity(effectiveIncreasedContrast ? 0.90 : 0.72)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .shadow(
                    color: effectiveReduceTransparency ? .clear : shadow.color.opacity(prominence == .prominent ? 1.0 : 0.75),
                    radius: prominence == .prominent ? shadow.radius : shadow.radius * 0.75,
                    y: prominence == .prominent ? shadow.y : shadow.y * 0.7
                )

            case .quiet:
                // Flat whisper separation inside L1 stages (never nests L1 inside L1 or carved 3D grooves).
                shape.fill(
                    isDark
                        ? Color.white.opacity(effectiveIncreasedContrast ? 0.055 : 0.028)
                        : Color(red: 0.25, green: 0.23, blue: 0.20).opacity(effectiveIncreasedContrast ? 0.06 : 0.032)
                )
            }
        }
    }

    @ViewBuilder
    private func surfaceBorderOverlay(shape: RoundedRectangle, isDark: Bool) -> some View {
        if visualSkin == .classic {
            switch prominence {
            case .prominent, .standard:
                if isAlertTint {
                    shape.strokeBorder(
                        tint.opacity(effectiveIncreasedContrast ? 0.65 : 0.42),
                        lineWidth: effectiveIncreasedContrast ? 1.35 : 1.0
                    )
                } else {
                    shape.strokeBorder(
                        CNSurfaceTokens.classicBorder(
                            level: .l1Stage,
                            scheme: colorScheme,
                            increasedContrast: effectiveIncreasedContrast
                        ),
                        lineWidth: effectiveIncreasedContrast ? 1.35 : 1.0
                    )
                }
            case .quiet:
                shape.strokeBorder(
                    CNSurfaceTokens.classicInnerBlockBorder(
                        for: colorScheme,
                        increasedContrast: effectiveIncreasedContrast
                    ),
                    lineWidth: 1.0
                )
            }
        } else {
            switch prominence {
            case .prominent, .standard:
                if isAlertTint {
                    shape.strokeBorder(
                        tint.opacity(effectiveIncreasedContrast ? 0.55 : 0.32),
                        lineWidth: effectiveIncreasedContrast ? 1.35 : 1.0
                    )
                } else {
                    shape.strokeBorder(
                        CNSurfaceTokens.glassStroke(
                            level: .l1Stage,
                            scheme: colorScheme,
                            increasedContrast: effectiveIncreasedContrast
                        ),
                        lineWidth: effectiveIncreasedContrast ? 1.35 : 1.0
                    )
                }
            case .quiet:
                if effectiveIncreasedContrast {
                    shape.strokeBorder(
                        isDark ? Color.white.opacity(0.26) : Color.black.opacity(0.22),
                        lineWidth: 1.0
                    )
                }
            }
        }
    }
}

/// Interactive Subordinate Card Modifier: Quiet L1 obsidian/porcelain glass at rest,
/// illuminates a restrained Emerald -> Ice -> Indigo optical aurora rim on hover.
private struct CNHoverHaloTileModifier: ViewModifier {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
    let cornerRadius: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let reduceTransparency = surfaceState?.syntheticReduceTransparency ?? envReduceTransparency
        let increasedContrast = (surfaceState?.syntheticIncreaseContrast ?? (envContrast == .increased))

        content
            .cnGlassSurface(.l1Stage, cornerRadius: cornerRadius, showsStroke: !isHovered || reduceTransparency || visualSkin == .classic, showsShadow: true)
            .overlay {
                if isHovered && !reduceTransparency {
                    if visualSkin == .classic {
                        shape.strokeBorder(
                            CNSurfaceTokens.classicPrimaryAccent(for: colorScheme).opacity(0.75),
                            lineWidth: increasedContrast ? 1.45 : 1.15
                        )
                        .allowsHitTesting(false)
                    } else {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.75),
                                    CNSurfaceTokens.auroraIce(for: colorScheme).opacity(0.85),
                                    CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(0.72)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: increasedContrast ? 1.45 : 1.15
                        )
                        .allowsHitTesting(false)
                    }
                }
            }
            .onHover { isHovered = $0 }
    }
}

extension View {
    func cnCard(
        prominence: CNSurfaceProminence = .standard,
        tint: Color = CNTheme.accent
    ) -> some View {
        modifier(CNCeramicSurfaceModifier(prominence: prominence, tint: tint))
    }

    func cnHeroPanel() -> some View {
        cnCard(prominence: .prominent, tint: CNTheme.accent)
    }

    func cnHoverHaloCard(cornerRadius: CGFloat = CNSurfaceTokens.cardRadius) -> some View {
        modifier(CNHoverHaloTileModifier(cornerRadius: cornerRadius))
    }

    func cnInsetPanel() -> some View {
        cnCard(prominence: .quiet, tint: CNTheme.accent)
    }

    func cnLiquidGlass(
        cornerRadius: CGFloat = CNSurfaceTokens.cardRadius,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            CNLiquidGlassModifier(
                cornerRadius: cornerRadius,
                isCapsule: false,
                interactive: interactive,
                tint: tint
            )
        )
    }

    func cnLiquidGlassCapsule(
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            CNLiquidGlassModifier(
                cornerRadius: 999,
                isCapsule: true,
                interactive: interactive,
                tint: tint
            )
        )
    }

    @ViewBuilder
    func cnGlassButton(prominent: Bool = false) -> some View {
        if prominent {
            self.cnPrimaryAuroraButton(size: .small)
        } else {
            self.cnSecondaryGlassButton(size: .small)
        }
    }

    func monospacedMetric() -> some View {
        self.monospacedDigit()
    }

    func cnModalAppearance(_ preference: AppAppearancePreference) -> some View {
        self
            .preferredColorScheme(preference.preferredColorScheme)
            .background(CNModalAppearanceConfigurator(appearanceOverride: preference.nsAppearance))
    }
}

extension Color {
    static func outcome(_ outcome: ActivityEntry.Outcome) -> Color {
        switch outcome {
        case .success: return CNTheme.success
        case .partial: return CNTheme.warning
        case .failed: return CNTheme.danger
        }
    }
}

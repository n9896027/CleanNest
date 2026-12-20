import AppKit
import SwiftUI
import CleanNestCore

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

    static let accent = dynamicColor(
        light: (0.165, 0.435, 0.592, 1.0), // #2A6F97 Deep Celadon Glaze Ink
        dark: (0.310, 0.765, 0.969, 1.0)   // #4FC3F7 Glacial Prism Cyan
    )
    static let accentStrong = dynamicColor(
        light: (0.129, 0.365, 0.514, 1.0), // #215D83 Celadon Cobalt
        dark: (0.447, 0.690, 0.988, 1.0)   // #72B0FC Luminous Ice Blue
    )
    static let forestInk = dynamicColor(
        light: (0.094, 0.102, 0.125, 1.0), // #181A20 Deep Kiln Ink
        dark: (0.957, 0.965, 0.984, 1.0)   // #F4F6FB Pearl White Ink
    )
    static let forestInkForeground = dynamicColor(
        light: (0.988, 0.984, 0.976, 1.0), // #FCFBF9 Warm Porcelain White
        dark: (0.035, 0.043, 0.067, 1.0)   // #090B11 Obsidian Ink
    )

    // Categorical Optical / Nacre Palette
    static let cyan = dynamicColor(
        light: (0.196, 0.545, 0.682, 1.0), // #328BAE Celadon Cyan
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Glacial Cyan
    )
    static let mint = dynamicColor(
        light: (0.235, 0.588, 0.647, 1.0), // #3C96A5 Qingbai Glaze
        dark: (0.490, 0.827, 0.988, 1.0)   // #7DD3FC Ice Cyan
    )
    static let violet = dynamicColor(
        light: (0.475, 0.412, 0.725, 1.0), // #7969B9 Opal Lavender Ink
        dark: (0.753, 0.518, 0.988, 1.0)   // #C084FC Thin-Film Violet
    )

    // Thin-Film Interference (Dark) & Akoya Mother-of-Pearl Nacre (Light) Tokens
    static let haloCoral = dynamicColor(
        light: (0.953, 0.667, 0.627, 1.0), // #F3AAA0 Akoya Rose-Champagne
        dark: (1.000, 0.478, 0.349, 1.0)   // #FF7A59 Thin-Film Coral
    )
    static let haloAmber = dynamicColor(
        light: (0.965, 0.808, 0.651, 1.0), // #F6CEA6 Warm Champagne Gold
        dark: (0.984, 0.749, 0.141, 1.0)   // #FBBF24 Prism Amber
    )
    static let haloViolet = dynamicColor(
        light: (0.765, 0.694, 0.941, 1.0), // #C3B1F0 Opal Lavender Nacre
        dark: (0.831, 0.475, 0.976, 1.0)   // #D479F9 Thin-Film Orchid
    )
    static let haloCyan = dynamicColor(
        light: (0.522, 0.812, 0.902, 1.0), // #85CFE6 Celadon Ice Nacre
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Thin-Film Ice Cyan
    )

    // Semantic States
    static let success = dynamicColor(
        light: (0.165, 0.490, 0.620, 1.0), // #2A7D9E Calm Celadon
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Glacial Cyan
    )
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
        light: (0.973, 0.965, 0.945, 1.0), // #F8F6F1 Glazed Alabaster Stage
        dark: (0.031, 0.035, 0.051, 1.0)   // #08090D Matte Obsidian Stage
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
    static let ceramicHeroBorder = dynamicColor(
        light: (0.765, 0.694, 0.941, 0.45),
        dark: (0.220, 0.741, 0.973, 0.35)
    )

    static let surface = dynamicColor(
        light: (0.992, 0.988, 0.980, 1.0), // #FDFCFA Glazed Porcelain Tile
        dark: (0.051, 0.063, 0.090, 1.0)   // #0D1017 Quiet Matte Obsidian Card
    )
    static let surfaceElevated = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.99), // #FFFFFF Pure Specular Glaze
        dark: (0.075, 0.090, 0.129, 0.98)   // #131721 Elevated Obsidian
    )
    static let surfaceSubtle = dynamicColor(
        light: (0.914, 0.898, 0.867, 0.97), // #E9E5DD Carved Bisque Groove
        dark: (0.043, 0.051, 0.075, 0.96)   // #0B0D13 Recessed Obsidian Groove
    )
    static let rowHover = dynamicColor(
        light: (0.949, 0.898, 0.918, 0.28), // Subtle Rose-Nacre Hover Blush
        dark: (0.220, 0.741, 0.973, 0.055)
    )
    static let divider = dynamicColor(
        light: (0.420, 0.388, 0.349, 0.11), // Soft Warm Bisque Hairline
        dark: (1.000, 1.000, 1.000, 0.068)
    )
    static let hairline = dynamicColor(
        light: (0.450, 0.416, 0.376, 0.13), // Delicate Ceramic Rim Line
        dark: (0.850, 0.910, 1.000, 0.082)
    )

    static let glassFill = dynamicColor(
        light: (1.000, 0.996, 0.990, 0.88), // Translucent Glazed Porcelain
        dark: (0.067, 0.082, 0.118, 0.82)   // Smoked Obsidian Glass
    )
    static let glassActiveFill = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.98), // Raised White Porcelain Pill
        dark: (0.090, 0.110, 0.157, 0.94)   // Active Matte Obsidian Pill
    )
    static let glassRimTop = dynamicColor(
        light: (1.000, 1.000, 1.000, 1.00), // Thick White Porcelain Glaze Lip
        dark: (0.920, 0.960, 1.000, 0.18)   // Specular Obsidian Micro-Bevel
    )
    static let glassRimBottom = dynamicColor(
        light: (0.720, 0.690, 0.650, 0.22), // Bisque Base Thickness
        dark: (0.220, 0.741, 0.973, 0.14)   // Glacial Cyan Edge Hint
    )
    static let specularHighlight = glassRimTop
    static let secondaryText = Color(nsColor: .secondaryLabelColor)

    static let pagePadding: CGFloat = 30
    static let cardPadding: CGFloat = 20
    static let cardRadius: CGFloat = 18
    static let controlRadius: CGFloat = 11
    static let contentMaxWidth: CGFloat = 1_160

    static func isAlert(_ color: Color) -> Bool {
        color == warning || color == danger || color == .orange || color == .red
    }

    // MARK: - Canonical Optical / Nacre Gradient Builders

    static func thinFilmRimGradient(isDark: Bool, angleOffset: Double = 0) -> AngularGradient {
        if isDark {
            return AngularGradient(
                stops: [
                    .init(color: Color(red: 1.00, green: 0.47, blue: 0.31), location: 0.00),
                    .init(color: Color(red: 0.98, green: 0.72, blue: 0.18), location: 0.11),
                    .init(color: Color.white.opacity(0.14), location: 0.26),
                    .init(color: Color(red: 0.22, green: 0.74, blue: 0.97), location: 0.48),
                    .init(color: Color(red: 0.51, green: 0.55, blue: 0.97), location: 0.66),
                    .init(color: Color(red: 0.91, green: 0.47, blue: 0.98), location: 0.80),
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
                    .init(color: Color(red: 0.765, green: 0.694, blue: 0.941), location: 0.66),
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let cornerRadius: CGFloat
    let isCapsule: Bool
    let interactive: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        if colorScheme == .light && !reduceTransparency {
            porcelainCapsuleOrTile(content)
        } else if reduceTransparency {
            opaqueFallback(content)
        } else {
            darkObsidianGlass(content)
        }
    }

    @ViewBuilder
    private func porcelainCapsuleOrTile(_ content: Content) -> some View {
        let fillGradient = LinearGradient(
            colors: [
                Color.white,
                Color(red: 0.969, green: 0.957, blue: 0.937)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        if isCapsule {
            content
                .background {
                    Capsule()
                        .fill(
                            fillGradient
                                .shadow(.inner(color: .white, radius: 1.0, x: 0, y: 1.5))
                                .shadow(.inner(color: Color(red: 0.74, green: 0.71, blue: 0.67).opacity(0.28), radius: 2, x: 0, y: -1.5))
                        )
                        .shadow(color: Color(red: 0.28, green: 0.25, blue: 0.22).opacity(0.07), radius: 6, y: 2.5)
                        .overlay {
                            if let tint {
                                Capsule().fill(tint.opacity(0.08))
                            }
                        }
                }
                .overlay(
                    Capsule().strokeBorder(Color(red: 0.48, green: 0.45, blue: 0.40).opacity(0.14), lineWidth: 0.65)
                )
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background {
                    shape
                        .fill(
                            fillGradient
                                .shadow(.inner(color: .white, radius: 1.2, x: 0, y: 1.8))
                                .shadow(.inner(color: Color(red: 0.74, green: 0.71, blue: 0.67).opacity(0.26), radius: 2.5, x: 0, y: -1.5))
                        )
                        .shadow(color: Color(red: 0.28, green: 0.25, blue: 0.22).opacity(0.07), radius: 8, y: 3)
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(0.08))
                            }
                        }
                }
                .overlay(
                    shape.strokeBorder(Color(red: 0.48, green: 0.45, blue: 0.40).opacity(0.14), lineWidth: 0.65)
                )
        }
    }

    @ViewBuilder
    private func darkObsidianGlass(_ content: Content) -> some View {
        let rimGradient = LinearGradient(
            colors: [
                Color.white.opacity(0.16),
                Color.white.opacity(0.05),
                CNTheme.haloCyan.opacity(0.14)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        if isCapsule {
            content
                .background {
                    ZStack {
                        Capsule()
                            .fill(Color(red: 0.055, green: 0.067, blue: 0.094))
                            .shadow(color: Color.black.opacity(0.42), radius: 8, y: 3)
                        if let tint {
                            Capsule().fill(tint.opacity(0.15))
                        }
                    }
                }
                .overlay(Capsule().strokeBorder(rimGradient, lineWidth: 0.75))
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background {
                    ZStack {
                        shape
                            .fill(Color(red: 0.055, green: 0.067, blue: 0.094))
                            .shadow(color: Color.black.opacity(0.42), radius: 10, y: 3)
                        if let tint {
                            shape.fill(tint.opacity(0.15))
                        }
                    }
                }
                .overlay(shape.strokeBorder(rimGradient, lineWidth: 0.75))
        }
    }

    @ViewBuilder
    private func opaqueFallback(_ content: Content) -> some View {
        if isCapsule {
            content
                .background(CNTheme.surfaceElevated, in: Capsule())
                .overlay(Capsule().strokeBorder(CNTheme.hairline, lineWidth: 0.8))
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background(CNTheme.surfaceElevated, in: shape)
                .overlay(shape.strokeBorder(CNTheme.hairline, lineWidth: 0.8))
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
///   - Dark: Matte Obsidian Focal Card + 1.35pt Thin-Film Interference Rim + Localized Corner Bloom
///   - Light: Dehua Thick-Glazed Bone China Vessel + Subsurface Akoya Mother-of-Pearl Blush + 2.2pt Pure White Glaze Lip
/// - `.standard`:
///   - Dark: Whisper-quiet Matte Obsidian (`#0D1017`) — zero rainbow clutter
///   - Light: Sculpted Glazed White Porcelain Tile (`2pt` white glaze top lip + warm bisque contact shadow)
/// - `.quiet`:
///   - Dark: Recessed Obsidian Well (`#0B0D13`)
///   - Light: Carved Concave Bisque Porcelain Groove (`.shadow(.inner(...))`)
private struct CNCeramicSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let prominence: CNSurfaceProminence
    let tint: Color

    private var radius: CGFloat {
        switch prominence {
        case .prominent: return 20
        case .standard: return 17
        case .quiet: return 13
        }
    }

    private var paddingAmount: CGFloat {
        switch prominence {
        case .prominent: return 24
        case .standard: return 18
        case .quiet: return 13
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
                ZStack {
                    if prominence == .prominent && !reduceTransparency && !isAlertTint {
                        prominentOuterAura(shape: shape, isDark: isDark)
                    }
                    surfaceBackground(shape: shape, isDark: isDark)
                }
            }
            .overlay {
                surfaceBorderOverlay(shape: shape, isDark: isDark)
            }
    }

    @ViewBuilder
    private func prominentOuterAura(shape: RoundedRectangle, isDark: Bool) -> some View {
        if isDark {
            let base = Color(red: 0.035, green: 0.043, blue: 0.063)
            shape.fill(base)
                .shadow(color: Color.black.opacity(0.62), radius: 22, y: 12)
            shape.fill(base)
                .shadow(color: Color(red: 1.00, green: 0.47, blue: 0.31).opacity(0.15), radius: 18, x: -10, y: -6)
            shape.fill(base)
                .shadow(color: Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.16), radius: 20, x: 12, y: 8)
        } else {
            shape.fill(Color.white)
                .shadow(color: Color(red: 0.34, green: 0.30, blue: 0.27).opacity(0.09), radius: 20, y: 10)
            shape.fill(Color.white)
                .shadow(color: Color(red: 0.95, green: 0.67, blue: 0.63).opacity(0.20), radius: 15, x: -8, y: -4)
            shape.fill(Color.white)
                .shadow(color: Color(red: 0.52, green: 0.81, blue: 0.90).opacity(0.22), radius: 17, x: 10, y: 7)
        }
    }

    @ViewBuilder
    private func surfaceBackground(shape: RoundedRectangle, isDark: Bool) -> some View {
        switch prominence {
        case .prominent:
            if isAlertTint {
                shape.fill(
                    LinearGradient(
                        colors: [
                            tint.opacity(isDark ? 0.14 : 0.09),
                            CNTheme.surface
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            } else if isDark {
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.055, green: 0.067, blue: 0.098),
                                Color(red: 0.035, green: 0.043, blue: 0.063)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    if !reduceTransparency {
                        shape.fill(
                            RadialGradient(
                                colors: [CNTheme.haloCoral.opacity(0.085), .clear],
                                center: UnitPoint(x: 0.10, y: 0.0),
                                startRadius: 6,
                                endRadius: 280
                            )
                        )
                        shape.fill(
                            RadialGradient(
                                colors: [CNTheme.haloCyan.opacity(0.095), .clear],
                                center: UnitPoint(x: 0.90, y: 1.0),
                                startRadius: 6,
                                endRadius: 300
                            )
                        )
                    }
                }
            } else {
                // Light Mode: Glazed Bone China + Subsurface Akoya Mother-of-Pearl Blush + Thick 2.2pt Glaze Lip
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white,
                                Color(red: 0.988, green: 0.984, blue: 0.976),
                                Color(red: 0.961, green: 0.949, blue: 0.925)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .shadow(.inner(color: .white, radius: 1.2, x: 0, y: 2.4))
                        .shadow(.inner(color: Color(red: 0.73, green: 0.71, blue: 0.78).opacity(0.28), radius: 4.5, x: 0, y: -2.5))
                    )
                    if !reduceTransparency {
                        // Subsurface Rose-Champagne Blush
                        shape.fill(
                            RadialGradient(
                                colors: [Color(red: 0.988, green: 0.839, blue: 0.882).opacity(0.38), .clear],
                                center: UnitPoint(x: 0.07, y: 0.14),
                                startRadius: 8,
                                endRadius: 290
                            )
                        )
                        // Subsurface Opal-Lavender Sheen
                        shape.fill(
                            RadialGradient(
                                colors: [Color(red: 0.863, green: 0.831, blue: 0.988).opacity(0.30), .clear],
                                center: UnitPoint(x: 0.55, y: 1.0),
                                startRadius: 8,
                                endRadius: 270
                            )
                        )
                        // Subsurface Celadon-Ice Corner Luster
                        shape.fill(
                            RadialGradient(
                                colors: [Color(red: 0.776, green: 0.933, blue: 0.973).opacity(0.42), .clear],
                                center: UnitPoint(x: 0.94, y: 0.84),
                                startRadius: 8,
                                endRadius: 300
                            )
                        )
                        // Gallery Window Curved Specular Glaze Highlight
                        shape.fill(
                            RadialGradient(
                                colors: [Color.white.opacity(0.95), .clear],
                                center: UnitPoint(x: 0.26, y: 0.0),
                                startRadius: 4,
                                endRadius: 260
                            )
                        )
                    }
                }
            }

        case .standard:
            if isDark {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.055, green: 0.067, blue: 0.094),
                            Color(red: 0.039, green: 0.047, blue: 0.071)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else {
                // Sculpted Glazed Porcelain Tile
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white,
                                Color(red: 0.984, green: 0.976, blue: 0.965),
                                Color(red: 0.953, green: 0.941, blue: 0.918)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .shadow(.inner(color: .white, radius: 1.0, x: 0, y: 2.0))
                        .shadow(.inner(color: Color(red: 0.76, green: 0.74, blue: 0.70).opacity(0.24), radius: 3.5, x: 0, y: -2.0))
                    )
                    if !reduceTransparency {
                        shape.fill(
                            RadialGradient(
                                colors: [Color.white.opacity(0.85), .clear],
                                center: UnitPoint(x: 0.22, y: 0.0),
                                startRadius: 2,
                                endRadius: 200
                            )
                        )
                    }
                }
                .shadow(color: Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.062), radius: 12, y: 5)
            }

        case .quiet:
            if isDark {
                shape.fill(CNTheme.surfaceSubtle)
            } else {
                // Carved Concave Bisque Porcelain Groove
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.894, green: 0.878, blue: 0.847),
                            Color(red: 0.933, green: 0.918, blue: 0.894)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .shadow(.inner(color: Color(red: 0.36, green: 0.32, blue: 0.28).opacity(0.16), radius: 3.5, x: 0, y: 2.0))
                    .shadow(.inner(color: .white.opacity(0.90), radius: 1.0, x: 0, y: -1.0))
                )
            }
        }
    }

    @ViewBuilder
    private func surfaceBorderOverlay(shape: RoundedRectangle, isDark: Bool) -> some View {
        switch prominence {
        case .prominent:
            if isAlertTint {
                shape.strokeBorder(tint.opacity(0.32), lineWidth: 1.1)
            } else {
                shape.strokeBorder(
                    CNTheme.thinFilmRimGradient(isDark: isDark),
                    lineWidth: isDark ? 1.35 : 1.75
                )
            }
        case .standard:
            if isDark {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.10), Color.white.opacity(0.045)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            } else {
                shape.strokeBorder(
                    Color(red: 0.52, green: 0.49, blue: 0.45).opacity(0.13),
                    lineWidth: 0.7
                )
            }
        case .quiet:
            shape.strokeBorder(
                isDark ? CNTheme.hairline : Color.white.opacity(0.75),
                lineWidth: 0.65
            )
        }
    }
}

/// Interactive Subordinate Card Modifier: Quiet at rest, awakens delicate Thin-Film (Dark) or Nacre Blush (Light) on hover.
private struct CNHoverHaloTileModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let cornerRadius: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = (colorScheme == .dark)

        content
            .background {
                if isDark {
                    shape.fill(
                        LinearGradient(
                            colors: isHovered
                                ? [Color(red: 0.067, green: 0.082, blue: 0.122), Color(red: 0.043, green: 0.055, blue: 0.082)]
                                : [Color(red: 0.055, green: 0.067, blue: 0.094), Color(red: 0.039, green: 0.047, blue: 0.071)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                } else {
                    ZStack {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white,
                                    Color(red: 0.988, green: 0.980, blue: 0.969),
                                    Color(red: 0.957, green: 0.945, blue: 0.922)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .shadow(.inner(color: .white, radius: 1.0, x: 0, y: 2.0))
                            .shadow(.inner(color: Color(red: 0.76, green: 0.74, blue: 0.70).opacity(0.24), radius: 3.0, x: 0, y: -1.8))
                        )
                        if isHovered && !reduceTransparency {
                            shape.fill(
                                RadialGradient(
                                    colors: [Color(red: 0.988, green: 0.855, blue: 0.894).opacity(0.32), .clear],
                                    center: .topLeading,
                                    startRadius: 4,
                                    endRadius: 210
                                )
                            )
                            shape.fill(
                                RadialGradient(
                                    colors: [Color(red: 0.796, green: 0.933, blue: 0.976).opacity(0.34), .clear],
                                    center: .bottomTrailing,
                                    startRadius: 4,
                                    endRadius: 210
                                )
                            )
                        }
                    }
                    .shadow(
                        color: Color(red: 0.30, green: 0.27, blue: 0.23).opacity(isHovered ? 0.09 : 0.055),
                        radius: isHovered ? 14 : 9,
                        y: isHovered ? 6 : 4
                    )
                }
            }
            .overlay {
                if isHovered && !reduceTransparency {
                    shape.strokeBorder(
                        CNTheme.thinFilmRimGradient(isDark: isDark),
                        lineWidth: isDark ? 1.15 : 1.4
                    )
                } else {
                    shape.strokeBorder(
                        isDark
                            ? Color.white.opacity(0.08)
                            : Color(red: 0.52, green: 0.49, blue: 0.45).opacity(0.13),
                        lineWidth: 0.7
                    )
                }
            }
            .animation(.easeOut(duration: 0.18), value: isHovered)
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

    func cnHoverHaloCard(cornerRadius: CGFloat = 15) -> some View {
        modifier(CNHoverHaloTileModifier(cornerRadius: cornerRadius))
    }

    func cnInsetPanel() -> some View {
        cnCard(prominence: .quiet, tint: CNTheme.accent)
    }

    func cnLiquidGlass(
        cornerRadius: CGFloat = 14,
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
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
                    .tint(CNTheme.accentStrong)
            } else {
                self.buttonStyle(.glass)
                    .tint(nil)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
                    .tint(CNTheme.accentStrong)
            } else {
                self.buttonStyle(.bordered)
                    .tint(nil)
            }
        }
        #else
        if prominent {
            self.buttonStyle(.borderedProminent)
                .tint(CNTheme.accentStrong)
        } else {
            self.buttonStyle(.bordered)
                .tint(nil)
        }
        #endif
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

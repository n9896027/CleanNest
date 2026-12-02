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

    // Primary Brand & Interactive Focus — CleanNest Sage Emerald & Deep Forest Ceramic
    static let accent = dynamicColor(
        light: (0.106, 0.541, 0.404, 1.0), // #1B8A67 Warm Botanical Jade
        dark: (0.216, 0.788, 0.576, 1.0)   // #37C993 Soft Celadon Jade
    )
    static let accentStrong = dynamicColor(
        light: (0.090, 0.463, 0.341, 1.0), // #177657 Rich Forest Jade
        dark: (0.145, 0.608, 0.447, 1.0)   // #259B72 Deep Luminous Jade
    )
    static let forestInk = dynamicColor(
        light: (0.086, 0.200, 0.161, 1.0), // #163329 Draft C Ceramic CTA Fill
        dark: (0.235, 0.808, 0.604, 1.0)   // #3CCEA0 Luminous Dark-Mode Ceramic Fill
    )
    static let forestInkForeground = dynamicColor(
        light: (0.957, 0.984, 0.973, 1.0), // #F4FBF8 Warm Ivory on Forest Ink
        dark: (0.055, 0.137, 0.106, 1.0)   // #0E231B Deep Pine Ink on Celadon
    )

    // Restrained Botanical / Mineral Categorical Palette
    static let cyan = dynamicColor(
        light: (0.180, 0.525, 0.588, 1.0), // #2E8696 Mineral Teal
        dark: (0.376, 0.745, 0.808, 1.0)
    )
    static let mint = dynamicColor(
        light: (0.133, 0.569, 0.427, 1.0), // #22916D Sage Mint
        dark: (0.278, 0.800, 0.588, 1.0)
    )
    static let violet = dynamicColor(
        light: (0.435, 0.478, 0.784, 1.0), // #6F7AC8 Soft Periwinkle Slate
        dark: (0.604, 0.639, 0.925, 1.0)
    )

    // Semantic States (Warm Amber & Terracotta Coral — never harsh neon)
    static let success = dynamicColor(
        light: (0.118, 0.565, 0.412, 1.0),
        dark: (0.243, 0.788, 0.553, 1.0)
    )
    static let warning = dynamicColor(
        light: (0.722, 0.431, 0.043, 1.0), // #B86E0B Warm Ochre Amber
        dark: (0.933, 0.686, 0.275, 1.0)
    )
    static let danger = dynamicColor(
        light: (0.776, 0.275, 0.239, 1.0), // #C6463D Terracotta Red
        dark: (0.929, 0.424, 0.396, 1.0)
    )

    // Scheme C Surface Architecture:
    // 1. Unified Warm Linen Outer Shell (`#EFEEE9` Light / `#111413` Dark)
    // 2. Floating Warm Alabaster Paper Stage (`#FCFBF8` Light / `#171B19` Dark)
    // 3. Sculptural Ceramic Focal Pair (`ceramicHero` & `ceramicStone`)
    static let shellBackdrop = dynamicColor(
        light: (0.937, 0.933, 0.914, 1.0), // #EFEEE9 Warm Linen
        dark: (0.067, 0.078, 0.075, 1.0)   // #111413 Deep Pine Linen
    )
    static let stage = dynamicColor(
        light: (0.988, 0.984, 0.973, 1.0), // #FCFBF8 Warm Alabaster Paper
        dark: (0.090, 0.106, 0.098, 1.0)   // #171B19 Soft Graphite Paper
    )
    static let canvas = stage
    static let sidebar = Color.clear

    static let ceramicHeroStart = dynamicColor(
        light: (0.914, 0.957, 0.933, 1.0), // #E9F4EE Sage Glaze
        dark: (0.094, 0.153, 0.129, 1.0)   // #182721 Deep Sage Glaze
    )
    static let ceramicHeroEnd = dynamicColor(
        light: (0.973, 0.969, 0.949, 1.0), // #F8F7F2 Warm Ivory Glaze
        dark: (0.106, 0.125, 0.118, 1.0)   // #1B201E Warm Graphite
    )
    static let ceramicHeroBorder = dynamicColor(
        light: (0.106, 0.541, 0.404, 0.14),
        dark: (0.216, 0.788, 0.576, 0.20)
    )

    // Calm Tonal Stone Surfaces (replaces harsh wireframe boxes across all 5 workspaces)
    static let surface = dynamicColor(
        light: (0.965, 0.961, 0.941, 1.0), // #F6F5F0 Sculptural Warm Stone
        dark: (0.114, 0.133, 0.125, 1.0)   // #1D2220 Soft Elevated Graphite
    )
    static let surfaceElevated = dynamicColor(
        light: (1.000, 1.000, 0.996, 0.96),
        dark: (0.141, 0.165, 0.157, 0.96)
    )
    static let surfaceSubtle = dynamicColor(
        light: (0.949, 0.945, 0.925, 0.95), // #F2F1EC Recessed Linen
        dark: (0.078, 0.094, 0.086, 0.95)
    )
    static let rowHover = dynamicColor(
        light: (0.06, 0.10, 0.08, 0.032),
        dark: (1.00, 1.00, 1.00, 0.036)
    )
    static let divider = dynamicColor(
        light: (0.12, 0.14, 0.13, 0.068),   // #EAE9E3 Delicate Paper Rule
        dark: (1.00, 1.00, 1.00, 0.068)
    )
    static let hairline = dynamicColor(
        light: (0.12, 0.14, 0.13, 0.058),   // Whisper-soft ceramic edge
        dark: (1.00, 1.00, 1.00, 0.072)
    )

    // Glisse (`0kzh/glisse`) Calibrated Liquid Glass Optical Tokens
    static let glassFill = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.66), // --lg-glass light
        dark: (0.165, 0.180, 0.173, 0.64)   // --lg-glass dark
    )
    static let glassActiveFill = dynamicColor(
        light: (0.992, 0.988, 0.976, 0.92), // Luminous Alabaster Lens
        dark: (0.220, 0.247, 0.235, 0.84)
    )
    static let glassRimTop = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.88), // --lg-rim-shine top lip
        dark: (1.000, 1.000, 1.000, 0.20)
    )
    static let glassRimBottom = dynamicColor(
        light: (0.08, 0.10, 0.09, 0.075),   // --lg-edge bottom lip
        dark: (1.00, 1.00, 1.00, 0.075)
    )
    static let specularHighlight = glassRimTop
    static let secondaryText = Color(nsColor: .secondaryLabelColor)

    static let pagePadding: CGFloat = 30
    static let cardPadding: CGFloat = 20
    static let cardRadius: CGFloat = 16
    static let controlRadius: CGFloat = 10
    static let contentMaxWidth: CGFloat = 1_160

    static func isAlert(_ color: Color) -> Bool {
        color == warning || color == danger || color == .orange || color == .red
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
        case .light: return "温润浅色"
        case .dark: return "静谧深色"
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

/// Warm Alabaster Paper Stage Backdrop (used inside the floating right-hand stage & sheets).
struct AppCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            CNTheme.stage

            if !reduceTransparency {
                RadialGradient(
                    colors: [
                        CNTheme.accent.opacity(colorScheme == .dark ? 0.032 : 0.022),
                        Color.clear
                    ],
                    center: .topLeading,
                    startRadius: 20,
                    endRadius: 520
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// Outer Warm-Linen Window Backdrop (`#EFEEE9` Light / `#111413` Dark) with subtle optical luminance
/// so floating Liquid Glass pills, sidebars, and toolbars have tonal depth behind them to refract.
struct CNShellBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            CNTheme.shellBackdrop

            if !reduceTransparency {
                LinearGradient(
                    colors: [
                        CNTheme.accent.opacity(colorScheme == .dark ? 0.045 : 0.030),
                        Color.clear,
                        Color.white.opacity(colorScheme == .dark ? 0.01 : 0.22)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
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

/// Restrained warm-linen glyph badge — whisper-quiet neutral stone by default,
/// warming to soft amber/terracotta only on real alerts.
struct CNIconTile: View {
    let symbol: String
    var tint: Color = CNTheme.accent
    var size: CGFloat = 28

    private var isAlertTint: Bool {
        CNTheme.isAlert(tint)
    }

    var body: some View {
        let radius = max(6.5, size * 0.26)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(isAlertTint ? tint.opacity(0.12) : CNTheme.surfaceSubtle)
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .medium))
                .foregroundStyle(isAlertTint ? tint : .secondary)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(isAlertTint ? tint.opacity(0.22) : CNTheme.hairline, lineWidth: 0.6)
        )
    }
}

// MARK: - Apple Liquid Glass (`macOS 26+` native `.glassEffect` + Glisse optical fallback)

private struct CNLiquidGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let cornerRadius: CGFloat
    let isCapsule: Bool
    let interactive: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        if reduceTransparency {
            opaqueFallback(content)
        } else {
            glassBody(content)
        }
    }

    @ViewBuilder
    private func glassBody(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let baseGlass: Glass = {
                var g: Glass = .regular
                if let tint { g = g.tint(tint) }
                if interactive { g = g.interactive() }
                return g
            }()
            if isCapsule {
                content.glassEffect(baseGlass, in: .capsule)
            } else {
                content.glassEffect(
                    baseGlass,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
            }
        } else {
            glisseFallback(content)
        }
        #else
        glisseFallback(content)
        #endif
    }

    @ViewBuilder
    private func glisseFallback(_ content: Content) -> some View {
        let rimGradient = LinearGradient(
            colors: [
                CNTheme.glassRimTop,
                CNTheme.glassRimTop.opacity(0.25),
                CNTheme.glassRimBottom
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        if isCapsule {
            content
                .background {
                    ZStack {
                        CNVisualEffectBackground(material: .hudWindow, blendingMode: .withinWindow)
                        CNTheme.glassFill
                        if let tint { tint.opacity(colorScheme == .dark ? 0.16 : 0.10) }
                    }
                    .clipShape(Capsule())
                }
                .overlay(Capsule().strokeBorder(rimGradient, lineWidth: 0.8))
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.07), radius: 8, y: 3)
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background {
                    ZStack {
                        CNVisualEffectBackground(material: .hudWindow, blendingMode: .withinWindow)
                        CNTheme.glassFill
                        if let tint { tint.opacity(colorScheme == .dark ? 0.16 : 0.10) }
                    }
                    .clipShape(shape)
                }
                .overlay(shape.strokeBorder(rimGradient, lineWidth: 0.8))
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.07), radius: 10, y: 3)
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

/// Scheme C Surface Modifier:
/// - `.prominent`: Sculptural Ceramic Glaze Card (Sage-Alabaster gradient + 1pt soft glaze rim, zero heavy shadow)
/// - `.standard`: Calm Warm-Stone Sheet (`#F6F5F0` Light / `#1D2220` Dark, whisper-faint edge, zero wireframe clutter)
/// - `.quiet`: Soft Recessed Linen (`#F2F1EC` Light / `#141816` Dark)
private struct CNCeramicSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let prominence: CNSurfaceProminence
    let tint: Color

    private var radius: CGFloat {
        switch prominence {
        case .prominent: return 16
        case .standard: return 14
        case .quiet: return 11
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
        content
            .padding(paddingAmount)
            .background {
                switch prominence {
                case .prominent:
                    if isAlertTint {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(colorScheme == .dark ? 0.14 : 0.085),
                                    CNTheme.stage
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else if reduceTransparency {
                        shape.fill(CNTheme.surface)
                    } else {
                        shape.fill(
                            LinearGradient(
                                colors: [CNTheme.ceramicHeroStart, CNTheme.ceramicHeroEnd],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                case .standard:
                    shape.fill(CNTheme.surface)
                case .quiet:
                    shape.fill(CNTheme.surfaceSubtle)
                }
            }
            .overlay {
                shape.strokeBorder(
                    prominence == .prominent
                        ? (isAlertTint ? tint.opacity(0.24) : CNTheme.ceramicHeroBorder)
                        : CNTheme.hairline,
                    lineWidth: prominence == .prominent ? 1.0 : 0.65
                )
            }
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

    func cnInsetPanel() -> some View {
        self
            .padding(13)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
            )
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

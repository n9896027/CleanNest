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

    // Primary Brand & Precision Telemetry Spectrum — Titanium Electric Cobalt (Light) & Obsidian Glacial Cyan (Dark)
    static let accent = dynamicColor(
        light: (0.145, 0.388, 0.922, 1.0), // #2563EB Electric Cobalt
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Glacial Cyan
    )
    static let accentStrong = dynamicColor(
        light: (0.114, 0.306, 0.847, 1.0), // #1D4ED8 Deep Cobalt
        dark: (0.376, 0.647, 0.980, 1.0)   // #60A5FA Luminous Ice Blue
    )
    static let forestInk = dynamicColor(
        light: (0.059, 0.090, 0.165, 1.0), // #0F172A Obsidian Titanium Primary CTA
        dark: (0.945, 0.961, 0.976, 1.0)   // #F1F5F9 Pure Anodized Titanium White CTA
    )
    static let forestInkForeground = dynamicColor(
        light: (0.973, 0.980, 0.988, 1.0), // #F8FAFC Crisp Ice White on Obsidian
        dark: (0.035, 0.051, 0.086, 1.0)   // #090D16 Space Black Ink on Titanium White
    )

    // Precision Optical Spectrum Categorical Palette (Zero Website Green)
    static let cyan = dynamicColor(
        light: (0.024, 0.714, 0.831, 1.0), // #06B6D4 Optical Cyan
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Glacial Cyan
    )
    static let mint = dynamicColor(
        light: (0.008, 0.518, 0.780, 1.0), // #0284C7 Telemetry Cerulean
        dark: (0.490, 0.827, 0.988, 1.0)   // #7DD3FC Ice Cyan
    )
    static let violet = dynamicColor(
        light: (0.310, 0.275, 0.898, 1.0), // #4F46E5 Precision Ultramarine
        dark: (0.506, 0.549, 0.973, 1.0)   // #818CF8 Soft Indigo
    )

    // Semantic States (Cobalt/Cyan Online, Signal Amber Warning, Coral Red Danger)
    static let success = dynamicColor(
        light: (0.145, 0.388, 0.922, 1.0), // #2563EB Electric Cobalt Healthy/Ready
        dark: (0.220, 0.741, 0.973, 1.0)   // #38BDF8 Glacial Cyan Healthy/Ready
    )
    static let warning = dynamicColor(
        light: (0.851, 0.467, 0.024, 1.0), // #D97706 Signal Amber
        dark: (0.984, 0.749, 0.141, 1.0)   // #FBBF24 Luminous Signal Amber
    )
    static let danger = dynamicColor(
        light: (0.863, 0.149, 0.149, 1.0), // #DC2626 Precision Red
        dark: (0.973, 0.443, 0.443, 1.0)   // #F87171 Soft Coral Red
    )

    // Titanium Cobalt (Light) & Space Black Obsidian Prism (Dark) Surface Architecture:
    // 1. Anodized Aluminum / Space-Black Outer Chassis (`#E6ECF4` Light / `#090C13` Dark)
    // 2. Optical Ice-White / Dark Prism Inset Stage (`#F9FBFF` Light / `#0F1521` Dark)
    // 3. Refractive Titanium Focal Cards & Machined Panels
    static let shellBackdrop = dynamicColor(
        light: (0.898, 0.922, 0.953, 1.0), // #E5EBF3 Anodized Silver-Ice
        dark: (0.035, 0.047, 0.075, 1.0)   // #090C13 Space Black Chassis
    )
    static let stage = dynamicColor(
        light: (0.976, 0.984, 1.000, 1.0), // #F9FBFF Optical White Stage
        dark: (0.059, 0.082, 0.129, 1.0)   // #0F1521 Dark Prism Stage
    )
    static let canvas = stage
    static let sidebar = Color.clear

    static let ceramicHeroStart = dynamicColor(
        light: (1.000, 1.000, 1.000, 1.0), // #FFFFFF Specular Titanium Top
        dark: (0.090, 0.125, 0.192, 1.0)   // #172031 Deep Prism Top
    )
    static let ceramicHeroEnd = dynamicColor(
        light: (0.937, 0.961, 0.992, 1.0), // #EFF5FD Cool Cobalt-Ice Sheen
        dark: (0.067, 0.094, 0.149, 1.0)   // #111826 Space Obsidian Base
    )
    static let ceramicHeroBorder = dynamicColor(
        light: (0.145, 0.388, 0.922, 0.18),
        dark: (0.220, 0.741, 0.973, 0.24)
    )

    // Machined Titanium & Obsidian Panel Surfaces
    static let surface = dynamicColor(
        light: (0.953, 0.969, 0.992, 1.0), // #F3F7FD Cool Brushed Panel
        dark: (0.082, 0.110, 0.165, 1.0)   // #151C2A Elevated Obsidian Panel
    )
    static let surfaceElevated = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.98),
        dark: (0.102, 0.137, 0.204, 0.98)  // #1A2334
    )
    static let surfaceSubtle = dynamicColor(
        light: (0.918, 0.941, 0.973, 0.96), // #EAF0F8 Recessed Titanium Track
        dark: (0.067, 0.090, 0.137, 0.96)  // #111723 Recessed Obsidian Track
    )
    static let rowHover = dynamicColor(
        light: (0.059, 0.090, 0.165, 0.036),
        dark: (0.220, 0.741, 0.973, 0.055)
    )
    static let divider = dynamicColor(
        light: (0.059, 0.090, 0.165, 0.072),
        dark: (1.000, 1.000, 1.000, 0.068)
    )
    static let hairline = dynamicColor(
        light: (0.059, 0.090, 0.165, 0.082),
        dark: (0.780, 0.890, 1.000, 0.095)
    )

    // Glisse (`0kzh/glisse`) Calibrated Liquid Glass Optical Tokens
    static let glassFill = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.76), // Cool Optical Glass Light
        dark: (0.102, 0.137, 0.208, 0.68)   // Smoked Prism Glass Dark
    )
    static let glassActiveFill = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.95), // Specular White Lens
        dark: (0.153, 0.204, 0.302, 0.88)   // Luminous Obsidian Lens
    )
    static let glassRimTop = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.96), // --lg-rim-shine top lip
        dark: (0.880, 0.950, 1.000, 0.24)   // Specular Ice Rim
    )
    static let glassRimBottom = dynamicColor(
        light: (0.145, 0.388, 0.922, 0.12), // Cool Cobalt Refraction Edge
        dark: (0.220, 0.741, 0.973, 0.12)   // Glacial Cyan Refraction Edge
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
        case .light: return "钛银浅色"
        case .dark: return "黑钛深色"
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

/// Optical White (Light) & Dark Prism (Dark) Stage Backdrop.
struct AppCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            CNTheme.stage

            if !reduceTransparency {
                RadialGradient(
                    colors: [
                        CNTheme.accent.opacity(colorScheme == .dark ? 0.065 : 0.032),
                        Color.clear
                    ],
                    center: colorScheme == .dark ? .top : .topTrailing,
                    startRadius: 16,
                    endRadius: 560
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// Anodized Silver-Ice (Light) & Space-Black Obsidian (Dark) Outer Chassis Backdrop.
struct CNShellBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            CNTheme.shellBackdrop

            if !reduceTransparency {
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.025 : 0.42),
                        Color.clear,
                        CNTheme.accent.opacity(colorScheme == .dark ? 0.035 : 0.028)
                    ],
                    startPoint: .top,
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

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

    // Primary Brand & Interactive Focus — CleanNest Precision Jade / Forest Emerald
    static let accent = dynamicColor(
        light: (0.055, 0.486, 0.357, 1.0),
        dark: (0.192, 0.816, 0.624, 1.0)
    )
    static let accentStrong = dynamicColor(
        light: (0.047, 0.451, 0.329, 1.0),
        dark: (0.075, 0.495, 0.355, 1.0)
    )

    // Restrained Technical Categorical Palette
    static let cyan = dynamicColor(
        light: (0.067, 0.435, 0.522, 1.0),
        dark: (0.310, 0.757, 0.835, 1.0)
    )
    static let mint = dynamicColor(
        light: (0.071, 0.475, 0.322, 1.0),
        dark: (0.227, 0.792, 0.569, 1.0)
    )
    static let violet = dynamicColor(
        light: (0.310, 0.278, 0.706, 1.0),
        dark: (0.569, 0.533, 0.941, 1.0)
    )

    // Semantic Telemetry States
    static let success = dynamicColor(
        light: (0.075, 0.478, 0.298, 1.0),
        dark: (0.216, 0.788, 0.533, 1.0)
    )
    static let warning = dynamicColor(
        light: (0.690, 0.392, 0.008, 1.0),
        dark: (0.945, 0.682, 0.243, 1.0)
    )
    static let danger = dynamicColor(
        light: (0.765, 0.173, 0.180, 1.0),
        dark: (0.937, 0.369, 0.376, 1.0)
    )

    // Tonal Graphite (Dark) & Warm Alabaster Paper (Light) Surface Hierarchy
    static let canvas = dynamicColor(
        light: (0.957, 0.965, 0.961, 1.0),
        dark: (0.067, 0.078, 0.082, 1.0)
    )
    static let sidebar = Color.clear
    static let surface = dynamicColor(
        light: (1.000, 1.000, 1.000, 0.96),
        dark: (0.094, 0.110, 0.118, 0.95)
    )
    static let surfaceElevated = dynamicColor(
        light: (1.000, 1.000, 1.000, 1.00),
        dark: (0.122, 0.141, 0.153, 0.98)
    )
    static let surfaceSubtle = dynamicColor(
        light: (0.922, 0.933, 0.929, 0.92),
        dark: (0.075, 0.090, 0.098, 0.92)
    )
    static let rowHover = dynamicColor(
        light: (0.04, 0.09, 0.07, 0.035),
        dark: (1.00, 1.00, 1.00, 0.032)
    )
    static let divider = dynamicColor(
        light: (0.05, 0.08, 0.07, 0.085),
        dark: (1.00, 1.00, 1.00, 0.072)
    )
    static let hairline = dynamicColor(
        light: (0.05, 0.08, 0.07, 0.095),
        dark: (1.00, 1.00, 1.00, 0.082)
    )
    static let specularHighlight = dynamicColor(
        light: (1.00, 1.00, 1.00, 0.85),
        dark: (1.00, 1.00, 1.00, 0.115)
    )
    static let secondaryText = Color(nsColor: .secondaryLabelColor)

    static let pagePadding: CGFloat = 22
    static let cardPadding: CGFloat = 15
    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 8
    static let contentMaxWidth: CGFloat = 1_280

    static func isAlert(_ color: Color) -> Bool {
        color == warning || color == danger || color == .orange || color == .red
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
        return "CleanNest \(shortVersion) (\(build))"
    }
}

struct AppCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            CNTheme.canvas

            if !reduceTransparency {
                LinearGradient(
                    colors: [
                        CNTheme.accent.opacity(colorScheme == .dark ? 0.028 : 0.020),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: UnitPoint(x: 0.5, y: 0.36)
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
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.styleMask.insert(.fullSizeContentView)
    }
}

/// Restrained technical glyph frame — replaces saturated rainbow glass tiles
/// with a low-noise hardware micro-badge that only tints strongly on alerts.
struct CNIconTile: View {
    let symbol: String
    var tint: Color = CNTheme.accent
    var size: CGFloat = 28

    private var isAlertTint: Bool {
        CNTheme.isAlert(tint)
    }

    var body: some View {
        let radius = max(6, size * 0.24)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(isAlertTint ? tint.opacity(0.11) : CNTheme.surfaceSubtle)
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .medium))
                .foregroundStyle(isAlertTint ? tint : .secondary)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(isAlertTint ? tint.opacity(0.24) : CNTheme.hairline, lineWidth: 0.7)
        )
    }
}

enum CNSurfaceProminence {
    case standard
    case prominent
    case quiet
}

private struct CNGlassSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let prominence: CNSurfaceProminence
    let tint: Color

    private var radius: CGFloat {
        prominence == .prominent ? 14 : CNTheme.cardRadius
    }

    private var shadowOpacity: Double {
        if colorScheme == .dark {
            switch prominence {
            case .prominent: return 0.22
            case .standard: return 0.12
            case .quiet: return 0
            }
        } else {
            switch prominence {
            case .prominent: return 0.055
            case .standard: return 0.032
            case .quiet: return 0
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .padding(prominence == .prominent ? 17 : CNTheme.cardPadding)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(prominence == .quiet ? CNTheme.surfaceSubtle : CNTheme.surface)

                    if prominence == .prominent && !reduceTransparency {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        tint.opacity(colorScheme == .dark ? 0.065 : 0.045),
                                        Color.clear
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: UnitPoint(x: 0.65, y: 0.75)
                                )
                            )
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                prominence == .prominent
                                    ? tint.opacity(colorScheme == .dark ? 0.28 : 0.22)
                                    : CNTheme.specularHighlight,
                                CNTheme.hairline
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(color: Color.black.opacity(shadowOpacity), radius: prominence == .prominent ? 10 : 5, y: 2)
    }
}

extension View {
    func cnCard(
        prominence: CNSurfaceProminence = .standard,
        tint: Color = CNTheme.accent
    ) -> some View {
        modifier(CNGlassSurfaceModifier(prominence: prominence, tint: tint))
    }

    func cnHeroPanel() -> some View {
        cnCard(prominence: .prominent, tint: CNTheme.accent)
    }

    func cnInsetPanel() -> some View {
        self
            .padding(13)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )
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

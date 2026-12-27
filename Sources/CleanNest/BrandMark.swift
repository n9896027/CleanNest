import SwiftUI

/// CleanNest v0.14.5 Dual-Material Optical Brand Mark:
/// - Dark Mode / AppIcon: Anodized Obsidian cabochon with Thin-Film Interference ring & Pearl core
/// - Light Mode UI: Sculpted Glazed Porcelain cabochon with Akoya Mother-of-Pearl ring
struct CNNestMark: View {
    var size: CGFloat = 40
    var castsShadow = true
    var forceObsidianBase = false
    @Environment(\.colorScheme) private var colorScheme
    #if ICON_GENERATOR
    private var isCosmic: Bool { false }
    private static let cosmicCopperGlow = Color(red: 184.0 / 255.0, green: 125.0 / 255.0, blue: 82.0 / 255.0)
    private static let cosmicAmberGold = Color(red: 223.0 / 255.0, green: 168.0 / 255.0, blue: 127.0 / 255.0)
    private static let cosmicChampagne = Color(red: 244.0 / 255.0, green: 220.0 / 255.0, blue: 188.0 / 255.0)
    #else
    @Environment(\.cnVisualSkin) private var visualSkin
    private var isCosmic: Bool { visualSkin == .cosmic }
    private static let cosmicCopperGlow = CNSurfaceTokens.cosmicCopperGlow
    private static let cosmicAmberGold = CNSurfaceTokens.cosmicAmberGold
    private static let cosmicChampagne = CNSurfaceTokens.cosmicChampagne
    #endif

    private var useObsidian: Bool {
        forceObsidianBase || colorScheme == .dark
    }

    var body: some View {
        let corner = size * 0.275
        ZStack {
            if useObsidian || isCosmic {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: isCosmic ? [
                                Color(red: 0.165, green: 0.125, blue: 0.094),
                                Color(red: 0.047, green: 0.039, blue: 0.031)
                            ] : [
                                Color(red: 0.118, green: 0.149, blue: 0.220),
                                Color(red: 0.039, green: 0.047, blue: 0.075)
                            ],
                            center: UnitPoint(x: 0.30, y: 0.25),
                            startRadius: 0,
                            endRadius: size * 0.85
                        )
                    )
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white,
                                Color(red: 0.992, green: 0.969, blue: 0.976),
                                Color(red: 0.918, green: 0.945, blue: 0.976)
                            ],
                            center: UnitPoint(x: 0.30, y: 0.22),
                            startRadius: 0,
                            endRadius: size * 0.90
                        )
                        .shadow(.inner(color: .white, radius: 1.0, x: 0, y: 1.5))
                        .shadow(.inner(color: Color(red: 0.69, green: 0.73, blue: 0.80).opacity(0.42), radius: 2.0, x: 0, y: -1.5))
                    )
            }

            // Thin-Film / Mother-of-Pearl Orbital Ring
            Circle()
                .stroke(
                    AngularGradient(
                        stops: isCosmic
                            ? [
                                // Cosmic Sovereign warm copper → amber → champagne orbital ring (zero cool cyan).
                                .init(color: Self.cosmicCopperGlow, location: 0.00),
                                .init(color: Self.cosmicAmberGold, location: 0.30),
                                .init(color: Self.cosmicChampagne, location: 0.58),
                                .init(color: Self.cosmicAmberGold, location: 0.82),
                                .init(color: Self.cosmicCopperGlow, location: 1.00)
                            ]
                            : useObsidian
                            ? [
                                .init(color: Color(red: 1.00, green: 0.48, blue: 0.35), location: 0.00),
                                .init(color: Color(red: 0.98, green: 0.75, blue: 0.18), location: 0.22),
                                .init(color: Color(red: 0.35, green: 0.66, blue: 0.97), location: 0.55),
                                .init(color: Color(red: 0.22, green: 0.74, blue: 0.97), location: 0.82),
                                .init(color: Color(red: 1.00, green: 0.48, blue: 0.35), location: 1.00)
                            ]
                            : [
                                .init(color: Color(red: 0.949, green: 0.608, blue: 0.557), location: 0.00),
                                .init(color: Color(red: 0.890, green: 0.722, blue: 0.471), location: 0.24),
                                .init(color: Color(red: 0.612, green: 0.718, blue: 0.929), location: 0.56),
                                .init(color: Color(red: 0.486, green: 0.776, blue: 0.875), location: 0.84),
                                .init(color: Color(red: 0.949, green: 0.608, blue: 0.557), location: 1.00)
                            ],
                        center: .center,
                        angle: .degrees(135)
                    ),
                    lineWidth: max(1.6, size * 0.072)
                )
                .frame(width: size * 0.52, height: size * 0.52)
                .shadow(
                    color: isCosmic
                        ? Self.cosmicAmberGold.opacity(0.40)
                        : useObsidian
                        ? Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.45)
                        : Color(red: 0.61, green: 0.72, blue: 0.93).opacity(0.28),
                    radius: size * 0.09
                )

            // Center Akoya Pearl Core
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white,
                            isCosmic
                                ? Self.cosmicChampagne
                                : useObsidian
                                ? Color(red: 0.88, green: 0.93, blue: 0.99)
                                : Color(red: 0.9, green: 0.98, blue: 0.94)
                        ],
                        center: UnitPoint(x: 0.32, y: 0.28),
                        startRadius: 0,
                        endRadius: size * 0.14
                    )
                )
                .frame(width: size * 0.16, height: size * 0.16)
        }
        .frame(width: size, height: size)
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(
                    useObsidian
                        ? Color.white.opacity(0.16)
                        : Color.white.opacity(0.95),
                    lineWidth: max(0.75, size * 0.022)
                )
        }
        .shadow(
            color: castsShadow
                ? (isCosmic
                    ? Self.cosmicCopperGlow.opacity(0.26)
                    : useObsidian
                    ? Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.24)
                    : Color(red: 0.32, green: 0.28, blue: 0.25).opacity(0.14))
                : .clear,
            radius: castsShadow ? size * 0.22 : 0,
            y: castsShadow ? size * 0.08 : 0
        )
        .accessibilityHidden(true)
    }
}

/// Square artwork used by `CleanNestIconGenerator` (`AppIcon.icns`).
struct CNNestAppIconArtwork: View {
    let size: CGFloat

    var body: some View {
        CNNestMark(size: size * 0.89, castsShadow: false, forceObsidianBase: true)
            .frame(width: size, height: size)
    }
}

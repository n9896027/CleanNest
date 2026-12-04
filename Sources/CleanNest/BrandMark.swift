import SwiftUI

/// CleanNest v0.14.5 Dual-Material Optical Brand Mark:
/// - Dark Mode / AppIcon: Anodized Obsidian cabochon with Thin-Film Interference ring & Pearl core
/// - Light Mode UI: Sculpted Glazed Porcelain cabochon with Akoya Mother-of-Pearl ring
struct CNNestMark: View {
    var size: CGFloat = 40
    var castsShadow = true
    var forceObsidianBase = false
    @Environment(\.colorScheme) private var colorScheme

    private var useObsidian: Bool {
        forceObsidianBase || colorScheme == .dark
    }

    var body: some View {
        let corner = size * 0.275
        ZStack {
            if useObsidian {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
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
                        stops: useObsidian
                            ? [
                                .init(color: Color(red: 1.00, green: 0.48, blue: 0.35), location: 0.00),
                                .init(color: Color(red: 0.98, green: 0.75, blue: 0.18), location: 0.22),
                                .init(color: Color(red: 0.66, green: 0.35, blue: 0.97), location: 0.55),
                                .init(color: Color(red: 0.22, green: 0.74, blue: 0.97), location: 0.82),
                                .init(color: Color(red: 1.00, green: 0.48, blue: 0.35), location: 1.00)
                            ]
                            : [
                                .init(color: Color(red: 0.949, green: 0.608, blue: 0.557), location: 0.00),
                                .init(color: Color(red: 0.890, green: 0.722, blue: 0.471), location: 0.24),
                                .init(color: Color(red: 0.718, green: 0.612, blue: 0.929), location: 0.56),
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
                    color: useObsidian
                        ? Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.45)
                        : Color(red: 0.72, green: 0.61, blue: 0.93).opacity(0.28),
                    radius: size * 0.09
                )

            // Center Akoya Pearl Core
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white,
                            useObsidian
                                ? Color(red: 0.88, green: 0.93, blue: 0.99)
                                : Color(red: 0.98, green: 0.90, blue: 0.94)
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
                ? (useObsidian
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

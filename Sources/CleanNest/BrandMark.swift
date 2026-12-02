import SwiftUI

/// CleanNest's canonical precision optical brand mark (Anodized Obsidian-Cobalt squircle
/// with segmented orbital telemetry arcs and a Glacial Cyan optical core).
/// Shared across the sidebar, About surface, MenuBar popover, and `CleanNestIconGenerator` (`AppIcon.icns`).
struct CNNestMark: View {
    var size: CGFloat = 40
    var castsShadow = true

    var body: some View {
        let corner = size * 0.265
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            CNNestBrandPalette.obsidian,
                            CNNestBrandPalette.deepCobalt,
                            CNNestBrandPalette.electricCobalt
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            CNNestBrandPalette.glacialCyan.opacity(0.36),
                            Color.clear
                        ],
                        center: .topTrailing,
                        startRadius: 0,
                        endRadius: size * 0.78
                    )
                )

            // Outer precision segmented optical ring
            Circle()
                .trim(from: 0.08, to: 0.84)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.95),
                            CNNestBrandPalette.iceCyan.opacity(0.75)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(
                        lineWidth: max(1.1, size * 0.072),
                        lineCap: .round
                    )
                )
                .frame(width: size * 0.58, height: size * 0.58)
                .rotationEffect(.degrees(-42))

            // Secondary inner telemetry arc
            Circle()
                .trim(from: 0.14, to: 0.62)
                .stroke(
                    CNNestBrandPalette.glacialCyan.opacity(0.62),
                    style: StrokeStyle(
                        lineWidth: max(0.85, size * 0.042),
                        lineCap: .round
                    )
                )
                .frame(width: size * 0.38, height: size * 0.38)
                .rotationEffect(.degrees(135))

            // Luminous Glacial Cyan optical core
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white,
                            CNNestBrandPalette.glacialCyan
                        ],
                        center: .topLeading,
                        startRadius: 0,
                        endRadius: size * 0.16
                    )
                )
                .frame(width: size * 0.175, height: size * 0.175)
                .shadow(color: CNNestBrandPalette.glacialCyan.opacity(0.7), radius: size * 0.08)
        }
        .frame(width: size, height: size)
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.42),
                            CNNestBrandPalette.glacialCyan.opacity(0.22),
                            Color.white.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: max(0.7, size * 0.018)
                )
        }
        .shadow(
            color: castsShadow ? CNNestBrandPalette.electricCobalt.opacity(0.26) : .clear,
            radius: castsShadow ? size * 0.20 : 0,
            y: castsShadow ? size * 0.08 : 0
        )
        .accessibilityHidden(true)
    }
}

/// Square artwork used by `CleanNestIconGenerator` (`AppIcon.icns`).
struct CNNestAppIconArtwork: View {
    let size: CGFloat

    var body: some View {
        CNNestMark(size: size * 0.89, castsShadow: false)
            .frame(width: size, height: size)
    }
}

private enum CNNestBrandPalette {
    static let obsidian = Color(red: 0.047, green: 0.075, blue: 0.145)       // #0C1325
    static let deepCobalt = Color(red: 0.098, green: 0.200, blue: 0.490)     // #19337D
    static let electricCobalt = Color(red: 0.145, green: 0.388, blue: 0.922) // #2563EB
    static let glacialCyan = Color(red: 0.220, green: 0.741, blue: 0.973)    // #38BDF8
    static let iceCyan = Color(red: 0.729, green: 0.902, blue: 0.992)        // #BAE6FD
}

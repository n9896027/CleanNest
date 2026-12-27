import SwiftUI
import CleanNestCore

// MARK: - 3D Akoya South Sea Pearl Sphere Primitive

/// Renders a true 3D spherical Akoya / South Sea Pearl:
/// - Light Mode: Pinpoint gallery window highlight + warm rose-champagne / opal-champagne / celadon-ice orient + bottom glaze bounce
/// - Dark Mode: Luminous ceramic-pearl sphere with crisp specular highlight and subtle iridescent aura
struct CNAkoyaPearlOrb: View {
    var diameter: CGFloat = 22
    var symbol: String? = nil
    var symbolSize: CGFloat? = nil
    var isEnergized: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = (colorScheme == .dark)
        ZStack {
            if isDark {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: .white, location: 0.00),
                                .init(color: Color(red: 0.93, green: 0.95, blue: 0.99), location: 0.56),
                                .init(color: Color(red: 0.76, green: 0.81, blue: 0.88), location: 1.00)
                            ],
                            center: UnitPoint(x: 0.34, y: 0.28),
                            startRadius: 0,
                            endRadius: diameter * 0.68
                        )
                    )
                    .overlay {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        (isEnergized ? CNTheme.haloCyan : Color.black).opacity(isEnergized ? 0.18 : 0.12),
                                        .clear
                                    ],
                                    center: .center,
                                    startRadius: diameter * 0.18,
                                    endRadius: diameter * 0.66
                                )
                            )
                    }
            } else {
                // Multi-layered South Sea / Akoya Mother-of-Pearl Sphere
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: .white, location: 0.00),
                                .init(color: Color(red: 0.992, green: 0.898, blue: 0.933), location: 0.38),
                                .init(color: Color(red: 0.875, green: 0.894, blue: 0.984), location: 0.68),
                                .init(color: Color(red: 0.808, green: 0.918, blue: 0.961), location: 0.88),
                                .init(color: Color(red: 0.973, green: 0.961, blue: 0.941), location: 1.00)
                            ],
                            center: UnitPoint(x: 0.40, y: 0.42),
                            startRadius: 0,
                            endRadius: diameter * 0.65
                        )
                    )
                    .overlay {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), .clear, Color(red: 0.42, green: 0.52, blue: 0.62).cosmicWarm(Color(red: 0.620, green: 0.503, blue: 0.420)).opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .overlay {
                        // Sharp upper-left window pinpoint reflection
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [.white, .white.opacity(0.0)],
                                    center: UnitPoint(x: 0.29, y: 0.23),
                                    startRadius: 0,
                                    endRadius: diameter * 0.26
                                )
                            )
                    }
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.95), lineWidth: 0.8))
                    .overlay {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        (isEnergized ? Color(red: 0.92, green: 0.69, blue: 0.78) : Color(red: 0.30, green: 0.26, blue: 0.23)).opacity(0.16),
                                        .clear
                                    ],
                                    center: UnitPoint(x: 0.58, y: 0.62),
                                    startRadius: diameter * 0.20,
                                    endRadius: diameter * 0.66
                                )
                            )
                    }
            }

            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize ?? max(9.5, diameter * 0.42), weight: .bold))
                    .foregroundStyle(Color(red: 0.11, green: 0.12, blue: 0.17))
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - 01 CNHaloToggleStyle (Halo Switch / Akoya Pearl Switch)

/// Control 01 from Halo Optical Spec:
/// - OFF: Neutral recessed slate/bisque groove with crisp border
/// - ON: High-contrast brand accent fill (both light & dark) so state is unmistakable at a glance
struct CNHaloToggleStyle: ToggleStyle {
    var width: CGFloat = 46
    var height: CGFloat = 25
    var showsLabel: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let isDark = (colorScheme == .dark)
        let isOn = configuration.isOn
        let pad: CGFloat = 2.5
        let orbSize = height - pad * 2

        let toggleControl = Button {
            guard isEnabled else { return }
            if reduceMotion {
                configuration.isOn.toggle()
            } else {
                staticUpdate {
                    configuration.isOn.toggle()
                }
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                // Aurora optical toggle track:
                // Dark ON: Emerald Aurora (#2DD4BF) -> Ice Aurora Blue (#38BDF8)
                // Light ON: Celadon Glaze (#0D9488) -> Clear Sky (#0284C7)
                if isDark {
                    Capsule()
                        .fill(
                            isOn
                                ? LinearGradient(
                                    colors: [
                                        Color(red: 0.176, green: 0.831, blue: 0.749).cosmicWarm(Color(red: 0.831, green: 0.627, blue: 0.449)), // #2DD4BF
                                        Color(red: 0.220, green: 0.741, blue: 0.973).cosmicWarm(Color(red: 0.973, green: 0.734, blue: 0.525))  // #38BDF8
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                : LinearGradient(
                                    colors: [
                                        Color(red: 0.125, green: 0.141, blue: 0.184),
                                        Color(red: 0.095, green: 0.108, blue: 0.145)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isOn
                                    ? Color(red: 0.569, green: 0.945, blue: 0.910).cosmicWarm(Color(red: 0.945, green: 0.744, blue: 0.569)).opacity(0.72)
                                    : Color.white.opacity(0.16),
                                lineWidth: 1.0
                            )
                        )
                } else {
                    Capsule()
                        .fill(
                            isOn
                                ? LinearGradient(
                                    colors: [
                                        Color(red: 0.051, green: 0.580, blue: 0.533).cosmicWarm(Color(red: 0.580, green: 0.424, blue: 0.313)), // #0D9488
                                        Color(red: 0.008, green: 0.518, blue: 0.780).cosmicWarm(Color(red: 0.780, green: 0.571, blue: 0.421))  // #0284C7
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                : LinearGradient(
                                    colors: [
                                        Color(red: 0.690, green: 0.675, blue: 0.648),
                                        Color(red: 0.750, green: 0.736, blue: 0.710)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isOn
                                    ? Color(red: 0.043, green: 0.455, blue: 0.460).cosmicWarm(Color(red: 0.460, green: 0.326, blue: 0.230)).opacity(0.45)
                                    : Color(red: 0.330, green: 0.310, blue: 0.285).opacity(0.32),
                                lineWidth: 1.0
                            )
                        )
                }

                // Crisp ceramic thumb with subtle optical separation
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white,
                                isDark ? Color(red: 0.94, green: 0.97, blue: 0.99) : Color(red: 0.985, green: 0.982, blue: 0.975)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Circle().strokeBorder(
                            isDark
                                ? Color.black.opacity(0.16)
                                : Color.black.opacity(0.08),
                            lineWidth: 0.6
                        )
                    )
                    .shadow(
                        color: Color.black.opacity(isDark ? 0.36 : 0.20),
                        radius: 2.2,
                        y: 1.0
                    )
                    .frame(width: orbSize, height: orbSize)
                    .padding(pad)
            }
            .frame(width: width, height: height)
            .shadow(
                color: (isOn && isEnabled)
                    ? (isDark
                        ? Color(red: 0.176, green: 0.831, blue: 0.749).cosmicWarm(Color(red: 0.831, green: 0.627, blue: 0.449)).opacity(0.32)
                        : Color(red: 0.051, green: 0.580, blue: 0.533).cosmicWarm(Color(red: 0.580, green: 0.424, blue: 0.313)).opacity(0.20))
                    : .clear,
                radius: 6,
                y: 1.5
            )
            .opacity(isEnabled ? 1.0 : 0.48)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            // Preserve the caller’s label, live state and native switch action.
            Toggle(configuration).toggleStyle(.switch)
        }

        if showsLabel {
            HStack(alignment: .center, spacing: 10) {
                configuration.label
                Spacer(minLength: 8)
                toggleControl
            }
        } else {
            toggleControl
        }
    }
}

// MARK: - 02 CNPrismActionButton (Prism Capsule / Sculpted Porcelain Cradle CTA)

/// Control 02 from Halo Optical Spec for Hero Primary Actions:
/// - Dark Mode: Obsidian capsule interior + 1.5pt Thin-Film Spectrum Rim + trailing 3D Pearl Badge
/// - Light Mode: Carved Bisque Porcelain Cradle holding a Domed Mother-of-Pearl Glazed Porcelain Capsule + 3D Akoya Pearl Badge
struct CNPrismActionButton: View {
    let title: String
    var badgeSymbol: String = "sparkles"
    var disabled: Bool = false
    var isVerbatim: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(isVerbatim ? title : CNL10n.string(title))
                    .lineLimit(1)
                Image(systemName: badgeSymbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(disabled ? .secondary : CNSurfaceTokens.accent(for: colorScheme))
                    .frame(width: 22, height: 22)
                    .background(
                        Circle().fill(
                            disabled
                                ? Color.primary.opacity(0.06)
                                : CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.18 : 0.12)
                        )
                    )
            }
        }
        .cnPrimaryAuroraButton(size: .prominent)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(disabled)
    }
}

// MARK: - 03 CNSpectrumAllocationBar (Continuous Optical / Porcelain Glaze Spectrum Rail + Pearl Orb)

/// Control 03 from Halo Optical Spec:
/// Replaces the blocky 44-tick bar with a continuous optical spectrum rail (Dark) or carved concave porcelain
/// glaze channel (Light), crowned by a luminous 3D Akoya Pearl sphere at the active / post-cleanup threshold.
struct CNSpectrumAllocationBar: View {
    let totalBytes: Int64
    let freeBytes: Int64
    let candidateBytes: Int64
    var showBoundaryOrb: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    private var metrics: (coreRatio: Double, candidateRatio: Double, orbRatio: Double) {
        guard totalBytes > 0 else { return (0, 0, 0) }
        let clampedFree = min(totalBytes, max(0, freeBytes))
        let usedTotal = max(0, totalBytes - clampedFree)
        let clampedCandidate = min(usedTotal, max(0, candidateBytes))
        let coreUsed = max(0, usedTotal - clampedCandidate)

        let coreR = min(1, max(0, Double(coreUsed) / Double(totalBytes)))
        let candR = min(max(0, 1 - coreR), max(0, Double(clampedCandidate) / Double(totalBytes)))
        // If reclaimable candidate exists, place the pearl orb at the target post-cleanup boundary (coreR);
        // otherwise place it at the current used level (coreR).
        let orbR = clampedCandidate > 0 ? coreR : min(0.985, max(0.015, coreR))
        return (coreR, candR, orbR)
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        let m = metrics

        GeometryReader { proxy in
            let w = proxy.size.width
            if w >= 12 {
                let trackHeight: CGFloat = isDark ? 8 : 11
                let fillInset: CGFloat = isDark ? 0 : 1.5
                let fillHeight: CGFloat = trackHeight - fillInset * 2
                let coreWidth = max(0, (w - fillInset * 2) * m.coreRatio)
                let candWidth = max(0, (w - fillInset * 2) * m.candidateRatio)
                let orbX = min(w - 10, max(10, fillInset + (w - fillInset * 2) * m.orbRatio))

                ZStack(alignment: .leading) {
                    // A gradient draws the recessed rim without allocating a
                    // temporary SwiftUI inner-shadow surface for the HUD track.
                    if isDark {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.black.opacity(0.85), Color(red: 0.082, green: 0.094, blue: 0.133)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                            .frame(height: trackHeight)
                    } else {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.77, green: 0.74, blue: 0.70),
                                        Color(red: 0.863, green: 0.843, blue: 0.808),
                                        Color(red: 0.925, green: 0.910, blue: 0.882)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(alignment: .bottom) {
                                Capsule()
                                    .strokeBorder(Color.white.opacity(0.92), lineWidth: 0.7)
                            }
                            .frame(height: trackHeight)
                    }

                    // Fill Segments
                    HStack(spacing: 0) {
                        if coreWidth > 1 {
                            let coreShape = UnevenRoundedRectangle(
                                topLeadingRadius: 99,
                                bottomLeadingRadius: 99,
                                bottomTrailingRadius: candWidth <= 1 ? 99 : 0,
                                topTrailingRadius: candWidth <= 1 ? 99 : 0
                            )
                            coreShape
                                .fill(coreFillGradient(isDark: isDark, hasCandidate: candWidth > 1))
                                .overlay(alignment: .top) {
                                    if !isDark {
                                        Rectangle()
                                            .fill(Color.white.opacity(0.46))
                                            .frame(height: fillHeight * 0.42)
                                    }
                                }
                                .clipShape(coreShape)
                                .frame(width: coreWidth, height: fillHeight)
                        }

                        if candWidth > 1 {
                            let candShape = UnevenRoundedRectangle(
                                topLeadingRadius: coreWidth <= 1 ? 99 : 0,
                                bottomLeadingRadius: coreWidth <= 1 ? 99 : 0,
                                bottomTrailingRadius: 99,
                                topTrailingRadius: 99
                            )
                            candShape
                                .fill(reclaimSpectrumGradient(isDark: isDark))
                                .overlay(alignment: .top) {
                                    if !isDark {
                                        Rectangle()
                                            .fill(Color.white.opacity(0.56))
                                            .frame(height: fillHeight * 0.45)
                                    }
                                }
                                .clipShape(candShape)
                                .overlay(candShape.strokeBorder(
                                    isDark ? CNTheme.haloCyan.opacity(0.52) : Color(red: 0.66, green: 0.85, blue: 0.8).opacity(0.48),
                                    lineWidth: 0.7
                                ))
                                .frame(width: candWidth, height: fillHeight)
                        }
                    }
                    .padding(.horizontal, fillInset)

                    // 3D Akoya Pearl Boundary Orb
                    if showBoundaryOrb && (coreWidth + candWidth) > 4 {
                        CNAkoyaPearlOrb(
                            diameter: isDark ? 18 : 20,
                            isEnergized: candWidth > 1 || m.coreRatio > 0.05
                        )
                        .position(x: orbX, y: proxy.size.height / 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 22)
        .accessibilityHidden(true)
    }

    private func coreFillGradient(isDark: Bool, hasCandidate: Bool) -> LinearGradient {
        if hasCandidate {
            return isDark
                ? LinearGradient(
                    colors: [Color(red: 0.22, green: 0.27, blue: 0.38).cosmicWarm(Color(red: 0.380, green: 0.287, blue: 0.220)), Color(red: 0.22, green: 0.58, blue: 0.78).cosmicWarm(Color(red: 0.780, green: 0.571, blue: 0.421))],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                : LinearGradient(
                    colors: [Color(red: 0.62, green: 0.66, blue: 0.73), Color(red: 0.50, green: 0.65, blue: 0.74).cosmicWarm(Color(red: 0.740, green: 0.600, blue: 0.500))],
                    startPoint: .leading,
                    endPoint: .trailing
                )
        } else {
            // When no cleanup candidate is pending, let the main used bar carry the signature optical/nacre spectrum!
            return reclaimSpectrumGradient(isDark: isDark)
        }
    }

    private func reclaimSpectrumGradient(isDark: Bool) -> LinearGradient {
        if isDark {
            return LinearGradient(
                colors: [
                    Color(red: 0.22, green: 0.68, blue: 0.88).cosmicWarm(Color(red: 0.880, green: 0.664, blue: 0.475)),
                    Color(red: 0.47, green: 0.89, blue: 0.98).cosmicWarm(Color(red: 0.980, green: 0.740, blue: 0.529)),
                    Color(red: 1.00, green: 0.48, blue: 0.35),
                    Color(red: 0.22, green: 0.74, blue: 0.97).cosmicWarm(Color(red: 0.970, green: 0.732, blue: 0.524))
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        } else {
            return LinearGradient(
                colors: [
                    Color(red: 0.48, green: 0.75, blue: 0.85).cosmicWarm(Color(red: 0.850, green: 0.653, blue: 0.480)),
                    Color(red: 0.949, green: 0.710, blue: 0.792),
                    Color(red: 0.961, green: 0.745, blue: 0.620),
                    Color(red: 0.514, green: 0.808, blue: 0.898).cosmicWarm(Color(red: 0.898, green: 0.693, blue: 0.514))
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }
}

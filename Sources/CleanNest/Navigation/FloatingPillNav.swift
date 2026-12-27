import SwiftUI

/// Bottom-center floating L2 glass pill navigation bar housing all 6 workspaces.
/// - Selected pill morphs via `matchedGeometryEffect` + `CNMotion.jelly` (`spring(0.4, bounce: 0.3)`),
///   accompanied by a 1.5x-area Ice Cyan underside soft glow (`blur(12)`) and optical bottom rim refraction.
/// - Hover keeps every icon anchored in place (zero magnetic displacement) with subtle static pill highlight.
/// - Keyboard `⌘1–6` & `⌘,` switches strictly execute with zero animation (direct jump).
struct FloatingPillNav: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envColorSchemeContrast
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    let activeWorkspace: PrimaryWorkspace
    let onSelect: (PrimaryWorkspace) -> Void

    @Namespace private var pillNamespace
    @State private var itemFrames: [PrimaryWorkspace: CGRect] = [:]
    @State private var navFrameInWindow: CGRect = .zero
    @State private var hoveredItem: PrimaryWorkspace?

    static let orderedWorkspaces: [PrimaryWorkspace] = [
        .home, .storage, .runtime, .system, .pro, .settings
    ]

    private var accent: Color {
        CNSurfaceTokens.accent(for: colorScheme)
    }

    private var highlight: Color {
        CNSurfaceTokens.scanHighlight(for: colorScheme)
    }

    private var isReduced: Bool {
        (surfaceState.syntheticReduceMotion ?? reduceMotion) || gate.reduceMotionActive
    }

    private var suppressesAmbientGlow: Bool {
        if visualSkin == .classic { return true }
        let reducedTransparency = surfaceState.syntheticReduceTransparency ?? envReduceTransparency
        let increasedContrast = surfaceState.syntheticIncreaseContrast ?? (envColorSchemeContrast == .increased)
        return reducedTransparency || increasedContrast
    }

    private var selectedItemCenterXNormalized: CGFloat {
        guard let frame = itemFrames[activeWorkspace], navFrameInWindow.width > 1 else {
            return 0.5
        }
        let localCenter = frame.midX - navFrameInWindow.minX
        return min(0.95, max(0.05, localCenter / navFrameInWindow.width))
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.orderedWorkspaces) { workspace in
                navItemButton(workspace)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background {
            GeometryReader { geo in
                let frame = geo.frame(in: .named("cn.window"))
                Color.clear
                    .onAppear { navFrameInWindow = frame }
                    .onChange(of: frame) { _, newFrame in
                        navFrameInWindow = newFrame
                    }
            }
        }
        .cnGlassCapsule(.l2Floating)
        .overlay {
            // Optical bottom-rim refraction aligned under the active jelly pill (Aurora vs warm-copper Cosmic).
            if visualSkin == .aurora {
                Capsule()
                    .strokeBorder(
                        RadialGradient(
                            colors: [
                                CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.82 : 0.56),
                                CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.72 : 0.48),
                                CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(colorScheme == .dark ? 0.46 : 0.28),
                                Color.clear
                            ],
                            center: UnitPoint(x: selectedItemCenterXNormalized, y: 1.0),
                            startRadius: 4,
                            endRadius: 120
                        ),
                        lineWidth: 1.35
                    )
                    .allowsHitTesting(false)
            } else if visualSkin == .cosmic {
                Capsule()
                    .strokeBorder(
                        RadialGradient(
                            colors: [
                                CNSurfaceTokens.cosmicChampagne.opacity(0.55),
                                CNSurfaceTokens.cosmicAmberGold.opacity(0.62),
                                CNSurfaceTokens.cosmicCopperGlow.opacity(0.28),
                                Color.clear
                            ],
                            center: UnitPoint(x: selectedItemCenterXNormalized, y: 1.0),
                            startRadius: 4,
                            endRadius: 120
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
            }
        }
        .background(alignment: .bottom) {
            // 1.5x pill-area underside soft glow beneath the floating track (Aurora spectral vs Cosmic warm copper).
            if !suppressesAmbientGlow, let activeFrame = itemFrames[activeWorkspace], navFrameInWindow.width > 1 {
                let offsetX = activeFrame.midX - navFrameInWindow.midX
                let glowWidth = max(132, activeFrame.width * 1.65)
                ZStack {
                    if visualSkin == .cosmic {
                        Ellipse()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.cosmicCopperGlow.opacity(0.22),
                                        CNSurfaceTokens.cosmicAmberGold.opacity(0.32),
                                        CNSurfaceTokens.cosmicCopperGlow.opacity(0.18)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: glowWidth, height: 24)
                            .blur(radius: 12)
                            .offset(x: offsetX, y: 10)
                    } else {
                        Ellipse()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.34 : 0.22),
                                        CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.36 : 0.24),
                                        CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(colorScheme == .dark ? 0.26 : 0.16)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            // Contained underside glow: stays tucked under the dock instead of spilling to the window edge.
                            .frame(width: glowWidth * 0.86, height: 20)
                            .blur(radius: 10)
                            .offset(x: offsetX, y: 6)

                        Ellipse()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.24 : 0.16),
                                        Color.clear
                                    ],
                                    center: .center,
                                    startRadius: 1,
                                    endRadius: activeFrame.width * 0.55
                                )
                            )
                            .frame(width: activeFrame.width * 1.05, height: 14)
                            .blur(radius: 7)
                            .offset(x: offsetX, y: 4)
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func navItemButton(_ workspace: PrimaryWorkspace) -> some View {
        let isSelected = activeWorkspace == workspace
        let isHovered = isItemHovered(workspace)

        return Button {
            if let anim = CNMotion.resolved(CNMotion.jelly, gate: gate, reduceMotion: reduceMotion) {
                withAnimation(anim) {
                    onSelect(workspace)
                }
            } else {
                staticUpdate {
                    onSelect(workspace)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: workspace.symbol)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? (visualSkin == .classic
                                ? Color.white
                                : (colorScheme == .dark ? Color.white : CNSurfaceTokens.primaryInk(for: colorScheme)))
                            : (isHovered ? CNSurfaceTokens.primaryInk(for: colorScheme) : CNSurfaceTokens.secondaryInk(for: colorScheme))
                    )

                Text(verbatim: Self.shortLabel(for: workspace))
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? (visualSkin == .classic
                                ? Color.white
                                : (colorScheme == .dark ? Color.white : CNSurfaceTokens.primaryInk(for: colorScheme)))
                            : (isHovered ? CNSurfaceTokens.primaryInk(for: colorScheme) : CNSurfaceTokens.secondaryInk(for: colorScheme))
                    )
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background {
                if isSelected {
                    selectedJellyPill
                } else if isHovered {
                    Capsule()
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.05)
                                : Color.black.opacity(0.04)
                        )
                }
            }
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("cn.window"))
                    Color.clear
                        .onAppear {
                            itemFrames[workspace] = frame
                            surfaceState.recordedAnchors["nav.\(workspace.rawValue)"] = CGPoint(x: frame.midX, y: frame.midY)
                        }
                        .onChange(of: frame) { _, newFrame in
                            itemFrames[workspace] = newFrame
                            surfaceState.recordedAnchors["nav.\(workspace.rawValue)"] = CGPoint(x: newFrame.midX, y: newFrame.midY)
                        }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // No system focus ring: it refracted a cool blue halo around the selected "首页" pill.
        .focusEffectDisabled()
        .onHover { hovering in
            guard gate.isLive, surfaceState.syntheticCursorPoint == nil else { return }
            if hovering {
                hoveredItem = workspace
            } else if hoveredItem == workspace {
                hoveredItem = nil
            }
        }
        .help(
            workspace.shortcutNumber.map { CNL10n.format("%@（⌘%d）", workspace.displayName, $0) }
                ?? (workspace == .settings ? CNL10n.format("%@（⌘,）", workspace.displayName) : workspace.displayName)
        )
        .accessibilityLabel(workspace.displayName)
        .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
    }

    @ViewBuilder
    private var selectedJellyPill: some View {
        if visualSkin == .classic {
            Capsule()
                .fill(CNSurfaceTokens.classicPrimaryAccent(for: colorScheme))
        } else if visualSkin == .cosmic {
            ZStack {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                CNSurfaceTokens.cosmicCopperGlow.opacity(0.32),
                                CNSurfaceTokens.cosmicAmberGold.opacity(0.28),
                                CNSurfaceTokens.cosmicObsidianGlass.opacity(0.76)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                CNSurfaceTokens.cosmicChampagne.opacity(0.84),
                                CNSurfaceTokens.cosmicAmberGold.opacity(0.82),
                                CNSurfaceTokens.cosmicCopperGlow.opacity(0.54)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            }
            .cnLiquidGlassLens(isCapsule: true, intensity: 1.0)
            .shadow(
                color: CNSurfaceTokens.cosmicAmberGold.opacity(0.28),
                radius: 10,
                y: 3
            )
            .modifier(NavPillMatchedGeometry(id: "cn.floatingNav.pill", namespace: pillNamespace, enabled: !isReduced))
        } else {
            ZStack {
                // Jelly pill interior aurora optics (emerald -> ice blue -> nebula indigo glaze).
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [
                                    CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.30),
                                    CNSurfaceTokens.auroraIce(for: .dark).opacity(0.32),
                                    CNSurfaceTokens.auroraIndigo(for: .dark).opacity(0.36)
                                ]
                                : [
                                    Color.white.opacity(0.96),
                                    CNSurfaceTokens.auroraIce(for: .light).opacity(0.16),
                                    CNSurfaceTokens.auroraEmerald(for: .light).opacity(0.12)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                // Top inner specular aurora glass rim + chromatic Fresnel edge
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [
                                    CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.78),
                                    CNSurfaceTokens.auroraIce(for: .dark).opacity(0.68),
                                    CNSurfaceTokens.auroraAmber(for: .dark).opacity(0.45)
                                ]
                                : [Color.white, CNSurfaceTokens.auroraIce(for: .light).opacity(0.45)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.15
                    )
            }
            .cnLiquidGlassLens(isCapsule: true, intensity: 1.15)
            .shadow(
                color: CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.42 : 0.18),
                radius: 12,
                y: 4
            )
            .modifier(NavPillMatchedGeometry(id: "cn.floatingNav.pill", namespace: pillNamespace, enabled: !isReduced))
        }
    }

    private func isItemHovered(_ workspace: PrimaryWorkspace) -> Bool {
        guard gate.isLive else { return false }
        if let synthetic = surfaceState.syntheticCursorPoint,
           let frame = itemFrames[workspace] {
            return frame.insetBy(dx: -4, dy: -4).contains(synthetic)
        }
        return hoveredItem == workspace
    }

    /// Navigation icons remain strictly anchored on pointer hover (zero magnetic displacement).
    static func magneticHoverOffset(localPoint: CGPoint?, itemSize: CGSize) -> CGSize {
        _ = localPoint
        _ = itemSize
        return .zero
    }

    static func shortLabel(for workspace: PrimaryWorkspace) -> String {
        switch workspace {
        case .home: return CNL10n.string("首页")
        case .storage: return CNL10n.string("空间")
        case .runtime: return CNL10n.string("运行")
        case .system: return CNL10n.string("系统")
        case .pro: return "Pro"
        case .settings: return CNL10n.string("设置")
        }
    }
}

private struct NavPillMatchedGeometry: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.matchedGeometryEffect(id: id, in: namespace)
        } else {
            content
        }
    }
}

import SwiftUI

/// Bottom-center floating L2 glass pill navigation bar housing all 6 workspaces.
/// - Selected pill morphs via `matchedGeometryEffect` + `CNMotion.jelly` (`spring(0.4, bounce: 0.3)`),
///   accompanied by a 1.5x-area Ice Cyan underside soft glow (`blur(12)`) and optical bottom rim refraction.
/// - Pointer hover gently attracts each icon up to `<= 3pt` toward the cursor (`spring(0.25, 0.2)`).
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
    @State private var hoverLocalPoint: [PrimaryWorkspace: CGPoint] = [:]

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
            // Optical bottom-rim multi-spectral aurora refraction aligned under the active jelly pill (Aurora only).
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
            }
        }
        .background(alignment: .bottom) {
            // 1.5x pill-area underside soft multi-spectral night aurora glow beneath the floating track.
            if !suppressesAmbientGlow, let activeFrame = itemFrames[activeWorkspace], navFrameInWindow.width > 1 {
                let offsetX = activeFrame.midX - navFrameInWindow.midX
                let glowWidth = max(132, activeFrame.width * 1.65)
                ZStack {
                    Ellipse()
                        .fill(
                            LinearGradient(
                                colors: [
                                    CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.52 : 0.30),
                                    CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.54 : 0.32),
                                    CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(colorScheme == .dark ? 0.42 : 0.22)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: glowWidth, height: 30)
                        .blur(radius: 13)
                        .offset(x: offsetX, y: 12)

                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.36 : 0.20),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 1,
                                endRadius: activeFrame.width * 0.55
                            )
                        )
                        .frame(width: activeFrame.width * 1.15, height: 18)
                        .blur(radius: 8)
                        .offset(x: offsetX, y: 7)
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func navItemButton(_ workspace: PrimaryWorkspace) -> some View {
        let isSelected = activeWorkspace == workspace
        let magneticOffset = computeMagneticOffset(for: workspace)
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
                    .offset(magneticOffset)
                    .animation(
                        CNMotion.resolved(CNMotion.magnetic, gate: gate, reduceMotion: reduceMotion),
                        value: magneticOffset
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
        .onContinuousHover(coordinateSpace: .local) { phase in
            guard gate.isLive, surfaceState.syntheticCursorPoint == nil else { return }
            switch phase {
            case .active(let pt):
                hoveredItem = workspace
                hoverLocalPoint[workspace] = pt
            case .ended:
                if hoveredItem == workspace { hoveredItem = nil }
                hoverLocalPoint.removeValue(forKey: workspace)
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
        } else {
            ZStack {
                // Jelly pill interior aurora optics (emerald -> ice blue -> nebula indigo glaze).
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [
                                    CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.26),
                                    CNSurfaceTokens.auroraIce(for: .dark).opacity(0.28),
                                    CNSurfaceTokens.auroraIndigo(for: .dark).opacity(0.32)
                                ]
                                : [
                                    Color.white.opacity(0.96),
                                    CNSurfaceTokens.auroraIce(for: .light).opacity(0.14),
                                    CNSurfaceTokens.auroraIndigo(for: .light).opacity(0.10)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                // Top inner specular aurora glass rim
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [
                                    CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.55),
                                    CNSurfaceTokens.auroraIce(for: .dark).opacity(0.40),
                                    CNSurfaceTokens.auroraViolet(for: .dark).opacity(0.35)
                                ]
                                : [Color.white, CNSurfaceTokens.auroraIce(for: .light).opacity(0.32)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(
                color: CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.34 : 0.16),
                radius: 10,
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

    private func computeMagneticOffset(for workspace: PrimaryWorkspace) -> CGSize {
        guard gate.isLive, !isReduced, let frame = itemFrames[workspace], frame.width > 1 else {
            return .zero
        }
        let local: CGPoint?
        if let synthetic = surfaceState.syntheticCursorPoint {
            let expanded = frame.insetBy(dx: -10, dy: -10)
            if expanded.contains(synthetic) {
                local = CGPoint(x: synthetic.x - frame.minX, y: synthetic.y - frame.minY)
            } else {
                local = nil
            }
        } else if hoveredItem == workspace {
            local = hoverLocalPoint[workspace]
        } else {
            local = nil
        }
        guard let local else { return .zero }
        let dx = (local.x - frame.width * 0.5) / max(1, frame.width * 0.5)
        let dy = (local.y - frame.height * 0.5) / max(1, frame.height * 0.5)
        let clampedX = max(-3.0, min(3.0, dx * 3.0))
        let clampedY = max(-2.5, min(2.5, dy * 2.5))
        return CGSize(width: clampedX, height: clampedY)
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

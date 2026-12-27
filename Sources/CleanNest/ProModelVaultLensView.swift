import Foundation
import SwiftUI
import CleanNestCore

struct ProModelVaultLensView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    var lensFocusOnly: Bool = false

    @State private var drillStack: [SpaceLensNode] = []
    @State private var selectedNodeID: String?
    @State private var hoveredNodeID: String?
    @State private var windowVisible = false
    @State private var occlusionVisible = false

    private var report: AIModelVaultScanReport? {
        store.proModelVaultReport
    }

    private var effectiveReduceMotion: Bool {
        (surfaceState?.syntheticReduceMotion ?? reduceMotion) || (gate?.reduceMotionActive ?? false)
    }

    private var animates: Bool {
        ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: windowVisible,
            occlusionContainsVisible: occlusionVisible,
            reduceMotion: effectiveReduceMotion
        ) && (gate?.mode != .frozen)
    }

    private var resolvedInteractionAnimation: Animation? {
        if let gate {
            return CNMotion.resolved(CNMotion.snap, gate: gate, reduceMotion: effectiveReduceMotion)
        }
        return effectiveReduceMotion ? nil : CNMotion.snap
    }

    private var currentChildren: [SpaceLensNode] {
        if let top = drillStack.last {
            return top.children
        }
        return report?.rootNodes ?? []
    }

    private var currentTotalBytes: Int64 {
        if let top = drillStack.last {
            return max(top.logicalBytes, top.totalPhysicalBytes)
        }
        guard let report else { return 0 }
        return max(report.totalLogicalBytes, report.totalPhysicalBytes)
    }

    private var activeNodeID: String? {
        let allVisible = currentChildren + currentChildren.flatMap(\.children)
        if let hoveredNodeID, allVisible.contains(where: { $0.id == hoveredNodeID }) {
            return hoveredNodeID
        }
        if let selectedNodeID, allVisible.contains(where: { $0.id == selectedNodeID }) {
            return selectedNodeID
        }
        return currentChildren.first?.id
    }

    private var inspectedNode: SpaceLensNode? {
        let allVisible = currentChildren + currentChildren.flatMap(\.children)
        if let activeNodeID, let found = allVisible.first(where: { $0.id == activeNodeID }) {
            return found
        }
        return drillStack.last ?? currentChildren.first
    }

    private var mutedCaptionColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.62) : Color(red: 0.38, green: 0.39, blue: 0.42)
    }

    private struct AuroraArcPalette {
        let start: Color
        let end: Color
        let rim: Color
        let swatch: Color
    }

    /// Obsidian Night Aurora & Warm Porcelain Mother-of-Pearl optical arc palettes.
    /// Every stop stays strictly outside the HSV purple zone H in [260, 310] with S > 0.25.
    private func lensArcPalette(at index: Int) -> AuroraArcPalette {
        let isDark = colorScheme == .dark
        if visualSkin == .classic {
            // Classic matte high-distinction qualitative utility palette (strictly zero purple H ∈ [260°, 310°]).
            let classicDark: [AuroraArcPalette] = [
                AuroraArcPalette(start: Color(red: 0.055, green: 0.647, blue: 0.914).cosmicWarm(Color(red: 0.914, green: 0.690, blue: 0.494)), end: Color(red: 0.055, green: 0.647, blue: 0.914).cosmicWarm(Color(red: 0.914, green: 0.690, blue: 0.494)), rim: Color(red: 0.220, green: 0.741, blue: 0.973).cosmicWarm(Color(red: 0.973, green: 0.734, blue: 0.525)), swatch: Color(red: 0.055, green: 0.647, blue: 0.914).cosmicWarm(Color(red: 0.914, green: 0.690, blue: 0.494))), // Sky Blue
                AuroraArcPalette(start: Color(red: 0.078, green: 0.722, blue: 0.569).cosmicWarm(Color(red: 0.722, green: 0.528, blue: 0.390)), end: Color(red: 0.078, green: 0.722, blue: 0.569).cosmicWarm(Color(red: 0.722, green: 0.528, blue: 0.390)), rim: Color(red: 0.204, green: 0.827, blue: 0.600), swatch: Color(red: 0.078, green: 0.722, blue: 0.569).cosmicWarm(Color(red: 0.722, green: 0.528, blue: 0.390))), // Utility Emerald
                AuroraArcPalette(start: Color(red: 0.922, green: 0.620, blue: 0.165), end: Color(red: 0.922, green: 0.620, blue: 0.165), rim: Color(red: 0.984, green: 0.749, blue: 0.286), swatch: Color(red: 0.922, green: 0.620, blue: 0.165)), // Matte Amber
                AuroraArcPalette(start: Color(red: 0.231, green: 0.510, blue: 0.867).cosmicWarm(Color(red: 0.867, green: 0.654, blue: 0.468)), end: Color(red: 0.231, green: 0.510, blue: 0.867).cosmicWarm(Color(red: 0.867, green: 0.654, blue: 0.468)), rim: Color(red: 0.420, green: 0.651, blue: 0.941).cosmicWarm(Color(red: 0.941, green: 0.710, blue: 0.508)), swatch: Color(red: 0.231, green: 0.510, blue: 0.867).cosmicWarm(Color(red: 0.867, green: 0.654, blue: 0.468))), // Steel Blue
                AuroraArcPalette(start: Color(red: 0.863, green: 0.420, blue: 0.369), end: Color(red: 0.863, green: 0.420, blue: 0.369), rim: Color(red: 0.941, green: 0.541, blue: 0.490), swatch: Color(red: 0.863, green: 0.420, blue: 0.369)), // Terracotta Coral
                AuroraArcPalette(start: Color(red: 0.180, green: 0.690, blue: 0.745).cosmicWarm(Color(red: 0.745, green: 0.545, blue: 0.402)), end: Color(red: 0.180, green: 0.690, blue: 0.745).cosmicWarm(Color(red: 0.745, green: 0.545, blue: 0.402)), rim: Color(red: 0.353, green: 0.804, blue: 0.855).cosmicWarm(Color(red: 0.855, green: 0.645, blue: 0.462)), swatch: Color(red: 0.180, green: 0.690, blue: 0.745).cosmicWarm(Color(red: 0.745, green: 0.545, blue: 0.402)))  // Slate Teal
            ]
            let classicLight: [AuroraArcPalette] = [
                AuroraArcPalette(start: Color(red: 0.008, green: 0.518, blue: 0.780).cosmicWarm(Color(red: 0.780, green: 0.571, blue: 0.421)), end: Color(red: 0.008, green: 0.518, blue: 0.780).cosmicWarm(Color(red: 0.780, green: 0.571, blue: 0.421)), rim: Color(red: 0.055, green: 0.647, blue: 0.914).cosmicWarm(Color(red: 0.914, green: 0.690, blue: 0.494)), swatch: Color(red: 0.008, green: 0.518, blue: 0.780).cosmicWarm(Color(red: 0.780, green: 0.571, blue: 0.421))),
                AuroraArcPalette(start: Color(red: 0.059, green: 0.533, blue: 0.420).cosmicWarm(Color(red: 0.533, green: 0.378, blue: 0.267)), end: Color(red: 0.059, green: 0.533, blue: 0.420).cosmicWarm(Color(red: 0.533, green: 0.378, blue: 0.267)), rim: Color(red: 0.078, green: 0.722, blue: 0.569).cosmicWarm(Color(red: 0.722, green: 0.528, blue: 0.390)), swatch: Color(red: 0.059, green: 0.533, blue: 0.420).cosmicWarm(Color(red: 0.533, green: 0.378, blue: 0.267))),
                AuroraArcPalette(start: Color(red: 0.749, green: 0.451, blue: 0.055), end: Color(red: 0.749, green: 0.451, blue: 0.055), rim: Color(red: 0.878, green: 0.569, blue: 0.125), swatch: Color(red: 0.749, green: 0.451, blue: 0.055)),
                AuroraArcPalette(start: Color(red: 0.157, green: 0.388, blue: 0.690).cosmicWarm(Color(red: 0.690, green: 0.505, blue: 0.373)), end: Color(red: 0.157, green: 0.388, blue: 0.690).cosmicWarm(Color(red: 0.690, green: 0.505, blue: 0.373)), rim: Color(red: 0.251, green: 0.510, blue: 0.820).cosmicWarm(Color(red: 0.820, green: 0.619, blue: 0.443)), swatch: Color(red: 0.157, green: 0.388, blue: 0.690).cosmicWarm(Color(red: 0.690, green: 0.505, blue: 0.373))),
                AuroraArcPalette(start: Color(red: 0.733, green: 0.298, blue: 0.251), end: Color(red: 0.733, green: 0.298, blue: 0.251), rim: Color(red: 0.839, green: 0.412, blue: 0.365), swatch: Color(red: 0.733, green: 0.298, blue: 0.251)),
                AuroraArcPalette(start: Color(red: 0.098, green: 0.510, blue: 0.561).cosmicWarm(Color(red: 0.561, green: 0.410, blue: 0.303)), end: Color(red: 0.098, green: 0.510, blue: 0.561).cosmicWarm(Color(red: 0.561, green: 0.410, blue: 0.303)), rim: Color(red: 0.176, green: 0.631, blue: 0.686).cosmicWarm(Color(red: 0.686, green: 0.502, blue: 0.370)), swatch: Color(red: 0.098, green: 0.510, blue: 0.561).cosmicWarm(Color(red: 0.561, green: 0.410, blue: 0.303)))
            ]
            let palettes = isDark ? classicDark : classicLight
            return palettes[index % palettes.count]
        }
        let darkPalettes: [AuroraArcPalette] = [
            // 0: Emerald Aurora Teal (#2DD4BF -> #34D399)
            AuroraArcPalette(
                start: Color(red: 0.176, green: 0.831, blue: 0.749).cosmicWarm(Color(red: 0.831, green: 0.627, blue: 0.449)),
                end: Color(red: 0.204, green: 0.827, blue: 0.600),
                rim: Color(red: 0.569, green: 0.945, blue: 0.890).cosmicWarm(Color(red: 0.945, green: 0.744, blue: 0.569)),
                swatch: Color(red: 0.176, green: 0.831, blue: 0.749).cosmicWarm(Color(red: 0.831, green: 0.627, blue: 0.449))
            ),
            // 1: Ice Aurora Blue (#38BDF8 -> #60A5FA)
            AuroraArcPalette(
                start: Color(red: 0.220, green: 0.741, blue: 0.973).cosmicWarm(Color(red: 0.973, green: 0.734, blue: 0.525)),
                end: Color(red: 0.376, green: 0.647, blue: 0.980).cosmicWarm(Color(red: 0.980, green: 0.740, blue: 0.529)),
                rim: Color(red: 0.686, green: 0.894, blue: 1.000).cosmicWarm(Color(red: 1.000, green: 0.833, blue: 0.686)),
                swatch: Color(red: 0.220, green: 0.741, blue: 0.973).cosmicWarm(Color(red: 0.973, green: 0.734, blue: 0.525))
            ),
            // 2: Nebula Indigo (#60A5FA -> #818CF8, H=213..235)
            AuroraArcPalette(
                start: Color(red: 0.376, green: 0.647, blue: 0.980).cosmicWarm(Color(red: 0.980, green: 0.740, blue: 0.529)),
                end: Color(red: 0.506, green: 0.549, blue: 0.973).cosmicWarm(Color(red: 0.973, green: 0.734, blue: 0.525)),
                rim: Color(red: 0.725, green: 0.757, blue: 1.000).cosmicWarm(Color(red: 1.000, green: 0.853, blue: 0.725)),
                swatch: Color(red: 0.506, green: 0.549, blue: 0.973).cosmicWarm(Color(red: 0.973, green: 0.734, blue: 0.525))
            ),
            // 3: Glacial Cyan (#22D3EE -> #38BDF8)
            AuroraArcPalette(
                start: Color(red: 0.133, green: 0.827, blue: 0.933).cosmicWarm(Color(red: 0.933, green: 0.704, blue: 0.504)),
                end: Color(red: 0.220, green: 0.741, blue: 0.973).cosmicWarm(Color(red: 0.973, green: 0.734, blue: 0.525)),
                rim: Color(red: 0.620, green: 0.933, blue: 0.984).cosmicWarm(Color(red: 0.984, green: 0.790, blue: 0.620)),
                swatch: Color(red: 0.133, green: 0.827, blue: 0.933).cosmicWarm(Color(red: 0.933, green: 0.704, blue: 0.504))
            ),
            // 4: Restrained Twilight Rose Glow (H~342 deg, S<=0.44, isolated from blue/indigo)
            AuroraArcPalette(
                start: Color(red: 0.863, green: 0.498, blue: 0.608),
                end: Color(red: 0.910, green: 0.596, blue: 0.694),
                rim: Color(red: 0.969, green: 0.761, blue: 0.824),
                swatch: Color(red: 0.863, green: 0.498, blue: 0.608)
            ),
            // 5: Aurora Mint (#34D399 -> #2DD4BF)
            AuroraArcPalette(
                start: Color(red: 0.204, green: 0.827, blue: 0.600),
                end: Color(red: 0.176, green: 0.831, blue: 0.749).cosmicWarm(Color(red: 0.831, green: 0.627, blue: 0.449)),
                rim: Color(red: 0.620, green: 0.949, blue: 0.835),
                swatch: Color(red: 0.204, green: 0.827, blue: 0.600)
            )
        ]
        let lightPalettes: [AuroraArcPalette] = [
            // 0: Celadon Glaze
            AuroraArcPalette(
                start: Color(red: 0.122, green: 0.541, blue: 0.510).cosmicWarm(Color(red: 0.541, green: 0.383, blue: 0.271)),
                end: Color(red: 0.165, green: 0.631, blue: 0.596).cosmicWarm(Color(red: 0.631, green: 0.462, blue: 0.341)),
                rim: Color(red: 0.349, green: 0.749, blue: 0.718).cosmicWarm(Color(red: 0.749, green: 0.548, blue: 0.404)),
                swatch: Color(red: 0.122, green: 0.541, blue: 0.510).cosmicWarm(Color(red: 0.541, green: 0.383, blue: 0.271))
            ),
            // 1: Clear Sky Nacre
            AuroraArcPalette(
                start: Color(red: 0.153, green: 0.510, blue: 0.722).cosmicWarm(Color(red: 0.722, green: 0.528, blue: 0.390)),
                end: Color(red: 0.231, green: 0.604, blue: 0.816).cosmicWarm(Color(red: 0.816, green: 0.616, blue: 0.441)),
                rim: Color(red: 0.471, green: 0.761, blue: 0.910).cosmicWarm(Color(red: 0.910, green: 0.687, blue: 0.491)),
                swatch: Color(red: 0.153, green: 0.510, blue: 0.722).cosmicWarm(Color(red: 0.722, green: 0.528, blue: 0.390))
            ),
            // 2: Pearl Indigo (H~229 deg, strictly safe)
            AuroraArcPalette(
                start: Color(red: 0.357, green: 0.420, blue: 0.753).cosmicWarm(Color(red: 0.753, green: 0.551, blue: 0.407)),
                end: Color(red: 0.431, green: 0.490, blue: 0.824).cosmicWarm(Color(red: 0.824, green: 0.622, blue: 0.445)),
                rim: Color(red: 0.639, green: 0.682, blue: 0.918).cosmicWarm(Color(red: 0.918, green: 0.769, blue: 0.639)),
                swatch: Color(red: 0.357, green: 0.420, blue: 0.753).cosmicWarm(Color(red: 0.753, green: 0.551, blue: 0.407))
            ),
            // 3: Sky Celadon
            AuroraArcPalette(
                start: Color(red: 0.184, green: 0.592, blue: 0.702).cosmicWarm(Color(red: 0.702, green: 0.514, blue: 0.379)),
                end: Color(red: 0.267, green: 0.678, blue: 0.792).cosmicWarm(Color(red: 0.792, green: 0.579, blue: 0.428)),
                rim: Color(red: 0.522, green: 0.816, blue: 0.894).cosmicWarm(Color(red: 0.894, green: 0.696, blue: 0.522)),
                swatch: Color(red: 0.184, green: 0.592, blue: 0.702).cosmicWarm(Color(red: 0.702, green: 0.514, blue: 0.379))
            ),
            // 4: Warm Pearl Rose (H~341 deg, S<=0.42)
            AuroraArcPalette(
                start: Color(red: 0.725, green: 0.420, blue: 0.518),
                end: Color(red: 0.796, green: 0.514, blue: 0.604),
                rim: Color(red: 0.898, green: 0.706, blue: 0.769),
                swatch: Color(red: 0.725, green: 0.420, blue: 0.518)
            ),
            // 5: Jade Glaze
            AuroraArcPalette(
                start: Color(red: 0.149, green: 0.573, blue: 0.455),
                end: Color(red: 0.204, green: 0.659, blue: 0.529),
                rim: Color(red: 0.431, green: 0.792, blue: 0.686),
                swatch: Color(red: 0.149, green: 0.573, blue: 0.455)
            )
        ]
        let palettes = isDark ? darkPalettes : lightPalettes
        return palettes[index % palettes.count]
    }

    private func lensPaletteColor(at index: Int) -> Color {
        lensArcPalette(at: index).swatch
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            lensAndInspectorCard
                .id("pro-model-vault-lens")
            if !lensFocusOnly {
                duplicateGroupsCard
                    .id("pro-model-vault-duplicates")
                ProSameVolumeSpacePlanCard()
            }
            if !lensFocusOnly, let partials = report?.stalePartialArtifacts, !partials.isEmpty {
                stalePartialsCard(partials)
            }
        }
        .background {
            ThermalHostProbe { visible, occlusion in
                if windowVisible != visible { windowVisible = visible }
                if occlusionVisible != occlusion { occlusionVisible = occlusion }
            }
        }
        .onAppear {
            if store.proModelVaultReport == nil && !store.proModelVaultIsScanning {
                Task { await store.scanProModelVault() }
            }
        }
        .onChange(of: store.proModelVaultReport?.capturedAt) { _, _ in
            drillStack = []
            selectedNodeID = nil
            hoveredNodeID = nil
        }
    }

    // MARK: - Radial Space Lens + Inspector

    private var lensAndInspectorCard: some View {
        SurfaceCard(
            title: "APFS 径向空间透镜",
            symbol: "circle.hexagongrid",
            prominence: .standard,
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    breadcrumbBar
                    Spacer(minLength: 8)
                    if store.proModelVaultIsScanning {
                        StaticBusyIndicator().controlSize(.small)
                    }
                    Button {
                        Task { await store.scanProModelVault() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                            Text(CNL10n.string("重新扫描金库"))
                        }
                    }
                    .cnSecondaryGlassButton(size: .small)
                    .disabled(store.proModelVaultIsScanning)
                }

                if let report, !report.rootNodes.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 20) {
                            radialLensStage(report: report)
                                .frame(width: 252, height: 252)
                            inspectorPanel(report: report)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            radialLensStage(report: report)
                                .frame(width: 248, height: 248)
                                .frame(maxWidth: .infinity, alignment: .center)
                            inspectorPanel(report: report)
                        }
                    }
                } else if store.proModelVaultIsScanning {
                    HStack(spacing: 10) {
                        StaticBusyIndicator().controlSize(.small)
                        Text(CNL10n.string("正在以只读模式扫描本地 AI 模型目录与 APFS 块共享状态…"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 28)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(CNL10n.string("未在常见本地模型目录中检测到权重文件"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(CNL10n.string("已检查 HuggingFace、Ollama、LM Studio 与 MLX 默认本地目录。下载本地模型后可在此查看 APFS 共享块与零损克隆去重机会。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 18)
                }
            }
        }
    }

    private var breadcrumbBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                Button {
                    drillStack = []
                    selectedNodeID = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "externaldrive.connected.to.line.below")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(CNL10n.string("模型金库根目录"))
                            .font(.system(size: 11.5, weight: drillStack.isEmpty ? .semibold : .medium))
                    }
                    .foregroundStyle(drillStack.isEmpty ? CNTheme.accent : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        (drillStack.isEmpty ? CNTheme.accent.opacity(0.12) : CNTheme.surfaceSubtle.opacity(0.65)),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)

                ForEach(Array(drillStack.enumerated()), id: \.element.id) { index, crumb in
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(mutedCaptionColor)
                    Button {
                        drillStack = Array(drillStack.prefix(index + 1))
                        selectedNodeID = crumb.id
                    } label: {
                        Text(verbatim: crumb.name)
                            .font(.system(size: 11.5, weight: index == drillStack.count - 1 ? .semibold : .medium))
                            .foregroundStyle(index == drillStack.count - 1 ? CNTheme.accent : .secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                (index == drillStack.count - 1 ? CNTheme.accent.opacity(0.12) : CNTheme.surfaceSubtle.opacity(0.65)),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private struct RadialLensGeometry {
        let side: CGFloat
        let center: CGPoint
        let innerCavityRadius: CGFloat
        let ring1Inner: CGFloat
        let ring1Outer: CGFloat
        let ring2Inner: CGFloat
        let ring2Outer: CGFloat
        let outerScaleRadius: CGFloat
        let highlightRadialLift: CGFloat

        var primaryTrackMid: CGFloat { (ring1Inner + ring1Outer) / 2.0 }
        var secondaryTrackMid: CGFloat { (ring2Inner + ring2Outer) / 2.0 }

        init(side: CGFloat, reduceMotion: Bool) {
            self.side = side
            self.center = CGPoint(x: side / 2, y: side / 2)
            // Generous obsidian / warm-porcelain inner cavity + slender optical aurora track + fine outer sub-arcs
            self.innerCavityRadius = side * 0.305
            self.ring1Inner = side * 0.325
            self.ring1Outer = side * 0.388
            self.ring2Inner = side * 0.412
            self.ring2Outer = side * 0.440
            self.outerScaleRadius = side * 0.472
            self.highlightRadialLift = reduceMotion ? 0.0 : 3.5
        }
    }

    private struct RadialLensReadout {
        let centerTitle: String
        let centerPrimary: String
        let centerSecondary: String
        let focusColor: Color
    }

    private func makeRadialLensReadout(
        report: AIModelVaultScanReport,
        slices: [LensSlice],
        highlightedID: String?
    ) -> RadialLensReadout {
        let focusNode = inspectedNode
        let focusBytes = focusNode.map { max($0.logicalBytes, $0.totalPhysicalBytes) } ?? currentTotalBytes
        let totalBytes = max(Int64(1), currentTotalBytes)
        let focusSharePct = min(100.0, max(0.0, Double(focusBytes) / Double(totalBytes) * 100.0))
        let focusColor: Color = slices.first(where: { $0.node.id == highlightedID })?.palette.swatch
            ?? CNSurfaceTokens.auroraEmerald(for: colorScheme)

        let centerTitle = focusNode?.name ?? (drillStack.last?.name ?? CNL10n.string("模型金库"))
        let centerPrimary = CleanNestFormatting.bytes(focusBytes)
        let centerSecondary: String
        if !drillStack.isEmpty && hoveredNodeID == nil && selectedNodeID == nil {
            centerSecondary = CNL10n.string("点击返回上级")
        } else {
            let pctText = String(format: "%.1f%%", focusSharePct)
            if report.totalSharedBlockBytes > 0 {
                let sharedBytes = focusNode?.sharedBlockBytes ?? report.totalSharedBlockBytes
                centerSecondary = "\(pctText) · " + CNL10n.format("共享块 %@", CleanNestFormatting.bytes(sharedBytes))
            } else {
                centerSecondary = pctText
            }
        }
        return RadialLensReadout(
            centerTitle: centerTitle,
            centerPrimary: centerPrimary,
            centerSecondary: centerSecondary,
            focusColor: focusColor
        )
    }

    private func radialLensStage(report: AIModelVaultScanReport) -> some View {
        let slices = buildLensSlices(nodes: currentChildren)
        let isDark = colorScheme == .dark
        let highlightedID = activeNodeID
        let readout = makeRadialLensReadout(report: report, slices: slices, highlightedID: highlightedID)

        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let geometry = RadialLensGeometry(side: side, reduceMotion: effectiveReduceMotion)

            ZStack {
                radialLensCanvas(
                    geometry: geometry,
                    slices: slices,
                    highlightedID: highlightedID,
                    readout: readout,
                    isDark: isDark
                )
                radialLensCenterReadout(geometry: geometry, readout: readout)
            }
            .frame(width: geometry.side, height: geometry.side)
        }
    }

    private func radialLensCanvas(
        geometry: RadialLensGeometry,
        slices: [LensSlice],
        highlightedID: String?,
        readout: RadialLensReadout,
        isDark: Bool
    ) -> some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            drawLensChamber(in: &context, center: c, geometry: geometry, isDark: isDark)
            drawLensTicks(in: &context, center: c, geometry: geometry, isDark: isDark)
            drawLensTracks(in: &context, center: c, geometry: geometry, isDark: isDark)
            if visualSkin == .aurora {
                drawPlanetaryRingOrbitalParticles(
                    in: &context,
                    center: c,
                    geometry: geometry,
                    slices: slices,
                    highlightedID: highlightedID,
                    isDark: isDark
                )
            }
            drawLensArcs(
                in: &context,
                center: c,
                geometry: geometry,
                slices: slices,
                highlightedID: highlightedID,
                isDark: isDark
            )
            drawLensCenterCavity(
                in: &context,
                center: c,
                geometry: geometry,
                focusColor: readout.focusColor,
                isDark: isDark
            )
        }
        .frame(width: geometry.side, height: geometry.side)
        .animation(resolvedInteractionAnimation, value: highlightedID)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            handleLensHover(phase, geometry: geometry, slices: slices)
        }
        .onTapGesture { location in
            handleLensTap(location, geometry: geometry, slices: slices)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CNL10n.string("模型目录空间占用环形图"))
        .accessibilityValue(CNL10n.format("%@，共 %@，%d 个扇区", readout.centerTitle, readout.centerPrimary, slices.count))
        .accessibilityHint(CNL10n.string("选择扇区查看占用，再次选择目录可进入下一级。"))
        .accessibilityActions {
            if !drillStack.isEmpty {
                Button(CNL10n.string("返回上级目录")) { returnToParent() }
            }
            ForEach(slices) { slice in
                let node = slice.node
                let size = CleanNestFormatting.bytes(max(node.logicalBytes, node.totalPhysicalBytes))
                Button(CNL10n.format("检视 %@，%@", node.name, size)) {
                    hoveredNodeID = nil
                    activateSlice(node)
                }
            }
        }
    }

    private func drawPlanetaryRingOrbitalParticles(
        in context: inout GraphicsContext,
        center: CGPoint,
        geometry: RadialLensGeometry,
        slices: [LensSlice],
        highlightedID: String?,
        isDark: Bool
    ) {
        let gold = isDark
            ? Color(red: 1.00, green: 0.72, blue: 0.02)
            : Color(red: 0.78, green: 0.50, blue: 0.06)
        let cyan = CNSurfaceTokens.auroraIce(for: colorScheme)
        let emerald = CNSurfaceTokens.auroraEmerald(for: colorScheme)

        // Outer celestial mass-spectrometer orbit track & cardinal tick crosshairs
        let orbitR = geometry.ring2Outer + 12
        context.stroke(
            Path(ellipseIn: CGRect(x: center.x - orbitR, y: center.y - orbitR, width: orbitR * 2, height: orbitR * 2)),
            with: .color(cyan.opacity(isDark ? 0.24 : 0.20)),
            style: StrokeStyle(lineWidth: 0.65, dash: [3, 4])
        )
        var crossPath = Path()
        for idx in 0..<4 {
            let a = Double(idx) * Double.pi * 0.5
            let cA = CGFloat(Foundation.cos(a))
            let sA = CGFloat(Foundation.sin(a))
            crossPath.move(to: CGPoint(x: center.x + cA * (orbitR - 4), y: center.y + sA * (orbitR - 4)))
            crossPath.addLine(to: CGPoint(x: center.x + cA * (orbitR + 5), y: center.y + sA * (orbitR + 5)))
        }
        context.stroke(crossPath, with: .color(gold.opacity(isDark ? 0.65 : 0.52)), lineWidth: 0.9)

        // Luminous orbital dust stream particles along planetary ring bands (64 deterministic astronomical motes)
        let palette: [Color] = [emerald, cyan, gold, CNSurfaceTokens.auroraRose(for: colorScheme)]
        let basePhase = surfaceState?.syntheticTime ?? 2.8
        for idx in 0..<64 {
            let f = Double(idx)
            let h1 = abs((Foundation.sin(f * 19.37) * 43758.5453).truncatingRemainder(dividingBy: 1.0))
            let h2 = abs((Foundation.sin(f * 73.11) * 19341.231).truncatingRemainder(dividingBy: 1.0))
            let laneR: CGFloat = (idx % 3 == 0)
                ? (geometry.ring1Inner - 5 + CGFloat(h1) * 4)
                : ((idx % 3 == 1)
                    ? (geometry.ring1Outer + 3 + CGFloat(h1) * 5)
                    : (geometry.ring2Outer + 5 + CGFloat(h1) * 8))
            let theta = h2 * Double.pi * 2.0 + basePhase * (idx % 2 == 0 ? 0.14 : -0.10)
            let px = center.x + CGFloat(Foundation.cos(theta)) * laneR
            let py = center.y + CGFloat(Foundation.sin(theta)) * laneR
            let r: CGFloat = (idx % 5 == 0) ? 1.85 : 1.15
            let col = palette[idx % palette.count]
            let alpha = (isDark ? 0.80 : 0.60) * (0.45 + 0.55 * h1)
            context.fill(
                Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                with: .color((idx % 6 == 0 && isDark ? Color.white : col).opacity(alpha))
            )
        }

        // Highlighted planetary sector stellar pulse halo & tactical radial reticle
        if let activeSlice = slices.first(where: { $0.node.id == highlightedID }) ?? slices.first {
            let midAngle = (activeSlice.startAngle + activeSlice.endAngle) * 0.5
            let pulseR = geometry.ring2Outer + 8
            var pulseArc = Path()
            pulseArc.addArc(
                center: center,
                radius: pulseR,
                startAngle: .radians(activeSlice.startAngle),
                endAngle: .radians(activeSlice.endAngle),
                clockwise: false
            )
            context.stroke(
                pulseArc,
                with: .color(gold.opacity(isDark ? 0.82 : 0.68)),
                style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
            )
            let mx = center.x + CGFloat(Foundation.cos(midAngle)) * pulseR
            let my = center.y + CGFloat(Foundation.sin(midAngle)) * pulseR
            let dotR: CGFloat = 3.0
            context.fill(
                Path(ellipseIn: CGRect(x: mx - dotR, y: my - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(isDark ? Color.white : gold)
            )
        }
    }

    private func handleLensHover(_ phase: HoverPhase, geometry: RadialLensGeometry, slices: [LensSlice]) {
        switch phase {
        case .active(let location):
            let hit = hitTestSlice(
                at: location,
                center: geometry.center,
                innerHoleRadius: geometry.ring1Inner - 6,
                ring1Outer: geometry.ring1Outer + 6,
                ring2Outer: geometry.ring2Outer + 10,
                slices: slices
            )
            if hoveredNodeID != hit?.node.id {
                hoveredNodeID = hit?.node.id
            }
        case .ended:
            if hoveredNodeID != nil {
                hoveredNodeID = nil
            }
        }
    }

    private func handleLensTap(_ location: CGPoint, geometry: RadialLensGeometry, slices: [LensSlice]) {
        let dist = CGFloat(Foundation.hypot(Double(location.x - geometry.center.x), Double(location.y - geometry.center.y)))
        if dist <= geometry.innerCavityRadius {
            returnToParent()
            return
        }
        if let hit = hitTestSlice(
            at: location,
            center: geometry.center,
            innerHoleRadius: geometry.ring1Inner - 6,
            ring1Outer: geometry.ring1Outer + 6,
            ring2Outer: geometry.ring2Outer + 10,
            slices: slices
        ) {
            activateSlice(hit.node)
        }
    }

    private func drawLensChamber(
        in context: inout GraphicsContext,
        center c: CGPoint,
        geometry: RadialLensGeometry,
        isDark: Bool
    ) {
        // 1. Ambient outer obsidian / warm-porcelain optical chamber bed
        let chamberRect = CGRect(
            x: c.x - geometry.outerScaleRadius,
            y: c.y - geometry.outerScaleRadius,
            width: geometry.outerScaleRadius * 2,
            height: geometry.outerScaleRadius * 2
        )
        let chamberColors: [Color] = isDark
            ? [
                Color(red: 0.024, green: 0.027, blue: 0.043).opacity(0.95),
                Color(red: 0.031, green: 0.035, blue: 0.051).opacity(0.62),
                Color.clear
            ]
            : [
                Color(red: 0.973, green: 0.965, blue: 0.945).opacity(0.95),
                Color(red: 0.955, green: 0.946, blue: 0.925).opacity(0.55),
                Color.clear
            ]
        context.fill(
            Path(ellipseIn: chamberRect),
            with: .radialGradient(
                Gradient(colors: chamberColors),
                center: c,
                startRadius: geometry.innerCavityRadius * 0.4,
                endRadius: geometry.outerScaleRadius
            )
        )
    }

    private func drawLensTicks(
        in context: inout GraphicsContext,
        center c: CGPoint,
        geometry: RadialLensGeometry,
        isDark: Bool
    ) {
        // 2. Subtle precision instrument tick marks around outer perimeter
        let tickCount = 36
        for i in 0..<tickCount {
            let angle = Double(i) / Double(tickCount) * Double.pi * 2.0 - Double.pi / 2.0
            let isMajor = (i % 3 == 0)
            let r0 = geometry.outerScaleRadius - (isMajor ? 5.0 : 2.8)
            let r1 = geometry.outerScaleRadius - 0.8
            var tick = Path()
            let cosAngle = CGFloat(Foundation.cos(Double(angle)))
            let sinAngle = CGFloat(Foundation.sin(Double(angle)))
            tick.move(to: CGPoint(x: c.x + cosAngle * r0, y: c.y + sinAngle * r0))
            tick.addLine(to: CGPoint(x: c.x + cosAngle * r1, y: c.y + sinAngle * r1))
            let tickColor: Color = isDark
                ? Color.white.opacity(isMajor ? 0.14 : 0.055)
                : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(isMajor ? 0.16 : 0.065)
            context.stroke(
                tick,
                with: .color(tickColor),
                lineWidth: isMajor ? 0.9 : 0.6
            )
        }
    }

    private func drawLensTracks(
        in context: inout GraphicsContext,
        center c: CGPoint,
        geometry: RadialLensGeometry,
        isDark: Bool
    ) {
        // 3. Recessed primary & secondary optical track grooves (hairline, zero heavy blocks)
        let primaryTrackMid = geometry.primaryTrackMid
        let primaryTrackRect = CGRect(
            x: c.x - primaryTrackMid,
            y: c.y - primaryTrackMid,
            width: primaryTrackMid * 2,
            height: primaryTrackMid * 2
        )
        let primaryTrackColor: Color = isDark
            ? Color.white.opacity(0.038)
            : Color(red: 0.34, green: 0.31, blue: 0.27).opacity(0.065)
        context.stroke(
            Path(ellipseIn: primaryTrackRect),
            with: .color(primaryTrackColor),
            lineWidth: geometry.ring1Outer - geometry.ring1Inner
        )

        let secondaryTrackMid = geometry.secondaryTrackMid
        let secondaryTrackRect = CGRect(
            x: c.x - secondaryTrackMid,
            y: c.y - secondaryTrackMid,
            width: secondaryTrackMid * 2,
            height: secondaryTrackMid * 2
        )
        let secondaryTrackColor: Color = isDark
            ? Color.white.opacity(0.025)
            : Color(red: 0.34, green: 0.31, blue: 0.27).opacity(0.045)
        context.stroke(
            Path(ellipseIn: secondaryTrackRect),
            with: .color(secondaryTrackColor),
            lineWidth: geometry.ring2Outer - geometry.ring2Inner
        )
    }

    private func drawLensArcs(
        in context: inout GraphicsContext,
        center c: CGPoint,
        geometry: RadialLensGeometry,
        slices: [LensSlice],
        highlightedID: String?,
        isDark: Bool
    ) {
        // 4. Draw non-highlighted optical arcs first, then highlighted arcs on top
        let orderedSlices = slices.sorted { lhs, rhs in
            let lHi = (lhs.node.id == highlightedID || lhs.parentID == highlightedID)
            let rHi = (rhs.node.id == highlightedID || rhs.parentID == highlightedID)
            if lHi != rHi { return !lHi }
            return lhs.depth > rhs.depth
        }

        for slice in orderedSlices {
            drawSingleLensArc(
                in: &context,
                center: c,
                geometry: geometry,
                slice: slice,
                highlightedID: highlightedID,
                isDark: isDark
            )
        }
    }

    private func drawSingleLensArc(
        in context: inout GraphicsContext,
        center c: CGPoint,
        geometry: RadialLensGeometry,
        slice: LensSlice,
        highlightedID: String?,
        isDark: Bool
    ) {
        let isDirectHit = slice.node.id == highlightedID
        let isChildOfHit = slice.depth == 1 && slice.parentID == highlightedID
        let isDepth0 = slice.depth == 0
        let lift: CGFloat = isDirectHit ? geometry.highlightRadialLift : (isChildOfHit ? geometry.highlightRadialLift * 0.65 : 0.0)
        let arcRadius: CGFloat = (isDepth0 ? geometry.primaryTrackMid : geometry.secondaryTrackMid) + lift
        let baseThickness: CGFloat = isDepth0
            ? (geometry.ring1Outer - geometry.ring1Inner)
            : (geometry.ring2Outer - geometry.ring2Inner)
        let extraThickness: CGFloat = isDepth0
            ? (isDirectHit ? 2.6 : 0.0)
            : ((isDirectHit || isChildOfHit) ? 1.4 : 0.0)
        let arcThickness: CGFloat = baseThickness + extraThickness

        // Compensate for round stroke endcaps (half line width on each end) plus crisp dark/porcelain gap
        // so translucent neighboring optical arcs never overlap at sector junctions.
        let isClassic = (visualSkin == .classic)
        let span = slice.endAngle - slice.startAngle
        let capPad = isClassic ? 0.0 : Double(arcThickness * 0.52) / Double(max(1, arcRadius))
        let visualGap = isClassic
            ? (2.0 / Double(max(1, arcRadius)))
            : (isDepth0 ? 0.044 : 0.024)
        let halfTrim = min(span * 0.42, capPad + visualGap * 0.5)
        let a0 = slice.startAngle + halfTrim
        let a1 = slice.endAngle - halfTrim
        guard a1 > a0 + 0.004 else { return }

        var arcPath = Path()
        arcPath.addArc(
            center: c,
            radius: arcRadius,
            startAngle: .radians(a0),
            endAngle: .radians(a1),
            clockwise: false
        )

        let pStart = CGPoint(
            x: c.x + CGFloat(Foundation.cos(Double(a0))) * arcRadius,
            y: c.y + CGFloat(Foundation.sin(Double(a0))) * arcRadius
        )
        let pEnd = CGPoint(
            x: c.x + CGFloat(Foundation.cos(Double(a1))) * arcRadius,
            y: c.y + CGFloat(Foundation.sin(Double(a1))) * arcRadius
        )
        let fillOpacity: Double
        if isClassic {
            if isDirectHit {
                fillOpacity = 1.0
            } else if isChildOfHit {
                fillOpacity = 0.85
            } else if isDepth0 {
                fillOpacity = 0.88
            } else {
                fillOpacity = 0.55
            }
        } else if isDirectHit {
            fillOpacity = isDark ? 0.94 : 0.90
        } else if isChildOfHit {
            fillOpacity = isDark ? 0.74 : 0.68
        } else if isDepth0 {
            fillOpacity = isDark ? 0.66 : 0.62
        } else {
            fillOpacity = isDark ? 0.34 : 0.32
        }

        let arcGradient = Gradient(colors: [
            slice.palette.start.opacity(fillOpacity),
            slice.palette.end.opacity(fillOpacity)
        ])

        // Subtle multi-pass optical aurora star-ring bloom behind highlighted arc (Aurora only; disabled in Classic)
        if !isClassic && (isDirectHit || isChildOfHit) {
            let bloomAlpha: Double = isDark ? (isDirectHit ? 0.42 : 0.20) : (isDirectHit ? 0.26 : 0.12)
            let bloomGradient = Gradient(colors: [
                slice.palette.start.opacity(bloomAlpha),
                slice.palette.end.opacity(bloomAlpha)
            ])
            let bloomWidth: CGFloat = arcThickness + (isDirectHit ? 10.5 : 4.5)
            let bloomRadius: CGFloat = isDirectHit ? 11.0 : 5.0
            context.drawLayer { layerCtx in
                layerCtx.addFilter(.blur(radius: bloomRadius))
                layerCtx.stroke(
                    arcPath,
                    with: .linearGradient(bloomGradient, startPoint: pStart, endPoint: pEnd),
                    style: StrokeStyle(lineWidth: bloomWidth, lineCap: .round)
                )
            }

            // Secondary outer energy pulse halo ring around direct-hit sector
            if isDirectHit && isDepth0 {
                let pulseRadius = arcRadius + arcThickness * 0.72
                var pulsePath = Path()
                pulsePath.addArc(
                    center: c,
                    radius: pulseRadius,
                    startAngle: .radians(a0),
                    endAngle: .radians(a1),
                    clockwise: false
                )
                context.stroke(
                    pulsePath,
                    with: .color(slice.palette.rim.opacity(isDark ? 0.65 : 0.45)),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 5])
                )
            }
        }

        // Primary arc stroke (flat butt cap with 2pt separation in Classic; rounded aurora ribbon in Aurora)
        context.stroke(
            arcPath,
            with: .linearGradient(arcGradient, startPoint: pStart, endPoint: pEnd),
            style: StrokeStyle(lineWidth: arcThickness, lineCap: isClassic ? .butt : .round)
        )

        // Fine outer specular glass filament + luminous star-ring leading glint along primary/highlighted arcs (Aurora only)
        if !isClassic && (isDepth0 || isDirectHit) {
            let rimRadius = arcRadius + arcThickness * 0.42
            var rimPath = Path()
            rimPath.addArc(
                center: c,
                radius: rimRadius,
                startAngle: .radians(a0),
                endAngle: .radians(a1),
                clockwise: false
            )
            let rimOpacity: Double = isDirectHit ? (isDark ? 0.94 : 0.78) : (isDark ? 0.36 : 0.48)
            context.stroke(
                rimPath,
                with: .color(slice.palette.rim.opacity(rimOpacity)),
                style: StrokeStyle(lineWidth: isDirectHit ? 1.5 : 0.85, lineCap: .round)
            )

            if isDirectHit {
                let tipDotRect = CGRect(x: pEnd.x - 3.5, y: pEnd.y - 3.5, width: 7.0, height: 7.0)
                let tipHaloRect = CGRect(x: pEnd.x - 8.5, y: pEnd.y - 8.5, width: 17.0, height: 17.0)
                context.fill(
                    Path(ellipseIn: tipHaloRect),
                    with: .color(slice.palette.rim.opacity(isDark ? 0.42 : 0.26))
                )
                context.fill(
                    Path(ellipseIn: tipDotRect),
                    with: .color(isDark ? Color.white.opacity(0.95) : slice.palette.rim)
                )
            }
        }
    }

    private func drawLensCenterCavity(
        in context: inout GraphicsContext,
        center c: CGPoint,
        geometry: RadialLensGeometry,
        focusColor: Color,
        isDark: Bool
    ) {
        // 5. Pure Obsidian / Warm Porcelain recessed center lens cavity with 1px overhead skylight rim
        let r = geometry.innerCavityRadius
        let cavityRect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        let cavityColors: [Color] = isDark
            ? [
                Color(red: 0.036, green: 0.042, blue: 0.062),
                Color(red: 0.0235, green: 0.0275, blue: 0.0431)
            ]
            : [
                Color.white,
                Color(red: 0.9725, green: 0.9647, blue: 0.9451)
            ]
        context.fill(
            Path(ellipseIn: cavityRect),
            with: .radialGradient(
                Gradient(colors: cavityColors),
                center: CGPoint(x: c.x, y: c.y - r * 0.28),
                startRadius: 4,
                endRadius: r * 1.1
            )
        )
        // Subtle reflected aurora tint kissing the lower cavity wall
        let tintColors: [Color] = [focusColor.opacity(isDark ? 0.11 : 0.075), Color.clear]
        context.fill(
            Path(ellipseIn: cavityRect),
            with: .radialGradient(
                Gradient(colors: tintColors),
                center: CGPoint(x: c.x, y: c.y + r * 0.55),
                startRadius: 2,
                endRadius: r * 0.95
            )
        )
        // Crisp 1px overhead skylight ring on inner cavity
        let rimColors: [Color] = isDark
            ? [Color.white.opacity(0.22), focusColor.opacity(0.26), Color.white.opacity(0.05)]
            : [Color.white.opacity(0.96), focusColor.opacity(0.22), Color.black.opacity(0.06)]
        context.stroke(
            Path(ellipseIn: cavityRect),
            with: .linearGradient(
                Gradient(colors: rimColors),
                startPoint: CGPoint(x: c.x, y: c.y - r),
                endPoint: CGPoint(x: c.x, y: c.y + r)
            ),
            lineWidth: 1.0
        )
    }

    private func radialLensCenterReadout(
        geometry: RadialLensGeometry,
        readout: RadialLensReadout
    ) -> some View {
        // Center hub readout (adaptive scale factor prevents truncation across zh-Hans/zh-Hant/en)
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Circle()
                    .fill(readout.focusColor)
                    .frame(width: 5.5, height: 5.5)
                Text(verbatim: readout.centerTitle)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)
            }
            .frame(maxWidth: geometry.innerCavityRadius * 1.66)

            Text(verbatim: readout.centerPrimary)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .tracking(-0.4)
                .monospacedDigit()
                .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .allowsTightening(true)
                .frame(maxWidth: geometry.innerCavityRadius * 1.72)

            Text(verbatim: readout.centerSecondary)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(
                    drillStack.isEmpty
                        ? (visualSkin == .classic
                            ? CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
                            : CNSurfaceTokens.auroraEmerald(for: colorScheme))
                        : CNSurfaceTokens.secondaryInk(for: colorScheme)
                )
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
                .frame(maxWidth: geometry.innerCavityRadius * 1.72)
        }
        .allowsHitTesting(false)
    }

    private func returnToParent() {
        guard !drillStack.isEmpty else { return }
        drillStack.removeLast()
        selectedNodeID = drillStack.last?.id
    }

    private func activateSlice(_ node: SpaceLensNode) {
        if selectedNodeID == node.id && node.isDirectory && !node.children.isEmpty {
            if animates {
                staticUpdate { drillStack.append(node) }
            } else {
                drillStack.append(node)
            }
        } else {
            selectedNodeID = node.id
        }
    }

    private func inspectorPanel(report: AIModelVaultScanReport) -> some View {
        let node = inspectedNode
        return VStack(alignment: .leading, spacing: 6.5) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.string("当前检视目录"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: node?.name ?? CNL10n.string("模型金库"))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let node, node.isDirectory, !node.children.isEmpty, drillStack.last?.id != node.id {
                    Button {
                        drillStack.append(node)
                        selectedNodeID = node.children.first?.id ?? node.id
                    } label: {
                        HStack(spacing: 4) {
                            Text(CNL10n.string("钻取子目录"))
                                .font(.system(size: 11.5, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .foregroundStyle(CNTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            CNTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.10),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(CNTheme.accent.opacity(0.38), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let node {
                Text(verbatim: ProPrivacyRedactor.redact(node.path))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                HStack(spacing: 10) {
                    lensMetricBox(
                        titleKey: "逻辑体积",
                        value: CleanNestFormatting.bytes(node.logicalBytes),
                        tint: .primary
                    )
                    lensMetricBox(
                        titleKey: "独立物理占用",
                        value: CleanNestFormatting.bytes(node.exclusivePhysicalBytes),
                        tint: CNTheme.accent
                    )
                    lensMetricBox(
                        titleKey: "APFS 共享块",
                        value: CleanNestFormatting.bytes(node.sharedBlockBytes),
                        tint: CNTheme.mint
                    )
                }

                // Visual comparison bar between exclusive physical and shared CoW blocks
                let denom = max(Int64(1), node.exclusivePhysicalBytes + node.sharedBlockBytes)
                let sharedRatio = Double(node.sharedBlockBytes) / Double(denom)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(CNL10n.format("文件计数：%d", node.fileCount))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(CNL10n.format("共享块占比 %.0f%%", sharedRatio * 100))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(CNTheme.mint)
                    }
                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06))
                            HStack(spacing: 2) {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                CNSurfaceTokens.auroraIce(for: colorScheme),
                                                CNSurfaceTokens.auroraIndigo(for: colorScheme)
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(4, barGeo.size.width * CGFloat(1.0 - sharedRatio)))
                                if sharedRatio > 0.01 {
                                    Capsule()
                                        .fill(CNSurfaceTokens.auroraEmerald(for: colorScheme))
                                        .frame(width: max(4, barGeo.size.width * CGFloat(sharedRatio)))
                                }
                            }
                        }
                    }
                    .frame(height: 5.5)
                }

                if node.isDirectory {
                    Rectangle().fill(CNTheme.divider).frame(height: 0.7)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CNL10n.string("Time Machine 备份排除"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(CNL10n.string("标记不纳入 Time Machine 备份（免管理员权限），避免百 GB 模型权重重复挤爆外置备份盘。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Toggle(
                            CNL10n.string("Time Machine 备份排除"),
                            isOn: Binding(
                                get: { node.isTimeMachineExcluded },
                                set: { next in
                                    Task {
                                        await store.setModelDirectoryTimeMachineExcluded(next, path: node.path)
                                    }
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 42, height: 23))
                    }
                }
            }

            // Compact synchronized color-legend directory list (bidirectional selection with radial slices)
            if !currentChildren.isEmpty {
                Rectangle().fill(CNTheme.divider).frame(height: 0.7)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(CNL10n.string("已扫描模型目录色标图例"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(CNL10n.string("独立物理占用 · 写时复制共享"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(mutedCaptionColor)
                    }
                    VStack(spacing: 2.5) {
                        ForEach(Array(currentChildren.enumerated()), id: \.element.id) { idx, child in
                            legendRow(child: child, color: lensPaletteColor(at: idx))
                        }
                    }
                }
            }

            Rectangle().fill(CNTheme.divider).frame(height: 0.7)

            HStack(spacing: 14) {
                Text(CNL10n.format("已扫目录：%d 处", report.scannedRoots.count))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text(CNL10n.format("可零损去重：%@", CleanNestFormatting.bytes(report.totalEstimatedCoWReclaimableBytes)))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(report.totalEstimatedCoWReclaimableBytes > 0 ? CNTheme.success : .secondary)
                Spacer()
                Text(CNL10n.string(drillStack.isEmpty ? "点击扇区或图例切换检视目录" : "点击圆心返回上级"))
                    .font(.system(size: 11))
                    .foregroundStyle(mutedCaptionColor)
            }
        }
    }

    private func legendRow(child: SpaceLensNode, color: Color) -> some View {
        let isSelected = activeNodeID == child.id
        let isDark = colorScheme == .dark
        let denom = max(Int64(1), child.exclusivePhysicalBytes + child.sharedBlockBytes)
        let sharedRatio = Double(child.sharedBlockBytes) / Double(denom)

        return Button {
            selectedNodeID = child.id
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(color.opacity(isSelected ? 0.96 : 0.65))
                    .frame(width: isSelected ? 3.0 : 2.2, height: 14)
                Circle()
                    .fill(color)
                    .frame(width: 7.5, height: 7.5)
                    .shadow(color: isSelected ? color.opacity(isDark ? 0.65 : 0.35) : .clear, radius: 4)
                Text(verbatim: child.name)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNSurfaceTokens.primaryInk(for: colorScheme) : CNSurfaceTokens.secondaryInk(for: colorScheme))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(verbatim: CleanNestFormatting.bytes(child.exclusivePhysicalBytes))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? CNSurfaceTokens.primaryInk(for: colorScheme) : CNSurfaceTokens.secondaryInk(for: colorScheme))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.06))
                    Capsule()
                        .fill(CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.90))
                        .frame(width: max(sharedRatio > 0.01 ? 4 : 0, 44 * CGFloat(sharedRatio)))
                }
                .frame(width: 44, height: 4.5)
                Text(String(format: "%.0f%%", sharedRatio * 100))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(sharedRatio > 0.01 ? CNSurfaceTokens.auroraEmerald(for: colorScheme) : mutedCaptionColor)
                    .frame(width: 30, alignment: .trailing)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(
                        isSelected
                            ? color.opacity(isDark ? 0.14 : 0.10)
                            : (isDark ? Color.white.opacity(0.025) : Color.black.opacity(0.024))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(
                        isSelected ? color.opacity(isDark ? 0.56 : 0.45) : Color.clear,
                        lineWidth: 0.9
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredNodeID = child.id
            } else if hoveredNodeID == child.id {
                hoveredNodeID = nil
            }
        }
    }

    private func lensMetricBox(titleKey: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(titleKey))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cnOpticalInnerBlock(padding: 7)
    }

    // MARK: - Duplicate Weight Groups (APFS CoW Clonefile Dedup)

    private var duplicateGroupsCard: some View {
        let groups = report?.duplicateGroups ?? []
        let totalSave = report?.totalEstimatedCoWReclaimableBytes ?? 0
        return SurfaceCard(
            title: "AI 模型重复权重 · APFS 零损克隆去重",
            symbol: "doc.on.doc",
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(CNL10n.string("同一 APFS 卷内跨工具重复保存的大权重文件，经全量流式 SHA-256 校验后以写时复制无损共享物理数据块，逻辑路径零改动、推理无感知。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    StatusPill(
                        text: totalSave > 0
                            ? CNL10n.format("可零损释放 %@", CleanNestFormatting.bytes(totalSave))
                            : CNL10n.string("已无重复权重"),
                        symbol: nil,
                        style: totalSave > 0 ? .success : .neutral,
                        showDot: false
                    )
                }

                if groups.isEmpty {
                    Text(CNL10n.string("当前模型金库未发现可进一步写时复制合并的跨目录重复大权重。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 10) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { idx, group in
                            duplicateGroupRow(group, isPrimaryAction: idx == 0)
                        }
                    }
                }
            }
        }
    }

    private func duplicateGroupRow(_ group: ModelDuplicateCandidateGroup, isPrimaryAction: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: group.files.first?.fileName ?? group.id)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Text(CNL10n.format(
                        "单文件 %@ · 共 %d 份相同指纹 · 预计零损释放 %@ 物理块",
                        CleanNestFormatting.bytes(group.fileSizeBytes),
                        group.files.count,
                        CleanNestFormatting.bytes(group.estimatedReclaimablePhysicalBytes)
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                if isPrimaryAction {
                    CNProPrimaryActionButton(
                        title: store.proLicenseOverview.isProUnlocked ? "执行无损克隆去重" : "解锁并执行去重",
                        symbol: "square.on.square.intersection.dashed",
                        disabled: store.proIsExecutingAction
                    ) {
                        Task { await store.deduplicateModelGroup(group) }
                    }
                } else {
                    Button {
                        Task { await store.deduplicateModelGroup(group) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.on.square.intersection.dashed")
                                .font(.system(size: 11, weight: .semibold))
                            Text(CNL10n.string(store.proLicenseOverview.isProUnlocked ? "执行无损克隆去重" : "解锁并执行去重"))
                        }
                    }
                    .cnSecondaryGlassButton(size: .regular)
                    .disabled(store.proIsExecutingAction)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                    let isCanonical = index == 0
                    HStack(spacing: 7) {
                        Text(CNL10n.string(isCanonical ? "基准副本" : "重复副本"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isCanonical ? CNTheme.accent : CNTheme.warning)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(
                                (isCanonical ? CNTheme.accent : CNTheme.warning)
                                    .opacity(colorScheme == .dark ? 0.16 : 0.11),
                                in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            )
                        Text(verbatim: ProPrivacyRedactor.redact(file.path))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        if isCanonical {
                            Text(verbatim: CleanNestFormatting.bytes(file.allocatedBytes))
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text(CNL10n.format("可零损释放 %@", CleanNestFormatting.bytes(file.allocatedBytes)))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(CNTheme.success)
                        }
                    }
                }
            }
        }
        .cnOpticalInnerBlock(padding: 12)
    }

    // MARK: - Stale Partial Artifacts

    private func stalePartialsCard(_ partials: [ModelStalePartialArtifact]) -> some View {
        SurfaceCard(
            title: "中断下载残片清单（只读核查）",
            symbol: "exclamationmark.triangle",
            tint: CNTheme.warning
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(partials) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.fileName)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(verbatim: ProPrivacyRedactor.redact(item.path))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        Text(verbatim: CleanNestFormatting.bytes(item.allocatedBytes))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(CNTheme.warning)
                        Button(CNL10n.string("在访达中定位")) {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                        }
                        .cnSecondaryGlassButton(size: .small)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Radial Geometry Helpers

    private struct LensSlice: Identifiable {
        let id: String
        let node: SpaceLensNode
        let parentID: String?
        let depth: Int
        let startAngle: Double
        let endAngle: Double
        let palette: AuroraArcPalette
    }

    private func buildLensSlices(nodes: [SpaceLensNode]) -> [LensSlice] {
        let total = max(Int64(1), nodes.reduce(Int64(0)) { $0 + max($1.logicalBytes, $1.totalPhysicalBytes) })
        var cursor = -Double.pi / 2
        var result: [LensSlice] = []

        for (idx, node) in nodes.enumerated() {
            let weight = Double(max(node.logicalBytes, node.totalPhysicalBytes)) / Double(total)
            let span = max(0.06, weight * Double.pi * 2.0)
            let start = cursor
            let end = min(-Double.pi / 2 + Double.pi * 2.0, cursor + span)
            let arcPalette = lensArcPalette(at: idx)
            result.append(
                LensSlice(
                    id: "d0:\(node.id)",
                    node: node,
                    parentID: nil,
                    depth: 0,
                    startAngle: start,
                    endAngle: end,
                    palette: arcPalette
                )
            )

            if !node.children.isEmpty {
                let childTotal = max(Int64(1), node.children.reduce(Int64(0)) { $0 + max($1.logicalBytes, $1.totalPhysicalBytes) })
                var subCursor = start
                for child in node.children.prefix(8) {
                    let childWeight = Double(max(child.logicalBytes, child.totalPhysicalBytes)) / Double(childTotal)
                    let childSpan = max(0.025, childWeight * (end - start))
                    let childEnd = min(end, subCursor + childSpan)
                    result.append(
                        LensSlice(
                            id: "d1:\(child.id)",
                            node: child,
                            parentID: node.id,
                            depth: 1,
                            startAngle: subCursor,
                            endAngle: childEnd,
                            palette: arcPalette
                        )
                    )
                    subCursor = childEnd
                }
            }
            cursor = end
        }
        return result
    }

    private func hitTestSlice(
        at point: CGPoint,
        center: CGPoint,
        innerHoleRadius: CGFloat,
        ring1Outer: CGFloat,
        ring2Outer: CGFloat,
        slices: [LensSlice]
    ) -> LensSlice? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let radius = CGFloat(Foundation.hypot(Double(dx), Double(dy)))
        let targetDepth: Int
        if radius >= innerHoleRadius && radius <= ring1Outer {
            targetDepth = 0
        } else if radius > ring1Outer && radius <= ring2Outer {
            targetDepth = 1
        } else {
            return nil
        }

        var angle = Foundation.atan2(Double(dy), Double(dx))
        if angle < -Double.pi / 2 {
            angle += Double.pi * 2.0
        }
        return slices.first { slice in
            slice.depth == targetDepth && angle >= slice.startAngle && angle <= slice.endAngle
        }
    }
}

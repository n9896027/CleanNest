import AppKit
import CleanNestCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(LiveSurfaceGate.self) private var injectedGate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var injectedSurfaceState: SurfaceInteractionState?

    @State private var fallbackGate: LiveSurfaceGate = LiveSurfaceGate()
    @State private var fallbackSurfaceState: SurfaceInteractionState = SurfaceInteractionState()
    @State private var showingFeatureSearch: Bool = RootView.snapshotPaletteRequested
    private static let snapshotPaletteRequested: Bool = ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_PALETTE"] == "1"
    @State private var routeHistory = RouteNavigationHistory(
        initial: NavigationRouteResolver.resolve(legacySurface: .overview)
    )
    @State private var isApplyingHistoryRoute = false
    @State private var shockwaveActive = false
    @State private var shockwaveStartDate: Date?
    @State private var shockwaveOriginNorm = CGPoint(x: 0.5, y: 0.5)
    @State private var shockwaveOutgoingSkin: CNVisualSkin = .aurora
    @State private var shockwaveTargetSkin: CNVisualSkin = .aurora
    @State private var shockwaveTask: Task<Void, Never>?

    private static let shockwaveDuration: TimeInterval = 0.65

    var syntheticTime: Double? = nil

    private var activeGate: LiveSurfaceGate {
        injectedGate ?? fallbackGate
    }

    private var activeSurfaceState: SurfaceInteractionState {
        injectedSurfaceState ?? fallbackSurfaceState
    }

    private var activeSelection: SidebarItem {
        store.selection ?? .overview
    }

    private var activeWorkspace: PrimaryWorkspace {
        activeSelection.workspace
    }

    var body: some View {
        let gate = activeGate
        let prototype = activeSurfaceState
        let activeSkin = store.effectiveVisualSkin

        let stage = rootStageContent(activeSkin: activeSkin, prototype: prototype)
        let configured = applyEnvironmentModifiers(
            to: stage,
            activeSkin: activeSkin,
            gate: gate,
            prototype: prototype
        )
        let observed = applyStateObservationModifiers(
            to: configured,
            activeSkin: activeSkin,
            gate: gate,
            prototype: prototype
        )
        return applyPresentationModifiers(
            to: observed,
            activeSkin: activeSkin,
            gate: gate,
            prototype: prototype
        )
    }

    private func rootStageContent(
        activeSkin: CNVisualSkin,
        prototype: SurfaceInteractionState
    ) -> some View {
        let syntheticProgress = prototype.syntheticShockwaveProgress
        let isShockwaveRunning = (syntheticProgress != nil) || shockwaveActive
        let resolvedOrigin = prototype.syntheticShockwaveOrigin ?? shockwaveOriginNorm
        let resolvedTarget = prototype.syntheticShockwaveTargetSkin ?? (isShockwaveRunning ? shockwaveTargetSkin : activeSkin)

        return Group {
            if let fixedProgress = syntheticProgress {
                shockwaveMorphStage(
                    targetSkin: resolvedTarget,
                    progress: fixedProgress,
                    originNorm: resolvedOrigin,
                    prototype: prototype
                )
            } else if shockwaveActive, let start = shockwaveStartDate {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !shockwaveActive)) { timeline in
                    let raw = timeline.date.timeIntervalSince(start) / Self.shockwaveDuration
                    let clamped = min(1.0, max(0.0, raw))
                    shockwaveMorphStage(
                        targetSkin: resolvedTarget,
                        progress: clamped,
                        originNorm: resolvedOrigin,
                        prototype: prototype
                    )
                }
            } else {
                singleSkinStage(skin: activeSkin, prototype: prototype)
            }
        }
    }

    private func singleSkinStage(
        skin: CNVisualSkin,
        prototype: SurfaceInteractionState
    ) -> some View {
        ZStack {
            // L0 Scene Backdrop (classic flat high-contrast canvas vs Cosmic Sovereign 20K GPU / Aurora Hypernova)
            SceneBackdrop(
                cursorPoint: nil,
                thermalLoad: store.auroraThermalLoad,
                scanBoost: (store.cleanupScanIsActive || store.phase.isBusy || prototype.syntheticSonarPulseProgress != nil) ? 1.0 : 0.0
            )

            if store.snapshotHostsMenuBarPopover {
                MenuBarPopoverSnapshotHost()
                    .frame(width: 400, height: 736)
            } else if !prototype.syntheticStageOnly {
                mainStage(activeSkin: skin, prototype: prototype)
            }
        }
        .background {
            GeometryReader { geo in
                let sz = geo.size
                Color.clear
                    .onAppear {
                        prototype.recordedAnchors["window.size"] = CGPoint(x: sz.width, y: sz.height)
                        prototype.isOverviewActive = (activeSelection == .overview)
                    }
                    .onChange(of: sz) { _, newSize in
                        prototype.recordedAnchors["window.size"] = CGPoint(x: newSize.width, y: newSize.height)
                    }
            }
        }
        .environment(\.cnVisualSkin, skin)
    }

    /// 0.65s Shockwave Portal Skin Morph:
    /// Renders outgoing skin outside the expanding radial ring and incoming skin inside,
    /// driven by GPU `[[stitchable]] shockwavePortal` refraction + quad-spectral wavefront ring.
    private func shockwaveMorphStage(
        targetSkin: CNVisualSkin,
        progress: Double,
        originNorm: CGPoint,
        prototype: SurfaceInteractionState
    ) -> some View {
        let outgoingSkin: CNVisualSkin = (shockwaveOutgoingSkin != targetSkin)
            ? shockwaveOutgoingSkin
            : ((targetSkin == .classic) ? .aurora : .classic)
        let eased = 1.0 - Foundation.pow(1.0 - min(1.0, max(0.0, progress)), 2.2)

        return GeometryReader { geo in
            let sz = geo.size
            let cx = sz.width * originNorm.x
            let cy = sz.height * originNorm.y
            let maxDX = max(cx, sz.width - cx)
            let maxDY = max(cy, sz.height - cy)
            let maxR = CGFloat(Foundation.hypot(Double(maxDX), Double(maxDY))) + 24
            let currentR = maxR * CGFloat(eased)

            ZStack {
                // Outgoing skin visible outside the expanding shockwave radius
                singleSkinStage(skin: outgoingSkin, prototype: prototype)

                // Incoming skin revealed seamlessly inside the shockwave portal
                singleSkinStage(skin: targetSkin, prototype: prototype)
                    .mask {
                        Circle()
                            .frame(width: max(2, currentR * 2), height: max(2, currentR * 2))
                            .position(x: cx, y: cy)
                    }

                // Crisp quad-spectral optical plasma wavefront crest + chromatic dispersion arcs
                // (never wraps NSViewRepresentable CAMetalLayer in SwiftUI .layerEffect to avoid
                // system forbidden-placeholder fallback).
                ShockwaveWavefrontRing(
                    center: CGPoint(x: cx, y: cy),
                    radius: currentR,
                    progress: progress,
                    isDark: colorScheme == .dark,
                    toAurora: targetSkin == .aurora
                )
                .allowsHitTesting(false)
            }
        }
    }

    private func mainStage(
        activeSkin: CNVisualSkin,
        prototype: SurfaceInteractionState
    ) -> some View {
        // Full-bleed spacious stage: physical top chrome bar (54pt) strictly above content stage
        // so real macOS .titled + .fullSizeContentView windows never clip sub-tabs or headers.
        VStack(spacing: 0) {
            topChromeBar(skin: activeSkin)
            if !store.actionablePendingAgentPlans.isEmpty {
                AgentPendingPlanBanner()
            }
            if store.isShowingCosmicTryOnBanner {
                cosmicTryOnBanner
            } else if store.showingUpgradeClassicDefaultNotice && !store.proLicenseOverview.isProUnlocked {
                upgradeClassicDefaultNoticeBanner
            }
            WorkspaceDetailContainerView(activeItem: activeSelection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            bottomNavigationBackdrop(skin: activeSkin)
        }
        .overlay(alignment: .bottom) {
            FloatingPillNav(
                activeWorkspace: activeWorkspace,
                onSelect: { workspace in
                    store.selectWorkspace(workspace)
                }
            )
            .padding(.bottom, 16)
        }
        .overlay(alignment: .bottomTrailing) {
            ToastStack()
                .padding(.trailing, 20)
                .padding(.bottom, 102) // >= 34pt vertical & >= 59pt horizontal clearance from FloatingPillNav
        }
        .overlay {
            // Synthetic pointer overlay during offscreen 60fps demo recording only.
            if let cursor = prototype.syntheticCursorPoint {
                SyntheticPointerIndicator(pressed: prototype.syntheticCursorPressed)
                    .position(cursor)
                    .allowsHitTesting(false)
            }
        }
    }

    private func bottomNavigationBackdrop(skin: CNVisualSkin) -> some View {
        // Subtle bottom anchor behind FloatingPillNav only; never dims content above the pill.
        let base = CNSurfaceTokens.resolvedSceneBase(for: colorScheme, skin: skin)
        // Cosmic content pages (settings, cleanup …): a taller warm-obsidian fade dims the stray lower
        // accretion-disk arc behind dense content, while the overview keeps its full cinematic stage.
        let isCosmicContentPage = skin == .cosmic && activeSelection != .overview
        let cosmicStops: [Gradient.Stop] = [
            Gradient.Stop(color: CNSurfaceTokens.cosmicObsidianGlass.opacity(0.0), location: 0.0),
            Gradient.Stop(color: CNSurfaceTokens.cosmicObsidianGlass.opacity(0.62), location: 0.45),
            Gradient.Stop(color: base.opacity(0.92), location: 1.0)
        ]
        let midOpacity: Double = skin == .classic ? 0.78 : 0.55
        let endOpacity: Double = skin == .classic ? 0.96 : 0.88
        let standardStops: [Gradient.Stop] = [
            Gradient.Stop(color: base.opacity(0.0), location: 0.0),
            Gradient.Stop(color: base.opacity(midOpacity), location: 0.5),
            Gradient.Stop(color: base.opacity(endOpacity), location: 1.0)
        ]
        return LinearGradient(
            stops: isCosmicContentPage ? cosmicStops : standardStops,
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: isCosmicContentPage ? 220 : 68)
        .allowsHitTesting(false)
    }

    private func applyEnvironmentModifiers<Content: View>(
        to content: Content,
        activeSkin: CNVisualSkin,
        gate: LiveSurfaceGate,
        prototype: SurfaceInteractionState
    ) -> some View {
        let tintColor: Color = {
            switch activeSkin {
            case .classic: return CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
            case .aurora: return CNSurfaceTokens.accent(for: colorScheme)
            case .cosmic: return CNSurfaceTokens.cosmicAmberGold
            }
        }()
        return content
            .coordinateSpace(name: "cn.window")
            .environment(\.cnVisualSkin, activeSkin)
            .environment(\.cnAuroraMotionTier, store.auroraMotionTier)
            .environment(\.cnKunpengRoamMode, store.kunpengRoamMode)
            .environment(gate)
            .environment(prototype)
            .monospacedDigit()
            .tint(tintColor)
            // Cosmic Sovereign is an OLED deep-space scene: its chrome always renders in dark appearance.
            .preferredColorScheme(activeSkin == .cosmic ? .dark : store.appearancePreference.preferredColorScheme)
            .background(CNWindowChromeConfigurator(
                appearanceOverride: activeSkin == .cosmic ? NSAppearance(named: .darkAqua) : store.appearancePreference.nsAppearance
            ))
            .background { workspaceKeyboardShortcuts }
    }

    private func applyStateObservationModifiers<Content: View>(
        to content: Content,
        activeSkin: CNVisualSkin,
        gate: LiveSurfaceGate,
        prototype: SurfaceInteractionState
    ) -> some View {
        let withPrimary = content
            .onAppear {
                handleOnAppear(activeSkin: activeSkin, gate: gate)
            }
            .onChange(of: activeSkin) { oldSkin, nextSkin in
                handleVisualSkinMorph(from: oldSkin, to: nextSkin, gate: gate, prototype: prototype)
            }
            .onChange(of: store.auroraMotionTier) { _, nextTier in
                gate.auroraMotionTier = nextTier
            }
            .onChange(of: store.selection) { _, value in
                handleSelectionChange(value)
            }
            .onChange(of: store.selectedSettingsSection) { _, _ in
                handleSectionRouteChange(expected: .settings)
            }
            .onDisappear {
                shockwaveTask?.cancel()
                shockwaveTask = nil
                shockwaveActive = false
            }
        return withPrimary
            .onChange(of: store.selectedProSection) { _, _ in
                handleSectionRouteChange(expected: .proCockpit)
            }
            .onChange(of: store.agentWorkspaceState.selectedProvider) { _, _ in
                handleSectionRouteChange(expected: .agentWorkspace)
            }
            .onChange(of: historySyncSignature) { _, _ in
                syncCurrentHistoryFrame()
            }
            .onChange(of: store.phase) { _, newPhase in
                handlePhaseChange(newPhase, prototype: prototype)
            }
    }

    private func handleOnAppear(activeSkin: CNVisualSkin, gate: LiveSurfaceGate) {
        gate.auroraMotionTier = store.auroraMotionTier
        gate.setClassicSkinStatic(activeSkin == .classic)
        let initial = activeSelection
        store.recordWorkspaceSubItem(initial)
        routeHistory.visit(currentRoute(for: initial))
    }

    private func handleVisualSkinMorph(
        from oldSkin: CNVisualSkin,
        to nextSkin: CNVisualSkin,
        gate: LiveSurfaceGate,
        prototype: SurfaceInteractionState
    ) {
        guard oldSkin != nextSkin else {
            gate.setClassicSkinStatic(nextSkin == .classic)
            return
        }
        let reduceMotion = (prototype.syntheticReduceMotion ?? false) || gate.reduceMotionActive
        // Respect Reduce Motion & headless/benchmark immediate transitions (0.00 FPS Classic return).
        if reduceMotion || CleanNestLaunchContext.isSurfaceBenchmarkRun {
            shockwaveTask?.cancel()
            shockwaveTask = nil
            shockwaveActive = false
            gate.setClassicSkinStatic(nextSkin == .classic)
            return
        }

        shockwaveTask?.cancel()
        shockwaveOutgoingSkin = oldSkin
        shockwaveTargetSkin = nextSkin
        shockwaveOriginNorm = CGPoint(x: 0.5, y: 0.5)
        shockwaveStartDate = Date()
        shockwaveActive = true

        if nextSkin != .classic {
            gate.setClassicSkinStatic(false)
            if nextSkin == .cosmic {
                prototype.liveWarpStart = Date()
            }
        }

        shockwaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(Self.shockwaveDuration * 1000)))
            guard !Task.isCancelled else { return }
            shockwaveActive = false
            shockwaveStartDate = nil
            prototype.liveWarpStart = nil
            // Immediately tear down all shaders and lock gate frozen when morph lands on Classic.
            gate.setClassicSkinStatic(nextSkin == .classic)
        }
    }

    private func handleSelectionChange(_ value: SidebarItem?) {
        let next = value ?? .overview
        let wasOverview = activeSurfaceState.isOverviewActive
        let isNowOverview = (next == .overview)
        activeSurfaceState.isOverviewActive = isNowOverview
        if store.effectiveVisualSkin == .aurora,
           store.auroraMotionTier == .cosmicSovereign,
           activeGate.isLive,
           !activeGate.reduceMotionActive,
           !CleanNestLaunchContext.isSurfaceBenchmarkRun,
           wasOverview != isNowOverview {
            activeSurfaceState.liveWarpStart = Date()
        }
        store.recordWorkspaceSubItem(next)
        guard !isApplyingHistoryRoute else { return }
        routeHistory.visit(currentRoute(for: next))
    }

    private func handleSectionRouteChange(expected: SidebarItem) {
        guard !isApplyingHistoryRoute, activeSelection == expected else { return }
        routeHistory.visit(currentRoute(for: expected))
    }

    private func applyPresentationModifiers<Content: View>(
        to content: Content,
        activeSkin: CNVisualSkin,
        gate: LiveSurfaceGate,
        prototype: SurfaceInteractionState
    ) -> some View {
        content
            .sheet(isPresented: $showingFeatureSearch) {
                FeatureSearchView()
                    .environmentObject(store)
                    .environment(\.cnVisualSkin, activeSkin)
                    .environment(gate)
                    .environment(prototype)
                    .cnModalAppearance(store.appearancePreference)
            }
            .sheet(isPresented: $store.showingTechnicalDetail) {
                TechnicalDetailSheet(detail: store.lastTechnicalDetail)
                    .environment(\.cnVisualSkin, activeSkin)
                    .environment(gate)
                    .environment(prototype)
                    .cnModalAppearance(store.appearancePreference)
            }
            .sheet(item: Binding(
                get: { store.activeAgentApprovalPlan },
                set: { nextPlan in
                    if let current = store.activeAgentApprovalPlan, nextPlan == nil {
                        store.deferAgentApprovalSheet(planID: current.id)
                    } else {
                        store.activeAgentApprovalPlanID = nextPlan?.id
                    }
                }
            )) { plan in
                AgentOptimizationApprovalSheet(plan: plan)
                    .environmentObject(store)
                    .environment(\.cnVisualSkin, activeSkin)
                    .environment(gate)
                    .environment(prototype)
                    .cnModalAppearance(store.appearancePreference)
            }
            .task(id: activeSelection) {
                await store.activatePage(activeSelection)
            }
    }

    private func handlePhaseChange(_ newPhase: OperationPhase, prototype: SurfaceInteractionState) {
        switch newPhase {
        case .success(let message):
            prototype.toastCenter.push(
                title: CNL10n.string("操作已完成"),
                detail: message,
                tone: .success
            )
        case .warning(let message):
            prototype.toastCenter.push(
                title: CNL10n.string("需要注意"),
                detail: message,
                tone: .warning
            )
        case .failed(let message):
            prototype.toastCenter.push(
                title: CNL10n.string("未能完成"),
                detail: message,
                tone: .danger
            )
        default:
            break
        }
    }

    // MARK: - Unified Physical Top Chrome Bar (Zero Overlap Contract)

    private func topChromeBar(skin: CNVisualSkin) -> some View {
        ZStack {
            HStack(spacing: 12) {
                topLeftChromeBar
                    .padding(.leading, 78)
                Spacer(minLength: 12)
                topRightChromeControls
                    .padding(.trailing, 18)
            }
            ActivityIsland(syntheticTime: syntheticTime)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .background {
            if skin == .classic {
                CNSurfaceTokens.classicSurfaceFill(level: .l1Stage, scheme: colorScheme)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(CNSurfaceTokens.classicBorder(level: .l1Stage, scheme: colorScheme))
                            .frame(height: 1)
                    }
                    .allowsHitTesting(false)
            } else if skin == .cosmic {
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.76),
                        Color.black.opacity(0.32),
                        Color.black.opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            } else {
                LinearGradient(
                    colors: [
                        CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0.92),
                        CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0.68),
                        CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
        }
    }

    /// Single-line 32pt non-modal preview banner directly below `topChromeBar` when unlicensed users try Pro `.cosmic`.
    private var cosmicTryOnBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CNSurfaceTokens.cosmicAmberGold)
            Text(CNL10n.string("正在免费试穿 Pro「星海鲲鹏」电影底片操控台 · 原 v20 极光与经典皮肤永久免费"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(CNSurfaceTokens.cosmicPrimaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
            Spacer(minLength: 8)
            Button(CNL10n.string("解锁 Pro")) {
                store.proActivationPromptHint = CNL10n.string("激活离线 CN1 许可即可永久启用「星海鲲鹏」电影底片操控台与全部 Pro 能力。")
                store.proActivationFocusRequestID = UUID()
                store.openProCockpit(section: .turboAndTelemetry)
            }
            .cnPrimaryAuroraButton(size: .mini)

            Button(CNL10n.string("退出试穿")) {
                store.exitCosmicPreview()
            }
            .cnSecondaryGlassButton(size: .mini)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .background(CNSurfaceTokens.cosmicObsidianGlass.opacity(0.92))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            CNSurfaceTokens.cosmicCopperGlow.opacity(0.32),
                            CNSurfaceTokens.cosmicAmberGold.opacity(0.58),
                            CNSurfaceTokens.cosmicChampagne.opacity(0.45),
                            CNSurfaceTokens.cosmicCopperGlow.opacity(0.28)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.8)
        }
    }

    /// Optional non-modal banner inviting free users to preview the flagship Pro Cosmic Sovereign console.
    private var upgradeClassicDefaultNoticeBanner: some View {
        let isDark = (colorScheme == .dark)
        return HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(CNSurfaceTokens.auroraIce(for: colorScheme))
            Text(CNL10n.string("v20 极光与 18.1 经典均已永久免费直享；全新 Pro 旗舰「星海鲲鹏」电影底片操控台现已开放免费试穿。"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.84)
            Spacer(minLength: 8)
            Button(CNL10n.string("免费试穿星海鲲鹏")) {
                store.startCosmicPreview()
            }
            .cnPrimaryAuroraButton(size: .mini)

            Button(CNL10n.string("知道了")) {
                store.dismissUpgradeClassicDefaultNotice()
            }
            .cnSecondaryGlassButton(size: .mini)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .background(
            isDark
                ? Color(red: 0.090, green: 0.106, blue: 0.145)
                : Color(red: 0.953, green: 0.949, blue: 0.933)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CNSurfaceTokens.classicBorder(level: .l1Stage, scheme: colorScheme))
                .frame(height: 1)
        }
    }

    private var topLeftChromeBar: some View {
        HStack(spacing: 8) {
            CNNestMark(size: 20, castsShadow: false)
            Text("CleanNest")
                .font(.system(size: 13, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
        }
        .opacity(0.85)
    }

    private var topRightChromeControls: some View {
        HStack(spacing: 8) {
            topThreeTierSkinSwitcher

            Button {
                showingFeatureSearch = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .semibold))
                    Text("⌘K")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .cnGlassCapsule(.l2Floating, showsShadow: false)
            }
            .buttonStyle(.plain)
            .help(CNL10n.string("命令面板与快速跳转（⌘K）"))
            .accessibilityLabel(CNL10n.string("查找功能"))

            Button {
                let next: AppAppearancePreference = (colorScheme == .dark) ? .light : .dark
                store.setAppearancePreference(next)
            } label: {
                Image(systemName: colorScheme == .dark ? "sun.max" : "moon")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    .frame(width: 28, height: 26)
                    .cnGlassCapsule(.l2Floating, showsShadow: false)
            }
            .buttonStyle(.plain)
            .help(CNL10n.string("切换暗色 / 亮色瓷感磨砂主题"))
            .accessibilityLabel(CNL10n.string("切换外观"))
        }
    }

    private var topThreeTierSkinSwitcher: some View {
        let active = store.effectiveVisualSkin
        let isDark = (colorScheme == .dark)
        return HStack(spacing: 2) {
            ForEach(CNVisualSkin.allCases) { skin in
                let selected = (active == skin)
                Button {
                    store.selectVisualSkin(skin)
                } label: {
                    HStack(spacing: 3) {
                        if skin == .cosmic {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        Text(CNL10n.string(skin.shortSwitcherKey))
                            .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(
                        selected
                            ? (isDark ? Color.white : Color(red: 0.05, green: 0.10, blue: 0.20))
                            : CNSurfaceTokens.secondaryInk(for: colorScheme)
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background {
                        if selected {
                            if skin == .cosmic {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                CNSurfaceTokens.cosmicCopperGlow.opacity(0.36),
                                                CNSurfaceTokens.cosmicAmberGold.opacity(0.30),
                                                CNSurfaceTokens.cosmicChampagne.opacity(0.22)
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(CNSurfaceTokens.cosmicAmberGold.opacity(0.60), lineWidth: 0.7)
                                    )
                            } else {
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(isDark ? 0.14 : 0.90),
                                            Color.white.opacity(isDark ? 0.10 : 0.80)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .cnGlassCapsule(.l2Floating, showsShadow: false)
    }

    // MARK: - Zero-Animation Keyboard Shortcuts (⌘1–6, ⌘,, ⌘[, ⌘])

    private var workspaceKeyboardShortcuts: some View {
        ZStack {
            Button(CNL10n.string("总览")) {
                staticUpdate { store.selectKeyboardShortcut(.command1) }
            }
            .keyboardShortcut("1", modifiers: .command)

            Button(CNL10n.string("运行")) {
                staticUpdate { store.selectKeyboardShortcut(.command2) }
            }
            .keyboardShortcut("2", modifiers: .command)

            Button(CNL10n.string("空间")) {
                staticUpdate { store.selectKeyboardShortcut(.command3) }
            }
            .keyboardShortcut("3", modifiers: .command)

            Button(CNL10n.string("系统")) {
                staticUpdate { store.selectKeyboardShortcut(.command4) }
            }
            .keyboardShortcut("4", modifiers: .command)

            Button(CNL10n.string("记录与恢复")) {
                staticUpdate { store.selectKeyboardShortcut(.command5) }
            }
            .keyboardShortcut("5", modifiers: .command)

            Button(CNL10n.string("Pro 工作台")) {
                staticUpdate { store.selectKeyboardShortcut(.command6) }
            }
            .keyboardShortcut("6", modifiers: .command)

            Button(PrimaryWorkspace.settings.displayName) {
                staticUpdate { store.selectKeyboardShortcut(.commandComma) }
            }
            .keyboardShortcut(",", modifiers: .command)

            Button("查找功能") {
                showingFeatureSearch = true
            }
            .keyboardShortcut("k", modifiers: .command)

            Button("返回") {
                if let route = routeHistory.back() {
                    staticUpdate { applyHistoryRoute(route) }
                }
            }
            .disabled(!routeHistory.canGoBack)
            .keyboardShortcut("[", modifiers: .command)

            Button("前进") {
                if let route = routeHistory.forward() {
                    staticUpdate { applyHistoryRoute(route) }
                }
            }
            .disabled(!routeHistory.canGoForward)
            .keyboardShortcut("]", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }

    private var historySyncSignature: String {
        [
            store.developerToolsMode.rawValue,
            store.diskShowsSystemData ? "1" : "0",
            store.cleanupSpaceMode.rawValue,
            store.cleanupFilterColdCachesOnly ? "1" : "0",
            store.processesAndPortsMode.rawValue,
            store.localPortRadarFilter.rawValue,
            store.portRadarSearchQuery,
            store.selectedPortRadarEntryID ?? ""
        ].joined(separator: "|")
    }

    private func syncCurrentHistoryFrame() {
        guard !isApplyingHistoryRoute else { return }
        routeHistory.updateCurrent(currentRoute(for: activeSelection))
    }

    private func currentRoute(for item: SidebarItem) -> NavigationRoute {
        switch item {
        case .settings:
            return NavigationRouteResolver.resolve(legacySettingsSection: store.selectedSettingsSection, origin: .sidebar)
        case .proCockpit:
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(store.selectedProSection.workbenchSegment),
                origin: .sidebar
            )
        case .agentWorkspace:
            let focus = store.agentWorkspaceState.selectedProvider.map { NavigationFocusTarget.agentProvider($0) }
            return NavigationRoute(destination: .aiAssistants, focus: focus, origin: .sidebar)
        case .containersAndSimulators:
            return NavigationRoute(
                destination: .developerTools,
                segment: .developerTools(store.developerToolsMode),
                origin: .sidebar
            )
        case .runtimeProcesses, .portRadar:
            let query = store.portRadarSearchQuery
            var filters: [String: String] = ["filter": store.localPortRadarFilter.rawValue]
            if !query.isEmpty { filters["query"] = query }
            if let selectedPortID = store.selectedPortRadarEntryID {
                filters["selectedPortID"] = selectedPortID
            }
            return NavigationRoute(
                destination: .processesAndPorts,
                segment: .processesAndPorts(store.processesAndPortsMode),
                focus: query.isEmpty ? nil : .portQuery(query),
                filterContext: filters,
                origin: .sidebar
            )
        case .models:
            let query = store.requestedLocalModelSearchQuery ?? ""
            return NavigationRoute(
                destination: .localModels,
                focus: query.isEmpty ? nil : .localModel(id: nil, query: query),
                filterContext: query.isEmpty ? [:] : ["query": query],
                origin: .sidebar
            )
        case .analyze:
            let query = store.requestedSystemDataQuery ?? ""
            let isSystemData = store.diskShowsSystemData || store.requestedShowSystemDataSheet
            return NavigationRoute(
                destination: .diskBrowser,
                segment: isSystemData ? .disk(.systemData) : .disk(.folders),
                focus: query.isEmpty ? nil : .systemData(locationID: nil, query: query),
                filterContext: query.isEmpty ? [:] : ["query": query],
                origin: .sidebar
            )
        case .cleanup, .spaceAdvisor, .evolution:
            let focus = store.snapshotFocusedCleanupKind.map { NavigationFocusTarget.cleanupKind($0.rawValue) }
            return NavigationRoute(
                destination: .cleanupSpace,
                segment: .cleanup(store.cleanupSpaceMode),
                focus: focus,
                filterContext: ["coldCachesOnly": store.cleanupFilterColdCachesOnly ? "true" : "false"],
                origin: .sidebar
            )
        default:
            return item.targetRoute
        }
    }

    static func resolvedSidebarItem(for route: NavigationRoute) -> SidebarItem {
        SidebarItem(surface: NavigationRouteResolver.legacySurface(for: route))
    }

    static func shouldSuppressAutomaticScan(
        for route: NavigationRoute,
        currentSelection: SidebarItem
    ) -> Bool {
        guard route.origin == .history, !route.triggersAutomaticScan else { return false }
        return resolvedSidebarItem(for: route) != currentSelection
    }

    private func applyHistoryRoute(_ route: NavigationRoute) {
        isApplyingHistoryRoute = true
        defer {
            DispatchQueue.main.async {
                isApplyingHistoryRoute = false
            }
        }
        if Self.shouldSuppressAutomaticScan(for: route, currentSelection: activeSelection) {
            store.suppressNextAutomaticScanForHistory = true
        }
        if let legacySettings = route.legacySettingsSectionHint, legacySettings != .thermal {
            store.selectedSettingsSection = legacySettings
        } else if case .settings(let targetSection) = route.segment {
            store.selectedSettingsSection = targetSection.legacySettingsSection
        }
        switch route.segment {
        case .pro(let proSegment):
            store.selectedProSection = ProCockpitSection(workbenchSegment: proSegment)
        case .developerTools(let devSegment):
            store.developerToolsMode = devSegment
        case .disk(let diskSegment):
            store.diskShowsSystemData = (diskSegment == .systemData)
        case .cleanup(let cleanupSegment):
            store.cleanupSpaceMode = cleanupSegment
        case .processesAndPorts(let runtimeSegment):
            store.processesAndPortsMode = runtimeSegment
        default:
            break
        }
        switch route.focus {
        case .agentProvider(let provider):
            store.agentWorkspaceState.selectedProvider = provider
        case .portQuery(let query):
            store.portRadarSearchQuery = query
        case .localModel(_, let query):
            store.requestedLocalModelSearchQuery = query
        case .systemData(_, let query):
            store.requestedSystemDataQuery = query
            store.diskShowsSystemData = true
        case .cleanupKind(let raw):
            store.snapshotFocusedCleanupKind = CleanupKind(rawValue: raw)
        case .scrollAnchor(let anchor):
            store.requestedSnapshotScrollTarget = anchor
        default:
            if route.destination == .processesAndPorts {
                store.portRadarSearchQuery = route.filterContext["query"] ?? ""
            }
        }
        if let cold = route.filterContext["coldCachesOnly"] {
            store.cleanupFilterColdCachesOnly = (cold == "true")
        }
        if let portFilterRaw = route.filterContext["filter"],
           let parsedPortFilter = LocalPortRadarFilter(rawValue: portFilterRaw) {
            store.localPortRadarFilter = parsedPortFilter
        }
        if route.destination == .processesAndPorts {
            store.selectedPortRadarEntryID = route.filterContext["selectedPortID"]
        }
        store.selection = Self.resolvedSidebarItem(for: route)
    }
}

/// Crisp synthetic macOS-style pointer rendered inside offscreen 60fps demo captures
/// so scripted hover/click/press interactions are visually unmistakable without touching real hardware input.
private struct SyntheticPointerIndicator: View {
    let pressed: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if pressed {
                Circle()
                    .stroke(Color(red: 0.490, green: 0.827, blue: 0.988).cosmicWarm(Color(red: 0.988, green: 0.746, blue: 0.534)).opacity(0.50), lineWidth: 1.2)
                    .frame(width: 14, height: 14)
                    .offset(x: -6, y: -6)
            }
            Image(systemName: "cursorarrow")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.white)
                .shadow(color: Color.black.opacity(0.75), radius: 3, x: 0, y: 1.5)
                .scaleEffect(pressed ? 0.90 : 1.0)
                .offset(x: -3, y: -2)
        }
    }
}

struct TechnicalDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("诊断详情").font(.title3.weight(.semibold))
                    Text("这些信息只来自本机，可复制后用于排查问题。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .cnGlassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }

            ScrollView {
                Text(detail.isEmpty ? "没有额外诊断信息。" : detail)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .cnOpticalInnerBlock(cornerRadius: CNSurfaceTokens.innerBlockRadius)

            HStack {
                Spacer()
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(detail, forType: .string)
                }
                .cnSecondaryGlassButton(size: .regular)
            }
        }
        .padding(22)
        .monospacedDigit()
        .background(CNTheme.stage)
        .frame(width: 620, height: 420)
    }
}

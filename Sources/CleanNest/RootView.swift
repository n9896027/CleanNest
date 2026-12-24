import AppKit
import CleanNestCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(LiveSurfaceGate.self) private var injectedGate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var injectedSurfaceState: SurfaceInteractionState?

    @State private var fallbackGate = LiveSurfaceGate()
    @State private var fallbackSurfaceState = SurfaceInteractionState()
    @State private var showingFeatureSearch = (ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_PALETTE"] == "1")
    @State private var routeHistory = RouteNavigationHistory(
        initial: NavigationRouteResolver.resolve(legacySurface: .overview)
    )
    @State private var isApplyingHistoryRoute = false
    @State private var windowCursorPoint: CGPoint?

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

        ZStack {
            // L0 Scene Backdrop (dark #07080C / light porcelain #F4F2ED + 18pt dot matrix + cursor lift)
            SceneBackdrop(cursorPoint: windowCursorPoint)

            if store.snapshotHostsMenuBarPopover {
                MenuBarPopoverSnapshotHost()
                    .frame(width: 400, height: 648)
            } else {
                // Full-bleed spacious stage: physical top chrome bar (54pt) strictly above content stage
                // so real macOS .titled + .fullSizeContentView windows never clip sub-tabs or headers.
                VStack(spacing: 0) {
                    topChromeBar
                    WorkspaceDetailContainerView(activeItem: activeSelection)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                }
                .ignoresSafeArea(.container, edges: .top)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        // Subtle bottom anchor behind FloatingPillNav only; never dims content above the pill.
                        LinearGradient(
                            colors: [
                                CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0.0),
                                CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0.55),
                                CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0.88)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 68)
                        .allowsHitTesting(false)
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
        }
        .coordinateSpace(name: "cn.window")
        .environment(gate)
        .environment(prototype)
        .onContinuousHover(coordinateSpace: .named("cn.window")) { phase in
            guard gate.isLive, prototype.syntheticCursorPoint == nil else {
                if windowCursorPoint != nil { windowCursorPoint = nil }
                return
            }
            switch phase {
            case .active(let pt):
                windowCursorPoint = pt
            case .ended:
                windowCursorPoint = nil
            }
        }
        .monospacedDigit()
        .tint(CNSurfaceTokens.accent(for: colorScheme))
        .preferredColorScheme(store.appearancePreference.preferredColorScheme)
        .background(CNWindowChromeConfigurator(appearanceOverride: store.appearancePreference.nsAppearance))
        .background { workspaceKeyboardShortcuts }
        .onAppear {
            let initial = activeSelection
            store.recordWorkspaceSubItem(initial)
            routeHistory.visit(currentRoute(for: initial))
        }
        .onChange(of: store.selection) { _, value in
            let next = value ?? .overview
            store.recordWorkspaceSubItem(next)
            guard !isApplyingHistoryRoute else { return }
            routeHistory.visit(currentRoute(for: next))
        }
        .onChange(of: store.selectedSettingsSection) { _, _ in
            guard !isApplyingHistoryRoute, activeSelection == .settings else { return }
            routeHistory.visit(currentRoute(for: .settings))
        }
        .onChange(of: store.selectedProSection) { _, _ in
            guard !isApplyingHistoryRoute, activeSelection == .proCockpit else { return }
            routeHistory.visit(currentRoute(for: .proCockpit))
        }
        .onChange(of: store.agentWorkspaceState.selectedProvider) { _, _ in
            guard !isApplyingHistoryRoute, activeSelection == .agentWorkspace else { return }
            routeHistory.visit(currentRoute(for: .agentWorkspace))
        }
        .onChange(of: historySyncSignature) { _, _ in
            syncCurrentHistoryFrame()
        }
        .onChange(of: store.phase) { _, newPhase in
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
        .sheet(isPresented: $showingFeatureSearch) {
            FeatureSearchView()
                .environmentObject(store)
                .environment(gate)
                .environment(prototype)
                .cnModalAppearance(store.appearancePreference)
        }
        .sheet(isPresented: $store.showingTechnicalDetail) {
            TechnicalDetailSheet(detail: store.lastTechnicalDetail)
                .environment(gate)
                .environment(prototype)
                .cnModalAppearance(store.appearancePreference)
        }
        .task(id: activeSelection) {
            await store.activatePage(activeSelection)
        }
    }

    // MARK: - Unified Physical Top Chrome Bar (Zero Overlap Contract)

    private var topChromeBar: some View {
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
        .background(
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
        )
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
                    .stroke(Color(red: 0.490, green: 0.827, blue: 0.988).opacity(0.50), lineWidth: 1.2)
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

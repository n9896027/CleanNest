import AppKit
import SwiftUI
import CleanNestCore

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showingFeatureSearch = (ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_PALETTE"] == "1")
    @State private var routeHistory = RouteNavigationHistory(
        initial: NavigationRouteResolver.resolve(legacySurface: .overview)
    )
    @State private var isApplyingHistoryRoute = false

    private var activeSelection: SidebarItem {
        store.selection ?? .overview
    }

    var body: some View {
        ZStack {
            CNShellBackdrop()

            if store.snapshotHostsMenuBarPopover {
                MenuBarPopoverSnapshotHost()
                    .frame(width: 400, height: 620)
            } else {
            HStack(spacing: 0) {
                SidebarView(onOpenSearch: { showingFeatureSearch = true })
                    .frame(width: 238)

                ZStack(alignment: .bottom) {
                    AppCanvas()

                    WorkspaceDetailContainerView(activeItem: activeSelection)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    OperationBanner()
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .background {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(CNTheme.stage)
                        .shadow(
                            color: colorScheme == .dark
                                ? Color.black.opacity(0.42)
                                : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.075),
                            radius: 14,
                            y: 4
                        )
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.068) : Color.white.opacity(0.94),
                            lineWidth: colorScheme == .dark ? 0.75 : 1.0
                        )
                )
                .padding(.top, 10)
                .padding(.bottom, 10)
                .padding(.trailing, 10)
            }
            }
        }
        .monospacedDigit()
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        .tint(CNTheme.accent)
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
        .sheet(isPresented: $showingFeatureSearch) {
            FeatureSearchView()
                .environmentObject(store)
                .cnModalAppearance(store.appearancePreference)
        }
        .sheet(isPresented: $store.showingTechnicalDetail) {
            TechnicalDetailSheet(detail: store.lastTechnicalDetail)
                .cnModalAppearance(store.appearancePreference)
        }
        .sheet(isPresented: $store.showingUpdateChecker) {
            UpdateCheckView()
                .environmentObject(store)
                .cnModalAppearance(store.appearancePreference)
        }
        .task(id: activeSelection) {
            await store.activatePage(activeSelection)
        }
    }

    private var workspaceKeyboardShortcuts: some View {
        ZStack {
            Button(CNL10n.string("总览")) {
                store.selectKeyboardShortcut(.command1)
            }
            .keyboardShortcut("1", modifiers: .command)

            Button(CNL10n.string("运行")) {
                store.selectKeyboardShortcut(.command2)
            }
            .keyboardShortcut("2", modifiers: .command)

            Button(CNL10n.string("空间")) {
                store.selectKeyboardShortcut(.command3)
            }
            .keyboardShortcut("3", modifiers: .command)

            Button(CNL10n.string("系统")) {
                store.selectKeyboardShortcut(.command4)
            }
            .keyboardShortcut("4", modifiers: .command)

            Button(CNL10n.string("记录与恢复")) {
                store.selectKeyboardShortcut(.command5)
            }
            .keyboardShortcut("5", modifiers: .command)

            Button(CNL10n.string("Pro 工作台")) {
                store.selectKeyboardShortcut(.command6)
            }
            .keyboardShortcut("6", modifiers: .command)

            Button(PrimaryWorkspace.settings.displayName) {
                store.selectKeyboardShortcut(.commandComma)
            }
            .keyboardShortcut(",", modifiers: .command)
            Button("查找功能") {
                showingFeatureSearch = true
            }
            .keyboardShortcut("k", modifiers: .command)
            Button("返回") {
                if let route = routeHistory.back() {
                    applyHistoryRoute(route)
                }
            }
            .disabled(!routeHistory.canGoBack)
            .keyboardShortcut("[", modifiers: .command)
            Button("前进") {
                if let route = routeHistory.forward() {
                    applyHistoryRoute(route)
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

private struct SidebarView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredWorkspace: PrimaryWorkspace?
    let onOpenSearch: () -> Void

    private var activeWorkspace: PrimaryWorkspace {
        (store.selection ?? .overview).workspace
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.top, 38)
                .padding(.horizontal, 18)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 3.5) {
                ForEach(PrimaryWorkspace.primaryWorkspaces) { workspace in
                    workspaceRow(workspace)
                }
            }
            .padding(.horizontal, 13)

            Spacer(minLength: 16)

            sidebarHudSwitchGroove
                .padding(.horizontal, 13)
                .padding(.bottom, 10)

            sidebarBottomBar
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
        }
    }

    private var brand: some View {
        let isDark = (colorScheme == .dark)
        return HStack(spacing: 10) {
            CNNestMark(size: 30, castsShadow: false)
            Text("CleanNest")
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.25)
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            Button(action: onOpenSearch) {
                HStack(spacing: 3.5) {
                    Image(systemName: "sparkle.magnifyingglass")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isDark ? CNTheme.haloCyan : CNTheme.accent)
                    Text("⌘K")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8.5)
                .padding(.vertical, 4.5)
                .cnLiquidGlassCapsule(interactive: true)
                .overlay {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: isDark
                                    ? [CNTheme.haloCoral.opacity(0.55), CNTheme.haloCyan.opacity(0.45), CNTheme.haloCyan.opacity(0.60)]
                                    : [
                                        Color(red: 0.95, green: 0.67, blue: 0.63).opacity(0.75),
                                        Color.white,
                                        Color(red: 0.52, green: 0.81, blue: 0.90).opacity(0.75)
                                    ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                }
            }
            .buttonStyle(.plain)
            .help("命令面板与快速跳转（⌘K）")
            .accessibilityLabel(CNL10n.string("查找功能"))
        }
    }

    private func workspaceBadge(for workspace: PrimaryWorkspace) -> (text: String, tint: Color)? {
        switch workspace {
        case .runtime:
            let orphans = store.effectiveOrphanMCPCount
            if orphans > 0 {
                return ("\(orphans)", CNTheme.warning)
            }
            return nil
        case .system:
            if store.systemAlertEvents.contains(where: \.isActive) {
                return ("!", CNTheme.warning)
            }
            return nil
        case .pro:
            if store.demoMode {
                return (CNL10n.string("演示数据"), CNTheme.warning)
            }
            if store.proTurboJournal != nil || store.thermalEscortActive {
                return (CNL10n.string("运行中"), CNTheme.success)
            }
            switch store.proLicenseOverview.tier {
            case .unlicensed:
                return nil
            case .foundingPro:
                return ("PRO", CNTheme.success)
            case .teamPack:
                return ("TEAM", CNTheme.mint)
            }
        default:
            return nil
        }
    }

    private var proSidebarOpportunityHint: String {
        if store.demoMode,
           let stage = store.spaceAdvisorReport?.storageSlimming?.stage,
           stage.reclaimableBytes > 0 {
            return CNL10n.format("空间计划约 %@", CleanNestFormatting.bytes(stage.reclaimableBytes))
        }
        if store.proTurboJournal != nil {
            return CNL10n.string("会话进行中 · 可恢复应用")
        }
        if store.thermalEscortActive {
            return CNL10n.string("温控托管中 · 可一键交还")
        }
        if let plan = store.proTurboPlan, plan.estimatedTotalReclaimableBytes > 0 {
            return CNL10n.format("本机预估可腾退 %@ · 查看性能与温控预演", CleanNestFormatting.memoryBytes(plan.estimatedTotalReclaimableBytes))
        }
        if let vault = store.proModelVaultReport, vault.totalEstimatedCoWReclaimableBytes > 0 {
            return CNL10n.format("同卷可共享 %@", CleanNestFormatting.bytes(vault.totalEstimatedCoWReclaimableBytes))
        }
        if store.effectiveOrphanMCPCount > 0 {
            return CNL10n.format("仅残留进程 %d 个", store.effectiveOrphanMCPCount)
        }
        return CNL10n.string("查看可用功能")
    }

    private func workspaceRow(_ workspace: PrimaryWorkspace) -> some View {
        let isSelected = activeWorkspace == workspace
        let isHovered = hoveredWorkspace == workspace
        let badge = workspaceBadge(for: workspace)
        return Button {
            staticUpdate {
                store.selectWorkspace(workspace)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: workspace.symbol)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNTheme.accent : Color.secondary)
                    .frame(width: 20, alignment: .center)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(workspace.displayName)
                        .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                    if workspace == .pro {
                        let hintColor: Color = isSelected ? CNTheme.accent : Color.secondary
                        Text(proSidebarOpportunityHint)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(hintColor)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if let badge {
                    Text(badge.text)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(badge.tint.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 11)
            .frame(height: workspace == .pro ? 44 : 36)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .background {
            if isSelected {
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.075, green: 0.090, blue: 0.133),
                                    Color(red: 0.047, green: 0.059, blue: 0.086)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: CNTheme.haloCyan.opacity(0.14), radius: 8, x: 3, y: 2)
                        .shadow(color: Color.black.opacity(0.42), radius: 7, y: 2)
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white,
                                    Color(red: 0.980, green: 0.973, blue: 0.957)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .shadow(.inner(color: .white, radius: 1.0, x: 0, y: 1.8))
                            .shadow(.inner(color: Color(red: 0.75, green: 0.73, blue: 0.69).opacity(0.25), radius: 2.5, x: 0, y: -1.5))
                        )
                        .shadow(color: Color(red: 0.95, green: 0.68, blue: 0.64).opacity(0.14), radius: 8, x: -3, y: 1)
                        .shadow(color: Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.08), radius: 8, y: 3)
                }
            } else if isHovered {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(CNTheme.rowHover)
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [
                                    CNTheme.haloCoral.opacity(0.75),
                                    CNTheme.haloCyan.opacity(0.60),
                                    CNTheme.haloCyan.opacity(0.82)
                                ]
                                : [
                                    Color(red: 0.953, green: 0.667, blue: 0.627),
                                    Color.white,
                                    Color(red: 0.694, green: 0.765, blue: 0.941),
                                    Color(red: 0.522, green: 0.812, blue: 0.902)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: colorScheme == .dark ? 1.05 : 1.25
                    )
            }
        }
        .onHover { hovering in
            hoveredWorkspace = hovering ? workspace : (hoveredWorkspace == workspace ? nil : hoveredWorkspace)
        }
        .help(
            workspace.shortcutNumber.map { CNL10n.format("%@ · %@（⌘%d）", workspace.displayName, workspace.subtitle, $0) }
                ?? (workspace == .settings ? CNL10n.format("%@（⌘,）", workspace.displayName) : workspace.displayName)
        )
        .accessibilityLabel(workspace.displayName)
        .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
    }

    private var sidebarHudSwitchGroove: some View {
        let isDark = (colorScheme == .dark)
        return HStack(spacing: 8) {
            Text("桌面轻卡片常驻")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Toggle(
                "桌面轻卡片常驻",
                isOn: Binding(
                    get: { store.desktopWidgetsEnabled },
                    set: { store.setDesktopWidgetsEnabled($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(CNHaloToggleStyle(width: 42, height: 23))
            .accessibilityLabel(CNL10n.string("桌面轻卡片常驻"))
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 7.5)
        .background {
            let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
            if isDark {
                shape.fill(Color.white.opacity(0.025))
            } else {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.894, green: 0.878, blue: 0.847),
                            Color(red: 0.933, green: 0.918, blue: 0.894)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .shadow(.inner(color: Color(red: 0.36, green: 0.32, blue: 0.28).opacity(0.14), radius: 3, x: 0, y: 1.5))
                    .shadow(.inner(color: .white.opacity(0.90), radius: 0.8, x: 0, y: -1.0))
                )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.065) : Color.white.opacity(0.75), lineWidth: 0.7)
        )
    }

    private var sidebarBottomBar: some View {
        HStack(spacing: 4) {
            Button {
                store.selectWorkspace(.settings)
            } label: {
                HStack(spacing: 5.5) {
                    Image(systemName: activeWorkspace == .settings ? "gearshape.fill" : "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(activeWorkspace == .settings ? CNTheme.accent : .secondary)
                    Text(PrimaryWorkspace.settings.displayName)
                        .font(.system(size: 12.5, weight: activeWorkspace == .settings ? .semibold : .regular))
                        .foregroundStyle(activeWorkspace == .settings ? .primary : .secondary)
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 4)
                .fixedSize(horizontal: true, vertical: false)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PrimaryWorkspace.settings.displayName)

            Spacer(minLength: 4)

            Button {
                let next: AppAppearancePreference
                switch store.appearancePreference {
                case .light: next = .dark
                case .dark: next = .system
                case .system: next = .light
                }
                store.setAppearancePreference(next)
            } label: {
                HStack(spacing: 4.5) {
                    Image(systemName: appearanceSymbol)
                        .font(.system(size: 10.5, weight: .medium))
                    Text(CNL10n.string(store.appearancePreference.displayName))
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .help(CNL10n.string(store.appearancePreference.displayName))
            .accessibilityLabel(CNL10n.string(store.appearancePreference.displayName))

            Text(AppMetadata.shortVersion.map { "v\($0)" } ?? "dev")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var appearanceSymbol: String {
        switch store.appearancePreference {
        case .light: return "sun.max"
        case .dark: return "moon"
        case .system: return "circle.lefthalf.filled"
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
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )

            HStack {
                Spacer()
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(detail, forType: .string)
                }
                .cnGlassButton()
            }
        }
        .padding(22)
        .background(CNTheme.stage)
        .frame(width: 620, height: 420)
    }
}

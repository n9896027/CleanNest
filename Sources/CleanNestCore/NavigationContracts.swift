import Foundation

/// Target top-level workspace architecture (6 workspaces: 5 primary + bottom settings).
public enum CleanNestTargetWorkspace: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case home
    case proWorkbench
    case storage
    case runtime
    case system
    case settings

    public var id: String { rawValue }

    /// Ordered display workspaces in the sidebar (excluding bottom-pinned settings).
    public static let primaryOrdered: [CleanNestTargetWorkspace] = [
        .home,
        .proWorkbench,
        .storage,
        .runtime,
        .system
    ]

    public var displayTitleKey: String {
        switch self {
        case .home: return "首页"
        case .proWorkbench: return "Pro 工作台"
        case .storage: return "空间"
        case .runtime: return "运行"
        case .system: return "系统"
        case .settings: return "设置"
        }
    }

    public var destinations: [CleanNestRouteDestination] {
        switch self {
        case .home:
            return [.overview, .historyAndRecovery]
        case .proWorkbench:
            return [.proWorkbench]
        case .storage:
            return [.cleanupSpace, .diskBrowser, .appUninstaller, .developerTools]
        case .runtime:
            return [.processesAndPorts, .localModels, .aiAssistants]
        case .system:
            return [.systemStatus, .healthAndRepair]
        case .settings:
            return [.settings]
        }
    }

    public var defaultDestination: CleanNestRouteDestination {
        destinations.first ?? .overview
    }
}

/// Stable route destination identifiers (13 routable destinations across 6 workspaces).
/// Display titles, sidebar ordering, and keyboard shortcuts are deliberately decoupled from these IDs.
public enum CleanNestRouteDestination: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case overview
    case historyAndRecovery
    case proWorkbench
    case cleanupSpace
    case diskBrowser
    case appUninstaller
    case developerTools
    case processesAndPorts
    case localModels
    case aiAssistants
    case systemStatus
    case healthAndRepair
    case settings

    public var id: String { rawValue }

    public var workspace: CleanNestTargetWorkspace {
        switch self {
        case .overview, .historyAndRecovery:
            return .home
        case .proWorkbench:
            return .proWorkbench
        case .cleanupSpace, .diskBrowser, .appUninstaller, .developerTools:
            return .storage
        case .processesAndPorts, .localModels, .aiAssistants:
            return .runtime
        case .systemStatus, .healthAndRepair:
            return .system
        case .settings:
            return .settings
        }
    }

    public var displayTitleKey: String {
        switch self {
        case .overview: return "总览"
        case .historyAndRecovery: return "记录与恢复"
        case .proWorkbench: return "Pro 工作台"
        case .cleanupSpace: return "清理空间"
        case .diskBrowser: return "磁盘浏览"
        case .appUninstaller: return "应用卸载"
        case .developerTools: return "开发工具"
        case .processesAndPorts: return "进程与端口"
        case .localModels: return "本地模型"
        case .aiAssistants: return "AI 助手"
        case .systemStatus: return "系统状态"
        case .healthAndRepair: return "体检与修复"
        case .settings: return "设置"
        }
    }

    public var defaultSegment: NavigationRouteSegment? {
        switch self {
        case .proWorkbench:
            return .pro(.performanceAndCooling)
        case .cleanupSpace:
            return .cleanup(.allItems)
        case .diskBrowser:
            return .disk(.folders)
        case .developerTools:
            return .developerTools(.containers)
        case .processesAndPorts:
            return .processesAndPorts(.backgroundProcesses)
        case .healthAndRepair:
            return .healthAndRepair(.healthCheck)
        case .settings:
            return .settings(.generalAndUpdates)
        case .overview, .historyAndRecovery, .appUninstaller, .localModels, .aiAssistants, .systemStatus:
            return nil
        }
    }
}

/// Consolidated 6 settings sections for the target settings layout.
public enum CleanNestTargetSettingsSection: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case generalAndUpdates
    case menuBarAndDesktop
    case scanAndPrivacy
    case aiAnalysis
    case historyData
    case cliAndMCP

    public var id: String { rawValue }

    public var displayTitleKey: String {
        switch self {
        case .generalAndUpdates: return "常规与更新"
        case .menuBarAndDesktop: return "菜单栏与桌面"
        case .scanAndPrivacy: return "扫描与隐私"
        case .aiAnalysis: return "AI 分析"
        case .historyData: return "历史数据"
        case .cliAndMCP: return "命令行与 MCP"
        }
    }

    public var legacySettingsSection: CleanNestSettingsSection {
        switch self {
        case .generalAndUpdates: return .general
        case .menuBarAndDesktop: return .menuBar
        case .scanAndPrivacy: return .scanAndPrivacy
        case .aiAnalysis: return .localAI
        case .historyData: return .historyAndStorage
        case .cliAndMCP: return .advanced
        }
    }
}

public enum ProWorkbenchSegment: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case performanceAndCooling = "turbo"
    case modelStorage = "vault"
    case automation = "autopilot"
    case reportsAndTeam = "card"

    public var id: String { rawValue }

    public var displayTitleKey: String {
        switch self {
        case .performanceAndCooling: return "性能与温控"
        case .modelStorage: return "模型空间"
        case .automation: return "自动管理"
        case .reportsAndTeam: return "报告与团队"
        }
    }
}

public enum CleanupSpaceSegment: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case recommended
    case allItems
    case preferences

    public var id: String { rawValue }
}

public enum DeveloperToolsSegment: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case toolCaches
    case containers
    case simulators

    public var id: String { rawValue }
}

public enum ProcessesAndPortsSegment: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case backgroundProcesses
    case ports

    public var id: String { rawValue }
}

public enum HealthAndRepairSegment: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case healthCheck
    case repair

    public var id: String { rawValue }
}

public enum DiskBrowserScope: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case folders
    case applications
    case categories
    case largeFiles
    case systemData

    public var id: String { rawValue }
}

/// Sub-mode / segmented state carried alongside a destination.
public enum NavigationRouteSegment: Codable, Hashable, Sendable {
    case pro(ProWorkbenchSegment)
    case cleanup(CleanupSpaceSegment)
    case developerTools(DeveloperToolsSegment)
    case processesAndPorts(ProcessesAndPortsSegment)
    case healthAndRepair(HealthAndRepairSegment)
    case disk(DiskBrowserScope)
    case settings(CleanNestTargetSettingsSection)

    public var targetDestination: CleanNestRouteDestination {
        switch self {
        case .pro: return .proWorkbench
        case .cleanup: return .cleanupSpace
        case .developerTools: return .developerTools
        case .processesAndPorts: return .processesAndPorts
        case .healthAndRepair: return .healthAndRepair
        case .disk: return .diskBrowser
        case .settings: return .settings
        }
    }
}

/// Focused entity or anchor within a destination route.
public enum NavigationFocusTarget: Codable, Hashable, Sendable {
    case application(id: String)
    case localModel(id: String?, query: String)
    case agentProvider(AgentWorkspaceProvider)
    case systemData(locationID: String?, query: String)
    case ledgerRecord(id: String)
    case portQuery(String)
    case cleanupKind(String)
    case incidentEvent(id: String)
    case scrollAnchor(String)
}

/// Source of a navigation transition so callers can preserve user context and avoid accidental scans.
public enum NavigationOrigin: String, Codable, Hashable, Sendable {
    case sidebar
    case shortcut
    case commandPalette
    case history
    case deepLink
    case snapshotCapture
    case crossPageAction
    case menuBar
    case desktopCard
    case floatingHUD
}

/// Canonical keyboard shortcuts preserved across workspace layout updates.
public enum NavigationKeyboardShortcut: String, CaseIterable, Codable, Hashable, Sendable {
    case command1 = "⌘1"
    case command2 = "⌘2"
    case command3 = "⌘3"
    case command4 = "⌘4"
    case command5 = "⌘5"
    case command6 = "⌘6"
    case commandComma = "⌘,"

    public var defaultDestination: CleanNestRouteDestination {
        switch self {
        case .command1: return .overview
        case .command2: return .processesAndPorts
        case .command3: return .cleanupSpace
        case .command4: return .systemStatus
        case .command5: return .historyAndRecovery
        case .command6: return .proWorkbench
        case .commandComma: return .settings
        }
    }

    public var targetWorkspace: CleanNestTargetWorkspace {
        switch self {
        case .command1, .command5: return .home
        case .command2: return .runtime
        case .command3: return .storage
        case .command4: return .system
        case .command6: return .proWorkbench
        case .commandComma: return .settings
        }
    }
}

/// Structured, immutable route separating page identity, sub-mode, focused object,
/// active filters, navigation origin, and display title key.
public struct NavigationRoute: Codable, Hashable, Sendable {
    public let destination: CleanNestRouteDestination
    public let segment: NavigationRouteSegment?
    public let focus: NavigationFocusTarget?
    public let filterContext: [String: String]
    public let origin: NavigationOrigin
    public let displayTitleKey: String
    public let triggersAutomaticScan: Bool
    /// Preserves compatibility with legacy settings tabs (for example `.thermal` or `.about`)
    /// while routing toward the target architecture.
    public let legacySettingsSectionHint: CleanNestSettingsSection?

    public var workspace: CleanNestTargetWorkspace {
        destination.workspace
    }

    public init(
        destination: CleanNestRouteDestination,
        segment: NavigationRouteSegment? = nil,
        focus: NavigationFocusTarget? = nil,
        filterContext: [String: String] = [:],
        origin: NavigationOrigin = .sidebar,
        displayTitleKey: String? = nil,
        triggersAutomaticScan: Bool = false,
        legacySettingsSectionHint: CleanNestSettingsSection? = nil
    ) {
        self.destination = destination
        if let segment, segment.targetDestination == destination {
            self.segment = segment
        } else {
            self.segment = nil
        }
        self.focus = focus
        self.filterContext = filterContext
        self.origin = origin
        self.displayTitleKey = displayTitleKey ?? destination.displayTitleKey
        self.triggersAutomaticScan = triggersAutomaticScan
        self.legacySettingsSectionHint = legacySettingsSectionHint
    }

    /// Key used to suppress duplicate consecutive history entries while still capturing
    /// distinct sub-modes, focused objects, and filter states.
    public var historyIdentity: NavigationHistoryIdentity {
        NavigationHistoryIdentity(
            destination: destination,
            segment: segment,
            focus: focus,
            filterContext: filterContext
        )
    }

    public func asHistoryTraversal() -> NavigationRoute {
        NavigationRoute(
            destination: destination,
            segment: segment,
            focus: focus,
            filterContext: filterContext,
            origin: .history,
            displayTitleKey: displayTitleKey,
            triggersAutomaticScan: false,
            legacySettingsSectionHint: legacySettingsSectionHint
        )
    }
}

public struct NavigationHistoryIdentity: Codable, Hashable, Sendable {
    public let destination: CleanNestRouteDestination
    public let segment: NavigationRouteSegment?
    public let focus: NavigationFocusTarget?
    public let filterContext: [String: String]

    public init(
        destination: CleanNestRouteDestination,
        segment: NavigationRouteSegment?,
        focus: NavigationFocusTarget?,
        filterContext: [String: String]
    ) {
        self.destination = destination
        self.segment = segment
        self.focus = focus
        self.filterContext = filterContext
    }
}

/// Deterministic resolved output for snapshot automation and deep links,
/// providing both the canonical route and legacy surface/tab compatibility fields.
public struct ResolvedSnapshotRoute: Equatable, Sendable {
    public let route: NavigationRoute
    public let legacySurface: CleanNestSurface
    public let legacySettingsSection: CleanNestSettingsSection?
    public let proSegment: ProWorkbenchSegment?
    public let agentProvider: AgentWorkspaceProvider?
    public let showAgentNativeTools: Bool
    public let coldCachesOnly: Bool
    public let focusedCleanupKindRawValue: String?
    public let scrollTarget: String?
    public let hostsMenuBarPopover: Bool

    public init(
        route: NavigationRoute,
        legacySurface: CleanNestSurface,
        legacySettingsSection: CleanNestSettingsSection?,
        proSegment: ProWorkbenchSegment?,
        agentProvider: AgentWorkspaceProvider?,
        showAgentNativeTools: Bool,
        coldCachesOnly: Bool,
        focusedCleanupKindRawValue: String?,
        scrollTarget: String?,
        hostsMenuBarPopover: Bool
    ) {
        self.route = route
        self.legacySurface = legacySurface
        self.legacySettingsSection = legacySettingsSection
        self.proSegment = proSegment
        self.agentProvider = agentProvider
        self.showAgentNativeTools = showAgentNativeTools
        self.coldCachesOnly = coldCachesOnly
        self.focusedCleanupKindRawValue = focusedCleanupKindRawValue
        self.scrollTarget = scrollTarget
        self.hostsMenuBarPopover = hostsMenuBarPopover
    }
}

/// Lossless, deterministic compatibility mapper between legacy 18 surfaces / 8 settings sections /
/// 4 Pro sections / shortcuts / ⌘K / SnapshotCapture parameters and the target route model.
public enum NavigationRouteResolver {
    /// Resolves an explicit route against remembered per-destination segments.
    /// Invariant: an explicit segment on the requested route ALWAYS takes precedence over
    /// the last visited segment for that destination.
    public static func resolve(
        explicit route: NavigationRoute,
        rememberedSegments: [CleanNestRouteDestination: NavigationRouteSegment]
    ) -> NavigationRoute {
        if route.segment != nil {
            return route
        }
        if let remembered = rememberedSegments[route.destination],
           remembered.targetDestination == route.destination {
            return NavigationRoute(
                destination: route.destination,
                segment: remembered,
                focus: route.focus,
                filterContext: route.filterContext,
                origin: route.origin,
                displayTitleKey: route.displayTitleKey,
                triggersAutomaticScan: route.triggersAutomaticScan,
                legacySettingsSectionHint: route.legacySettingsSectionHint
            )
        }
        return NavigationRoute(
            destination: route.destination,
            segment: route.destination.defaultSegment,
            focus: route.focus,
            filterContext: route.filterContext,
            origin: route.origin,
            displayTitleKey: route.displayTitleKey,
            triggersAutomaticScan: route.triggersAutomaticScan,
            legacySettingsSectionHint: route.legacySettingsSectionHint
        )
    }

    public static func resolve(
        legacySurface surface: CleanNestSurface,
        settingsSection: CleanNestSettingsSection? = nil,
        proTabRawValue: String? = nil,
        origin: NavigationOrigin = .sidebar
    ) -> NavigationRoute {
        switch surface {
        case .overview:
            return NavigationRoute(destination: .overview, origin: origin)
        case .runtimeProcesses:
            return NavigationRoute(
                destination: .processesAndPorts,
                segment: .processesAndPorts(.backgroundProcesses),
                origin: origin
            )
        case .portRadar:
            return NavigationRoute(
                destination: .processesAndPorts,
                segment: .processesAndPorts(.ports),
                origin: origin
            )
        case .cleanup:
            return NavigationRoute(
                destination: .cleanupSpace,
                segment: .cleanup(.allItems),
                origin: origin
            )
        case .spaceAdvisor:
            return NavigationRoute(
                destination: .cleanupSpace,
                segment: .cleanup(.recommended),
                origin: origin
            )
        case .containersAndSimulators:
            return NavigationRoute(
                destination: .developerTools,
                segment: .developerTools(.containers),
                origin: origin
            )
        case .applications:
            return NavigationRoute(destination: .appUninstaller, origin: origin)
        case .disk:
            return NavigationRoute(
                destination: .diskBrowser,
                segment: .disk(.folders),
                origin: origin
            )
        case .devDoctor:
            return NavigationRoute(
                destination: .healthAndRepair,
                segment: .healthAndRepair(.healthCheck),
                origin: origin
            )
        case .systemStatus:
            return NavigationRoute(destination: .systemStatus, origin: origin)
        case .maintenance:
            return NavigationRoute(
                destination: .healthAndRepair,
                segment: .healthAndRepair(.repair),
                origin: origin
            )
        case .agentWorkspace:
            return NavigationRoute(destination: .aiAssistants, origin: origin)
        case .localModels:
            return NavigationRoute(destination: .localModels, origin: origin)
        case .learning:
            return NavigationRoute(
                destination: .cleanupSpace,
                segment: .cleanup(.preferences),
                origin: origin
            )
        case .activity:
            return NavigationRoute(destination: .historyAndRecovery, origin: origin)
        case .desktopWidgets:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.menuBarAndDesktop),
                focus: .scrollAnchor("desktop-cards"),
                origin: origin,
                legacySettingsSectionHint: .menuBar
            )
        case .proCockpit:
            if let proTabRawValue, let parsed = resolve(proTabRawValue: proTabRawValue, origin: origin) {
                return parsed
            }
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.performanceAndCooling),
                origin: origin
            )
        case .settings:
            if let settingsSection {
                return resolve(legacySettingsSection: settingsSection, origin: origin)
            }
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.generalAndUpdates),
                origin: origin,
                legacySettingsSectionHint: .general
            )
        }
    }

    public static func resolve(
        legacySettingsSection section: CleanNestSettingsSection,
        origin: NavigationOrigin = .deepLink
    ) -> NavigationRoute {
        switch section {
        case .general:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.generalAndUpdates),
                origin: origin,
                legacySettingsSectionHint: .general
            )
        case .about:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.generalAndUpdates),
                focus: .scrollAnchor("about"),
                origin: origin,
                legacySettingsSectionHint: .about
            )
        case .menuBar:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.menuBarAndDesktop),
                origin: origin,
                legacySettingsSectionHint: .menuBar
            )
        case .scanAndPrivacy:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.scanAndPrivacy),
                origin: origin,
                legacySettingsSectionHint: .scanAndPrivacy
            )
        case .localAI:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.aiAnalysis),
                origin: origin,
                legacySettingsSectionHint: .localAI
            )
        case .historyAndStorage:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.historyData),
                origin: origin,
                legacySettingsSectionHint: .historyAndStorage
            )
        case .advanced:
            return NavigationRoute(
                destination: .settings,
                segment: .settings(.cliAndMCP),
                origin: origin,
                legacySettingsSectionHint: .advanced
            )
        case .thermal:
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.performanceAndCooling),
                focus: .scrollAnchor("thermal-control"),
                origin: origin,
                legacySettingsSectionHint: .thermal
            )
        }
    }

    public static func resolve(
        proTabRawValue rawValue: String,
        origin: NavigationOrigin = .deepLink
    ) -> NavigationRoute? {
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "turbo", "performance", "cooling", "telemetry":
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.performanceAndCooling),
                origin: origin
            )
        case "vault", "model_vault", "models", "storage":
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.modelStorage),
                origin: origin
            )
        case "vault_duplicates", "model_vault_duplicates", "duplicates":
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.modelStorage),
                focus: .scrollAnchor("pro-model-vault-duplicates"),
                origin: origin
            )
        case "autopilot", "automation", "guard":
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.automation),
                origin: origin
            )
        case "card", "report", "reports", "team":
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.reportsAndTeam),
                origin: origin
            )
        case "report_policy", "policy", "weekly":
            return NavigationRoute(
                destination: .proWorkbench,
                segment: .pro(.reportsAndTeam),
                focus: .scrollAnchor("pro-weekly-report-and-policy"),
                origin: origin
            )
        default:
            return nil
        }
    }

    public static func resolve(
        shortcut: NavigationKeyboardShortcut,
        rememberedDestinationByWorkspace: [CleanNestTargetWorkspace: CleanNestRouteDestination] = [:],
        rememberedSegments: [CleanNestRouteDestination: NavigationRouteSegment] = [:]
    ) -> NavigationRoute {
        switch shortcut {
        case .command1:
            return NavigationRoute(destination: .overview, origin: .shortcut)
        case .command5:
            return NavigationRoute(destination: .historyAndRecovery, origin: .shortcut)
        case .command6:
            return resolve(
                explicit: NavigationRoute(destination: .proWorkbench, origin: .shortcut),
                rememberedSegments: rememberedSegments
            )
        case .commandComma:
            return resolve(
                explicit: NavigationRoute(destination: .settings, origin: .shortcut),
                rememberedSegments: rememberedSegments
            )
        case .command2, .command3, .command4:
            let workspace = shortcut.targetWorkspace
            let destination: CleanNestRouteDestination
            if let remembered = rememberedDestinationByWorkspace[workspace],
               workspace.destinations.contains(remembered) {
                destination = remembered
            } else {
                destination = shortcut.defaultDestination
            }
            return resolve(
                explicit: NavigationRoute(destination: destination, origin: .shortcut),
                rememberedSegments: rememberedSegments
            )
        }
    }

    public static func resolve(
        legacyPageRawValue rawValue: String,
        settingsSection: CleanNestSettingsSection? = nil,
        origin: NavigationOrigin = .commandPalette
    ) -> NavigationRoute? {
        guard let surface = legacySurface(fromLegacyPageRawValue: rawValue) else {
            return nil
        }
        return resolve(legacySurface: surface, settingsSection: settingsSection, origin: origin)
    }

    public static func resolve(
        commandPaletteTarget target: CommandPaletteTarget,
        origin: NavigationOrigin = .commandPalette
    ) -> NavigationRoute {
        switch target {
        case .exactRoute(let route):
            return route
        case .featurePage(let page, let settingsSection):
            if let resolved = resolve(legacyPageRawValue: page, settingsSection: settingsSection, origin: origin) {
                return resolved
            }
            return NavigationRoute(destination: .overview, origin: origin)
        case .installedApplication(let applicationID):
            return NavigationRoute(
                destination: .appUninstaller,
                focus: .application(id: applicationID),
                origin: origin
            )
        case .localModelEntry(let entryID, let displayName):
            return NavigationRoute(
                destination: .localModels,
                focus: .localModel(id: entryID, query: displayName),
                filterContext: ["query": displayName],
                origin: origin
            )
        case .detectedAgent(let provider):
            return NavigationRoute(
                destination: .aiAssistants,
                focus: .agentProvider(provider),
                origin: origin
            )
        case .systemDataCategory(let locationID, let queryText):
            return NavigationRoute(
                destination: .diskBrowser,
                segment: .disk(.systemData),
                focus: .systemData(locationID: locationID, query: queryText),
                filterContext: ["query": queryText],
                origin: origin
            )
        }
    }

    public static func resolveSnapshotParameters(
        page: String?,
        settingsSection: String? = nil,
        proTab: String? = nil,
        agent: String? = nil,
        subtab: String? = nil,
        coldFilter: Bool = false,
        cleanupTiers: Bool = false,
        scrollTo: String? = nil
    ) -> ResolvedSnapshotRoute {
        let normalizedPage = page?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hostsMenuBarPopover = normalizedPage == "menubar"

        var surface = snapshotLegacySurface(normalizedPage)
        var parsedSettingsSection = settingsSection.flatMap(CleanNestSettingsSection.init(rawValue:))
        var resolvedProSegment: ProWorkbenchSegment?
        var resolvedAgentProvider: AgentWorkspaceProvider?
        var showAgentNativeTools = false
        var resolvedColdFilter = coldFilter
        var focusedCleanupKind: String?
        var resolvedScrollTarget = (scrollTo?.isEmpty == false) ? scrollTo : nil
        var route: NavigationRoute

        if surface == .settings {
            if let section = parsedSettingsSection {
                route = resolve(legacySettingsSection: section, origin: .snapshotCapture)
                if section == .thermal {
                    surface = .proCockpit
                    parsedSettingsSection = nil
                    resolvedProSegment = .performanceAndCooling
                    if resolvedScrollTarget == nil {
                        resolvedScrollTarget = "thermal-control"
                    }
                }
            } else {
                parsedSettingsSection = .general
                route = resolve(legacySurface: .settings, settingsSection: .general, origin: .snapshotCapture)
            }
        } else if surface == .proCockpit {
            if normalizedPage == "agent-approval" || normalizedPage == "agent_approval"
                || normalizedPage == "agent-autopilot" || normalizedPage == "agent_autopilot" {
                route = NavigationRoute(
                    destination: .proWorkbench,
                    segment: .pro(.automation),
                    focus: .scrollAnchor(resolvedScrollTarget ?? "agent-autopilot-panel"),
                    origin: .snapshotCapture
                )
                resolvedProSegment = .automation
                if resolvedScrollTarget == nil {
                    resolvedScrollTarget = "agent-autopilot-panel"
                }
            } else if let proTab, let parsedRoute = resolve(proTabRawValue: proTab, origin: .snapshotCapture) {
                route = parsedRoute
                if case .pro(let seg) = parsedRoute.segment {
                    resolvedProSegment = seg
                }
                if resolvedScrollTarget == nil, case .scrollAnchor(let anchor) = parsedRoute.focus {
                    resolvedScrollTarget = anchor
                }
            } else {
                route = resolve(legacySurface: .proCockpit, origin: .snapshotCapture)
                resolvedProSegment = .performanceAndCooling
            }
        } else {
            route = resolve(legacySurface: surface, origin: .snapshotCapture)
        }

        if surface == .agentWorkspace {
            if let agent, let provider = AgentWorkspaceProvider(rawValue: agent) {
                resolvedAgentProvider = provider
                route = NavigationRoute(
                    destination: .aiAssistants,
                    focus: .agentProvider(provider),
                    origin: .snapshotCapture
                )
            }
            if subtab?.lowercased() == "nativetools" {
                resolvedAgentProvider = nil
                showAgentNativeTools = true
                surface = .containersAndSimulators
                route = NavigationRoute(
                    destination: .developerTools,
                    segment: .developerTools(.toolCaches),
                    origin: .snapshotCapture
                )
            }
        }

        if normalizedPage == "cleanup_tiers" || cleanupTiers {
            surface = .cleanup
            resolvedColdFilter = false
            focusedCleanupKind = CleanupKind.projectArtifact.rawValue
            if resolvedScrollTarget == nil {
                resolvedScrollTarget = "cleanup-group-\(CleanupKind.projectArtifact.rawValue)"
            }
            route = NavigationRoute(
                destination: .cleanupSpace,
                segment: .cleanup(.allItems),
                focus: .cleanupKind(CleanupKind.projectArtifact.rawValue),
                filterContext: ["coldCachesOnly": "false"],
                origin: .snapshotCapture
            )
        } else if resolvedColdFilter, surface == .cleanup {
            route = NavigationRoute(
                destination: .cleanupSpace,
                segment: .cleanup(.allItems),
                focus: route.focus,
                filterContext: ["coldCachesOnly": "true"],
                origin: .snapshotCapture
            )
        }

        if let resolvedScrollTarget, route.focus == nil {
            route = NavigationRoute(
                destination: route.destination,
                segment: route.segment,
                focus: .scrollAnchor(resolvedScrollTarget),
                filterContext: route.filterContext,
                origin: .snapshotCapture,
                displayTitleKey: route.displayTitleKey,
                triggersAutomaticScan: false,
                legacySettingsSectionHint: route.legacySettingsSectionHint
            )
        }

        return ResolvedSnapshotRoute(
            route: route,
            legacySurface: surface,
            legacySettingsSection: surface == .settings ? parsedSettingsSection : nil,
            proSegment: resolvedProSegment,
            agentProvider: resolvedAgentProvider,
            showAgentNativeTools: showAgentNativeTools,
            coldCachesOnly: resolvedColdFilter,
            focusedCleanupKindRawValue: focusedCleanupKind,
            scrollTarget: resolvedScrollTarget,
            hostsMenuBarPopover: hostsMenuBarPopover
        )
    }

    public static func legacySurface(for route: NavigationRoute) -> CleanNestSurface {
        switch route.destination {
        case .overview:
            return .overview
        case .historyAndRecovery:
            return .activity
        case .proWorkbench:
            return .proCockpit
        case .cleanupSpace:
            switch route.segment {
            case .cleanup(.recommended): return .spaceAdvisor
            case .cleanup(.preferences): return .learning
            default: return .cleanup
            }
        case .diskBrowser:
            return .disk
        case .appUninstaller:
            return .applications
        case .developerTools:
            return .containersAndSimulators
        case .processesAndPorts:
            switch route.segment {
            case .processesAndPorts(.ports): return .portRadar
            default: return .runtimeProcesses
            }
        case .localModels:
            return .localModels
        case .aiAssistants:
            return .agentWorkspace
        case .systemStatus:
            return .systemStatus
        case .healthAndRepair:
            switch route.segment {
            case .healthAndRepair(.repair): return .maintenance
            default: return .devDoctor
            }
        case .settings:
            if case .scrollAnchor("desktop-cards") = route.focus {
                return .desktopWidgets
            }
            return .settings
        }
    }

    public static func legacySurface(fromLegacyPageRawValue rawValue: String) -> CleanNestSurface? {
        switch rawValue {
        case "总览": return .overview
        case "孤儿与进程树": return .runtimeProcesses
        case "端口与 Worktree": return .portRadar
        case "清理空间": return .cleanup
        case "省空间推荐": return .spaceAdvisor
        case "容器与模拟器": return .containersAndSimulators
        case "应用卸载": return .applications
        case "磁盘浏览": return .disk
        case "新机与开发体检": return .devDoctor
        case "系统状态": return .systemStatus
        case "系统维护": return .maintenance
        case "Agent 工作区": return .agentWorkspace
        case "本地模型": return .localModels
        case "清理习惯": return .learning
        case "活动记录": return .activity
        case "桌面小组件": return .desktopWidgets
        case "Pro 驾驶舱": return .proCockpit
        case "设置": return .settings
        default: return nil
        }
    }

    public static func resolveExplicitSnapshotPage(_ rawPage: String?) -> CleanNestSurface? {
        guard let normalized = rawPage?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
              !normalized.isEmpty else {
            return nil
        }
        switch normalized {
        case "overview", "menubar": return .overview
        case "runtime", "processes", "orphans": return .runtimeProcesses
        case "ports", "radar", "worktrees", "runtime-ports", "runtime_ports": return .portRadar
        case "cleanup", "cleanup_tiers", "cleanup-tiers", "cleanup-review", "cleanup_review": return .cleanup
        case "space", "advisor", "spaceadvisor", "space-advisor", "space_advisor": return .spaceAdvisor
        case "containers", "simulators", "docker", "devtools", "containers-simulators", "containers_simulators": return .containersAndSimulators
        case "applications": return .applications
        case "disk", "analyze": return .disk
        case "doctor", "devdoctor", "system-alerts", "system_alerts", "health": return .devDoctor
        case "status": return .systemStatus
        case "maintenance", "repair": return .maintenance
        case "models", "model", "local-model-runtime", "local_model_runtime": return .localModels
        case "agents", "agent", "workspace", "agent-workspace", "agent_workspace": return .agentWorkspace
        case "evolution", "learning": return .learning
        case "activity", "history", "recovery": return .activity
        case "widgets", "desktopwidgets", "desktop-widgets", "desktop_widgets": return .desktopWidgets
        case "pro", "procockpit", "pro_cockpit", "pro-cockpit",
             "agent-approval", "agent_approval", "agent-autopilot", "agent_autopilot": return .proCockpit
        case "settings": return .settings
        default: return nil
        }
    }

    private static func snapshotLegacySurface(_ normalizedPage: String?) -> CleanNestSurface {
        resolveExplicitSnapshotPage(normalizedPage) ?? .overview
    }
}

/// Bounded route history that preserves focused objects and filters across back/forward traversal
/// and guarantees traversal never triggers automatic scans on unrelated pages.
public struct RouteNavigationHistory: Equatable, Sendable {
    public private(set) var entries: [NavigationRoute]
    public private(set) var index: Int
    public let capacity: Int

    public var current: NavigationRoute { entries[index] }
    public var canGoBack: Bool { index > 0 }
    public var canGoForward: Bool { index + 1 < entries.count }

    public init(initial: NavigationRoute, capacity: Int = 40) {
        self.capacity = max(2, capacity)
        self.entries = [initial]
        self.index = 0
    }

    public mutating func visit(_ route: NavigationRoute) {
        guard route.historyIdentity != current.historyIdentity else { return }
        entries = Array(entries.prefix(index + 1))
        entries.append(route)
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
        index = entries.count - 1
    }

    /// Updates the current stack frame in place when the user changes in-page sub-modes,
    /// search terms, or filters so back/forward traversal restores the latest state.
    public mutating func updateCurrent(_ route: NavigationRoute) {
        entries[index] = route
    }

    public mutating func back() -> NavigationRoute? {
        guard canGoBack else { return nil }
        index -= 1
        return current.asHistoryTraversal()
    }

    public mutating func forward() -> NavigationRoute? {
        guard canGoForward else { return nil }
        index += 1
        return current.asHistoryTraversal()
    }
}

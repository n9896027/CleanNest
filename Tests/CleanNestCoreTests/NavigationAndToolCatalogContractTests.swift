import CleanNestCore
import XCTest

final class NavigationAndToolCatalogContractTests: XCTestCase {
    func testTargetArchitectureCountsAndWorkspaceHierarchy() {
        XCTAssertEqual(CleanNestTargetWorkspace.allCases.count, 6)
        XCTAssertEqual(CleanNestTargetWorkspace.primaryOrdered.count, 5)
        XCTAssertEqual(CleanNestRouteDestination.allCases.count, 13)
        XCTAssertEqual(CleanNestTargetSettingsSection.allCases.count, 6)

        let coveredDestinations = Set(CleanNestTargetWorkspace.allCases.flatMap(\.destinations))
        XCTAssertEqual(coveredDestinations, Set(CleanNestRouteDestination.allCases))
    }

    func testAllLegacySurfacesMapDeterministically() {
        XCTAssertEqual(CleanNestSurface.allCases.count, 18)

        for surface in CleanNestSurface.allCases {
            let route = NavigationRouteResolver.resolve(legacySurface: surface, origin: .sidebar)
            XCTAssertFalse(route.displayTitleKey.isEmpty, "Missing title key for \(surface)")
            if let segment = route.segment {
                XCTAssertEqual(segment.targetDestination, route.destination)
            }
        }

        XCTAssertEqual(
            NavigationRouteResolver.resolve(legacySurface: .spaceAdvisor).segment,
            .cleanup(.recommended)
        )
        XCTAssertEqual(
            NavigationRouteResolver.resolve(legacySurface: .cleanup).segment,
            .cleanup(.allItems)
        )
        XCTAssertEqual(
            NavigationRouteResolver.resolve(legacySurface: .learning).segment,
            .cleanup(.preferences)
        )
        XCTAssertEqual(
            NavigationRouteResolver.resolve(legacySurface: .activity).destination,
            .historyAndRecovery
        )
        XCTAssertEqual(
            NavigationRouteResolver.resolve(legacySurface: .desktopWidgets).segment,
            .settings(.menuBarAndDesktop)
        )
        XCTAssertEqual(
            NavigationRouteResolver.resolve(legacySurface: .portRadar).segment,
            .processesAndPorts(.ports)
        )
        XCTAssertEqual(
            NavigationRouteResolver.resolve(legacySurface: .maintenance).segment,
            .healthAndRepair(.repair)
        )
    }

    func testAllLegacySettingsSectionsAndProTabsMapDeterministically() {
        XCTAssertEqual(CleanNestSettingsSection.allCases.count, 8)
        for section in CleanNestSettingsSection.allCases {
            let route = NavigationRouteResolver.resolve(legacySettingsSection: section)
            XCTAssertEqual(route.legacySettingsSectionHint, section)
        }

        let thermalRoute = NavigationRouteResolver.resolve(legacySettingsSection: .thermal)
        XCTAssertEqual(thermalRoute.destination, .proWorkbench)
        XCTAssertEqual(thermalRoute.segment, .pro(.performanceAndCooling))

        let aboutRoute = NavigationRouteResolver.resolve(legacySettingsSection: .about)
        XCTAssertEqual(aboutRoute.destination, .settings)
        XCTAssertEqual(aboutRoute.segment, .settings(.generalAndUpdates))
        XCTAssertEqual(aboutRoute.focus, .scrollAnchor("about"))

        for rawTab in ["turbo", "vault", "autopilot", "card", "report_policy", "vault_duplicates"] {
            let resolved = NavigationRouteResolver.resolve(proTabRawValue: rawTab)
            XCTAssertNotNil(resolved, "Failed to resolve pro tab: \(rawTab)")
            XCTAssertEqual(resolved?.destination, .proWorkbench)
        }
    }

    func testExplicitRouteOverridesRememberedSegmentAndShortcutsStayStable() {
        let remembered: [CleanNestRouteDestination: NavigationRouteSegment] = [
            .cleanupSpace: .cleanup(.recommended),
            .processesAndPorts: .processesAndPorts(.ports)
        ]

        let explicitAllItems = NavigationRoute(
            destination: .cleanupSpace,
            segment: .cleanup(.allItems),
            origin: .deepLink
        )
        let resolvedExplicit = NavigationRouteResolver.resolve(
            explicit: explicitAllItems,
            rememberedSegments: remembered
        )
        XCTAssertEqual(resolvedExplicit.segment, .cleanup(.allItems))

        let implicitCleanup = NavigationRoute(destination: .cleanupSpace, segment: nil, origin: .shortcut)
        let resolvedImplicit = NavigationRouteResolver.resolve(
            explicit: implicitCleanup,
            rememberedSegments: remembered
        )
        XCTAssertEqual(resolvedImplicit.segment, .cleanup(.recommended))

        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command1).destination, .overview)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command2).destination, .processesAndPorts)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command3).destination, .cleanupSpace)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command4).destination, .systemStatus)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command5).destination, .historyAndRecovery)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command6).destination, .proWorkbench)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .commandComma).destination, .settings)
    }

    func testRouteHistoryPreservesFocusAndFiltersWithoutTriggeringScans() {
        let initial = NavigationRoute(destination: .overview)
        let portRoute = NavigationRoute(
            destination: .processesAndPorts,
            segment: .processesAndPorts(.ports),
            focus: .portQuery("3000"),
            filterContext: ["query": "3000", "lanOnly": "true"],
            origin: .commandPalette,
            triggersAutomaticScan: true
        )
        let modelRoute = NavigationRoute(
            destination: .localModels,
            focus: .localModel(id: "m1", query: "qwen"),
            filterContext: ["provider": "ollama"],
            origin: .sidebar
        )

        var history = RouteNavigationHistory(initial: initial)
        history.visit(portRoute)
        history.visit(modelRoute)

        let backToPort = history.back()
        XCTAssertEqual(backToPort?.destination, .processesAndPorts)
        XCTAssertEqual(backToPort?.segment, .processesAndPorts(.ports))
        XCTAssertEqual(backToPort?.focus, .portQuery("3000"))
        XCTAssertEqual(backToPort?.filterContext, ["query": "3000", "lanOnly": "true"])
        XCTAssertEqual(backToPort?.origin, .history)
        XCTAssertEqual(backToPort?.triggersAutomaticScan, false)

        let forwardToModel = history.forward()
        XCTAssertEqual(forwardToModel?.destination, .localModels)
        XCTAssertEqual(forwardToModel?.focus, .localModel(id: "m1", query: "qwen"))
        XCTAssertEqual(forwardToModel?.triggersAutomaticScan, false)
    }

    func testSnapshotCaptureParameterResolutionAndCommandPaletteRoutes() {
        let proDuplicates = NavigationRouteResolver.resolveSnapshotParameters(
            page: "pro",
            proTab: "vault_duplicates"
        )
        XCTAssertEqual(proDuplicates.legacySurface, .proCockpit)
        XCTAssertEqual(proDuplicates.proSegment, .modelStorage)
        XCTAssertEqual(proDuplicates.scrollTarget, "pro-model-vault-duplicates")

        let nativeTools = NavigationRouteResolver.resolveSnapshotParameters(
            page: "agents",
            subtab: "nativetools"
        )
        XCTAssertEqual(nativeTools.legacySurface, .containersAndSimulators)
        XCTAssertTrue(nativeTools.showAgentNativeTools)
        XCTAssertEqual(nativeTools.route.destination, .developerTools)
        XCTAssertEqual(nativeTools.route.segment, .developerTools(.toolCaches))

        let cleanupTiers = NavigationRouteResolver.resolveSnapshotParameters(
            page: "cleanup_tiers",
            coldFilter: true
        )
        XCTAssertEqual(cleanupTiers.legacySurface, .cleanup)
        XCTAssertFalse(cleanupTiers.coldCachesOnly)
        XCTAssertEqual(cleanupTiers.focusedCleanupKindRawValue, CleanupKind.projectArtifact.rawValue)

        let paletteTarget = CommandPaletteTarget.systemDataCategory(locationID: "docker", queryText: "Docker")
        XCTAssertTrue(paletteTarget.isReadOnlyNavigation)
        XCTAssertEqual(paletteTarget.resolvedRoute.destination, .diskBrowser)
        XCTAssertEqual(paletteTarget.resolvedRoute.segment, .disk(.systemData))
    }

    func testReadOnlyToolCatalogSingleSourceOfTruth() {
        let descriptors = ReadOnlyIntegrationCatalog.mcpTools
        let uniqueNames = ReadOnlyIntegrationCatalog.uniqueMCPToolNames

        XCTAssertEqual(descriptors.count, uniqueNames.count)
        XCTAssertEqual(ReadOnlyIntegrationCatalog.mcpToolCount, ReadOnlyMCPServer.toolNames.count)
        XCTAssertEqual(uniqueNames, ReadOnlyMCPServer.toolNames)
        XCTAssertTrue(ReadOnlyMCPServer.instructions.contains("\(ReadOnlyIntegrationCatalog.mcpToolCount) local read-only tools"))

        XCTAssertEqual(ReadOnlyIntegrationCatalog.cliCommandVerbs, CleanNestCLIParser.supportedVerbs)
        XCTAssertEqual(ReadOnlyIntegrationCatalog.supportedClientCount, ManagedMCPClientKind.allCases.count)
        XCTAssertTrue(ReadOnlyIntegrationCatalog.allExposedToolsAreReadOnly)

        let summary = ReadOnlyIntegrationCatalog.summary(clientStatuses: [
            MCPClientStatusSummary(
                client: .cursor,
                configPath: "~/.cursor/mcp.json",
                state: .registeredCurrent(commandPath: "/Applications/CleanNest.app", siblingServerCount: 1)
            ),
            MCPClientStatusSummary(
                client: .codex,
                configPath: "~/.codex/config.toml",
                state: .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 0)
            )
        ])
        XCTAssertEqual(summary.mcpToolCount, descriptors.count)
        XCTAssertEqual(summary.supportedClientCount, ManagedMCPClientKind.allCases.count)
        XCTAssertEqual(summary.registeredClientCount, 1)
        XCTAssertTrue(summary.allExposedToolsAreReadOnly)
        XCTAssertEqual(Set(summary.localSetupMutationScopes), [.cliSymlinkManagement, .mcpClientConfigRegistration])
    }
}

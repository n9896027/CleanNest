import XCTest
import CleanNestCore

final class FeatureNavigationTests: XCTestCase {
    func testEveryExistingPageRemainsDiscoverable() {
        let pages = Set(FeatureDirectory.destinations.map(\.page))
        XCTAssertEqual(pages, Set(["总览", "清理空间", "应用卸载", "磁盘浏览", "系统状态", "系统维护", "Agent 工作区", "本地模型", "清理习惯", "活动记录", "设置"]))
        XCTAssertEqual(Set(FeatureDirectory.destinations.map(\.id)).count, FeatureDirectory.destinations.count)
    }

    func testSearchAcceptsHumanAndTechnicalKeywords() {
        for (query, expected) in [("重复文件", "cleanup"), ("Codex", "agents"), ("OMLX", "models"), ("温度", "status"), ("权限", "permissions"), ("更新", "about")] {
            XCTAssertTrue(FeatureDirectory.search(query).contains { $0.id == expected }, query)
        }
        XCTAssertEqual(FeatureDirectory.search(" \n"), FeatureDirectory.destinations)
        XCTAssertTrue(FeatureDirectory.search("xyz-no-feature").isEmpty)
        XCTAssertTrue(FeatureDirectory.search("模型 地址").contains { $0.id == "ai" })
    }

    func testSettingsResultsNavigateToKnownSectionsOnly() {
        let settings = FeatureDirectory.destinations.filter { $0.settingsSection != nil }
        XCTAssertTrue(settings.allSatisfy { $0.page == "设置" })
        XCTAssertEqual(Set(settings.compactMap(\.settingsSection)), Set(CleanNestSettingsSection.allCases.filter { $0 != .general }))
    }

    func testDirectFeatureNamesRankAboveIncidentalDescriptionMatches() {
        XCTAssertEqual(FeatureDirectory.search("模型").first?.id, "models")
        XCTAssertEqual(FeatureDirectory.search("清理空间").first?.id, "cleanup")
        XCTAssertEqual(FeatureDirectory.search("设置").first?.id, "settings")
    }

    func testBackForwardAndBranchDoNotDuplicateOrRetainStaleForwardHistory() {
        var history = PageNavigationHistory(initial: "总览")
        XCTAssertNil(history.back())
        history.visit("清理空间")
        history.visit("清理空间")
        history.visit("设置")
        XCTAssertEqual(history.pages.count, 3)
        XCTAssertEqual(history.back(), "清理空间")
        history.visit("清理空间") // Observing the navigation must not duplicate it.
        XCTAssertEqual(history.forward(), "设置")
        _ = history.back()
        history.visit("本地模型")
        XCTAssertFalse(history.canGoForward)
        XCTAssertEqual(history.pages, ["总览", "清理空间", "本地模型"])
    }

    func testHistoryHasBoundedRetention() {
        var history = PageNavigationHistory(initial: "initial")
        for index in 0..<500 { history.visit(String(index)) }
        XCTAssertEqual(history.pages.count, 40)
        XCTAssertEqual(history.current, "499")
        for _ in 0..<100 { _ = history.back() }
        XCTAssertFalse(history.canGoBack)
        XCTAssertEqual(history.index, 0)
    }

    func testCommandPaletteSearchesInMemoryEntitiesAlongsideFeaturePages() {
        let app = InstalledApplication(
            name: "Xcode",
            bundleIdentifier: "com.apple.dt.Xcode",
            version: "16.2",
            url: URL(fileURLWithPath: "/Applications/Xcode.app"),
            allocatedBytes: 12_000_000_000,
            modifiedAt: Date()
        )
        let model = LocalModelStorageEntry(
            id: "ollama:qwen2.5-coder:14b",
            source: .ollama,
            format: .ollamaManifest,
            displayName: "qwen2.5-coder:14b",
            ollamaTag: "qwen2.5-coder:14b",
            displayLocation: "~/.ollama/models",
            logicalBytes: 9_000_000_000,
            exclusiveBytes: 8_500_000_000,
            quantization: "Q4_K_M"
        )
        let detectedAgent = AgentWorkspaceAgentSnapshot(
            provider: .claude,
            detected: true,
            artifacts: [
                AgentWorkspaceArtifact(
                    id: "claude:sessions",
                    provider: .claude,
                    kind: .activeSessions,
                    sourcePaths: [],
                    allocatedBytes: 1_200_000_000,
                    logicalBytes: 1_200_000_000,
                    fileCount: 12,
                    directoryCount: 2,
                    activeFileCount: 0,
                    recentlyModifiedFileCount: 0,
                    oldFileCount: 0,
                    previewBytes: 0,
                    largestFileBytes: 500_000_000,
                    largestFilePath: nil,
                    latestModificationDate: nil,
                    disposition: .protected,
                    protectionReasons: [],
                    isComplete: true,
                    diagnostic: nil,
                    actionCandidates: []
                )
            ]
        )
        let undetectedAgent = AgentWorkspaceAgentSnapshot(
            provider: .cursor,
            detected: false,
            artifacts: []
        )
        let systemLocation = SystemDataLocation(
            id: "coresimulator",
            relativePath: "~/Library/Developer/CoreSimulator",
            name: "CoreSimulator 运行时与设备",
            owner: "Xcode",
            purpose: "模拟器设备数据",
            impact: "在 Xcode 设置中管理",
            disposition: .ownerManaged
        )
        let systemItem = SystemDataItem(
            location: systemLocation,
            url: URL(fileURLWithPath: "/Users/test/Library/Developer/CoreSimulator"),
            status: .measured,
            allocatedBytes: 18_000_000_000
        )
        let index = CommandPaletteEntityIndex(
            applications: [app],
            localModelEntries: [model],
            detectedAgents: [detectedAgent, undetectedAgent],
            systemDataItems: [systemItem]
        )

        XCTAssertEqual(index.loadedEntityCount, 4) // undetectedAgent must not be counted

        // Installed app search
        let appResults = CommandPaletteSearch.search("Xcode", index: index)
        XCTAssertEqual(appResults.first?.kind, .installedApplication)
        XCTAssertEqual(appResults.first?.target, .installedApplication(applicationID: app.id))
        XCTAssertTrue(appResults.contains { $0.kind == .systemDataCategory })

        // Local model entry search by name & quantization
        let modelResults = CommandPaletteSearch.search("qwen2.5", index: index)
        XCTAssertEqual(modelResults.first?.kind, .localModelEntry)
        XCTAssertEqual(modelResults.first?.target, .localModelEntry(entryID: model.id, displayName: model.displayName))

        // Detected agent search excludes undetected agents
        let claudeResults = CommandPaletteSearch.search("Claude", index: index)
        XCTAssertTrue(claudeResults.contains { item in
            item.kind == .detectedAgent && item.target == .detectedAgent(provider: .claude)
        })
        let cursorResults = CommandPaletteSearch.search("Cursor", index: index)
        XCTAssertFalse(cursorResults.contains { $0.kind == .detectedAgent })

        // System data category search
        let simResults = CommandPaletteSearch.search("CoreSimulator", index: index)
        XCTAssertEqual(simResults.first?.kind, .systemDataCategory)
        XCTAssertEqual(simResults.first?.target, .systemDataCategory(locationID: systemItem.id, queryText: systemLocation.name))

        // Read-only navigation invariant across every result
        for query in ["", "Xcode", "qwen", "Claude", "CoreSimulator", "清理空间"] {
            let results = CommandPaletteSearch.search(query, index: index)
            XCTAssertTrue(results.allSatisfy { $0.target.isReadOnlyNavigation }, "Every command palette result must remain strictly read-only for query: \(query)")
        }
    }

    func testCommandPaletteRankingPrefersExactAndPrefixMatchesOverSubstringAndSubtitle() {
        let exact = InstalledApplication(
            name: "Clean",
            bundleIdentifier: "com.example.clean",
            version: "1.0",
            url: URL(fileURLWithPath: "/Applications/Clean.app"),
            allocatedBytes: 10_000_000,
            modifiedAt: nil
        )
        let prefix = InstalledApplication(
            name: "CleanHelper",
            bundleIdentifier: "com.example.cleanhelper",
            version: "1.0",
            url: URL(fileURLWithPath: "/Applications/CleanHelper.app"),
            allocatedBytes: 500_000_000,
            modifiedAt: nil
        )
        let substring = InstalledApplication(
            name: "SuperCleanTool",
            bundleIdentifier: "com.example.superclean",
            version: "1.0",
            url: URL(fileURLWithPath: "/Applications/SuperCleanTool.app"),
            allocatedBytes: 900_000_000,
            modifiedAt: nil
        )
        let subtitleOnly = InstalledApplication(
            name: "Utility",
            bundleIdentifier: "com.example.clean.suite",
            version: "1.0",
            url: URL(fileURLWithPath: "/Applications/Utility.app"),
            allocatedBytes: 2_000_000_000,
            modifiedAt: nil
        )
        let index = CommandPaletteEntityIndex(applications: [subtitleOnly, substring, prefix, exact])
        let appResults = CommandPaletteSearch.search("clean", index: index)
            .filter { $0.kind == .installedApplication }

        XCTAssertEqual(appResults.map(\.title), ["Clean", "CleanHelper", "SuperCleanTool", "Utility"])
    }

    func testCommandPaletteHandlesEmptyUnscannedEntityStateCleanly() {
        let emptyIndex = CommandPaletteEntityIndex()
        XCTAssertEqual(emptyIndex.loadedEntityCount, 0)
        XCTAssertTrue(emptyIndex.isEmpty)

        let defaultResults = CommandPaletteSearch.search("", index: emptyIndex)
        XCTAssertEqual(defaultResults.count, FeatureDirectory.destinations.count)
        XCTAssertTrue(defaultResults.allSatisfy { $0.kind == .featurePage })

        let featureResults = CommandPaletteSearch.search("温度", index: emptyIndex)
        XCTAssertEqual(featureResults.first?.kind, .featurePage)
        XCTAssertFalse(featureResults.contains { $0.kind != .featurePage })

        XCTAssertTrue(CommandPaletteSearch.search("nonexistent-xyz-entity", index: emptyIndex).isEmpty)
    }

    func testCommandPaletteSelectionClampsAndMovesSafely() {
        XCTAssertEqual(CommandPaletteSelection.clamped(0, count: 0), 0)
        XCTAssertEqual(CommandPaletteSelection.clamped(-2, count: 5), 0)
        XCTAssertEqual(CommandPaletteSelection.clamped(10, count: 5), 4)
        XCTAssertEqual(CommandPaletteSelection.clamped(2, count: 5), 2)

        XCTAssertEqual(CommandPaletteSelection.move(current: 0, delta: 1, count: 0), 0)
        XCTAssertEqual(CommandPaletteSelection.move(current: 0, delta: -1, count: 4), 0)
        XCTAssertEqual(CommandPaletteSelection.move(current: 1, delta: 1, count: 4), 2)
        XCTAssertEqual(CommandPaletteSelection.move(current: 3, delta: 1, count: 4), 3)
    }
}

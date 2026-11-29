import Foundation
import XCTest
@testable import CleanNestCore

final class RealMachinePrecision0127Tests: XCTestCase {
    private func makeTempHome() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-0127-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testCleanupScannerPreservesDotDirectoriesAndStripsCompoundArchiveSuffixes() {
        XCTAssertEqual(
            CleanupScanner.candidateDisplayName(
                for: URL(fileURLWithPath: "/Users/demo/Library/Logs/com.openai.codex"),
                isDirectory: true
            ),
            "com.openai.codex"
        )
        XCTAssertEqual(
            CleanupScanner.candidateDisplayName(
                for: URL(fileURLWithPath: "/Users/demo/Library/Caches/com.apple.tipsd"),
                isDirectory: true
            ),
            "com.apple.tipsd"
        )
        XCTAssertEqual(
            CleanupScanner.candidateDisplayName(
                for: URL(fileURLWithPath: "/Users/demo/Library/Caches/Homebrew/portable-ruby-4.0.10.bottle.tar.gz"),
                isDirectory: false
            ),
            "portable-ruby-4.0.10.bottle"
        )
    }

    func testDownloadMediaScannerSkipsProjectAndWorkspaceAssetsInDocuments() async throws {
        let home = try makeTempHome()
        let oldDate = Date().addingTimeInterval(-30 * 86_400)
        let imagePayload = Data(repeating: 0xFF, count: 6 * 1_048_576)

        let personalPhoto = home.appendingPathComponent("Documents/Vacation/photo.jpg")
        try FileManager.default.createDirectory(at: personalPhoto.deletingLastPathComponent(), withIntermediateDirectories: true)
        try imagePayload.write(to: personalPhoto)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: personalPhoto.path)

        let gitRepoAsset = home.appendingPathComponent("Documents/MyRepo/assets/banner.jpg")
        try FileManager.default.createDirectory(at: gitRepoAsset.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Documents/MyRepo/.git"), withIntermediateDirectories: true)
        try imagePayload.write(to: gitRepoAsset)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: gitRepoAsset.path)

        let agentWorkspaceAsset = home.appendingPathComponent("Documents/kimi/workspace/assets/generated.jpg")
        try FileManager.default.createDirectory(at: agentWorkspaceAsset.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Documents/kimi/tasks"), withIntermediateDirectories: true)
        try imagePayload.write(to: agentWorkspaceAsset)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: agentWorkspaceAsset.path)

        let result = await DownloadMediaScanner(homeDirectory: home).scan(now: Date())
        let paths = Set(result.candidates.map { $0.url.standardizedFileURL.path })

        XCTAssertTrue(paths.contains(personalPhoto.standardizedFileURL.path))
        XCTAssertFalse(paths.contains(gitRepoAsset.standardizedFileURL.path))
        XCTAssertFalse(paths.contains(agentWorkspaceAsset.standardizedFileURL.path))
    }

    func testScannerWorkerDeduplicatesAgentManagedCacheAndLogRoots() async throws {
        let home = try makeTempHome()
        let oldDate = Date().addingTimeInterval(-45 * 86_400)

        let agentCache = home.appendingPathComponent("Library/Caches/kimi-code/blob.bin")
        let normalCache = home.appendingPathComponent("Library/Caches/com.example.client/blob.bin")
        for file in [agentCache, normalCache] {
            let dir = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(repeating: 0x42, count: 16_384).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: dir.path)
        }

        let response = try await ScannerWorker().scanCleanup(
            CleanupScannerRequest(
                homeDirectory: home,
                includeApplicationCaches: true,
                includeMediaAndDuplicates: false,
                developerMode: true
            )
        )
        let names = response.candidates.map(\.name)
        XCTAssertTrue(names.contains("com.example.client"))
        XCTAssertFalse(names.contains("kimi-code"))
    }

    func testSystemDataInternalSymlinksRemainMeasuredAndClaudeCodeVMIsMeasured() async throws {
        let home = try makeTempHome()
        let simFile = home.appendingPathComponent("Library/Developer/CoreSimulator/Versions/A/runtime.bin")
        try FileManager.default.createDirectory(at: simFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x33, count: 16_384).write(to: simFile)
        try FileManager.default.createSymbolicLink(
            atPath: home.appendingPathComponent("Library/Developer/CoreSimulator/Versions/Current").path,
            withDestinationPath: "A"
        )

        let claudeVMFile = home.appendingPathComponent("Library/Application Support/Claude/claude-code-vm/rootfs.img")
        try FileManager.default.createDirectory(at: claudeVMFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x55, count: 32_768).write(to: claudeVMFile)

        let first = try await SystemDataScanner().scan(homeDirectory: home, protectedAccessConfirmed: true)
        let simItem = try XCTUnwrap(first.items.first { $0.id == "simulators" })
        XCTAssertEqual(simItem.status, .measured)
        XCTAssertEqual(simItem.traversal?.symbolicLinkCount, 1)
        XCTAssertEqual(simItem.traversal?.externalSymbolicLinkCount, 0)

        let claudeItem = try XCTUnwrap(first.items.first { $0.id == "claude-vm" })
        XCTAssertEqual(claudeItem.status, .measured)
        XCTAssertGreaterThan(claudeItem.allocatedBytes ?? 0, 0)

        try Data(repeating: 0x33, count: 65_536).write(to: home.appendingPathComponent("Library/Developer/CoreSimulator/Versions/A/extra.bin"))
        let second = try await SystemDataScanner().scan(homeDirectory: home, protectedAccessConfirmed: true)
        let updatedSim = try XCTUnwrap(second.items.first { $0.id == "simulators" })
        XCTAssertGreaterThan(updatedSim.change(from: simItem) ?? 0, 0)
    }

    func testNativeMemoryProbeCapturesKernelSwapUsageWithoutInventedHealthScore() {
        let memory = SystemMemoryProbe.sample()
        XCTAssertNotNil(memory.swapUsedBytes)
        XCTAssertNotNil(memory.swapTotalBytes)
        let monitor = NativeMonitorSample(
            sampledAt: Date(),
            cpuUsage: 12,
            memoryUsedPercent: 50,
            memoryUsedBytes: 8_000_000_000,
            memoryTotalBytes: 16_000_000_000,
            memoryPressureLevel: .normal,
            diskUsedPercent: 60,
            diskFreeBytes: 100_000_000_000,
            networkDownloadBytesPerSecond: nil,
            networkUploadBytesPerSecond: nil,
            networkInterfaceName: nil,
            gpuUsage: nil,
            gpuRendererUsage: nil,
            gpuTilerUsage: nil,
            temperatureCelsius: 45,
            temperatureSource: "CPU",
            batteryTemperatureCelsius: nil,
            batteryTemperatureSource: nil,
            fanRPM: nil,
            fanCount: nil,
            batteryLevel: nil,
            batteryStatus: nil
        )
        let snapshot = NativeSystemSnapshotBuilder.makeSnapshot(
            monitor: monitor,
            memoryProbe: memory,
            batteryProbe: nil,
            processCount: ProcessMemoryInspector().processCount(),
            host: "Mac",
            logicalCPUCount: 8,
            uptimeSeconds: 3_600
        )
        XCTAssertNil(snapshot.healthScore)
        XCTAssertNotNil(snapshot.memorySwapUsedBytes)
        XCTAssertNotNil(snapshot.processCount)
    }

    func testLocalModelClassifierRejectsShellGrepAndArgumentFalsePositives() {
        XCTAssertNil(LocalModelRuntimeDiscovery.classifyPlatform(text: "/bin/zsh -c launchctl list | grep -i ollama"))
        XCTAssertNil(LocalModelRuntimeDiscovery.classifyPlatform(text: "/usr/bin/grep -E ollama|mlx"))
        XCTAssertNil(LocalModelRuntimeDiscovery.classifyPlatform(text: "python3 eval.py --provider ollama"))
        XCTAssertEqual(LocalModelRuntimeDiscovery.classifyPlatform(text: "/opt/homebrew/bin/ollama serve"), .ollama)

        let psOutput = "99999 501 2048 Fri Sep 11 13:33:33 2026 /bin/zsh /bin/zsh -c grep -i ollama"
        let parsed = LocalModelRuntimeDiscovery.parseProcessList(psOutput)
        XCTAssertNil(parsed[99_999]?.platform)
    }

    func testExpandedAgentRuleCatalogClassifiesRealMachineDirectories() throws {
        let catalog = AgentRuleCatalog.builtIn
        XCTAssertNoThrow(try catalog.validate())
        XCTAssertTrue(catalog.desktopProducts.contains { $0.id == "antigravity" })

        XCTAssertEqual(catalog.rule(for: .codex)?.classify(name: "skill-evaluations"), .activeSessions)
        XCTAssertEqual(catalog.rule(for: .codex)?.classify(name: "thread_history_1.sqlite"), .stateAndIndexes)
        XCTAssertEqual(catalog.rule(for: .workBuddy)?.classify(name: "binaries"), .runtime)
        XCTAssertEqual(catalog.rule(for: .workBuddy)?.classify(name: "traces"), .logs)
        XCTAssertEqual(catalog.rule(for: .kimi)?.classify(name: "daimon-share"), .activeSessions)
        XCTAssertEqual(catalog.rule(for: .kimi)?.classify(name: "Partitions"), .stateAndIndexes)
        XCTAssertEqual(catalog.rule(for: .hermes)?.classify(name: "hermes-agent"), .runtime)
        XCTAssertEqual(catalog.rule(for: .piAgent)?.classify(name: "npm"), .runtime)
        XCTAssertEqual(catalog.rule(for: .t3Code)?.classify(name: "tools"), .runtime)
        XCTAssertEqual(catalog.rule(for: .t3Code)?.classify(name: "scratch"), .temporaryFiles)
    }

    func testOrphanedBackupBundleAndSiblingApplicationProtection() async throws {
        let home = try makeTempHome()
        let appsDir = home.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)

        let backupBundle = appsDir.appendingPathComponent("HelperTool.app.backup.20260707-213321", isDirectory: true)
        try FileManager.default.createDirectory(at: backupBundle.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let backupPlist: [String: Any] = [
            "CFBundleIdentifier": "com.example.helper",
            "CFBundleName": "HelperTool",
            "CFBundleShortVersionString": "1.0"
        ]
        let backupData = try PropertyListSerialization.data(fromPropertyList: backupPlist, format: .xml, options: 0)
        try backupData.write(to: backupBundle.appendingPathComponent("Contents/Info.plist"))
        XCTAssertTrue(SafePathPolicy.isOrphanedApplicationBackupBundle(backupBundle))

        for copyName in ["DualApp.app", "DualApp2.app"] {
            let appURL = appsDir.appendingPathComponent(copyName, isDirectory: true)
            try FileManager.default.createDirectory(at: appURL.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            let info: [String: Any] = [
                "CFBundleIdentifier": "com.example.dualapp",
                "CFBundleName": "DualApp",
                "CFBundleShortVersionString": "2.0"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: appURL.appendingPathComponent("Contents/Info.plist"))
        }

        let sharedCache = home.appendingPathComponent("Library/Caches/com.example.dualapp", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedCache, withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 4_096).write(to: sharedCache.appendingPathComponent("cache.db"))

        let secondCopyURL = appsDir.appendingPathComponent("DualApp2.app", isDirectory: true)
        let secondCopy = InstalledApplication(
            name: "DualApp",
            bundleIdentifier: "com.example.dualapp",
            version: "2.0",
            url: secondCopyURL,
            allocatedBytes: 4_096,
            modifiedAt: Date(),
            fileIdentity: try ApplicationFileIdentity.capture(at: secondCopyURL)
        )
        let graph = await ApplicationDependencyGraphBuilder(homeDirectory: home).build(
            for: secondCopy,
            includeProtectedAppData: true
        )
        XCTAssertTrue(graph.separatelyRemovableNodes.isEmpty)
        let protectedNode = try XCTUnwrap(graph.nodes.first { $0.url.standardizedFileURL.path == sharedCache.standardizedFileURL.path })
        XCTAssertEqual(protectedNode.ownership, .sharedGroup)
        XCTAssertEqual(protectedNode.action, .readOnly)
    }

    func testProcessNameUntruncatesKernelCommAndTrashPreservesObservedLowerBound() async throws {
        XCTAssertEqual(
            ProcessMemoryInspector.resolveProcessName(
                reportedName: "T3 Code (Nightly) Helper (Rende",
                executablePath: "/Applications/T3 Stardust.app/Contents/Frameworks/T3 Code (Nightly) Helper (Renderer).app/Contents/MacOS/T3 Code (Nightly) Helper (Renderer)"
            ),
            "T3 Code (Nightly) Helper (Renderer)"
        )

        let home = try makeTempHome()
        let trash = home.appendingPathComponent("Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        for index in 0..<5 {
            try Data(repeating: 0x61, count: 4_096).write(to: trash.appendingPathComponent("f\(index).bin"))
        }
        let diagnostics = APFSReadOnlyDiagnostics(trashDirectory: trash, maximumTrashEntries: 1_000) { exe, args, _ in
            CommandResult(executable: exe, arguments: args, exitCode: 0, standardOutput: "Snapshots for disk /:\n", standardError: "", duration: 0)
        }
        let fullReport = await diagnostics.capture(selectedRoot: home)
        XCTAssertTrue(fullReport.trash.isComplete)
        XCTAssertGreaterThan(fullReport.trash.observedAllocatedBytes ?? 0, 0)

        let partialEvidence = APFSTrashSizeEvidence(
            logicalBytes: nil,
            allocatedBytes: nil,
            observedLogicalBytes: 20_480,
            observedAllocatedBytes: 20_480,
            visitedEntryCount: 1_000,
            unreadableEntryCount: 0,
            isComplete: false
        )
        XCTAssertNil(partialEvidence.allocatedBytes)
        XCTAssertEqual(partialEvidence.observedAllocatedBytes, 20_480)
    }

    func testMCPDiskEvidenceRootExistsAndLegacyActivityFlag() throws {
        let home = try makeTempHome()
        try FileManager.default.createDirectory(at: home.appendingPathComponent("ExistingDir"), withIntermediateDirectories: true)
        XCTAssertEqual(ReadOnlyMCPServer.diskEvidenceRootExists(rootHint: "~/ExistingDir", homeDirectory: home), true)
        XCTAssertEqual(ReadOnlyMCPServer.diskEvidenceRootExists(rootHint: "~/DeletedFixture", homeDirectory: home), false)

        let legacy = ActivityEntry(title: "更新清理引擎", detail: "Mole CLI 已检查并更新", outcome: .success)
        let modern = ActivityEntry(title: "清理空间", detail: "已移到废纸篓", outcome: .success)
        XCTAssertTrue(legacy.isLegacyExternalEngineRecord)
        XCTAssertFalse(modern.isLegacyExternalEngineRecord)
    }
}

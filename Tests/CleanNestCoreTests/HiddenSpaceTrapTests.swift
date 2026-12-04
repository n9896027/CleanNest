import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNestMutation

final class HiddenSpaceTrapTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestHiddenTrapTests-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testCodeSignCloneScannerRetainsNewestRunningCloneAndReclaimsStaleClones() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = tempRoot.appendingPathComponent("home", isDirectory: true)
        let darwinRoot = tempRoot.appendingPathComponent("darwin", isDirectory: true)
        let chromeCloneRoot = darwinRoot
            .appendingPathComponent("X/com.google.Chrome.code_sign_clone", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: chromeCloneRoot, withIntermediateDirectories: true)

        let newestClone = chromeCloneRoot.appendingPathComponent("code_sign_clone.newest", isDirectory: true)
        let staleClone1 = chromeCloneRoot.appendingPathComponent("code_sign_clone.stale1", isDirectory: true)
        let staleClone2 = chromeCloneRoot.appendingPathComponent("code_sign_clone.stale2", isDirectory: true)

        try writeSizedFile(in: newestClone, name: "ChromeBin", sizeBytes: 128_000, modifiedAt: now.addingTimeInterval(-3 * 3_600))
        try writeSizedFile(in: staleClone1, name: "ChromeBin", sizeBytes: 256_000, modifiedAt: now.addingTimeInterval(-48 * 3_600))
        try writeSizedFile(in: staleClone2, name: "ChromeBin", sizeBytes: 256_000, modifiedAt: now.addingTimeInterval(-72 * 3_600))

        let config = HiddenSpaceTrapScanner.Configuration(
            homeDirectory: home,
            customDarwinUserRoot: darwinRoot,
            customWorkspaceRoots: [],
            installedApplicationDirectories: [],
            minimumCloneAgeSeconds: 2 * 3_600,
            minimumCloneGroupBytes: 100_000
        )
        let snapshot = HiddenSpaceTrapScanner(configuration: config).scan(
            runningBundleIdentifiers: ["com.google.chrome"],
            now: now
        )

        XCTAssertEqual(snapshot.codeSignCloneGroups.count, 1)
        let group = try XCTUnwrap(snapshot.codeSignCloneGroups.first)
        XCTAssertEqual(group.appDisplayName, "Google Chrome")
        XCTAssertEqual(group.totalCloneCount, 3)
        XCTAssertEqual(group.staleCloneCount, 2)
        XCTAssertFalse(group.staleClonePaths.contains(newestClone.path))
        XCTAssertTrue(group.staleClonePaths.contains(staleClone1.path))
        XCTAssertTrue(group.staleClonePaths.contains(staleClone2.path))

        // Mutator skips any clone that still has an open file in lsof, and recycles truly idle stale clones
        let recycledBox = SendableStringArrayBox()
        let openFileInsideStale1 = staleClone1.appendingPathComponent("ChromeBin").path
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customDarwinUserRoot: darwinRoot,
            openFilesProbe: {
                AgentWorkspaceOpenFileProbe.Result(
                    records: [AgentWorkspaceOpenFile(processID: 999, commandName: "Google Chrome", path: openFileInsideStale1)],
                    succeeded: true,
                    diagnostic: ""
                )
            },
            itemRecycler: { url in
                recycledBox.append(url.standardizedFileURL.path)
                return nil
            }
        )

        let outcome = try await mutator.trashStaleCodeSignClones(
            groups: [group],
            minimumCloneAgeSeconds: 2 * 3_600,
            now: now
        )
        XCTAssertEqual(outcome.movedItemCount, 1)
        XCTAssertEqual(outcome.skippedActiveCount, 1)
        XCTAssertEqual(recycledBox.values, [staleClone2.standardizedFileURL.path])
    }

    func testProjectBuildCacheScannerFindsTurborepoCacheWithoutTouchingSourceCode() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = tempRoot.appendingPathComponent("home", isDirectory: true)
        let workspace = home.appendingPathComponent("Documents/CGK混打", isDirectory: true)
        let project = workspace.appendingPathComponent("ai-quest", isDirectory: true)
        try FileManager.default.createDirectory(at: project.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data("{\"name\":\"ai-quest\"}".utf8).write(to: project.appendingPathComponent("package.json"))
        try Data("export const main = 1;\n".utf8).write(to: project.appendingPathComponent("src/index.ts"))

        let turboCache = project.appendingPathComponent(".turbo/cache", isDirectory: true)
        try writeSizedFile(in: turboCache, name: "hash-a.tar.zst", sizeBytes: 400_000, modifiedAt: now.addingTimeInterval(-10 * 86_400))
        try setDirectoryMtime(turboCache, date: now.addingTimeInterval(-10 * 86_400))

        let config = HiddenSpaceTrapScanner.Configuration(
            homeDirectory: home,
            customDarwinUserRoot: tempRoot.appendingPathComponent("empty-darwin"),
            customWorkspaceRoots: [home.appendingPathComponent("Documents", isDirectory: true)],
            installedApplicationDirectories: [],
            minimumProjectCacheIdleSeconds: 1_800,
            minimumProjectCacheBytes: 100_000
        )
        let snapshot = HiddenSpaceTrapScanner(configuration: config).scan(runningBundleIdentifiers: [], now: now)

        XCTAssertEqual(snapshot.projectBuildCaches.count, 1)
        let item = try XCTUnwrap(snapshot.projectBuildCaches.first)
        XCTAssertEqual(item.projectName, "ai-quest")
        XCTAssertEqual(item.kind, .turborepoCache)
        XCTAssertGreaterThanOrEqual(item.allocatedBytes, 350_000)

        let recycledBox = SendableStringArrayBox()
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customWorkspaceRoots: [home.appendingPathComponent("Documents", isDirectory: true)],
            openFilesProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "")
            },
            itemRecycler: { url in
                recycledBox.append(url.standardizedFileURL.path)
                return nil
            }
        )
        let outcome = try await mutator.trashProjectBuildCaches(items: [item], now: now)
        XCTAssertEqual(outcome.movedItemCount, 1)
        XCTAssertEqual(recycledBox.values, [turboCache.standardizedFileURL.path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: project.appendingPathComponent("src/index.ts").path))
    }

    func testOrphanedAppSupportDistinguishesNeteaseMusicFromUninstalledNeteaseGameLauncher() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = tempRoot.appendingPathComponent("home", isDirectory: true)
        let appsDir = tempRoot.appendingPathComponent("Applications", isDirectory: true)
        let appSupport = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)

        // Installed NeteaseMusic.app (com.netease.163music) MUST NOT mask com.netease.yysls.launcher!
        try createMockAppBundle(
            in: appsDir,
            appName: "NeteaseMusic.app",
            bundleID: "com.netease.163music",
            displayName: "网易云音乐"
        )
        let musicSupport = appSupport.appendingPathComponent("com.netease.163music", isDirectory: true)
        let gameSupport = appSupport.appendingPathComponent("com.netease.yysls.launcher", isDirectory: true)
        try writeSizedFile(in: musicSupport, name: "cache.bin", sizeBytes: 300_000, modifiedAt: now.addingTimeInterval(-20 * 86_400))
        try writeSizedFile(in: gameSupport, name: "pak0.pak", sizeBytes: 512_000, modifiedAt: now.addingTimeInterval(-60 * 86_400))

        let config = HiddenSpaceTrapScanner.Configuration(
            homeDirectory: home,
            customDarwinUserRoot: tempRoot.appendingPathComponent("empty-darwin"),
            customWorkspaceRoots: [],
            installedApplicationDirectories: [appsDir],
            hasFullDiskAccess: false,
            minimumOrphanAppSupportBytes: 200_000
        )
        let snapshot = HiddenSpaceTrapScanner(configuration: config).scan(runningBundleIdentifiers: [], now: now)

        XCTAssertEqual(snapshot.orphanedAppSupportItems.count, 1)
        let orphan = try XCTUnwrap(snapshot.orphanedAppSupportItems.first)
        XCTAssertEqual(orphan.folderName, "com.netease.yysls.launcher")
        XCTAssertEqual(orphan.displayName, "《燕云十六声》游戏启动器数据包")
        XCTAssertTrue(orphan.isConfirmedUninstalled)
    }

    func testLocalModelLedgerAndSpaceAdvisorDiscoverDotMLXServeAndZeroDoubleCount() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = tempRoot.appendingPathComponent("home", isDirectory: true)
        let mlxModelDir = home.appendingPathComponent(".mlx-serve/models/Qwen4-Test-MLX-4bit", isDirectory: true)
        try FileManager.default.createDirectory(at: mlxModelDir, withIntermediateDirectories: true)

        let configJSON = """
        {"architectures":["Qwen4ExpForConditionalGeneration"],"model_type":"qwen4_exp","quantization":{"bits":4}}
        """
        try Data(configJSON.utf8).write(to: mlxModelDir.appendingPathComponent("config.json"))
        try writeSizedFile(in: mlxModelDir, name: "model-00001.safetensors", sizeBytes: 300_000, modifiedAt: now.addingTimeInterval(-30 * 86_400))

        let ledger = LocalModelStorageInspector().inspect(homeDirectory: home)
        XCTAssertEqual(ledger.entries.count, 1)
        let discoveredModel = try XCTUnwrap(ledger.entries.first)
        XCTAssertEqual(discoveredModel.source, .mlxDirectory)
        XCTAssertEqual(discoveredModel.displayName, "Qwen4-Test-MLX-4bit")

        // Verify SpaceSavingAdvisor surfaces safe traps without double counting + surfaces Trash reminder + large model card
        let largeModelEntry = LocalModelStorageEntry(
            id: "mlx:/demo/.mlx-serve/models/BigModel",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "BigModel-100B-4bit",
            displayLocation: "~/.mlx-serve/models/BigModel",
            locationPath: home.appendingPathComponent(".mlx-serve/models/BigModel").path,
            logicalBytes: 50_000_000_000,
            exclusiveBytes: 50_000_000_000,
            quantization: "4-bit",
            modifiedAt: now.addingTimeInterval(-80 * 86_400)
        )
        let syntheticLedger = LocalModelStorageLedgerSnapshot(
            entries: [largeModelEntry],
            orphanBlobs: [],
            issues: [],
            ollamaGraphIsComplete: true,
            totalPhysicalBytes: 50_000_000_000
        )
        let trapSnap = HiddenSpaceTrapSnapshot(
            capturedAt: now,
            codeSignCloneGroups: [
                CodeSignCloneTrapGroup(
                    id: "/var/folders/x/com.google.Chrome.code_sign_clone",
                    bundleIdentifier: "com.google.Chrome",
                    appDisplayName: "Google Chrome",
                    containerPath: "/var/folders/x/com.google.Chrome.code_sign_clone",
                    totalCloneCount: 10,
                    staleClonePaths: ["/var/folders/x/com.google.Chrome.code_sign_clone/code_sign_clone.1"],
                    reclaimableBytes: 15_000_000_000,
                    oldestModifiedAt: nil,
                    latestModifiedAt: nil
                )
            ],
            projectBuildCaches: [
                ProjectBuildCacheTrapItem(
                    id: "/Users/test/ai-quest/.turbo/cache",
                    projectName: "ai-quest",
                    projectPath: "/Users/test/ai-quest",
                    cachePath: "/Users/test/ai-quest/.turbo/cache",
                    kind: .turborepoCache,
                    allocatedBytes: 25_000_000_000,
                    lastModifiedAt: now.addingTimeInterval(-20 * 86_400)
                )
            ],
            orphanedAppSupportItems: [
                OrphanedAppSupportTrapItem(
                    id: "/Users/test/Library/Application Support/com.netease.yysls.launcher",
                    folderName: "com.netease.yysls.launcher",
                    displayName: "《燕云十六声》游戏启动器数据包",
                    directoryPath: "/Users/test/Library/Application Support/com.netease.yysls.launcher",
                    allocatedBytes: 60_000_000_000,
                    lastModifiedAt: now.addingTimeInterval(-90 * 86_400),
                    isConfirmedUninstalled: true
                )
            ],
            trashEvidence: TrashPendingSpaceEvidence(
                measuredTrashBytes: nil,
                measuredItemCount: 0,
                recentCleanNestMovedBytes: 30_000_000_000,
                trashIsTCCRestricted: true
            )
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: syntheticLedger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            hiddenTraps: trapSnap,
            now: now
        )

        XCTAssertEqual(report.safeImmediateBytes, 40_000_000_000)
        XCTAssertEqual(report.safeCleanupPlan.totalSafeBytes, 40_000_000_000)
        XCTAssertEqual(report.safeTrapHighlights.count, 2)
        XCTAssertEqual(report.reviewableAssetBytes, 110_000_000_000)
        XCTAssertTrue(report.trashEvidence.shouldHighlightReminder)
        XCTAssertEqual(report.trashEvidence.effectivePendingBytes, 30_000_000_000)
        XCTAssertTrue(report.heavyDecisions.contains {
            if case .orphanedAppSupport = $0.kind { return true }
            return false
        })
        XCTAssertTrue(report.heavyDecisions.contains {
            if case .individualLocalModel = $0.kind { return true }
            return false
        })
    }

    func testMutatorRejectsOrgNamespaceModelDirectoryAndProtectsActiveSubtreeBuildCache() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestTrapSafety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let now = Date()
        let oldDate = now.addingTimeInterval(-7 * 86_400)
        let recentDate = now.addingTimeInterval(-30)

        // 1. Create an `<org>` parent folder (`~/.mlx-serve/models/mlx-community/ModelA/weights.safetensors`)
        let orgDir = tempRoot.appendingPathComponent(".mlx-serve/models/mlx-community", isDirectory: true)
        let leafDir = orgDir.appendingPathComponent("ModelA", isDirectory: true)
        try writeSizedFile(in: leafDir, name: "weights.safetensors", sizeBytes: 4_096, modifiedAt: oldDate)

        let recycledPaths = SendableStringArrayBox()
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: tempRoot,
            customWorkspaceRoots: [tempRoot],
            openFilesProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "")
            },
            itemRecycler: { url in
                recycledPaths.append(url.standardizedFileURL.path)
                return url
            }
        )

        // Attempting to trash the `<org>` namespace container must fail closed
        do {
            _ = try await mutator.trashLocalModelDirectory(
                path: orgDir.path,
                displayName: "mlx-community",
                estimatedBytes: 4_096
            )
            XCTFail("Expected org container directory to be rejected")
        } catch {
            // Expected outsideVerifiedBoundary
        }

        // Trashing the actual leaf model directory succeeds
        let leafOutcome = try await mutator.trashLocalModelDirectory(
            path: leafDir.path,
            displayName: "mlx-community/ModelA",
            estimatedBytes: 4_096
        )
        XCTAssertEqual(leafOutcome.movedItemCount, 1)

        // 2. Build cache with old top-level mtime but recently modified nested file must be skipped
        let projDir = tempRoot.appendingPathComponent("Projects/web-app", isDirectory: true)
        let nextCacheDir = projDir.appendingPathComponent(".next/cache", isDirectory: true)
        let webpackSubDir = nextCacheDir.appendingPathComponent("webpack/client", isDirectory: true)
        try writeSizedFile(in: webpackSubDir, name: "0.pack", sizeBytes: 8_192, modifiedAt: recentDate)
        try setDirectoryMtime(nextCacheDir, date: oldDate)

        let cacheItem = ProjectBuildCacheTrapItem(
            id: nextCacheDir.path,
            projectName: "web-app",
            projectPath: projDir.path,
            cachePath: nextCacheDir.path,
            kind: .turborepoCache,
            allocatedBytes: 8_192,
            lastModifiedAt: oldDate
        )
        let cacheOut = try await mutator.trashProjectBuildCaches(
            items: [cacheItem],
            minimumIdleSeconds: 1_800,
            now: now
        )
        XCTAssertEqual(cacheOut.movedItemCount, 0)
        XCTAssertEqual(cacheOut.skippedActiveCount, 1)
    }

    // MARK: - Helpers

    private func writeSizedFile(in directory: URL, name: String, sizeBytes: Int, modifiedAt: Date) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent(name)
        let data = Data(repeating: 0x5A, count: sizeBytes)
        try data.write(to: fileURL)
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: fileURL.path)
        try setDirectoryMtime(directory, date: modifiedAt)
    }

    private func setDirectoryMtime(_ directory: URL, date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: directory.path)
    }

    private func createMockAppBundle(
        in directory: URL,
        appName: String,
        bundleID: String,
        displayName: String
    ) throws {
        let contentsDir = directory
            .appendingPathComponent(appName, isDirectory: true)
            .appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsDir, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleName": displayName,
            "CFBundleDisplayName": displayName,
            "CFBundleExecutable": "MockExec"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))
    }
}

private final class SendableStringArrayBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ value: String) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNestMutation

final class SpaceSavingAdvisorTests: XCTestCase {
    private var tempDirectories: [URL] = []

    override func tearDownWithError() throws {
        for dir in tempDirectories.reversed() {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
    }

    func testDirectlyProtectedTargetAllowsHomeAndVolumeRootWhileBlockingLeafProtectedDirs() {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        XCTAssertFalse(
            DiskPrivacyPolicy.isDirectlyProtectedTarget(root: URL(fileURLWithPath: "/"), homeDirectory: home)
        )
        XCTAssertFalse(
            DiskPrivacyPolicy.isDirectlyProtectedTarget(root: home, homeDirectory: home)
        )
        XCTAssertFalse(
            DiskPrivacyPolicy.isDirectlyProtectedTarget(
                root: home.appendingPathComponent("Library", isDirectory: true),
                homeDirectory: home
            )
        )
        XCTAssertFalse(
            DiskPrivacyPolicy.isDirectlyProtectedTarget(
                root: home.appendingPathComponent("Library/Developer", isDirectory: true),
                homeDirectory: home
            )
        )
        XCTAssertTrue(
            DiskPrivacyPolicy.isDirectlyProtectedTarget(
                root: home.appendingPathComponent("Library/Containers", isDirectory: true),
                homeDirectory: home
            )
        )
        XCTAssertTrue(
            DiskPrivacyPolicy.isDirectlyProtectedTarget(
                root: home.appendingPathComponent("Library/Application Support/Claude", isDirectory: true),
                homeDirectory: home
            )
        )
    }

    func testDiskAnalyzerSkipsProtectedSubtreesWithoutFDAAndInvalidatesCacheOnceFDAGranted() async throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-fda-test-\(UUID().uuidString)", isDirectory: true)
        tempDirectories.append(fakeHome)

        let devDir = fakeHome.appendingPathComponent("Library/Developer", isDirectory: true)
        let protectedDir = fakeHome.appendingPathComponent("Library/Containers/com.example.demo", isDirectory: true)
        try FileManager.default.createDirectory(at: devDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: protectedDir, withIntermediateDirectories: true)

        let devPayload = Data(repeating: 0x41, count: 65_536)
        let protectedPayload = Data(repeating: 0x42, count: 131_072)
        try devPayload.write(to: devDir.appendingPathComponent("build.bin"))
        try protectedPayload.write(to: protectedDir.appendingPathComponent("sandbox.bin"))

        let analyzer = NativeDiskAnalyzer()
        let now = Date()

        // 1. Scan fakeHome WITHOUT Full Disk Access -> must succeed, measure Library/Developer, and skip Library/Containers
        let outcomeWithoutFDA = try await analyzer.analyze(
            root: fakeHome,
            cache: DiskScanCacheStore(),
            mode: .reuseFreshCache,
            homeDirectory: fakeHome,
            includeProtectedLocations: false,
            now: now
        )
        XCTAssertGreaterThan(outcomeWithoutFDA.report.totalBytes, 0)
        XCTAssertEqual(outcomeWithoutFDA.coverage.skippedProtectedSubtreeCount, 1)
        XCTAssertEqual(outcomeWithoutFDA.coverage.statusLabel, "免授权有界遍历")

        // 2. Scan fakeHome WITH Full Disk Access passing the previous cache -> must NOT reuse the partial cache!
        let outcomeWithFDA = try await analyzer.analyze(
            root: fakeHome,
            cache: outcomeWithoutFDA.updatedCache,
            mode: .reuseFreshCache,
            homeDirectory: fakeHome,
            includeProtectedLocations: true,
            now: now.addingTimeInterval(5)
        )
        XCTAssertEqual(outcomeWithFDA.coverage.skippedProtectedSubtreeCount, 0)
        XCTAssertGreaterThan(outcomeWithFDA.report.totalBytes, outcomeWithoutFDA.report.totalBytes)
    }

    func testSpaceSavingAdvisorDeduplicatesAndPartitionsTiersAccurately() {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        let volume = DiskVolumeSnapshot(
            selectedRoot: URL(fileURLWithPath: "/"),
            volumeRoot: URL(fileURLWithPath: "/"),
            volumeName: "Macintosh HD",
            totalBytes: 1_000_000_000_000,
            availableBytes: 140_000_000_000,
            availableForImportantUsageBytes: 162_000_000_000,
            selectedRootIsVolumeRoot: true
        )

        let recommendedCandidate = CleanupCandidate(
            id: "/Users/tester/Library/Developer/Xcode/DerivedData/Demo",
            name: "Demo",
            url: home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Demo"),
            kind: .developer,
            allocatedBytes: 2_000_000_000,
            modifiedAt: Date().addingTimeInterval(-86_400 * 14),
            isRecommended: true,
            detail: "DerivedData"
        )
        let reviewCandidate = CleanupCandidate(
            id: "/Users/tester/Downloads/Installer.dmg",
            name: "Installer.dmg",
            url: home.appendingPathComponent("Downloads/Installer.dmg"),
            kind: .installer,
            allocatedBytes: 800_000_000,
            modifiedAt: Date().addingTimeInterval(-86_400 * 40),
            isRecommended: false,
            detail: "DMG"
        )

        let containerSnapshot = ContainerSimulatorSnapshot(
            capturedAt: Date(),
            virtualDisks: [
                ContainerVirtualDiskFootprint(
                    engine: .dockerDesktop,
                    path: "~/Library/Containers/com.docker.docker/Data/vms",
                    exists: true,
                    allocatedBytes: 28_000_000_000,
                    logicalBytes: 64_000_000_000,
                    fileCount: 2
                )
            ],
            dockerDaemon: DockerDaemonAudit(
                status: .running,
                executablePath: "/usr/local/bin/docker",
                categories: [],
                danglingImageCount: 2,
                danglingImageBytes: 1_500_000_000,
                buildCacheReclaimableBytes: 2_500_000_000,
                runningContainerCount: 1,
                diagnostic: "ok"
            ),
            simulator: SimulatorDeepAudit(
                simctlExecutablePath: "/usr/bin/xcrun",
                totalDeviceCount: 4,
                bootedDeviceCount: 0,
                unavailableDeviceCount: 1,
                unavailableShutdownCount: 1,
                unavailableBytes: 1_000_000_000,
                availableDevicesBytes: 4_000_000_000,
                coreSimulatorCachePath: "~/Library/Developer/CoreSimulator/Caches",
                coreSimulatorCacheBytes: 500_000_000,
                topDevices: [],
                runtimes: [],
                runtimeTotalBytes: 0,
                runtimeDeletableBytes: 0,
                diagnostic: "ok"
            )
        )

        let unlockedModel = LocalModelStorageEntry(
            id: "model-1",
            source: .ollama,
            format: .ollamaManifest,
            displayName: "qwen2.5:32b",
            ollamaTag: "qwen2.5:32b",
            displayLocation: "~/.ollama/models",
            logicalBytes: 20_000_000_000,
            exclusiveBytes: 14_000_000_000,
            sharedBytes: 6_000_000_000,
            sharedLayerCount: 2,
            lockReasons: [],
            canRemoveWithOllamaCLI: true
        )
        let lockedModel = LocalModelStorageEntry(
            id: "model-2",
            source: .ollama,
            format: .ollamaManifest,
            displayName: "qwen2.5:7b",
            ollamaTag: "qwen2.5:7b",
            displayLocation: "~/.ollama/models",
            logicalBytes: 5_000_000_000,
            exclusiveBytes: 5_000_000_000,
            sharedBytes: 0,
            sharedLayerCount: 0,
            lockReasons: [LocalModelStorageLockReason(kind: .runningRuntime, detail: "running")],
            canRemoveWithOllamaCLI: true
        )
        let modelLedger = LocalModelStorageLedgerSnapshot(
            entries: [unlockedModel, lockedModel],
            orphanBlobs: [],
            issues: [],
            ollamaGraphIsComplete: true,
            totalPhysicalBytes: 25_000_000_000
        )

        let largeUserApp = InstalledApplication(
            name: "Xcode",
            bundleIdentifier: "com.example.heavyide",
            version: "16.0",
            url: URL(fileURLWithPath: "/Applications/HeavyIDE.app"),
            allocatedBytes: 8_000_000_000,
            modifiedAt: Date()
        )
        let systemApp = InstalledApplication(
            name: "Safari",
            bundleIdentifier: "com.apple.Safari",
            version: "18.0",
            url: URL(fileURLWithPath: "/System/Applications/Safari.app"),
            allocatedBytes: 2_000_000_000,
            modifiedAt: Date()
        )

        // SystemData report includes both an already-covered ID ("docker") and an uncovered ID ("cargo")
        let dockerLoc = SystemDataCatalog.locations.first { $0.id == "docker" }!
        let cargoLoc = SystemDataCatalog.locations.first { $0.id == "cargo" }!
        let systemData = SystemDataReport(
            items: [
                SystemDataItem(location: dockerLoc, url: dockerLoc.url(in: home), status: .measured, allocatedBytes: 28_000_000_000),
                SystemDataItem(location: cargoLoc, url: cargoLoc.url(in: home), status: .measured, allocatedBytes: 3_000_000_000)
            ],
            volume: volume
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: volume,
            cleanupCandidates: [recommendedCandidate, reviewCandidate],
            containerSnapshot: containerSnapshot,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: modelLedger,
            applications: [largeUserApp, systemApp],
            systemData: systemData,
            diskReport: nil
        )

        // Safe immediate: 2.0 GB (recommended cleanup) + 4.0 GB (docker safe) + 1.5 GB (sim safe) = 7.5 GB
        XCTAssertEqual(report.safeImmediateBytes, 7_500_000_000)
        // Reviewable: 0.8 GB (review cleanup) + 14.0 GB (unlocked model exclusiveBytes only!) + 8.0 GB (HeavyIDE only) + 3.0 GB (cargo only, docker skipped!) = 25.8 GB
        XCTAssertEqual(report.reviewableAssetBytes, 25_800_000_000)
        XCTAssertEqual(report.apfsPurgeableBytes, 22_000_000_000)
        XCTAssertEqual(report.projectedAvailableBytesAfterSafeCleanup, 147_500_000_000)
        XCTAssertTrue(report.recommendations.contains { $0.id == "apfs-purgeable-disclosure" })
        XCTAssertTrue(report.recommendations.contains { $0.id == "container-vm-disclosure" })
    }

    func testMultiAgentSlimmingIncludesAllProvidersSafeCachesAndOptionalSandboxVM() {
        let now = Date()
        let kimi = AgentWorkspaceAgentSnapshot(
            provider: .kimi,
            detected: true,
            artifacts: [
                AgentWorkspaceArtifact(
                    id: "kimi:caches",
                    provider: .kimi,
                    kind: .caches,
                    sourcePaths: ["/Users/tester/Library/Caches/kimi-code"],
                    allocatedBytes: 1_370_000_000,
                    logicalBytes: 1_370_000_000,
                    fileCount: 400,
                    directoryCount: 12,
                    activeFileCount: 0,
                    recentlyModifiedFileCount: 0,
                    oldFileCount: 200,
                    previewBytes: 0,
                    largestFileBytes: 50_000_000,
                    largestFilePath: nil,
                    latestModificationDate: now.addingTimeInterval(-86_400 * 10),
                    disposition: .regenerable,
                    protectionReasons: [],
                    isComplete: true,
                    diagnostic: nil
                ),
                AgentWorkspaceArtifact(
                    id: "kimi:activeSessions",
                    provider: .kimi,
                    kind: .activeSessions,
                    sourcePaths: ["/Users/tester/Library/Application Support/kimi-desktop/daimon-share"],
                    allocatedBytes: 1_500_000_000,
                    logicalBytes: 1_500_000_000,
                    fileCount: 120,
                    directoryCount: 8,
                    activeFileCount: 2,
                    recentlyModifiedFileCount: 1,
                    oldFileCount: 50,
                    previewBytes: 0,
                    largestFileBytes: 80_000_000,
                    largestFilePath: nil,
                    latestModificationDate: now,
                    disposition: .protected,
                    protectionReasons: ["活跃使用中"],
                    isComplete: true,
                    diagnostic: nil
                )
            ]
        )

        let claude = AgentWorkspaceAgentSnapshot(
            provider: .claude,
            detected: true,
            artifacts: [
                AgentWorkspaceArtifact(
                    id: "claude:caches",
                    provider: .claude,
                    kind: .caches,
                    sourcePaths: ["/Users/tester/Library/Application Support/Claude/Cache"],
                    allocatedBytes: 700_000_000,
                    logicalBytes: 700_000_000,
                    fileCount: 300,
                    directoryCount: 5,
                    activeFileCount: 0,
                    recentlyModifiedFileCount: 0,
                    oldFileCount: 100,
                    previewBytes: 700_000_000,
                    largestFileBytes: 40_000_000,
                    largestFilePath: nil,
                    latestModificationDate: now.addingTimeInterval(-86_400 * 5),
                    disposition: .regenerable,
                    protectionReasons: [],
                    isComplete: true,
                    diagnostic: nil
                ),
                AgentWorkspaceArtifact(
                    id: "claude:virtualMachines",
                    provider: .claude,
                    kind: .virtualMachines,
                    sourcePaths: ["/Users/tester/Library/Application Support/Claude/claude-code-vm"],
                    allocatedBytes: 250_000_000,
                    logicalBytes: 250_000_000,
                    fileCount: 6,
                    directoryCount: 2,
                    activeFileCount: 0,
                    recentlyModifiedFileCount: 0,
                    oldFileCount: 6,
                    previewBytes: 0,
                    largestFileBytes: 240_000_000,
                    largestFilePath: nil,
                    latestModificationDate: now.addingTimeInterval(-86_400 * 45),
                    disposition: .keep,
                    protectionReasons: [],
                    isComplete: true,
                    diagnostic: nil
                ),
                AgentWorkspaceArtifact(
                    id: "claude:activeSessions",
                    provider: .claude,
                    kind: .activeSessions,
                    sourcePaths: ["/Users/tester/.claude/projects"],
                    allocatedBytes: 300_000_000,
                    logicalBytes: 300_000_000,
                    fileCount: 90,
                    directoryCount: 10,
                    activeFileCount: 0,
                    recentlyModifiedFileCount: 0,
                    oldFileCount: 10,
                    previewBytes: 0,
                    largestFileBytes: 20_000_000,
                    largestFilePath: nil,
                    latestModificationDate: now.addingTimeInterval(-86_400 * 2),
                    disposition: .keep,
                    protectionReasons: [],
                    isComplete: true,
                    diagnostic: nil
                )
            ]
        )

        let agentSnap = AgentWorkspaceSnapshot(
            capturedAt: now,
            previousCapturedAt: nil,
            agents: [kimi, claude],
            alerts: [],
            openFileProbeSucceeded: true,
            diagnostic: "ok"
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: agentSnap,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )

        XCTAssertEqual(report.safeCleanupPlan.agentSafeCacheBytes, 2_070_000_000)
        XCTAssertEqual(Set(report.safeCleanupPlan.agentSafeCacheProviderNames), Set(["Kimi", "Claude"]))
        XCTAssertEqual(report.agentSlimming?.detectedAgentCount, 2)
        XCTAssertEqual(report.agentSlimming?.preservedCoreBytes, 1_800_000_000)
        XCTAssertEqual(report.agentSlimming?.optionalItems.count, 1)
        XCTAssertEqual(report.agentSlimming?.optionalItems.first?.title, "Claude 隔离沙盒虚拟机")
        XCTAssertEqual(report.agentSlimming?.optionalItems.first?.idleDays, 45)
        XCTAssertFalse(report.agentSlimming?.optionalItems.first?.isLockedByActivity ?? true)
    }

    func testSimulatorRuntimeMemoryJoggerSurfacesBootedCustomDeviceAndTokenValidation() {
        XCTAssertTrue(ContainerSimulatorMutator.isValidSimulatorRuntimeToken("D574FB2D-9F2D-49FC-9DC8-F08575934D5F"))
        XCTAssertTrue(ContainerSimulatorMutator.isValidSimulatorRuntimeToken("com.apple.CoreSimulator.SimRuntime.iOS-27-2"))
        XCTAssertFalse(ContainerSimulatorMutator.isValidSimulatorRuntimeToken("all"))
        XCTAssertFalse(ContainerSimulatorMutator.isValidSimulatorRuntimeToken("ALL"))
        XCTAssertFalse(ContainerSimulatorMutator.isValidSimulatorRuntimeToken("-f"))
        XCTAssertFalse(ContainerSimulatorMutator.isValidSimulatorRuntimeToken("id;rm -rf"))

        let now = Date()
        let runtime = SimulatorRuntimeRecord(
            id: "D574FB2D-9F2D-49FC-9DC8-F08575934D5F",
            runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-27-2",
            platformName: "iOS",
            version: "27.2",
            build: "24B8117",
            sizeBytes: 8_315_434_484,
            state: "Ready",
            deletable: true,
            lastUsedAt: now.addingTimeInterval(-86_400 * 5)
        )
        let bootedCustomDevice = SimulatorDeviceRecord(
            id: "44BE5C7B-0BB3",
            name: "天枢内测",
            runtimeDisplayName: "iOS 27 2",
            state: "Booted",
            isAvailable: true,
            dataBytes: 512_000_000,
            dataPath: nil
        )
        let dockerStopped = ContainerVirtualDiskFootprint(
            engine: .dockerDesktop,
            path: "/Users/tester/Library/Containers/com.docker.docker/Data/vms",
            exists: true,
            allocatedBytes: 28_990_000_000,
            logicalBytes: 994_662_416_384,
            fileCount: 2,
            lastModifiedAt: now.addingTimeInterval(-86_400 * 123),
            isEngineRunning: false,
            forensicClues: ["虚拟磁盘文件：Docker.raw"]
        )
        let appleStopped = ContainerVirtualDiskFootprint(
            engine: .appleContainer,
            path: "/Users/tester/Library/Application Support/com.apple.container",
            exists: true,
            allocatedBytes: 1_370_000_000,
            logicalBytes: 1_370_000_000,
            fileCount: 39,
            lastModifiedAt: now.addingTimeInterval(-86_400 * 172),
            isEngineRunning: false,
            forensicClues: ["容器目录：dy-api", "无独立持久化数据卷"]
        )

        let snap = ContainerSimulatorSnapshot(
            capturedAt: now,
            virtualDisks: [dockerStopped, appleStopped],
            dockerDaemon: DockerDaemonAudit(
                status: .offline,
                executablePath: nil,
                categories: [],
                danglingImageCount: 0,
                danglingImageBytes: 0,
                buildCacheReclaimableBytes: 0,
                runningContainerCount: 0,
                diagnostic: "offline"
            ),
            simulator: SimulatorDeepAudit(
                simctlExecutablePath: "/Applications/Xcode.app/Contents/Developer/usr/bin/simctl",
                totalDeviceCount: 1,
                bootedDeviceCount: 1,
                unavailableDeviceCount: 0,
                unavailableShutdownCount: 0,
                unavailableBytes: 0,
                availableDevicesBytes: 512_000_000,
                coreSimulatorCachePath: "/Users/tester/Library/Developer/CoreSimulator/Caches",
                coreSimulatorCacheBytes: 0,
                topDevices: [bootedCustomDevice],
                runtimes: [runtime],
                runtimeTotalBytes: 8_315_434_484,
                runtimeDeletableBytes: 8_315_434_484,
                diagnostic: "booted"
            )
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: snap,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )

        let simDecision = report.heavyDecisions.first { $0.id.contains("D574FB2D") }
        XCTAssertNotNil(simDecision)
        XCTAssertTrue(simDecision?.memoryClue.contains("天枢内测") == true)
        XCTAssertTrue(simDecision?.statusTag.contains("后台运行中：天枢内测") == true)
        XCTAssertEqual(simDecision?.secondaryActionTitle, "仅关停后台虚拟手机")

        let appleDecision = report.heavyDecisions.first { $0.id == "heavy-vm-apple_container" }
        XCTAssertNotNil(appleDecision)
        XCTAssertTrue(appleDecision?.memoryClue.contains("dy-api") == true)
        XCTAssertTrue(appleDecision?.statusTag.contains("172 天") == true)
        XCTAssertFalse(appleDecision?.isActiveOrLocked ?? true)
    }

    func testTrashStoppedVirtualDiskFailsClosedWhenRunningOrOpenAndSucceedsWhenIdle() async throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-vm-trash-\(UUID().uuidString)", isDirectory: true)
        tempDirectories.append(fakeHome)

        let dockerVMs = fakeHome.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms/0/data", isDirectory: true)
        try FileManager.default.createDirectory(at: dockerVMs, withIntermediateDirectories: true)
        let rawDisk = dockerVMs.appendingPathComponent("Docker.raw")
        try Data(repeating: 0x5A, count: 32_768).write(to: rawDisk)

        let recycledBox = NSLockBox<[URL]>([])

        // 1. Fails closed when engine is running
        let runningMutator = ContainerSimulatorMutator(
            homeDirectory: fakeHome,
            activeEnginesProbe: { [.dockerDesktop] },
            openFilesProbe: { .init(records: [], succeeded: true, diagnostic: "ok") },
            itemRecycler: { url in
                recycledBox.withLock { $0.append(url) }
                return url
            }
        )
        do {
            _ = try await runningMutator.trashStoppedVirtualDisk(engine: .dockerDesktop)
            XCTFail("Expected activeWorkloadLocked when engine is running")
        } catch let error as ContainerSimulatorMutationError {
            if case .activeWorkloadLocked = error {} else {
                XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertTrue(recycledBox.withLock { $0.isEmpty })

        // 2. Fails closed when a file inside vms is open
        let openFileMutator = ContainerSimulatorMutator(
            homeDirectory: fakeHome,
            activeEnginesProbe: { [] },
            openFilesProbe: {
                .init(
                    records: [AgentWorkspaceOpenFile(processID: 999, commandName: "qemu", path: rawDisk.path)],
                    succeeded: true,
                    diagnostic: "ok"
                )
            },
            itemRecycler: { url in
                recycledBox.withLock { $0.append(url) }
                return url
            }
        )
        do {
            _ = try await openFileMutator.trashStoppedVirtualDisk(engine: .dockerDesktop)
            XCTFail("Expected activeWorkloadLocked when file is open")
        } catch let error as ContainerSimulatorMutationError {
            if case .activeWorkloadLocked = error {} else {
                XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertTrue(recycledBox.withLock { $0.isEmpty })

        // 3. Succeeds and recycles canonical vms folder when stopped & 0 open files
        let idleMutator = ContainerSimulatorMutator(
            homeDirectory: fakeHome,
            activeEnginesProbe: { [] },
            openFilesProbe: { .init(records: [], succeeded: true, diagnostic: "ok") },
            itemRecycler: { url in
                recycledBox.withLock { $0.append(url) }
                return url
            }
        )
        let outcome = try await idleMutator.trashStoppedVirtualDisk(engine: .dockerDesktop)
        XCTAssertGreaterThan(outcome.estimatedBytes, 0)
        let recycled = recycledBox.withLock { $0 }
        XCTAssertEqual(recycled.count, 1)
        XCTAssertEqual(
            recycled.first?.standardizedFileURL.path,
            fakeHome.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms").standardizedFileURL.path
        )
    }

    func testAgentSafeCacheMutatorRecyclesSettledCachesWhileProtectingRecentAndSessions() async throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-agent-cache-\(UUID().uuidString)", isDirectory: true)
        tempDirectories.append(fakeHome)

        let kimiCacheRoot = fakeHome.appendingPathComponent("Library/Caches/kimi-code", isDirectory: true)
        let settledBucket = kimiCacheRoot.appendingPathComponent("http-cache-v1", isDirectory: true)
        let recentBucket = kimiCacheRoot.appendingPathComponent("active-write", isDirectory: true)
        let sneakAuthDir = kimiCacheRoot.appendingPathComponent("oauth_tokens", isDirectory: true)
        try FileManager.default.createDirectory(at: settledBucket, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: recentBucket, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sneakAuthDir, withIntermediateDirectories: true)

        let settledFile = settledBucket.appendingPathComponent("chunk.bin")
        let recentFile = recentBucket.appendingPathComponent("live.bin")
        let authFile = sneakAuthDir.appendingPathComponent("secret.json")
        try Data(repeating: 0x31, count: 16_384).write(to: settledFile)
        try Data(repeating: 0x32, count: 16_384).write(to: recentFile)
        try Data(repeating: 0x33, count: 4_096).write(to: authFile)

        let twoHoursAgo = Date().addingTimeInterval(-7_200)
        try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: settledFile.path)
        try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: authFile.path)

        let snap = AgentWorkspaceSnapshot(
            capturedAt: Date(),
            previousCapturedAt: nil,
            agents: [
                AgentWorkspaceAgentSnapshot(
                    provider: .kimi,
                    detected: true,
                    artifacts: [
                        AgentWorkspaceArtifact(
                            id: "kimi:caches",
                            provider: .kimi,
                            kind: .caches,
                            sourcePaths: [kimiCacheRoot.path],
                            allocatedBytes: 36_864,
                            logicalBytes: 36_864,
                            fileCount: 3,
                            directoryCount: 3,
                            activeFileCount: 0,
                            recentlyModifiedFileCount: 0,
                            oldFileCount: 1,
                            previewBytes: 0,
                            largestFileBytes: 16_384,
                            largestFilePath: nil,
                            latestModificationDate: twoHoursAgo,
                            disposition: .regenerable,
                            protectionReasons: [],
                            isComplete: true,
                            diagnostic: nil
                        )
                    ]
                )
            ],
            alerts: [],
            openFileProbeSucceeded: true,
            diagnostic: "ok"
        )

        let recycledBox = NSLockBox<[String]>([])
        let mutator = AgentSafeCacheMutator(
            homeDirectory: fakeHome,
            minimumSettleSeconds: 900,
            openFilesProbe: { .init(records: [], succeeded: true, diagnostic: "ok") },
            itemRecycler: { url in
                recycledBox.withLock { $0.append(url.lastPathComponent) }
                return url
            }
        )

        let out = try await mutator.trashSafeAgentCaches(snapshot: snap, now: Date())
        XCTAssertEqual(out.movedItemCount, 1)
        XCTAssertEqual(out.skippedActiveCount, 2)
        XCTAssertEqual(recycledBox.withLock { $0 }, ["http-cache-v1"])
    }

    func testDormantProjectArtifactsAddOnceToReviewableAndNeverSafeImmediate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)

        let containerSnapshot = ContainerSimulatorSnapshot(
            capturedAt: now,
            virtualDisks: [],
            dockerDaemon: DockerDaemonAudit(
                status: .running,
                executablePath: "/usr/local/bin/docker",
                categories: [],
                danglingImageCount: 1,
                danglingImageBytes: 1_500_000_000,
                buildCacheReclaimableBytes: 500_000_000,
                runningContainerCount: 0,
                diagnostic: "ok"
            ),
            simulator: SimulatorDeepAudit(
                simctlExecutablePath: "/usr/bin/xcrun",
                totalDeviceCount: 0,
                bootedDeviceCount: 0,
                unavailableDeviceCount: 0,
                unavailableShutdownCount: 0,
                unavailableBytes: 0,
                availableDevicesBytes: 0,
                coreSimulatorCachePath: "~/Library/Developer/CoreSimulator/Caches",
                coreSimulatorCacheBytes: 0,
                topDevices: [],
                runtimes: [],
                runtimeTotalBytes: 0,
                runtimeDeletableBytes: 0,
                diagnostic: "ok"
            )
        )
        let reviewCandidate = CleanupCandidate(
            id: "/Users/tester/Downloads/Installer.dmg",
            name: "Installer.dmg",
            url: home.appendingPathComponent("Downloads/Installer.dmg"),
            kind: .installer,
            allocatedBytes: 800_000_000,
            modifiedAt: now.addingTimeInterval(-86_400 * 40),
            isRecommended: false,
            detail: "DMG"
        )

        let baseline = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [reviewCandidate],
            containerSnapshot: containerSnapshot,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        XCTAssertEqual(baseline.safeImmediateBytes, 2_000_000_000)
        XCTAssertEqual(baseline.reviewableAssetBytes, 800_000_000)
        XCTAssertFalse(baseline.recommendations.contains { $0.id == "project-artifacts-dormant" })

        let dormantBytes: Int64 = 420_000_000
        let dormantProjectRoot = workspace.appendingPathComponent("old-rust", isDirectory: true)
        let dormantTargetURL = dormantProjectRoot.appendingPathComponent("target", isDirectory: true)
        let dormantCandidate = CleanupCandidate(
            id: dormantTargetURL.path,
            name: "old-rust · target",
            url: dormantTargetURL,
            kind: .projectArtifact,
            allocatedBytes: dormantBytes,
            modifiedAt: now.addingTimeInterval(-86_400 * 60),
            isRecommended: false,
            detail: "Rust 构建产物",
            projectArtifactEvidence: ProjectArtifactEvidence(
                workspaceRoot: workspace,
                projectRoot: dormantProjectRoot,
                projectName: "old-rust",
                ecosystem: .rust,
                manifestFilename: "Cargo.toml",
                artifactDirectoryName: "target",
                newestSourceModifiedAt: now.addingTimeInterval(-86_400 * 60),
                inactiveDays: 60,
                gitStatus: .clean,
                isGitWorktree: false,
                lastCommitAt: now.addingTimeInterval(-86_400 * 75),
                activityTier: .dormant,
                tierReasons: [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
            )
        )

        let withDormant = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [reviewCandidate, dormantCandidate],
            containerSnapshot: containerSnapshot,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )

        // Ledger anti-double-counting invariant:
        // safeImmediateBytes is strictly unchanged (+0), reviewableAssetBytes increases by exactly +X (never +2X).
        XCTAssertEqual(withDormant.safeImmediateBytes, baseline.safeImmediateBytes)
        XCTAssertEqual(withDormant.reviewableAssetBytes, baseline.reviewableAssetBytes + dormantBytes)

        let dormantRec = withDormant.recommendations.first { $0.id == "project-artifacts-dormant" }
        XCTAssertNotNil(dormantRec)
        XCTAssertEqual(dormantRec?.tier, .reviewableAssets)
        XCTAssertEqual(dormantRec?.estimatedBytes, dormantBytes)
        XCTAssertEqual(dormantRec?.itemCount, 1)
        XCTAssertEqual(dormantRec?.destination, .cleanupAllReview)

        // Unknown-tier project artifacts remain in general review bucket and do not trigger dormant recommendation.
        let unknownProjectRoot = workspace.appendingPathComponent("non-git-app", isDirectory: true)
        let unknownCandidate = CleanupCandidate(
            id: unknownProjectRoot.appendingPathComponent("node_modules").path,
            name: "non-git-app · node_modules",
            url: unknownProjectRoot.appendingPathComponent("node_modules", isDirectory: true),
            kind: .projectArtifact,
            allocatedBytes: 120_000_000,
            modifiedAt: now.addingTimeInterval(-86_400 * 50),
            isRecommended: false,
            detail: "Node.js 构建产物",
            projectArtifactEvidence: ProjectArtifactEvidence(
                workspaceRoot: workspace,
                projectRoot: unknownProjectRoot,
                projectName: "non-git-app",
                ecosystem: .node,
                manifestFilename: "package.json",
                artifactDirectoryName: "node_modules",
                newestSourceModifiedAt: now.addingTimeInterval(-86_400 * 50),
                inactiveDays: 50,
                gitStatus: .notGitRepository,
                isGitWorktree: false,
                lastCommitAt: nil,
                activityTier: .unknown,
                tierReasons: [.notGitRepository]
            )
        )
        let unknownOnly = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [unknownCandidate],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        XCTAssertEqual(unknownOnly.safeImmediateBytes, 0)
        XCTAssertEqual(unknownOnly.reviewableAssetBytes, 120_000_000)
        XCTAssertFalse(unknownOnly.recommendations.contains { $0.id == "project-artifacts-dormant" })
        XCTAssertTrue(unknownOnly.recommendations.contains { $0.id == "cleanup-review" })
    }

    func testProtectedHotArtifactsSurfaceReadOnlySummaryWithoutInflatingActionableTotals() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let notices = [
            ProjectArtifactHotNotice(
                id: "/Users/tester/Workspace/live-web/node_modules",
                projectName: "live-web",
                artifactDirectoryName: "node_modules",
                allocatedBytes: 900_000_000,
                reasons: [.recentCommit, .recentSourceChange],
                lastCommitAt: now.addingTimeInterval(-86_400)
            ),
            ProjectArtifactHotNotice(
                id: "/Users/tester/Workspace/live-rust/target",
                projectName: "live-rust",
                artifactDirectoryName: "target",
                allocatedBytes: 600_000_000,
                reasons: [.gitDirty],
                lastCommitAt: now.addingTimeInterval(-86_400 * 5)
            )
        ]

        let withoutHot = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        let withHot = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            protectedHotArtifacts: notices,
            now: now
        )

        XCTAssertNil(withoutHot.protectedHotArtifactsSummary)
        XCTAssertEqual(withHot.protectedHotArtifactsSummary?.artifactCount, 2)
        XCTAssertEqual(withHot.protectedHotArtifactsSummary?.totalAllocatedBytes, 1_500_000_000)
        XCTAssertEqual(withHot.protectedHotArtifactsSummary?.notices, notices)
        XCTAssertEqual(withHot.safeImmediateBytes, withoutHot.safeImmediateBytes)
        XCTAssertEqual(withHot.reviewableAssetBytes, withoutHot.reviewableAssetBytes)
        XCTAssertEqual(withHot.recommendations, withoutHot.recommendations)
    }

    func testHotIntermediateProjectArtifactExcludedFromSafeImmediateAndReviewableBytes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let workspace = URL(fileURLWithPath: "/Users/tester/Workspace", isDirectory: true)

        let hotProjectRoot = workspace.appendingPathComponent("mid-active-swift", isDirectory: true)
        let hotCandidate = CleanupCandidate(
            id: hotProjectRoot.appendingPathComponent(".build").path,
            name: "mid-active-swift · .build",
            url: hotProjectRoot.appendingPathComponent(".build", isDirectory: true),
            kind: .projectArtifact,
            allocatedBytes: 180_000_000,
            modifiedAt: now.addingTimeInterval(-86_400 * 20),
            isRecommended: false,
            detail: "Swift 构建产物",
            projectArtifactEvidence: ProjectArtifactEvidence(
                workspaceRoot: workspace,
                projectRoot: hotProjectRoot,
                projectName: "mid-active-swift",
                ecosystem: .swift,
                manifestFilename: "Package.swift",
                artifactDirectoryName: ".build",
                newestSourceModifiedAt: now.addingTimeInterval(-86_400 * 20),
                inactiveDays: 20,
                gitStatus: .clean,
                isGitWorktree: false,
                lastCommitAt: now.addingTimeInterval(-86_400 * 40),
                activityTier: .hot,
                tierReasons: [.recentSourceChange]
            )
        )

        let unknownProjectRoot = workspace.appendingPathComponent("non-git-rust", isDirectory: true)
        let unknownCandidate = CleanupCandidate(
            id: unknownProjectRoot.appendingPathComponent("target").path,
            name: "non-git-rust · target",
            url: unknownProjectRoot.appendingPathComponent("target", isDirectory: true),
            kind: .projectArtifact,
            allocatedBytes: 120_000_000,
            modifiedAt: now.addingTimeInterval(-86_400 * 45),
            isRecommended: false,
            detail: "Rust 构建产物",
            projectArtifactEvidence: ProjectArtifactEvidence(
                workspaceRoot: workspace,
                projectRoot: unknownProjectRoot,
                projectName: "non-git-rust",
                ecosystem: .rust,
                manifestFilename: "Cargo.toml",
                artifactDirectoryName: "target",
                newestSourceModifiedAt: now.addingTimeInterval(-86_400 * 45),
                inactiveDays: 45,
                gitStatus: .notGitRepository,
                isGitWorktree: false,
                lastCommitAt: nil,
                activityTier: .unknown,
                tierReasons: [.notGitRepository]
            )
        )

        // Intermediate-band `.hot` project artifact (>= 100 MB) alone must add +0 to BOTH totals.
        let hotOnly = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [hotCandidate],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        XCTAssertEqual(hotOnly.safeImmediateBytes, 0)
        XCTAssertEqual(hotOnly.reviewableAssetBytes, 0)
        XCTAssertFalse(hotOnly.recommendations.contains { $0.id == "cleanup-review" })
        XCTAssertFalse(hotOnly.recommendations.contains { $0.id == "project-artifacts-dormant" })

        // Alongside an `.unknown` candidate, only `.unknown` (120 MB) counts in `reviewableAssetBytes`.
        let hotAndUnknown = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [hotCandidate, unknownCandidate],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        XCTAssertEqual(hotAndUnknown.safeImmediateBytes, 0)
        XCTAssertEqual(hotAndUnknown.reviewableAssetBytes, 120_000_000)
        XCTAssertTrue(hotAndUnknown.recommendations.contains { $0.id == "cleanup-review" })
        XCTAssertFalse(hotAndUnknown.recommendations.contains { $0.id == "project-artifacts-dormant" })
    }

    func testActiveMLXServeExactPathExcludesRunningModelAndDeductsReclaimableBytes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/dev", isDirectory: true)
        let activePath = "/Users/dev/.mlx-serve/models/acme-Model-35B-Q6"
        let dormantPath = "/Users/dev/.mlx-serve/models/acme-Model-70B-Q4"

        let activeEntry = LocalModelStorageEntry(
            id: "mlx:\(activePath)",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-35B-Q6",
            displayLocation: "~/.mlx-serve/models/acme-Model-35B-Q6",
            locationPath: activePath,
            logicalBytes: 48_000_000_000,
            exclusiveBytes: 48_000_000_000,
            modifiedAt: now.addingTimeInterval(-86_400 * 3),
            lockReasons: []
        )
        let dormantEntry = LocalModelStorageEntry(
            id: "mlx:\(dormantPath)",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-70B-Q4",
            displayLocation: "~/.mlx-serve/models/acme-Model-70B-Q4",
            locationPath: dormantPath,
            logicalBytes: 72_000_000_000,
            exclusiveBytes: 72_000_000_000,
            modifiedAt: now.addingTimeInterval(-86_400 * 10),
            lockReasons: []
        )
        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [dormantEntry, activeEntry],
            totalPhysicalBytes: 120_000_000_000
        )

        let mlxServeRuntime = LocalModelRuntimeInstance(
            id: "mlxServe:9001:11234",
            platform: .mlxServe,
            phase: .runningHealthy,
            modelIDs: ["acme-Model-35B-Q6"],
            defaultModelID: "acme-Model-35B-Q6",
            modelPaths: [activePath],
            process: LocalModelProcessSnapshot(
                pid: 9_001,
                commandName: "mlx-serve",
                executablePath: "/Users/dev/.mlx-serve/bin/mlx-serve",
                residentMemoryBytes: 38_000_000_000,
                startedAt: now.addingTimeInterval(-3_600)
            ),
            listeners: [LocalModelListener(host: "127.0.0.1", port: 11_234)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .listener, .platformAPI],
            diagnostic: "running"
        )
        let runtimeSnapshot = LocalModelRuntimeSnapshot(
            capturedAt: now,
            instances: [mlxServeRuntime],
            diagnostic: "ok"
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModelRuntimeSnapshot: runtimeSnapshot,
            homeDirectory: home,
            now: now
        )

        XCTAssertEqual(report.reviewableAssetBytes, 72_000_000_000)
        XCTAssertEqual(report.totalActionableBytes, 72_000_000_000)
        let llmRec = report.recommendations.first { $0.id == "model-dormant-weights" }
        XCTAssertEqual(llmRec?.estimatedBytes, 72_000_000_000)
        XCTAssertEqual(llmRec?.itemCount, 1)
        XCTAssertFalse(report.heavyDecisions.contains { $0.id == "heavy-model-\(activeEntry.id)" })
        XCTAssertTrue(report.heavyDecisions.contains { $0.id == "heavy-model-\(dormantEntry.id)" })
    }

    func testActiveLocalModelNormalizedIdentifiersAcrossMLXServeHuggingFaceOllamaLMStudioAndVLLM() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/dev", isDirectory: true)

        let entries: [LocalModelStorageEntry] = [
            // 1. MLX Serve directory matched via org/repo slug
            LocalModelStorageEntry(
                id: "mlx:/Users/dev/.mlx-serve/models/acme-Model-35B-Q6",
                source: .mlxDirectory,
                format: .safetensors,
                displayName: "acme-Model-35B-Q6",
                displayLocation: "~/.mlx-serve/models/acme-Model-35B-Q6",
                locationPath: "/Users/dev/.mlx-serve/models/acme-Model-35B-Q6",
                logicalBytes: 40_000_000_000,
                exclusiveBytes: 40_000_000_000
            ),
            // 2. HuggingFace hub cache models--org--repo matched via org-repo identifier
            LocalModelStorageEntry(
                id: "hf:models--acme--Reasoner-14B",
                source: .huggingFace,
                format: .safetensors,
                displayName: "acme/Reasoner-14B",
                huggingFaceRepoID: "acme/Reasoner-14B",
                displayLocation: "~/.cache/huggingface/hub/models--acme--Reasoner-14B",
                locationPath: "/Users/dev/.cache/huggingface/hub/models--acme--Reasoner-14B",
                logicalBytes: 16_000_000_000,
                exclusiveBytes: 16_000_000_000
            ),
            // 3. HuggingFace hub cache models--org--repo matched via org/repo:tag from vLLM/OpenAI-compatible server
            LocalModelStorageEntry(
                id: "hf:models--acme--Coder-32B",
                source: .huggingFace,
                format: .safetensors,
                displayName: "acme/Coder-32B",
                huggingFaceRepoID: "acme/Coder-32B",
                displayLocation: "~/.cache/huggingface/hub/models--acme--Coder-32B",
                locationPath: "/Users/dev/.cache/huggingface/hub/models--acme--Coder-32B",
                logicalBytes: 22_000_000_000,
                exclusiveBytes: 22_000_000_000
            ),
            // 4. LM Studio GGUF directory matched via nested .gguf path from llama.cpp
            LocalModelStorageEntry(
                id: "lmstudio:acme/Chat-8B-GGUF",
                source: .lmStudio,
                format: .gguf,
                displayName: "acme/Chat-8B-GGUF",
                displayLocation: "~/.lmstudio/models/acme/Chat-8B-GGUF",
                locationPath: "/Users/dev/.lmstudio/models/acme/Chat-8B-GGUF",
                logicalBytes: 6_000_000_000,
                exclusiveBytes: 6_000_000_000
            ),
            // 5. Ollama active tag (:latest implied)
            LocalModelStorageEntry(
                id: "ollama:llama3.2:latest",
                source: .ollama,
                format: .ollamaManifest,
                displayName: "llama3.2:latest",
                ollamaTag: "llama3.2:latest",
                displayLocation: "~/.ollama/models/manifests/registry.ollama.ai/library/llama3.2/latest",
                locationPath: "/Users/dev/.ollama/models/manifests/registry.ollama.ai/library/llama3.2/latest",
                logicalBytes: 4_000_000_000,
                exclusiveBytes: 4_000_000_000
            ),
            // 6. Truly dormant sibling Ollama tag (must remain reclaimable)
            LocalModelStorageEntry(
                id: "ollama:llama3.2:3b",
                source: .ollama,
                format: .ollamaManifest,
                displayName: "llama3.2:3b",
                ollamaTag: "llama3.2:3b",
                displayLocation: "~/.ollama/models/manifests/registry.ollama.ai/library/llama3.2/3b",
                locationPath: "/Users/dev/.ollama/models/manifests/registry.ollama.ai/library/llama3.2/3b",
                logicalBytes: 2_500_000_000,
                exclusiveBytes: 2_500_000_000
            )
        ]

        let ledger = LocalModelStorageLedgerSnapshot(
            entries: entries,
            totalPhysicalBytes: entries.reduce(0) { $0 + $1.exclusiveBytes }
        )

        let activeModels: [ActiveLocalModelDescriptor] = [
            ActiveLocalModelDescriptor(platform: .mlxServe, modelID: "acme/Model-35B-Q6"),
            ActiveLocalModelDescriptor(platform: .mlxLM, modelID: "ACME-REASONER-14B"),
            ActiveLocalModelDescriptor(platform: .openAICompatible, modelID: "acme/Coder-32B:main"),
            ActiveLocalModelDescriptor(
                platform: .llamaCPP,
                modelPath: "/Users/dev/.lmstudio/models/acme/Chat-8B-GGUF/Chat-8B-Q4_K_M.gguf"
            ),
            ActiveLocalModelDescriptor(platform: .ollama, modelID: "llama3.2")
        ]

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModels: activeModels,
            homeDirectory: home,
            now: now
        )

        XCTAssertEqual(report.reviewableAssetBytes, 2_500_000_000)
        let llmRec = report.recommendations.first { $0.id == "model-dormant-weights" }
        XCTAssertEqual(llmRec?.itemCount, 1)
        XCTAssertEqual(llmRec?.estimatedBytes, 2_500_000_000)
    }

    func testActiveLocalModelSymlinkResolutionMatchesCanonicalDirectory() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-symlink-model-\(UUID().uuidString)", isDirectory: true)
        tempDirectories.append(sandbox)

        let realDir = sandbox.appendingPathComponent("storage/acme-Model-35B-Q6", isDirectory: true)
        let siblingDir = sandbox.appendingPathComponent("storage/acme-Model-35B-Q6-Instruct", isDirectory: true)
        let symlinkParent = sandbox.appendingPathComponent("links", isDirectory: true)
        let symlinkURL = symlinkParent.appendingPathComponent("active-model", isDirectory: true)

        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: siblingDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: symlinkParent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: realDir)

        let activeEntry = LocalModelStorageEntry(
            id: "mlx:\(realDir.path)",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-35B-Q6",
            displayLocation: realDir.path,
            locationPath: realDir.path,
            logicalBytes: 30_000_000_000,
            exclusiveBytes: 30_000_000_000
        )
        let siblingEntry = LocalModelStorageEntry(
            id: "mlx:\(siblingDir.path)",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-35B-Q6-Instruct",
            displayLocation: siblingDir.path,
            locationPath: siblingDir.path,
            logicalBytes: 31_000_000_000,
            exclusiveBytes: 31_000_000_000
        )
        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [activeEntry, siblingEntry],
            totalPhysicalBytes: 61_000_000_000
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModels: [
                ActiveLocalModelDescriptor(platform: .mlxServe, modelPath: symlinkURL.path)
            ],
            homeDirectory: sandbox,
            now: now
        )

        XCTAssertEqual(report.reviewableAssetBytes, 31_000_000_000)
        XCTAssertFalse(report.heavyDecisions.contains { $0.id == "heavy-model-\(activeEntry.id)" })
        XCTAssertTrue(report.heavyDecisions.contains { $0.id == "heavy-model-\(siblingEntry.id)" })
    }

    func testSimilarPrefixesSiblingQuantizationsAndCollectionRootsDoNotFalseExcludeDormantModels() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/dev", isDirectory: true)

        // Path prefix boundary: `/models/Qwen-35B` must NOT match `/models/Qwen-35B-Instruct`
        XCTAssertFalse(
            ActiveLocalModelMatcher.pathsMatch(
                entryPath: "/Users/dev/.mlx-serve/models/Qwen-35B-Instruct",
                activePath: "/Users/dev/.mlx-serve/models/Qwen-35B",
                homeDirectory: home
            )
        )
        // Multi-model container root must NOT match all children inside it
        XCTAssertFalse(
            ActiveLocalModelMatcher.pathsMatch(
                entryPath: "/Users/dev/.mlx-serve/models/Qwen-35B",
                activePath: "/Users/dev/.mlx-serve/models",
                homeDirectory: home
            )
        )

        let exactActive = LocalModelStorageEntry(
            id: "mlx:/Users/dev/.mlx-serve/models/Qwen-7B",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "Qwen-7B",
            displayLocation: "~/.mlx-serve/models/Qwen-7B",
            locationPath: "/Users/dev/.mlx-serve/models/Qwen-7B",
            logicalBytes: 5_000_000_000,
            exclusiveBytes: 5_000_000_000
        )
        let similarPrefixModel = LocalModelStorageEntry(
            id: "mlx:/Users/dev/.mlx-serve/models/Qwen-7B-Instruct",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "Qwen-7B-Instruct",
            displayLocation: "~/.mlx-serve/models/Qwen-7B-Instruct",
            locationPath: "/Users/dev/.mlx-serve/models/Qwen-7B-Instruct",
            logicalBytes: 6_000_000_000,
            exclusiveBytes: 6_000_000_000
        )
        let largerSiblingModel = LocalModelStorageEntry(
            id: "mlx:/Users/dev/.mlx-serve/models/Qwen-70B",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "Qwen-70B",
            displayLocation: "~/.mlx-serve/models/Qwen-70B",
            locationPath: "/Users/dev/.mlx-serve/models/Qwen-70B",
            logicalBytes: 42_000_000_000,
            exclusiveBytes: 42_000_000_000
        )
        let siblingQuantQ4 = LocalModelStorageEntry(
            id: "mlx:/Users/dev/.mlx-serve/models/acme-Model-35B-Q4",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-35B-Q4",
            displayLocation: "~/.mlx-serve/models/acme-Model-35B-Q4",
            locationPath: "/Users/dev/.mlx-serve/models/acme-Model-35B-Q4",
            logicalBytes: 20_000_000_000,
            exclusiveBytes: 20_000_000_000
        )
        let siblingQuantQ8 = LocalModelStorageEntry(
            id: "mlx:/Users/dev/.mlx-serve/models/acme-Model-35B-Q8",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-35B-Q8",
            displayLocation: "~/.mlx-serve/models/acme-Model-35B-Q8",
            locationPath: "/Users/dev/.mlx-serve/models/acme-Model-35B-Q8",
            logicalBytes: 38_000_000_000,
            exclusiveBytes: 38_000_000_000
        )
        let distinctFolderSameName = LocalModelStorageEntry(
            id: "mlx:/Users/dev/Models/MLX/acme-Dup-14B",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Dup-14B",
            displayLocation: "~/Models/MLX/acme-Dup-14B",
            locationPath: "/Users/dev/Models/MLX/acme-Dup-14B",
            logicalBytes: 9_000_000_000,
            exclusiveBytes: 9_000_000_000
        )

        let entries = [
            exactActive,
            similarPrefixModel,
            largerSiblingModel,
            siblingQuantQ4,
            siblingQuantQ8,
            distinctFolderSameName
        ]
        let ledger = LocalModelStorageLedgerSnapshot(
            entries: entries,
            totalPhysicalBytes: entries.reduce(0) { $0 + $1.exclusiveBytes }
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModels: [
                ActiveLocalModelDescriptor(platform: .mlxServe, modelID: "Qwen-7B"),
                ActiveLocalModelDescriptor(platform: .mlxServe, modelID: "acme/Model-35B:Q4"),
                ActiveLocalModelDescriptor(
                    platform: .mlxLM,
                    modelPath: "/Users/dev/.mlx-serve/models/acme-Dup-14B"
                )
            ],
            homeDirectory: home,
            now: now
        )

        // Active: Qwen-7B (5 GB) + acme-Model-35B-Q4 (20 GB) excluded.
        // Dormant: Qwen-7B-Instruct (6 GB) + Qwen-70B (42 GB) + acme-Model-35B-Q8 (38 GB) + distinct path acme-Dup-14B (9 GB) = 95 GB.
        XCTAssertEqual(report.reviewableAssetBytes, 95_000_000_000)
        let llmRec = report.recommendations.first { $0.id == "model-dormant-weights" }
        XCTAssertEqual(llmRec?.itemCount, 4)
        XCTAssertFalse(report.heavyDecisions.contains { $0.id == "heavy-model-\(exactActive.id)" })
        XCTAssertFalse(report.heavyDecisions.contains { $0.id == "heavy-model-\(siblingQuantQ4.id)" })
        XCTAssertTrue(report.heavyDecisions.contains { $0.id == "heavy-model-\(similarPrefixModel.id)" })
        XCTAssertTrue(report.heavyDecisions.contains { $0.id == "heavy-model-\(largerSiblingModel.id)" })
        XCTAssertTrue(report.heavyDecisions.contains { $0.id == "heavy-model-\(siblingQuantQ8.id)" })
        XCTAssertTrue(report.heavyDecisions.contains { $0.id == "heavy-model-\(distinctFolderSameName.id)" })
    }

    func testNoActiveModelsAndStoppedRuntimesFallbackPreservesReclaimableModels() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/dev", isDirectory: true)
        let modelPath = "/Users/dev/.mlx-serve/models/acme-Model-35B-Q6"

        let entry = LocalModelStorageEntry(
            id: "mlx:\(modelPath)",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-35B-Q6",
            displayLocation: "~/.mlx-serve/models/acme-Model-35B-Q6",
            locationPath: modelPath,
            logicalBytes: 48_000_000_000,
            exclusiveBytes: 48_000_000_000
        )
        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [entry],
            totalPhysicalBytes: 48_000_000_000
        )

        // 1. Nil runtime snapshot & empty descriptors -> entry remains reclaimable
        let withoutRuntime = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            now: now
        )
        XCTAssertEqual(withoutRuntime.reviewableAssetBytes, 48_000_000_000)
        XCTAssertTrue(withoutRuntime.recommendations.contains { $0.id == "model-dormant-weights" })

        // 2. Stopped runtime instance must NOT exclude the model
        let stoppedRuntime = LocalModelRuntimeInstance(
            id: "mlxServe:stopped",
            platform: .mlxServe,
            phase: .stopped,
            modelIDs: ["acme-Model-35B-Q6"],
            defaultModelID: "acme-Model-35B-Q6",
            modelPaths: [modelPath],
            process: nil,
            listeners: [],
            exposure: .unknown,
            localNetworkAddresses: [],
            evidence: [.supervisor],
            diagnostic: "stopped"
        )
        let withStopped = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModelRuntimeSnapshot: LocalModelRuntimeSnapshot(instances: [stoppedRuntime], diagnostic: "stopped"),
            homeDirectory: home,
            now: now
        )
        XCTAssertEqual(withStopped.reviewableAssetBytes, 48_000_000_000)
        XCTAssertTrue(withStopped.recommendations.contains { $0.id == "model-dormant-weights" })

        // 3. When the sole model is actively running, no empty model-dormant-weights recommendation is emitted
        let runningRuntime = LocalModelRuntimeInstance(
            id: "mlxServe:9002:11234",
            platform: .mlxServe,
            phase: .runningHealthy,
            modelIDs: ["acme-Model-35B-Q6"],
            defaultModelID: "acme-Model-35B-Q6",
            process: nil,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 11_234)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.platformAPI],
            diagnostic: "running"
        )
        let allActive = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModelRuntimeSnapshot: LocalModelRuntimeSnapshot(instances: [runningRuntime], diagnostic: "ok"),
            homeDirectory: home,
            now: now
        )
        XCTAssertEqual(allActive.reviewableAssetBytes, 0)
        XCTAssertFalse(allActive.recommendations.contains { $0.id == "model-dormant-weights" })
        XCTAssertTrue(allActive.heavyDecisions.isEmpty)
    }

    func testLocalModelStorageInspectorLocksOnlyExactActiveMLXServeModelAndNotPrefixSibling() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-mlx-lock-\(UUID().uuidString)", isDirectory: true)
        tempDirectories.append(fakeHome)

        let activeDir = fakeHome.appendingPathComponent(".mlx-serve/models/acme-Model-35B", isDirectory: true)
        let siblingDir = fakeHome.appendingPathComponent(".mlx-serve/models/acme-Model-35B-Instruct", isDirectory: true)
        try FileManager.default.createDirectory(at: activeDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: siblingDir, withIntermediateDirectories: true)

        let configData = Data(#"{"architectures":["Qwen2ForCausalLM"],"model_type":"qwen2"}"#.utf8)
        let weightData = Data(repeating: 0x2A, count: 65_536)
        for dir in [activeDir, siblingDir] {
            try configData.write(to: dir.appendingPathComponent("config.json"))
            try weightData.write(to: dir.appendingPathComponent("model.safetensors"))
        }

        let runningInstance = LocalModelRuntimeInstance(
            id: "mlxServe:7777:11234",
            platform: .mlxServe,
            phase: .runningHealthy,
            modelIDs: ["acme/Model-35B"],
            defaultModelID: "acme/Model-35B",
            process: nil,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 11_234)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.platformAPI],
            diagnostic: "running"
        )
        let runtimeSnapshot = LocalModelRuntimeSnapshot(instances: [runningInstance], diagnostic: "ok")
        let ledger = LocalModelStorageInspector().inspect(
            homeDirectory: fakeHome,
            runtimeSnapshot: runtimeSnapshot
        )

        let activeEntry = try XCTUnwrap(ledger.entries.first { $0.displayName == "acme-Model-35B" })
        let siblingEntry = try XCTUnwrap(ledger.entries.first { $0.displayName == "acme-Model-35B-Instruct" })
        XCTAssertTrue(activeEntry.lockReasons.contains { $0.kind == .runningRuntime })
        XCTAssertTrue(siblingEntry.lockReasons.isEmpty)
    }

    func testCLIAndMCPAdvisorJSONExcludeActiveLocalModelConsistently() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/dev", isDirectory: true)
        let activePath = "/Users/dev/.mlx-serve/models/acme-Model-35B-Q6"
        let dormantPath = "/Users/dev/.mlx-serve/models/acme-Model-14B-Q4"

        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [
                LocalModelStorageEntry(
                    id: "mlx:\(activePath)",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "acme-Model-35B-Q6",
                    displayLocation: "~/.mlx-serve/models/acme-Model-35B-Q6",
                    locationPath: activePath,
                    logicalBytes: 48_000_000_000,
                    exclusiveBytes: 48_000_000_000
                ),
                LocalModelStorageEntry(
                    id: "mlx:\(dormantPath)",
                    source: .mlxDirectory,
                    format: .safetensors,
                    displayName: "acme-Model-14B-Q4",
                    displayLocation: "~/.mlx-serve/models/acme-Model-14B-Q4",
                    locationPath: dormantPath,
                    logicalBytes: 12_000_000_000,
                    exclusiveBytes: 12_000_000_000
                )
            ],
            totalPhysicalBytes: 60_000_000_000
        )
        let runtime = LocalModelRuntimeInstance(
            id: "mlxServe:9009:11234",
            platform: .mlxServe,
            phase: .runningHealthy,
            modelIDs: ["acme-Model-35B-Q6"],
            defaultModelID: "acme-Model-35B-Q6",
            process: nil,
            listeners: [LocalModelListener(host: "127.0.0.1", port: 11_234)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.platformAPI],
            diagnostic: "running"
        )
        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModelRuntimeSnapshot: LocalModelRuntimeSnapshot(instances: [runtime], diagnostic: "ok"),
            homeDirectory: home,
            now: now
        )

        let runner = CleanNestCLIRunner(
            homeDirectory: home,
            advisorProvider: { _ in report }
        )
        let cliResult = await runner.run(arguments: ["advisor", "--json"])
        XCTAssertEqual(cliResult.exitCode, 0)
        let cliData = try XCTUnwrap(cliResult.stdout.data(using: .utf8))
        let cliPayload = try JSONDecoder().decode(JSONValue.self, from: cliData)

        let encodedShared = CleanNestADEJSONEncoder(homeDirectory: home).advisorJSON(report, limit: 50)
        XCTAssertEqual(cliPayload, encodedShared)
        XCTAssertEqual(
            cliPayload.objectValue?["summary"]?.objectValue?["reviewable_asset_bytes"],
            .number(12_000_000_000)
        )
        let heavyArray: [JSONValue]
        if case .array(let items) = cliPayload.objectValue?["heavy_decisions"] {
            heavyArray = items
        } else {
            heavyArray = []
        }
        let heavyIDs = heavyArray.compactMap { $0.objectValue?["id"]?.stringValue }
        XCTAssertEqual(heavyIDs, ["heavy-model-mlx:~/.mlx-serve/models/acme-Model-14B-Q4"])
        XCTAssertFalse(cliResult.stdout.contains("acme-Model-35B-Q6"))
        XCTAssertFalse(cliResult.stdout.contains("/Users/dev"))
    }

    func testCrossRuntimeIdentifierSourceIsolationPreventsCrossEngineFalseLocks() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/dev", isDirectory: true)

        let mlxQwen3 = LocalModelStorageEntry(
            id: "mlx:/Users/dev/.mlx-serve/models/qwen3",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "qwen3",
            displayLocation: "~/.mlx-serve/models/qwen3",
            locationPath: "/Users/dev/.mlx-serve/models/qwen3",
            logicalBytes: 18_000_000_000,
            exclusiveBytes: 18_000_000_000
        )
        let ollamaQwen3 = LocalModelStorageEntry(
            id: "ollama:qwen3:latest",
            source: .ollama,
            format: .ollamaManifest,
            displayName: "qwen3:latest",
            ollamaTag: "qwen3:latest",
            displayLocation: "~/.ollama/models/manifests/registry.ollama.ai/library/qwen3/latest",
            locationPath: "/Users/dev/.ollama/models/manifests/registry.ollama.ai/library/qwen3/latest",
            logicalBytes: 6_000_000_000,
            exclusiveBytes: 6_000_000_000
        )
        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [mlxQwen3, ollamaQwen3],
            totalPhysicalBytes: 24_000_000_000
        )

        // 1. Ollama running `qwen3:latest` locks ONLY Ollama entry and must NOT suppress dormant MLX `qwen3`
        let ollamaActiveReport = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModels: [
                ActiveLocalModelDescriptor(platform: .ollama, modelID: "qwen3:latest")
            ],
            homeDirectory: home,
            now: now
        )
        XCTAssertEqual(ollamaActiveReport.reviewableAssetBytes, 18_000_000_000)
        XCTAssertTrue(ollamaActiveReport.heavyDecisions.contains { $0.id == "heavy-model-\(mlxQwen3.id)" })
        let ollamaActiveRec = ollamaActiveReport.recommendations.first { $0.id == "model-dormant-weights" }
        XCTAssertEqual(ollamaActiveRec?.itemCount, 1)
        XCTAssertEqual(ollamaActiveRec?.estimatedBytes, 18_000_000_000)

        // 2. MLX Serve running `qwen3` locks ONLY MLX entry and must NOT suppress dormant Ollama `qwen3:latest`
        let mlxActiveReport = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModels: [
                ActiveLocalModelDescriptor(platform: .mlxServe, modelID: "qwen3")
            ],
            homeDirectory: home,
            now: now
        )
        XCTAssertEqual(mlxActiveReport.reviewableAssetBytes, 6_000_000_000)
        XCTAssertFalse(mlxActiveReport.heavyDecisions.contains { $0.id == "heavy-model-\(mlxQwen3.id)" })
        let mlxActiveRec = mlxActiveReport.recommendations.first { $0.id == "model-dormant-weights" }
        XCTAssertEqual(mlxActiveRec?.itemCount, 1)
        XCTAssertEqual(mlxActiveRec?.estimatedBytes, 6_000_000_000)

        // 3. Unspecified / OpenAI-compatible platforms remain compatible fallbacks across sources
        XCTAssertTrue(ActiveLocalModelMatcher.isIdentifierMatchAllowed(platform: nil, for: .ollama))
        XCTAssertTrue(ActiveLocalModelMatcher.isIdentifierMatchAllowed(platform: nil, for: .mlxDirectory))
        XCTAssertTrue(ActiveLocalModelMatcher.isIdentifierMatchAllowed(platform: .openAICompatible, for: .ollama))
        XCTAssertTrue(ActiveLocalModelMatcher.isIdentifierMatchAllowed(platform: .openAICompatible, for: .huggingFace))
        XCTAssertFalse(ActiveLocalModelMatcher.isIdentifierMatchAllowed(platform: .ollama, for: .mlxDirectory))
        XCTAssertFalse(ActiveLocalModelMatcher.isIdentifierMatchAllowed(platform: .lmStudio, for: .ollama))
        XCTAssertFalse(ActiveLocalModelMatcher.isIdentifierMatchAllowed(platform: .llamaCPP, for: .ollama))
    }

    func testCollectionRootAncestorsNeverMatchNestedModels() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = URL(fileURLWithPath: "/Users/dev", isDirectory: true)
        let mlxModelPath = "/Users/dev/.mlx-serve/models/acme-Model-35B-Q6"
        let hfModelPath = "/Users/dev/.cache/huggingface/hub/models--acme--Model-14B"

        let ancestorPaths = [
            "/",
            "/Users",
            "/Users/dev",
            "~",
            "~/.mlx-serve",
            "/Users/dev/.mlx-serve",
            "~/.mlx-serve/models",
            "~/.cache",
            "~/.cache/huggingface",
            "/Users/dev/.cache/huggingface",
            "~/.cache/huggingface/hub",
            "~/Models"
        ]
        for ancestor in ancestorPaths {
            XCTAssertFalse(
                ActiveLocalModelMatcher.pathsMatch(
                    entryPath: mlxModelPath,
                    activePath: ancestor,
                    homeDirectory: home
                ),
                "Ancestor path \(ancestor) must not match nested MLX model"
            )
            XCTAssertFalse(
                ActiveLocalModelMatcher.pathsMatch(
                    entryPath: hfModelPath,
                    activePath: ancestor,
                    homeDirectory: home
                ),
                "Ancestor path \(ancestor) must not match nested HuggingFace model"
            )
        }

        // Without explicit homeDirectory, absolute ancestor paths must also be blocked
        for absoluteAncestor in ["/", "/Users", "/Users/dev", "/Users/dev/.mlx-serve", "/Users/dev/.cache/huggingface"] {
            XCTAssertFalse(
                ActiveLocalModelMatcher.pathsMatch(
                    entryPath: mlxModelPath,
                    activePath: absoluteAncestor,
                    homeDirectory: nil
                )
            )
            XCTAssertFalse(
                ActiveLocalModelMatcher.pathsMatch(
                    entryPath: hfModelPath,
                    activePath: absoluteAncestor,
                    homeDirectory: nil
                )
            )
        }

        // Verify SpaceSavingAdvisor still reports both models as dormant when ancestor paths are injected
        let mlxEntry = LocalModelStorageEntry(
            id: "mlx:\(mlxModelPath)",
            source: .mlxDirectory,
            format: .safetensors,
            displayName: "acme-Model-35B-Q6",
            displayLocation: "~/.mlx-serve/models/acme-Model-35B-Q6",
            locationPath: mlxModelPath,
            logicalBytes: 40_000_000_000,
            exclusiveBytes: 40_000_000_000
        )
        let hfEntry = LocalModelStorageEntry(
            id: "hf:models--acme--Model-14B",
            source: .huggingFace,
            format: .safetensors,
            displayName: "acme/Model-14B",
            huggingFaceRepoID: "acme/Model-14B",
            displayLocation: "~/.cache/huggingface/hub/models--acme--Model-14B",
            locationPath: hfModelPath,
            logicalBytes: 14_000_000_000,
            exclusiveBytes: 14_000_000_000
        )
        let ledger = LocalModelStorageLedgerSnapshot(
            entries: [mlxEntry, hfEntry],
            totalPhysicalBytes: 54_000_000_000
        )
        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: ledger,
            applications: [],
            systemData: nil,
            diskReport: nil,
            activeLocalModels: [
                ActiveLocalModelDescriptor(platform: .mlxServe, modelPath: "/"),
                ActiveLocalModelDescriptor(platform: .mlxServe, modelPath: "~"),
                ActiveLocalModelDescriptor(platform: .mlxServe, modelPath: "~/.mlx-serve"),
                ActiveLocalModelDescriptor(platform: .mlxLM, modelPath: "~/.cache/huggingface")
            ],
            homeDirectory: home,
            now: now
        )
        XCTAssertEqual(report.reviewableAssetBytes, 54_000_000_000)
        XCTAssertEqual(report.recommendations.first { $0.id == "model-dormant-weights" }?.itemCount, 2)
    }

    func testLiveCLIAndMCPAdvisorWireActiveRuntimeCorrelationEndToEnd() async throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleannest-live-advisor-\(UUID().uuidString)", isDirectory: true)
        tempDirectories.append(fakeHome)

        let activeDir = fakeHome.appendingPathComponent(".mlx-serve/models/acme-Live-35B-Q6", isDirectory: true)
        let dormantDir = fakeHome.appendingPathComponent(".mlx-serve/models/acme-Dormant-14B-Q4", isDirectory: true)
        try FileManager.default.createDirectory(at: activeDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dormantDir, withIntermediateDirectories: true)

        let configData = Data(#"{"architectures":["Qwen2ForCausalLM"],"model_type":"qwen2"}"#.utf8)
        let activeBytes: UInt64 = 1_500_000_000
        let dormantBytes: UInt64 = 1_200_000_000

        for (dir, weightSize) in [(activeDir, activeBytes), (dormantDir, dormantBytes)] {
            try configData.write(to: dir.appendingPathComponent("config.json"))
            let weightURL = dir.appendingPathComponent("model.safetensors")
            FileManager.default.createFile(atPath: weightURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: weightURL)
            defer { try? handle.close() }
            try handle.truncate(atOffset: weightSize)
        }

        let runningMLXServe = LocalModelRuntimeInstance(
            id: "mlxServe:9101:11234",
            platform: .mlxServe,
            phase: .runningHealthy,
            modelIDs: ["acme-Live-35B-Q6"],
            defaultModelID: "acme-Live-35B-Q6",
            process: LocalModelProcessSnapshot(
                pid: 9_101,
                commandName: "mlx-serve",
                executablePath: "/Users/dev/.mlx-serve/bin/mlx-serve",
                residentMemoryBytes: 1_200_000_000,
                startedAt: Date()
            ),
            listeners: [LocalModelListener(host: "127.0.0.1", port: 11_234)],
            exposure: .localOnly,
            localNetworkAddresses: [],
            evidence: [.process, .listener, .platformAPI],
            diagnostic: "running"
        )
        let runtimeSnapshot = LocalModelRuntimeSnapshot(
            instances: [runningMLXServe],
            diagnostic: "ok"
        )
        let missingSystemDataURL = fakeHome.appendingPathComponent("missing-system-data.json")
        let missingLedgerURL = fakeHome.appendingPathComponent("missing-local-model-ledger.json")
        let missingMetricsURL = fakeHome.appendingPathComponent("missing-metrics.sqlite3")

        let baselineLedger = LocalModelStorageInspector().inspect(homeDirectory: fakeHome)
        let dormantBaselineEntry = try XCTUnwrap(
            baselineLedger.entries.first { $0.displayName == "acme-Dormant-14B-Q4" }
        )
        let expectedDormantBytes = dormantBaselineEntry.exclusiveBytes
        XCTAssertGreaterThanOrEqual(expectedDormantBytes, Int64(dormantBytes))
        XCTAssertLessThan(expectedDormantBytes, Int64(dormantBytes) + 1_000_000)

        // 1. Direct CleanNestCLIRunner.captureLiveAdvisor end-to-end wiring
        let liveAdvisorReport = await CleanNestCLIRunner.captureLiveAdvisor(
            homeDirectory: fakeHome,
            systemDataURL: missingSystemDataURL,
            runtimeDiscoveryProvider: { runtimeSnapshot },
            hostScannerOverrides: .emptyHostScans
        )
        let cliLLMRec = try XCTUnwrap(
            liveAdvisorReport.recommendations.first { $0.id == "model-dormant-weights" }
        )
        XCTAssertEqual(cliLLMRec.itemCount, 1)
        XCTAssertEqual(cliLLMRec.estimatedBytes, expectedDormantBytes)
        XCTAssertFalse(
            liveAdvisorReport.heavyDecisions.contains { $0.id.contains("acme-Live-35B-Q6") }
        )
        XCTAssertTrue(
            liveAdvisorReport.heavyDecisions.contains { $0.id.contains("acme-Dormant-14B-Q4") }
        )

        // 2. Real ReadOnlyMCPServer default spaceAdvisorProvider + live cleannest.local_models wiring
        let mcpServer = ReadOnlyMCPServer(
            metricsDatabaseURL: missingMetricsURL,
            localModelLedgerURL: missingLedgerURL,
            systemDataURL: missingSystemDataURL,
            homeDirectory: fakeHome,
            localModelRuntimeProvider: { runtimeSnapshot },
            liveAdvisorHostOverrides: .emptyHostScans
        )

        let advisorCallReq = """
        {"jsonrpc":"2.0","id":101,"method":"tools/call","params":{"name":"cleannest.space_advisor_report","arguments":{"limit":25},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}
        """
        let advisorResponseData = await mcpServer.response(to: Data(advisorCallReq.utf8))
        let advisorRaw = try XCTUnwrap(advisorResponseData)
        let advisorEnvelope = try JSONDecoder().decode(JSONValue.self, from: advisorRaw)
        let advisorResult = try XCTUnwrap(advisorEnvelope.objectValue?["result"]?.objectValue)
        XCTAssertEqual(advisorResult["isError"], .bool(false))
        let advisorContent = try XCTUnwrap(advisorResult["structuredContent"]?.objectValue)

        let mcpRecommendations: [JSONValue]
        if case .array(let items) = advisorContent["recommendations"] {
            mcpRecommendations = items
        } else {
            mcpRecommendations = []
        }
        let mcpLLMRec = try XCTUnwrap(
            mcpRecommendations.first { $0.objectValue?["id"] == .string("model-dormant-weights") }?.objectValue
        )
        XCTAssertEqual(mcpLLMRec["item_count"], .number(1))
        XCTAssertEqual(mcpLLMRec["estimated_bytes"], .number(Double(expectedDormantBytes)))

        let mcpHeavyDecisions: [JSONValue]
        if case .array(let items) = advisorContent["heavy_decisions"] {
            mcpHeavyDecisions = items
        } else {
            mcpHeavyDecisions = []
        }
        let mcpHeavyIDs = mcpHeavyDecisions.compactMap { $0.objectValue?["id"]?.stringValue }
        XCTAssertFalse(mcpHeavyIDs.contains { $0.contains("acme-Live-35B-Q6") })
        XCTAssertTrue(mcpHeavyIDs.contains { $0.contains("acme-Dormant-14B-Q4") })

        // 3. Live cleannest.local_models (no persisted snapshot -> live_bounded_scan branch)
        let modelsCallReq = """
        {"jsonrpc":"2.0","id":102,"method":"tools/call","params":{"name":"cleannest.local_models","arguments":{"limit":16},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}
        """
        let modelsResponseData = await mcpServer.response(to: Data(modelsCallReq.utf8))
        let modelsRaw = try XCTUnwrap(modelsResponseData)
        let modelsEnvelope = try JSONDecoder().decode(JSONValue.self, from: modelsRaw)
        let modelsResult = try XCTUnwrap(modelsEnvelope.objectValue?["result"]?.objectValue)
        XCTAssertEqual(modelsResult["isError"], .bool(false))
        let modelsContent = try XCTUnwrap(modelsResult["structuredContent"]?.objectValue)

        XCTAssertEqual(modelsContent["source"], .string("live_bounded_scan"))
        XCTAssertEqual(modelsContent["locked_entry_count"], .number(1))
        XCTAssertEqual(modelsContent["unlocked_exclusive_bytes"], .number(Double(expectedDormantBytes)))

        let mcpModels: [JSONValue]
        if case .array(let items) = modelsContent["models"] {
            mcpModels = items
        } else {
            mcpModels = []
        }
        let liveModelObj = try XCTUnwrap(
            mcpModels.first { $0.objectValue?["display_name"] == .string("acme-Live-35B-Q6") }?.objectValue
        )
        let dormantModelObj = try XCTUnwrap(
            mcpModels.first { $0.objectValue?["display_name"] == .string("acme-Dormant-14B-Q4") }?.objectValue
        )
        XCTAssertEqual(liveModelObj["locked"], .bool(true))
        XCTAssertEqual(dormantModelObj["locked"], .bool(false))
    }
}

private final class NSLockBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func withLock<T>(_ body: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }
}

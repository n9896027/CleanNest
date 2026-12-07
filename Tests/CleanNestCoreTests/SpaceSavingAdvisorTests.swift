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

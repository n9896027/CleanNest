import Foundation
import XCTest
@testable import CleanNestCore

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
}

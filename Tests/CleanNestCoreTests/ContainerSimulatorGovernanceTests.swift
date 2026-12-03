import Foundation
import XCTest
import CleanNestCore
import CleanNestMutation

final class ContainerSimulatorGovernanceTests: XCTestCase {
    func testParseDockerSystemDFAndHumanByteStrings() {
        XCTAssertEqual(ContainerSimulatorAuditor.parseHumanDockerByteString("0B"), 0)
        XCTAssertEqual(ContainerSimulatorAuditor.parseHumanDockerByteString("812kB"), 812_000)
        XCTAssertEqual(ContainerSimulatorAuditor.parseHumanDockerByteString("420.5MB"), 420_500_000)
        XCTAssertEqual(ContainerSimulatorAuditor.parseHumanDockerByteString("1.94GB"), 1_940_000_000)
        XCTAssertEqual(ContainerSimulatorAuditor.parseHumanDockerByteString("1.5GiB"), 1_610_612_736)
        XCTAssertEqual(ContainerSimulatorAuditor.parseHumanDockerByteString("invalid"), 0)

        let jsonLines = """
        {"Active":"3","Reclaimable":"1.94GB (16%)","Size":"11.8GB","TotalCount":"14","Type":"Images"}
        {"Active":"2","Reclaimable":"84MB (20%)","Size":"412MB","TotalCount":"5","Type":"Containers"}
        {"Active":"4","Reclaimable":"0B (0%)","Size":"6.42GB","TotalCount":"9","Type":"Local Volumes"}
        {"Active":"0","Reclaimable":"3.68GB","Size":"3.68GB","TotalCount":"48","Type":"Build Cache"}
        """
        let categories = ContainerSimulatorAuditor.parseDockerSystemDF(jsonLinesOutput: jsonLines)
        XCTAssertEqual(categories.count, 4)

        let volumes = categories.first { $0.kind == "Local Volumes" }
        XCTAssertNotNil(volumes)
        XCTAssertEqual(volumes?.isReadOnlyProtected, true)

        let buildCache = categories.first { $0.kind == "Build Cache" }
        XCTAssertEqual(buildCache?.isReadOnlyProtected, false)
        XCTAssertEqual(buildCache?.estimatedReclaimableBytes, 3_680_000_000)
    }

    func testParseSimulatorDevicesAndBootedLockouts() throws {
        let bootedJSON = """
        {
          "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-2": [
              {
                "udid": "11111111-2222-3333-4444-555555555555",
                "name": "iPhone 16 Pro",
                "state": "Booted",
                "isAvailable": true,
                "dataPathSize": 3200000000,
                "dataPath": "/Users/test/Library/Developer/CoreSimulator/Devices/11111111"
              }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-16-4": [
              {
                "udid": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
                "name": "iPhone 14",
                "state": "Shutdown",
                "isAvailable": false,
                "dataPathSize": 1800000000,
                "dataPath": "/Users/test/Library/Developer/CoreSimulator/Devices/AAAAAAAA"
              }
            ]
          }
        }
        """
        let parsedBooted = try XCTUnwrap(
            ContainerSimulatorAuditor.parseSimulatorDevices(jsonData: Data(bootedJSON.utf8))
        )
        XCTAssertEqual(parsedBooted.total, 2)
        XCTAssertEqual(parsedBooted.booted, 1)
        XCTAssertEqual(parsedBooted.unavailable, 1)
        XCTAssertEqual(parsedBooted.unavailableShutdown, 1)
        XCTAssertEqual(parsedBooted.unavailableBytes, 1_800_000_000)
        XCTAssertEqual(parsedBooted.topDevices.first?.isBooted, true)

        let lockedSim = SimulatorDeepAudit(
            simctlExecutablePath: "/usr/bin/xcrun",
            totalDeviceCount: parsedBooted.total,
            bootedDeviceCount: parsedBooted.booted,
            unavailableDeviceCount: parsedBooted.unavailable,
            unavailableShutdownCount: parsedBooted.unavailableShutdown,
            unavailableBytes: parsedBooted.unavailableBytes,
            availableDevicesBytes: parsedBooted.availableBytes,
            coreSimulatorCachePath: "/Users/test/Library/Developer/CoreSimulator/Caches",
            coreSimulatorCacheBytes: 900_000_000,
            topDevices: parsedBooted.topDevices,
            runtimes: [],
            runtimeTotalBytes: 0,
            runtimeDeletableBytes: 0,
            diagnostic: "1 booted"
        )
        XCTAssertFalse(lockedSim.canDeleteUnavailableDevices, "Booted simulator must lock unavailable deletion")
        XCTAssertFalse(lockedSim.canTrashCoreSimulatorCaches, "Booted simulator must lock shared cache cleanup")

        let idleSim = SimulatorDeepAudit(
            simctlExecutablePath: "/usr/bin/xcrun",
            totalDeviceCount: 2,
            bootedDeviceCount: 0,
            unavailableDeviceCount: 1,
            unavailableShutdownCount: 1,
            unavailableBytes: 1_800_000_000,
            availableDevicesBytes: 3_200_000_000,
            coreSimulatorCachePath: "/Users/test/Library/Developer/CoreSimulator/Caches",
            coreSimulatorCacheBytes: 900_000_000,
            topDevices: [],
            runtimes: [],
            runtimeTotalBytes: 0,
            runtimeDeletableBytes: 0,
            diagnostic: "Idle"
        )
        XCTAssertTrue(idleSim.canDeleteUnavailableDevices)
        XCTAssertTrue(idleSim.canTrashCoreSimulatorCaches)
    }

    func testVirtualDiskMeasurementAndExternalRedaction() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestContainerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let orbData = root.appendingPathComponent(".orbstack/data", isDirectory: true)
        try FileManager.default.createDirectory(at: orbData, withIntermediateDirectories: true)
        try Data(repeating: 0x42, count: 16_384).write(to: orbData.appendingPathComponent("data.img"))

        let disks = ContainerSimulatorAuditor.measureVirtualDisks(homeDirectory: root)
        XCTAssertEqual(disks.count, ContainerEngineKind.allCases.count)
        let orbFootprint = try XCTUnwrap(disks.first { $0.engine == .orbStack })
        XCTAssertTrue(orbFootprint.exists)
        XCTAssertGreaterThanOrEqual(orbFootprint.logicalBytes, 16_384)
        XCTAssertEqual(orbFootprint.fileCount, 1)

        let colimaFootprint = try XCTUnwrap(disks.first { $0.engine == .colima })
        XCTAssertFalse(colimaFootprint.exists)

        let snapshot = ContainerSimulatorSnapshot(
            capturedAt: Date(),
            virtualDisks: disks,
            dockerDaemon: DockerDaemonAudit(
                status: .running,
                executablePath: root.appendingPathComponent(".local/bin/docker").path,
                categories: [],
                danglingImageCount: 2,
                danglingImageBytes: 500_000_000,
                buildCacheReclaimableBytes: 1_200_000_000,
                runningContainerCount: 1,
                diagnostic: "Running in \(root.path)"
            ),
            simulator: SimulatorDeepAudit(
                simctlExecutablePath: "/usr/bin/xcrun",
                totalDeviceCount: 1,
                bootedDeviceCount: 0,
                unavailableDeviceCount: 1,
                unavailableShutdownCount: 1,
                unavailableBytes: 800_000_000,
                availableDevicesBytes: 0,
                coreSimulatorCachePath: root.appendingPathComponent("Library/Developer/CoreSimulator/Caches").path,
                coreSimulatorCacheBytes: 400_000_000,
                topDevices: [
                    SimulatorDeviceRecord(
                        id: "12345678-90AB-CDEF-1234-567890ABCDEF",
                        name: "iPhone 15",
                        runtimeDisplayName: "iOS 17 5",
                        state: "Shutdown",
                        isAvailable: false,
                        dataBytes: 800_000_000,
                        dataPath: root.appendingPathComponent("Library/Developer/CoreSimulator/Devices/12345678").path
                    )
                ],
                runtimes: [],
                runtimeTotalBytes: 0,
                runtimeDeletableBytes: 0,
                diagnostic: "Scanned \(root.path)"
            )
        )

        XCTAssertEqual(snapshot.totalSafeReclaimableBytes, 2_900_000_000)

        let redacted = snapshot.redactedForExternalExport(homeDirectory: root)
        let encoded = String(data: try JSONEncoder().encode(redacted), encoding: .utf8) ?? ""
        XCTAssertFalse(encoded.contains(root.path), "Redacted export must never leak home directory")
        XCTAssertEqual(redacted.simulator.topDevices.first?.id, "12345678")
    }

    func testTrashCoreSimulatorCachesEnforcesBootedAndSymlinkLocks() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestSimMutatorTests-\(UUID().uuidString)", isDirectory: true)
        let cacheDir = root.appendingPathComponent("Library/Developer/CoreSimulator/Caches", isDirectory: true)
        let recycleBin = root.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: recycleBin, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let dyldSubdir = cacheDir.appendingPathComponent("dyld/24F74", isDirectory: true)
        try FileManager.default.createDirectory(at: dyldSubdir, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 4096).write(to: dyldSubdir.appendingPathComponent("cache.bin"))

        // 1. Booted simulator lock must abort fail-closed
        let lockedMutator = ContainerSimulatorMutator(
            homeDirectory: root,
            bootedSimulatorProbe: { 1 },
            itemRecycler: { url in
                let dst = recycleBin.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.moveItem(at: url, to: dst)
                return dst
            }
        )
        do {
            _ = try await lockedMutator.execute(.trashCoreSimulatorCaches)
            XCTFail("Expected activeWorkloadLocked when a simulator is booted")
        } catch let error as ContainerSimulatorMutationError {
            guard case .activeWorkloadLocked = error else {
                return XCTFail("Unexpected error case: \(error)")
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: dyldSubdir.path))

        // 2. Symlink inside Caches must abort fail-closed
        let symlinkURL = cacheDir.appendingPathComponent("escape-link")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: root)
        let idleMutator = ContainerSimulatorMutator(
            homeDirectory: root,
            bootedSimulatorProbe: { 0 },
            itemRecycler: { url in
                let dst = recycleBin.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
                try FileManager.default.moveItem(at: url, to: dst)
                return dst
            }
        )
        do {
            _ = try await idleMutator.execute(.trashCoreSimulatorCaches)
            XCTFail("Expected symlink inside Caches to abort fail-closed")
        } catch let error as ContainerSimulatorMutationError {
            guard case .activeWorkloadLocked = error else {
                return XCTFail("Unexpected error case: \(error)")
            }
        }

        // 3. Remove symlink -> clean execution moves dyld directory to recycleBin
        try FileManager.default.removeItem(at: symlinkURL)
        let outcome = try await idleMutator.execute(.trashCoreSimulatorCaches)
        XCTAssertEqual(outcome.trashedItemCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dyldSubdir.path))
    }

    func testPodmanAppleContainerAndHomebrewDryRunParsing() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestContainerExtTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let podmanDir = ContainerEngineKind.podmanMachine.defaultStorageURL(homeDirectory: root)
        let appleContainerDir = ContainerEngineKind.appleContainer.defaultStorageURL(homeDirectory: root)
        try FileManager.default.createDirectory(at: podmanDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appleContainerDir, withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 8192).write(to: podmanDir.appendingPathComponent("podman.raw"))
        try Data(repeating: 0x22, count: 4096).write(to: appleContainerDir.appendingPathComponent("rootfs.img"))

        let disks = ContainerSimulatorAuditor.measureVirtualDisks(homeDirectory: root)
        XCTAssertEqual(disks.count, 6)
        XCTAssertTrue(disks.first(where: { $0.engine == .podmanMachine })?.exists == true)
        XCTAssertTrue(disks.first(where: { $0.engine == .appleContainer })?.exists == true)

        let brewOutput = """
        Would remove: /Users/demo/Library/Caches/Homebrew/downloads/abc--ripgrep-14.1.tar.gz (5.4MB)
        Would remove: /Users/demo/Library/Caches/Homebrew/downloads/def--jq-1.7.tar.gz (1.2MB)
        ==> This operation would free approximately 6.6MB of disk space.
        """
        let parsedBrew = NativeDeveloperStorageInspector.parseHomebrewCleanupDryRun(output: brewOutput)
        XCTAssertEqual(parsedBrew.candidateCount, 2)
        XCTAssertEqual(parsedBrew.summaryLine, "==> This operation would free approximately 6.6MB of disk space.")
    }
}

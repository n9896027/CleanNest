import Darwin
import Foundation
import XCTest
@testable import CleanNest
@testable import CleanNestCore
@testable import CleanNestMutation

final class UpgradeLifecycleClosureTests: XCTestCase {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.zone.cleannest.upgrade-closure.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }

    private func makeIsolatedUpdateCacheDirectory() throws -> (root: URL, updatesURL: URL, cacheDir: AppUpdateCacheDirectory) {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("cleannest-update-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tempRoot.path)
        let updatesURL = tempRoot
            .appendingPathComponent("CleanNest", isDirectory: true)
            .appendingPathComponent("Updates", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        let cacheDir = try AppUpdateCacheDirectory(updatesURL, create: true)
        return (tempRoot, updatesURL, cacheDir)
    }

    // MARK: - 1. Build Number Upgrade Decision & Backwards Compatibility

    func testBuildNumberComparisonWithinSameSemanticVersion() throws {
        let package = AppUpdatePackage(
            name: "CleanNest-0.18.1-82.pkg",
            downloadURL: URL(string: "https://dl.cleannest.si/releases/download/v0.18.1/CleanNest-0.18.1-82.pkg")!,
            byteCount: 1024,
            sha256: String(repeating: "a", count: 64),
            version: "0.18.1",
            build: "82"
        )
        let release = GitHubReleaseInfo(
            version: SemanticVersion(parsing: "0.18.1")!,
            build: "82",
            tagName: "v0.18.1",
            title: "CleanNest 0.18.1",
            notes: "Hotfix",
            pageURL: URL(string: "https://github.com/n9896027/CleanNest/releases/tag/v0.18.1")!,
            publishedAt: Date(),
            installerPackage: package
        )

        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.18.1", localBuild: "81", release: release),
            .updateAvailable
        )
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.18.1", localBuild: "82", release: release),
            .upToDate
        )
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.18.1", localBuild: "83", release: release),
            .localVersionAhead
        )
        // Missing local build remains backward compatible with 3-segment semver comparison.
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.18.1", localBuild: nil, release: release),
            .upToDate
        )
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.18.0", localBuild: "99", release: release),
            .updateAvailable
        )
    }

    func testGitHubReleaseParserExtractsOptionalTopLevelBuildAndPackageBuild() throws {
        let jsonWithTopLevelBuild = """
        {
          "tag_name": "v0.18.1",
          "build": 82,
          "name": "CleanNest 0.18.1",
          "body": "Release notes",
          "html_url": "https://github.com/n9896027/CleanNest/releases/tag/v0.18.1",
          "draft": false,
          "prerelease": false,
          "published_at": "2026-12-22T00:00:00Z",
          "assets": []
        }
        """
        let parsed = try GitHubReleaseParser.parse(
            data: Data(jsonWithTopLevelBuild.utf8),
            owner: "n9896027",
            repository: "CleanNest"
        )
        XCTAssertEqual(parsed.resolvedBuild, "82")

        let jsonWithoutBuild = """
        {
          "tag_name": "v0.18.1",
          "name": "CleanNest 0.18.1",
          "body": "Release notes",
          "html_url": "https://github.com/n9896027/CleanNest/releases/tag/v0.18.1",
          "draft": false,
          "prerelease": false,
          "published_at": "2026-12-22T00:00:00Z",
          "assets": []
        }
        """
        let parsedNoBuild = try GitHubReleaseParser.parse(
            data: Data(jsonWithoutBuild.utf8),
            owner: "n9896027",
            repository: "CleanNest"
        )
        XCTAssertNil(parsedNoBuild.resolvedBuild)
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.18.1", localBuild: "81", release: parsedNoBuild),
            .upToDate
        )
    }

    // MARK: - 2. Relaunch Intent Beacon Atomic Write, TTL & Symlink Rejection

    func testRelaunchIntentAtomicWriteReadTTLAndSymlinkDefense() throws {
        let (_, updatesURL, cacheDir) = try makeIsolatedUpdateCacheDirectory()
        let nowEpoch: Int64 = 1_800_000_000
        let intent = AppUpdateRelaunchIntent(
            targetVersion: "0.18.1",
            targetBuild: "82",
            createdAtEpoch: nowEpoch,
            ttlSeconds: 1800,
            launchMode: .menubarOnly,
            sourcePID: 4242
        )

        try cacheDir.writeRelaunchIntent(intent)
        let loaded = try XCTUnwrap(cacheDir.readRelaunchIntent())
        XCTAssertEqual(loaded, intent)
        XCTAssertTrue(loaded.isValid(at: nowEpoch + 120))
        XCTAssertFalse(loaded.isValid(at: nowEpoch + 1801))
        XCTAssertFalse(loaded.isValid(at: nowEpoch - 120))

        // Verify 0600 permissions on disk.
        var info = stat()
        XCTAssertEqual(lstat(cacheDir.relaunchIntentURL.path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o7777, 0o600)

        // Replace file with a symlink and verify readRelaunchIntent refuses to dereference it.
        try cacheDir.removeRelaunchIntent()
        let decoyURL = updatesURL.deletingLastPathComponent().appendingPathComponent("decoy.json")
        try Data("{\"schemaVersion\":1}".utf8).write(to: decoyURL)
        try FileManager.default.createSymbolicLink(at: cacheDir.relaunchIntentURL, withDestinationURL: decoyURL)
        XCTAssertNil(cacheDir.readRelaunchIntent())
    }

    // MARK: - 3. Stale Package & Expired Beacon Cleanup

    func testCleanupStaleArtifactsRemovesOldPackagesAndExpiredIntentButPreservesSymlinkTarget() throws {
        let (tempRoot, updatesURL, cacheDir) = try makeIsolatedUpdateCacheDirectory()
        let oldPkg = updatesURL.appendingPathComponent("CleanNest-0.18.0-81.pkg")
        let keepPkg = updatesURL.appendingPathComponent("CleanNest-0.18.1-82.pkg")
        let oldPart = updatesURL.appendingPathComponent("CleanNest-0.17.0-80.pkg.part")
        let outsideTarget = tempRoot.appendingPathComponent("outside-precious.txt")
        try Data("pkg-old".utf8).write(to: oldPkg)
        try Data("pkg-keep".utf8).write(to: keepPkg)
        try Data("part-old".utf8).write(to: oldPart)
        try Data("keep-me".utf8).write(to: outsideTarget)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: oldPkg.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keepPkg.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: oldPart.path)

        let symlinkInUpdates = updatesURL.appendingPathComponent("evil.pkg")
        try FileManager.default.createSymbolicLink(at: symlinkInUpdates, withDestinationURL: outsideTarget)

        let nowEpoch: Int64 = 1_800_005_000
        let expiredIntent = AppUpdateRelaunchIntent(
            targetVersion: "0.18.0",
            targetBuild: "81",
            createdAtEpoch: nowEpoch - 3600,
            ttlSeconds: 1800,
            launchMode: .window,
            sourcePID: 100
        )
        try cacheDir.writeRelaunchIntent(expiredIntent)

        let result = try cacheDir.cleanupStaleArtifacts(
            keepingPackageFileName: "CleanNest-0.18.1-82.pkg",
            removeExpiredIntentOnly: true,
            nowEpoch: nowEpoch
        )
        XCTAssertEqual(result.removedPackageFiles, ["CleanNest-0.17.0-80.pkg.part", "CleanNest-0.18.0-81.pkg"])
        XCTAssertTrue(result.removedStaleIntent)
        XCTAssertTrue(FileManager.default.fileExists(atPath: keepPkg.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldPkg.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheDir.relaunchIntentURL.path))
        // Symlink target outside Updates must never be touched.
        XCTAssertTrue(FileManager.default.fileExists(atPath: outsideTarget.path))
    }

    // MARK: - 4. 15-Category Active Write-Operation Guard & Idle Non-Blocking

    @MainActor
    func testDeferredInstallerStillConfirmsManualQuitDuringWriteButAllowsPreinstallSignal() {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CleanNest.pkg")
        let package = AppUpdatePackage(
            name: url.lastPathComponent, downloadURL: url, byteCount: 1024,
            sha256: String(repeating: "a", count: 64), version: "0.18.1", build: "82"
        )
        store.appUpdateDownloadState = .installerOpened(packageURL: url, package: package)
        func requiresConfirmation(signal: Bool = false, powerOff: Bool = false) -> Bool {
            CleanNestAppDelegate.requiresTerminationConfirmation(
                store: store, terminationRequestedBySignal: signal, systemIsPoweringOff: powerOff
            )
        }

        XCTAssertTrue(store.appUpdateDownloadState.isInstallerOpened)
        XCTAssertFalse(requiresConfirmation())
        store.phase = .executing("Cleaning")
        XCTAssertTrue(requiresConfirmation())
        XCTAssertFalse(requiresConfirmation(signal: true))
        XCTAssertFalse(requiresConfirmation(powerOff: true))
        store.phase = .idle
        XCTAssertFalse(requiresConfirmation())
    }

    @MainActor
    func testActiveDestructiveOrWriteOperationGuardCoversMutationsWithoutBlockingIdleOrSteadyState() {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)

        // Fresh idle state must never block.
        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)

        // Steady-state passive features must NOT block:
        // - saved turbo journal awaiting optional restore
        // - passive autopilot background sleep task
        // - completed uninstall session summary
        // - updater's own states (no self-deadlock)
        store.proTurboJournal = TurboSessionJournal(createdAt: Date(), terminatedApps: [])
        store.proAutopilotEnabled = true
        var completedUninstall = ApplicationUninstallSession(applicationID: "app", applicationName: "Test")
        completedUninstall.finish()
        store.applicationUninstallSession = completedUninstall
        store.appUpdateState = .checking(currentVersion: "0.18.1")
        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)

        // 1. Cleanup / executing phase
        store.phase = .executing("Cleaning")
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.phase = .idle

        // 2. Restore
        store.cleanupRestoringItemID = "item-1"
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.cleanupRestoringItemID = nil

        // 3. Eject mounted installer
        store.ejectingMountedInstallerID = "dmg-1"
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.ejectingMountedInstallerID = nil

        // 4. Pro active execution & background autopilot mutating pass
        store.proIsExecutingAction = true
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.proIsExecutingAction = false
        store.proAutopilotBackgroundPassExecuting = true
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.proAutopilotBackgroundPassExecuting = false

        // 5. Space advisor action
        store.spaceAdvisorIsExecutingAction = true
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.spaceAdvisorIsExecutingAction = false

        // 6. Local model storage / stop / service start-stop
        store.localModelStorageActionID = "model-1"
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.localModelStorageActionID = nil
        store.localAIServiceState = .starting
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.localAIServiceState = .ready(modelID: "m1")
        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)

        // 7. Active uninstall session (incomplete)
        store.applicationUninstallSession = ApplicationUninstallSession(applicationID: "app-2", applicationName: "App2")
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.applicationUninstallSession?.finish()
        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)

        // 8. Container / Simulator action
        store.containerSimulatorIsRunningTargetedAction = true
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.containerSimulatorIsRunningTargetedAction = false

        // 9. Agent workspace recovery & native developer storage action
        store.agentWorkspaceRecoveryPhase = .creatingBackup
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.agentWorkspaceRecoveryPhase = .idle

        // 10. System maintenance
        if let firstMaintenance = MaintenanceAction.allCases.first {
            store.maintenanceStage = .executing(firstMaintenance)
            XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
            store.maintenanceStage = .idle
        }

        // 11. Orphan reap / process terminate / broken agents & symlinks
        store.orphanProcessReapIsRunning = true
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.orphanProcessReapIsRunning = false
        store.trashingBrokenSymlinks = true
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.trashingBrokenSymlinks = false

        // 12. Thermal control write in flight
        store.thermalControlInFlight = true
        XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation)
        store.thermalControlInFlight = false

        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)
    }

    // MARK: - 5. Menu Bar Silent Update Entry & Relaunch Mode Resolution

    @MainActor
    func testMenuBarAvailableUpdateReleaseAndRelaunchModeResolution() {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        store.isMainWindowVisible = false
        XCTAssertEqual(store.resolvedUpdateRelaunchMode, .menubarOnly)
        XCTAssertNil(store.menuBarAvailableUpdateRelease)

        let release = GitHubReleaseInfo(
            version: SemanticVersion(parsing: "0.18.1")!,
            build: "82",
            tagName: "v0.18.1",
            title: "CleanNest 0.18.1",
            notes: "Update notes",
            pageURL: URL(string: "https://github.com/n9896027/CleanNest/releases/tag/v0.18.1")!,
            publishedAt: Date()
        )
        store.appUpdateState = .updateAvailable(currentVersion: "0.18.0", release: release)
        XCTAssertEqual(store.menuBarAvailableUpdateRelease, release)

        store.isMainWindowVisible = true
        XCTAssertEqual(store.resolvedUpdateRelaunchMode, .window)
    }

    @MainActor
    func testShutdownForTerminationIsIdempotent() {
        let store = AppStore(settings: makeIsolatedDefaults(), demoModeOverride: false)
        XCTAssertFalse(store.hasShutdownForTermination)
        store.shutdownForTermination()
        XCTAssertTrue(store.hasShutdownForTermination)
        // Second call must be a safe no-op.
        store.shutdownForTermination()
        XCTAssertTrue(store.hasShutdownForTermination)
    }
}

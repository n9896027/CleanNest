import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import CleanNest
@testable import CleanNestCore
@testable import CleanNestMutation

final class UpgradeLifecycleClosureTests: XCTestCase {
    private func makeIsolatedDefaults() -> UserDefaults {
        InMemoryTestDefaults()
    }

    @MainActor
    private func makeIsolatedStore(
        defaults: UserDefaults? = nil,
        demoModeOverride: Bool = false
    ) -> AppStore {
        let store = AppStore(
            settings: defaults ?? makeIsolatedDefaults(),
            demoModeOverride: demoModeOverride,
            startBackgroundTasks: false
        )
        addTeardownBlock {
            Task { @MainActor in
                store.shutdownForTermination()
            }
        }
        return store
    }

    private func makeIsolatedUpdateCacheDirectory() throws -> (root: URL, updatesURL: URL, cacheDir: AppUpdateCacheDirectory) {
        let tempRoot = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true)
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
            localVersion: "0.18.1", localBuild: "81",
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
    func testDeferredInstallerDoesNotBypassQuitConfirmationDuringWrite() {
        let store = makeIsolatedStore()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CleanNest.pkg")
        let package = AppUpdatePackage(
            name: url.lastPathComponent, downloadURL: url, byteCount: 1024,
            sha256: String(repeating: "a", count: 64), version: "0.18.1", build: "82"
        )
        store.appUpdateDownloadState = .installerOpened(packageURL: url, package: package)
        func requiresConfirmation(powerOff: Bool = false) -> Bool {
            CleanNestAppDelegate.requiresTerminationConfirmation(
                store: store, systemIsPoweringOff: powerOff
            )
        }

        XCTAssertTrue(store.appUpdateDownloadState.isInstallerOpened)
        XCTAssertFalse(requiresConfirmation())
        store.phase = .executing("Cleaning")
        XCTAssertTrue(requiresConfirmation())
        XCTAssertFalse(requiresConfirmation(powerOff: true))
        store.phase = .idle
        XCTAssertFalse(requiresConfirmation())
    }

    @MainActor
    func testActiveDestructiveOrWriteOperationGuardCoversMutationsWithoutBlockingIdleOrSteadyState() {
        let store = makeIsolatedStore()

        // Fresh idle state must never block.
        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)

        // Steady-state passive features must NOT block:
        // - empty Turbo journal with no pending restore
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

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("test.pkg")
        let package = AppUpdatePackage(name: "test.pkg", downloadURL: url, byteCount: 12, sha256: "")
        store.appUpdateDownloadState = .downloading(package: package)
        store.appUpdateInstallerOpenIsInFlight = true
        store.proAutopilotBackgroundTask = Task {}
        defer { store.proAutopilotBackgroundTask?.cancel() }
        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)
        store.appUpdateDownloadState = .verifying(packageURL: url, package: package)
        XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation)

        // Assert each flag independently, including the return to idle. A
        // sticky flag must not turn every subsequent positive test green.
        var reasons = Set<String>()
        func exercise<T>(_ key: ReferenceWritableKeyPath<AppStore, T>, _ active: T, line: UInt = #line) {
            let idle = store[keyPath: key]
            XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation, line: line)
            store[keyPath: key] = active
            XCTAssertTrue(store.hasActiveDestructiveOrWriteOperation, line: line)
            XCTAssertEqual(store.activeDestructiveOrWriteOperationReasons.count, 1, line: line)
            XCTAssertFalse(store.activeOperationDescription.isEmpty, line: line)
            reasons.insert(store.activeOperationDescription)
            store[keyPath: key] = idle
            XCTAssertFalse(store.hasActiveDestructiveOrWriteOperation, line: line)
        }
        exercise(\.ledgerWriteInFlight, true)
        exercise(\.phase, .executing("Cleaning"))
        exercise(\.cleanupRestoringItemID, "item")
        exercise(\.cleanupRestoringRecordID, "record")
        exercise(\.ejectingMountedInstallerID, "dmg")
        exercise(\.proIsExecutingAction, true)
        exercise(\.proTurboJournal, TurboSessionJournal(terminatedApps: [
            TurboSessionJournalEntry(bundleIdentifier: "test", displayName: "App", bundlePath: "/test", physicalFootprintBytes: 1)
        ]))
        exercise(\.proAutopilotBackgroundPassExecuting, true)
        exercise(\.spaceAdvisorIsExecutingAction, true)
        exercise(\.localModelStorageActionID, "model")
        exercise(\.stoppingExternalLocalModelRuntimeID, "runtime")
        exercise(\.localAIServiceState, .starting)
        exercise(\.localAIServiceState, .stopping)
        exercise(\.applicationUninstallSession, ApplicationUninstallSession(applicationID: "test", applicationName: "Test"))
        exercise(\.containerSimulatorRunningAction, .pruneDockerBuildCache)
        exercise(\.containerSimulatorIsRunningTargetedAction, true)
        exercise(\.agentWorkspaceRecoveryPhase, .creatingBackup)
        exercise(\.nativeDeveloperStorageActionTool, .gitWorktree)
        let maintenance = MaintenanceAction.allCases[0]
        exercise(\.maintenanceStage, .executing(maintenance))
        exercise(\.maintenanceStage, .verifying(maintenance))
        exercise(\.maintenanceTokenLock, MaintenanceOperationTokenLock(activeToken: UUID()))
        exercise(\.orphanProcessReapIsRunning, true)
        exercise(\.terminatingMemoryProcessID, "pid")
        exercise(\.trashingBrokenLaunchAgents, true)
        exercise(\.trashingBrokenSymlinks, true)
        exercise(\.thermalControlInFlight, true)
        exercise(\.thermalCoordinator.thermalManualPercent, 60)
        exercise(\.thermalCoordinator.thermalAutopilotEnabled, true)
        XCTAssertEqual(reasons.count, 15)
    }

    @MainActor
    func testInstallerHandoffWhileWritingRetainsVerifiedPackageForRetry() throws {
        let (_, updates, cache) = try makeIsolatedUpdateCacheDirectory()
        let file = updates.appendingPathComponent("CleanNest-0.18.1-83.pkg")
        let bytes = Data("offline test".utf8)
        try bytes.write(to: file)
        let package = AppUpdatePackage(
            name: file.lastPathComponent, downloadURL: file, byteCount: Int64(bytes.count),
            sha256: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
            version: "0.18.1", build: "83"
        )
        let store = makeIsolatedStore()
        let verified = try VerifiedAppUpdatePackage(
            releaseVersion: "0.18.1", releaseBuild: "83", package: package, fileURL: file,
            trust: AppUpdateInstallerTrustEvidence(teamIdentifier: "NC33STD88A")
        )
        store.verifiedAppUpdatePackage = verified
        XCTAssertTrue(verified.package.isSameAsset(as: package))
        store.appUpdateDownloadState = .readyToInstall(packageURL: verified.fileURL, package: package)
        store.ledgerWriteInFlight = true
        store.openDownloadedUpdateInstaller()
        guard case let .failed(message, _, retryURL) = store.appUpdateDownloadState else {
            return XCTFail("Expected a busy error before handoff, got \(store.appUpdateDownloadState)")
        }
        XCTAssertTrue(message.contains(store.activeOperationDescription))
        XCTAssertEqual(retryURL, verified.fileURL)
        XCTAssertNotNil(store.verifiedAppUpdatePackage)
        XCTAssertNil(store.appUpdateDownloadTask)
        XCTAssertFalse(store.appUpdateInstallerOpenIsInFlight)
        XCTAssertNil(cache.readRelaunchIntent())
    }

    func testOptionalBuildTTLBoundaryAndInstalledDigestCacheCleanup() throws {
        let (_, updates, cache) = try makeIsolatedUpdateCacheDirectory()
        let now: Int64 = 1800000000
        let intent = AppUpdateRelaunchIntent(targetVersion: "0.18.1", createdAtEpoch: now, launchMode: .window)
        try cache.writeRelaunchIntent(intent)
        XCTAssertEqual(try XCTUnwrap(cache.readRelaunchIntent()), intent)
        XCTAssertTrue(intent.isValid(at: now + 1799))
        XCTAssertFalse(intent.isValid(at: now + 1800))
        XCTAssertFalse(intent.isValid(at: now - 1))
        XCTAssertFalse(intent.isValid(at: .min))
        let installed = "1234567890abcdef-CleanNest-0.18.1-82.pkg"
        let future = "fedcba0987654321-CleanNest-0.18.1-83.pkg"
        let keep = [future, future + ".part", future + ".part.meta.json", "other.pkg", "CleanNest-0.19.0-1.pkg"]
        for name in [installed] + keep { try Data().write(to: updates.appendingPathComponent(name)) }
        let result = try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: "82", nowEpoch: now)
        XCTAssertTrue(result.removedStaleIntent)
        XCTAssertEqual(result.removedPackageFiles, [installed])
        for name in keep { XCTAssertTrue(FileManager.default.fileExists(atPath: updates.appendingPathComponent(name).path)) }

        let pending = AppUpdateRelaunchIntent(targetVersion: "0.18.1", targetBuild: "83", createdAtEpoch: now, launchMode: .menubarOnly)
        try cache.writeRelaunchIntent(pending)
        for build in ["82", nil] {
            XCTAssertFalse(try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: build, nowEpoch: now).removedAnything)
        }
        XCTAssertEqual(cache.readRelaunchIntent(), pending)
        XCTAssertTrue(try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: "83", nowEpoch: now).removedStaleIntent)
    }

    func testLegacyPackageResolvesBuildAndConflictingManifestFailsClosed() throws {
        let json = """
        {"tag_name":"v0.18.1","draft":false,"prerelease":false,"html_url":"https://github.com/n9896027/CleanNest/releases/tag/v0.18.1",
        "assets":[{"name":"CleanNest-0.18.1-83.pkg","state":"uploaded","size":1,"digest":"sha256:\(String(repeating: "a", count: 64))",
        "browser_download_url":"https://github.com/n9896027/CleanNest/releases/download/v0.18.1/CleanNest-0.18.1-83.pkg"}]}
        """
        func parse(_ input: String) throws -> GitHubReleaseInfo {
            try GitHubReleaseParser.parse(data: Data(input.utf8), owner: "n9896027", repository: "CleanNest")
        }
        let release = try parse(json)
        XCTAssertEqual(try AppUpdatePolicy.decision(localVersion: "0.18.1", localBuild: "82", release: release), .updateAvailable)
        XCTAssertEqual(release.updatePromptID, "v0.18.1#83")
        XCTAssertThrowsError(try parse("{\"build\":\"82\"," + json.dropFirst()))
        XCTAssertEqual(try parse("{\"build\":\"83\"," + json.dropFirst()).resolvedBuild, "83")
    }

    // MARK: - 5. Menu Bar Silent Update Entry & Relaunch Mode Resolution

    @MainActor
    func testMenuBarAvailableUpdateReleaseAndRelaunchModeResolution() {
        let store = makeIsolatedStore()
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
        let store = makeIsolatedStore()
        XCTAssertFalse(store.hasShutdownForTermination)
        store.shutdownForTermination()
        XCTAssertTrue(store.hasShutdownForTermination)
        // Second call must be a safe no-op.
        store.shutdownForTermination()
        XCTAssertTrue(store.hasShutdownForTermination)
    }

    // An update can share the installed semantic version but carry a different build.
    private func promptRelease(build: String?) -> GitHubReleaseInfo {
        GitHubReleaseInfo(version: SemanticVersion(parsing: "0.18.1")!, build: build, tagName: "v0.18.1",
                          title: "Fixture", notes: "", pageURL: URL(string: "https://example.invalid/release")!,
                          publishedAt: nil)
    }

    func testPromptIdentityAndBannerDistinguishSameTagHotfixes() {
        let current = promptRelease(build: "82")
        let later = promptRelease(build: "83")
        XCTAssertNotEqual(current.updatePromptID, later.updatePromptID)
        XCTAssertNotEqual(current.updateDisplayVersion, later.updateDisplayVersion)
        XCTAssertTrue(later.updateDisplayVersion.contains(later.tagName))
        XCTAssertTrue(later.updateDisplayVersion.contains("83"))
    }

    func testLegacyPromptOmitsUnknownBuildFromBothIdentityAndDisplay() {
        for build in [nil, "", "  ", "unavailable"] {
            let release = promptRelease(build: build)
            XCTAssertEqual(release.updateDisplayVersion, release.tagName)
            XCTAssertEqual(release.updatePromptID, release.tagName)
        }
    }

    @MainActor
    func testMenuBannerDisappearsWhenUpdateIsNoLongerAvailable() {
        let store = makeIsolatedStore(demoModeOverride: true)
        let tag = "0.18.1"
        let release = promptRelease(build: "83")
        let inactive: [AppUpdateState] = [
            .idle, .checking(currentVersion: tag), .noPublishedRelease(currentVersion: tag),
            .upToDate(currentVersion: tag, release: release), .localVersionAhead(currentVersion: tag, release: release),
            .failed(currentVersion: tag, message: "offline")
        ]
        for state in inactive {
            store.appUpdateState = .updateAvailable(currentVersion: tag, release: release)
            XCTAssertEqual(store.menuBarAvailableUpdateRelease, release)
            store.appUpdateState = state
            XCTAssertNil(store.menuBarAvailableUpdateRelease)
        }
    }

    func testCleanupRemovesAllInstalledPartialDownloadCompanionsIdempotently() throws {
        let (_, updates, cache) = try makeIsolatedUpdateCacheDirectory()
        let names = ["", "ABCDEF0123456789-"].flatMap { prefix in
            ["", ".part", ".part.meta.json"].map { prefix + "CleanNest-0.18.1-82.pkg" + $0 }
        }
        for name in names { try Data().write(to: updates.appendingPathComponent(name)) }
        let result = try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: "82")
        XCTAssertEqual(result.removedPackageFiles, names.sorted())
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: updates.path).isEmpty)
        XCTAssertFalse(try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: "82").removedAnything)
    }

    func testCleanupPreservesUnrecognizedNamesAndSharedFiles() throws {
        let (_, updates, cache) = try makeIsolatedUpdateCacheDirectory()
        let name = "CleanNest-0.18.1-82.pkg"
        let names = [name, "backup-\(name)", "1234-\(name)", "\(name).json", "\(name).part.bak"]
        for file in names { try Data([1]).write(to: updates.appendingPathComponent(file)) }
        let fm = FileManager.default
        try fm.linkItem(at: updates.appendingPathComponent(name), to: updates.appendingPathComponent("another"))
        XCTAssertFalse(try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: "82").removedAnything)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: updates.path).sorted(), (names + ["another"]).sorted())
    }

    func testCleanupDoesNotGuessEqualVersionBuildWhenLocalMetadataIsInvalid() throws {
        let (_, updates, cache) = try makeIsolatedUpdateCacheDirectory()
        let file = updates.appendingPathComponent("CleanNest-0.18.1-81.pkg")
        try Data([1]).write(to: file)
        for build in [nil, "82beta", "-1", "８２", String(repeating: "9", count: 32)] {
            XCTAssertFalse(try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: build).removedAnything)
        }
        XCTAssertEqual(try Data(contentsOf: file), Data([1]))
        XCTAssertEqual(try cache.cleanupStaleArtifacts(localVersion: "0.18.2", localBuild: nil).removedPackageFiles,
                       [file.lastPathComponent])
    }

    func testCacheRejectsUpdatesDirectoryReplacementBeforeCleanup() throws {
        let (root, updates, cache) = try makeIsolatedUpdateCacheDirectory()
        let fm = FileManager.default
        let old = root.appendingPathComponent("original")
        let name = "CleanNest-0.18.1-81.pkg"
        try Data([1]).write(to: updates.appendingPathComponent(name))
        try fm.moveItem(at: updates, to: old)
        try fm.createDirectory(at: updates, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try Data([2]).write(to: updates.appendingPathComponent(name))
        XCTAssertThrowsError(try cache.cleanupStaleArtifacts(localVersion: "0.18.1", localBuild: "82"))
        XCTAssertEqual(try Data(contentsOf: old.appendingPathComponent(name)), Data([1]))
        XCTAssertEqual(try Data(contentsOf: updates.appendingPathComponent(name)), Data([2]))
    }

    func testRejectedIntentDoesNotReplacePendingMenuRelaunch() throws {
        let (_, _, cache) = try makeIsolatedUpdateCacheDirectory()
        let pending = AppUpdateRelaunchIntent(targetVersion: "0.18.1", targetBuild: "83", launchMode: .menubarOnly)
        try cache.writeRelaunchIntent(pending)
        let invalid: [AppUpdateRelaunchIntent] = [
            .init(schemaVersion: 2, targetVersion: "0.18.1", launchMode: .window),
            .init(targetVersion: "0.18.1-beta", launchMode: .window),
            .init(targetVersion: "0.18.1", targetBuild: "82x", launchMode: .window),
            .init(targetVersion: "0.18.1", ttlSeconds: 1801, launchMode: .window),
            .init(targetVersion: "0.18.1", launchMode: .window, sourcePID: 0)
        ]
        for intent in invalid {
            XCTAssertThrowsError(try cache.writeRelaunchIntent(intent))
            XCTAssertEqual(cache.readRelaunchIntent(), pending)
        }
    }

    // MARK: - 6. v0.19.1 Auto-Update Defaults, Prompt Policy, Write Lock & Termination Safety

    @MainActor
    func testAutomaticCheckDefaultsEnabledWhenUnsetAndRespectsExplicitFalse() {
        let defaults = makeIsolatedDefaults()
        XCTAssertNil(defaults.object(forKey: "automaticallyChecksForUpdates"))
        let defaultStore = makeIsolatedStore(defaults: defaults)
        XCTAssertTrue(defaultStore.automaticallyChecksForUpdates)

        defaultStore.setAutomaticallyChecksForUpdates(false)
        XCTAssertFalse(defaultStore.automaticallyChecksForUpdates)
        XCTAssertEqual(defaults.object(forKey: "automaticallyChecksForUpdates") as? Bool, false)

        let reloaded = makeIsolatedStore(defaults: defaults)
        XCTAssertFalse(reloaded.automaticallyChecksForUpdates)
    }

    func testAutomaticCheckPolicySupportsVersionChangeAndDebounce() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let twoMinutesAgo = now.addingTimeInterval(-120)
        let oneHourAgo = now.addingTimeInterval(-3600)
        let twentyFiveHoursAgo = now.addingTimeInterval(-25 * 3600)

        // Rapid restart debounce when no success yet.
        XCTAssertFalse(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: twoMinutesAgo,
            lastSuccessfulAt: nil,
            now: now
        ))
        // Cross-version upgrade forces a fresh check even inside 24h window.
        XCTAssertTrue(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: oneHourAgo,
            lastSuccessfulAt: oneHourAgo,
            lastCheckedLocalVersion: "0.18.1",
            currentLocalVersion: "0.19.1",
            now: now
        ))
        // Same version inside 24h does not re-check.
        XCTAssertFalse(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: oneHourAgo,
            lastSuccessfulAt: oneHourAgo,
            lastCheckedLocalVersion: "0.19.1",
            currentLocalVersion: "0.19.1",
            now: now
        ))
        // After 24h, checks again.
        XCTAssertTrue(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: twentyFiveHoursAgo,
            lastSuccessfulAt: twentyFiveHoursAgo,
            lastCheckedLocalVersion: "0.19.1",
            currentLocalVersion: "0.19.1",
            now: now
        ))
    }

    @MainActor
    func testUpdatePromptPolicyCoversAllThreeSurfacesRemindLaterSkipAndDeferral() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let release = promptRelease(build: "84")
        let nextRelease = promptRelease(build: "85")

        // Main window & desktop widgets present window when idle, defer when busy.
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: release.updatePromptID, surface: .mainWindow, hasActiveWriteOperation: false,
            skippedVersionID: nil, remindLaterUntil: nil, remindLaterVersionID: nil,
            alreadyPromptedVersionID: nil, now: now
        ), .presentWindow)
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: release.updatePromptID, surface: .desktopWidgets, hasActiveWriteOperation: false,
            skippedVersionID: nil, remindLaterUntil: nil, remindLaterVersionID: nil,
            alreadyPromptedVersionID: nil, now: now
        ), .presentWindow)
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: release.updatePromptID, surface: .desktopWidgets, hasActiveWriteOperation: true,
            skippedVersionID: nil, remindLaterUntil: nil, remindLaterVersionID: nil,
            alreadyPromptedVersionID: nil, now: now
        ), .deferUntilIdle)

        // Menu-bar-only presents banner + notification and never swallows prompt tag.
        let defaults = makeIsolatedDefaults()
        let store = makeIsolatedStore(defaults: defaults)
        store.isMainWindowVisible = false
        store.desktopWidgetsEnabled = false
        store.appUpdateState = .updateAvailable(currentVersion: "0.18.1", release: release)
        store.evaluateAutomaticUpdatePrompt(for: release, now: now)
        XCTAssertFalse(store.showingUpdateChecker)
        XCTAssertNil(defaults.string(forKey: "lastAutomaticUpdatePromptTag"))
        XCTAssertEqual(store.pendingDeferredUpdatePromptRelease, release)

        // Switching to desktop widget surface consumes deferred prompt.
        store.desktopWidgetsEnabled = true
        store.presentDeferredUpdatePromptIfIdle(now: now)
        XCTAssertTrue(store.showingUpdateChecker)

        // Remind Later suppresses same version for 24h, but allows a newer version immediately.
        store.remindLaterForAvailableUpdate(now: now)
        XCTAssertFalse(store.showingUpdateChecker)
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: release.updatePromptID, surface: .mainWindow, hasActiveWriteOperation: false,
            skippedVersionID: store.skippedAppUpdateVersionTag,
            remindLaterUntil: store.appUpdateRemindLaterUntil,
            remindLaterVersionID: store.appUpdateRemindLaterVersionTag,
            alreadyPromptedVersionID: nil, now: now.addingTimeInterval(3600)
        ), .suppressRemindLaterCooldown)
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: release.updatePromptID, surface: .mainWindow, hasActiveWriteOperation: false,
            skippedVersionID: store.skippedAppUpdateVersionTag,
            remindLaterUntil: store.appUpdateRemindLaterUntil,
            remindLaterVersionID: store.appUpdateRemindLaterVersionTag,
            alreadyPromptedVersionID: nil, now: now.addingTimeInterval(24 * 3600 + 1)
        ), .presentWindow)
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: nextRelease.updatePromptID, surface: .mainWindow, hasActiveWriteOperation: false,
            skippedVersionID: store.skippedAppUpdateVersionTag,
            remindLaterUntil: store.appUpdateRemindLaterUntil,
            remindLaterVersionID: store.appUpdateRemindLaterVersionTag,
            alreadyPromptedVersionID: nil, now: now.addingTimeInterval(60)
        ), .presentWindow)

        // Skip This Version suppresses banner and prompt for that version only.
        store.skipAvailableUpdateVersion()
        XCTAssertNil(store.menuBarAvailableUpdateRelease)
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: release.updatePromptID, surface: .mainWindow, hasActiveWriteOperation: false,
            skippedVersionID: store.skippedAppUpdateVersionTag,
            remindLaterUntil: nil, remindLaterVersionID: nil,
            alreadyPromptedVersionID: nil, now: now
        ), .suppressSkippedVersion)
        XCTAssertEqual(AppUpdatePromptPolicy.decision(
            releasePromptID: nextRelease.updatePromptID, surface: .mainWindow, hasActiveWriteOperation: false,
            skippedVersionID: store.skippedAppUpdateVersionTag,
            remindLaterUntil: nil, remindLaterVersionID: nil,
            alreadyPromptedVersionID: nil, now: now
        ), .presentWindow)
    }

    @MainActor
    func testActiveWriteLockLifecycleSyncAndStaleCleanup() throws {
        let (_, updatesURL, cache) = try makeIsolatedUpdateCacheDirectory()
        let store = makeIsolatedStore()
        store.activeWriteLockCacheDirectoryOverride = updatesURL

        store.phase = .executing("Cleaning")
        store.syncActiveWriteOperationLock()
        let lock = try XCTUnwrap(cache.readActiveWriteLock())
        XCTAssertEqual(lock.pid, ProcessInfo.processInfo.processIdentifier)
        XCTAssertTrue(lock.isValid())

        // Clearing operation removes lock immediately.
        store.phase = .idle
        store.syncActiveWriteOperationLock()
        XCTAssertNil(cache.readActiveWriteLock())

        // Shutdown also clears any active lock immediately.
        store.phase = .executing("Cleaning")
        store.syncActiveWriteOperationLock()
        XCTAssertNotNil(cache.readActiveWriteLock())
        store.shutdownForTermination()
        XCTAssertNil(cache.readActiveWriteLock())

        // Stale expired lock is removed by cleanupStaleArtifacts.
        let expiredLock = AppUpdateActiveWriteLock(
            pid: ProcessInfo.processInfo.processIdentifier,
            createdAtEpoch: 1_700_000_000,
            ttlSeconds: 60,
            operationSummary: "Old task"
        )
        try cache.writeActiveWriteLock(expiredLock)
        let cleanup = try cache.cleanupStaleArtifacts(localVersion: "0.19.1", localBuild: "84", nowEpoch: 1_800_000_000)
        XCTAssertTrue(cleanup.removedStaleWriteLock)
        XCTAssertNil(cache.readActiveWriteLock())
    }

    @MainActor
    func testUpdateHandoffFlagOnlyExemptsImmediateHandoffNotManualQuit() {
        let store = makeIsolatedStore()
        store.phase = .executing("Cleaning")
        XCTAssertTrue(CleanNestAppDelegate.requiresTerminationConfirmation(
            store: store, systemIsPoweringOff: false,
            terminationRequestedBySignal: false, terminationRequestedByUpdateHandoff: false
        ))
        XCTAssertFalse(CleanNestAppDelegate.requiresTerminationConfirmation(
            store: store, systemIsPoweringOff: false,
            terminationRequestedBySignal: true, terminationRequestedByUpdateHandoff: false
        ))
        XCTAssertFalse(CleanNestAppDelegate.requiresTerminationConfirmation(
            store: store, systemIsPoweringOff: false,
            terminationRequestedBySignal: false, terminationRequestedByUpdateHandoff: true
        ))
    }
}

import Foundation
import XCTest
@testable import CleanNestCore

final class OrphanedLeftoverScannerTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs = []
        super.tearDown()
    }

    func testApplicationSortByNameSizeAndLastOpenedHandlesUnknownHonestly() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let alpha = InstalledApplication(
            name: "Alpha",
            bundleIdentifier: "com.example.alpha",
            version: "1.0",
            url: URL(fileURLWithPath: "/Applications/Alpha.app"),
            allocatedBytes: 100_000_000,
            modifiedAt: now,
            lastUsedAt: now.addingTimeInterval(-5 * 86_400)
        )
        let beta = InstalledApplication(
            name: "Beta",
            bundleIdentifier: "com.example.beta",
            version: "2.0",
            url: URL(fileURLWithPath: "/Applications/Beta.app"),
            allocatedBytes: 500_000_000,
            modifiedAt: now,
            lastUsedAt: nil
        )
        let gamma = InstalledApplication(
            name: "Gamma",
            bundleIdentifier: "com.example.gamma",
            version: "3.0",
            url: URL(fileURLWithPath: "/Applications/Gamma.app"),
            allocatedBytes: 250_000_000,
            modifiedAt: now,
            lastUsedAt: now.addingTimeInterval(-90 * 86_400)
        )

        XCTAssertEqual(ApplicationScanner.sort([gamma, beta, alpha], by: .name).map(\.name), ["Alpha", "Beta", "Gamma"])
        XCTAssertEqual(ApplicationScanner.sort([alpha, gamma, beta], by: .size).map(\.name), ["Beta", "Gamma", "Alpha"])
        // Last opened surfaces longest-unused first, placing nil ("未知") last without inventing dates.
        XCTAssertEqual(ApplicationScanner.sort([alpha, beta, gamma], by: .lastOpened).map(\.name), ["Gamma", "Alpha", "Beta"])
    }

    func testInspectDroppedApplicationIsReadOnlyAndRejectsInvalidTargets() async throws {
        let sandbox = try makeTempDir("CleanNest-DropPreview")
        let validApp = sandbox.appendingPathComponent("PreviewOnly.app", isDirectory: true)
        try makeAppBundle(at: validApp, bundleIdentifier: "com.example.previewonly")

        let plainFolder = sandbox.appendingPathComponent("NotAnApp", isDirectory: true)
        try FileManager.default.createDirectory(at: plainFolder, withIntermediateDirectories: true)

        let fakeAppWithoutPlist = sandbox.appendingPathComponent("Broken.app", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeAppWithoutPlist, withIntermediateDirectories: true)

        let symlinkApp = sandbox.appendingPathComponent("Link.app", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkApp, withDestinationURL: validApp)

        let scanner = ApplicationScanner(homeDirectory: sandbox)
        let inspected = await scanner.inspectApplication(at: validApp)
        let inspectedPlain = await scanner.inspectApplication(at: plainFolder)
        let inspectedBroken = await scanner.inspectApplication(at: fakeAppWithoutPlist)
        let inspectedSymlink = await scanner.inspectApplication(at: symlinkApp)
        XCTAssertEqual(inspected?.bundleIdentifier, "com.example.previewonly")
        XCTAssertEqual(inspected?.name, "PreviewOnly")
        XCTAssertNil(inspectedPlain)
        XCTAssertNil(inspectedBroken)
        XCTAssertNil(inspectedSymlink)
        XCTAssertTrue(FileManager.default.fileExists(atPath: validApp.path))
    }

    func testOrphanedLeftoverScannerAllowsOnlyVerifiedOldReverseDNSEntriesInFourRoots() async throws {
        let sandbox = try makeTempDir("CleanNest-OrphanValid")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oldDate = now.addingTimeInterval(-45 * 86_400)

        // Valid orphaned leftovers in all 4 allowed roots:
        // - Caches, Saved Application State, HTTPStorages are corroborated non-Preferences evidence.
        // - Preferences plist with matching non-Preferences bundle ID is corroborated and included in `items`.
        // - Standalone Preferences plist without corroborating non-Preferences evidence is strictly separated.
        let oldCache = home.appendingPathComponent("Library/Caches/com.removed.widget", isDirectory: true)
        let oldCorroboratedPref = home.appendingPathComponent("Library/Preferences/com.removed.widget.plist", isDirectory: false)
        let oldSavedState = home.appendingPathComponent("Library/Saved Application State/org.gone.editor.savedState", isDirectory: true)
        let oldHTTP = home.appendingPathComponent("Library/HTTPStorages/io.oldvendor.client", isDirectory: true)
        let oldStandalonePref = home.appendingPathComponent("Library/Preferences/net.former.tool.plist", isDirectory: false)

        // Forbidden roots (Application Support and Group Containers) must NEVER be targeted
        let appSupport = home.appendingPathComponent("Library/Application Support/com.removed.widget", isDirectory: true)
        let groupContainer = home.appendingPathComponent("Library/Group Containers/com.removed.widget", isDirectory: true)

        for dir in [oldCache, oldSavedState, oldHTTP, appSupport, groupContainer] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let payload = dir.appendingPathComponent("data.bin")
            try Data(repeating: 0x33, count: 4_096).write(to: payload)
            try setMtime(oldDate, on: payload)
            try setMtime(oldDate, on: dir)
        }
        try FileManager.default.createDirectory(at: oldStandalonePref.deletingLastPathComponent(), withIntermediateDirectories: true)
        for pref in [oldCorroboratedPref, oldStandalonePref] {
            try Data(repeating: 0x44, count: 4_096).write(to: pref)
            try setMtime(oldDate, on: pref)
        }

        let env = OrphanedLeftoverEnvironment(
            applicationRoots: [sandbox.appendingPathComponent("Apps", isDirectory: true)],
            launchAgentRoots: [sandbox.appendingPathComponent("LaunchAgents", isDirectory: true)],
            launchServicesLookup: { _ in [] },
            runningBundleIDsProbe: { [] }
        )
        let scanner = OrphanedLeftoverScanner(homeDirectory: home, minimumAgeDays: 30, environment: env)
        let result = await scanner.scan(now: now)

        XCTAssertEqual(
            Set(result.items.map(\.bundleIdentifier)),
            ["com.removed.widget", "org.gone.editor", "io.oldvendor.client"]
        )
        XCTAssertEqual(
            result.items.filter { $0.bundleIdentifier == "com.removed.widget" }.count,
            2,
            "Corroborated Preferences plist sharing bundle ID with Caches must be retained alongside Caches"
        )
        XCTAssertEqual(
            result.standalonePreferenceItems.map(\.bundleIdentifier),
            ["net.former.tool"],
            "Uncorroborated 4 KB standalone plist must be strictly separated from primary items"
        )
        XCTAssertEqual(result.standalonePreferenceItems.first?.confidence, .standalonePreference)
        XCTAssertTrue(result.items.allSatisfy { $0.confidence == .corroborated })
        XCTAssertFalse(result.items.contains { $0.url.path.contains("Application Support") })
        XCTAssertFalse(result.items.contains { $0.url.path.contains("Group Containers") })
        XCTAssertTrue(result.items.allSatisfy { !$0.asCleanupCandidate.isRecommended })
        XCTAssertTrue(result.items.allSatisfy { $0.inactiveDays >= 30 })
    }

    func testOrphanedLeftoverScannerRejectsAllFalsePositiveClasses() async throws {
        let sandbox = try makeTempDir("CleanNest-OrphanReject")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let appsDir = sandbox.appendingPathComponent("Applications", isDirectory: true)
        let systemAppsDir = sandbox.appendingPathComponent("SystemApplications", isDirectory: true)
        let userAppsDir = home.appendingPathComponent("Applications", isDirectory: true)
        let launchAgentsDir = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let cachesDir = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oldDate = now.addingTimeInterval(-60 * 86_400)
        let recentDate = now.addingTimeInterval(-10 * 86_400)

        for dir in [appsDir, systemAppsDir, userAppsDir, launchAgentsDir, cachesDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        // Installed apps in /Applications, ~/Applications, /System/Applications
        try makeAppBundle(at: appsDir.appendingPathComponent("InstalledSys.app"), bundleIdentifier: "com.installed.sys")
        try makeAppBundle(at: userAppsDir.appendingPathComponent("InstalledUser.app"), bundleIdentifier: "com.installed.user")
        try makeAppBundle(at: systemAppsDir.appendingPathComponent("SystemTool.app"), bundleIdentifier: "org.system.tool")

        // LaunchAgent plist
        let agentPlist = launchAgentsDir.appendingPathComponent("com.daemon.service.plist")
        try PropertyListSerialization.data(
            fromPropertyList: ["Label": "com.daemon.service"],
            format: .xml,
            options: 0
        ).write(to: agentPlist)

        // Create cache entries for every false-positive class
        let rejectedCacheNames = [
            "com.installed.sys",           // installed in /Applications
            "com.installed.sys.helper",    // helper of installed app
            "com.installed.user",          // installed in ~/Applications
            "org.system.tool",             // installed in /System/Applications
            "com.ls.registered",           // registered in LaunchServices
            "com.running.process",         // currently running
            "com.daemon.service",          // active LaunchAgent
            "com.apple.Safari",            // com.apple.* excluded
            "com.zone.cleannest",          // CleanNest itself excluded
            "group.com.shared.suite",      // group.* excluded
            "Homebrew",                    // non-reverse-DNS
            "foo.bar",                     // fewer than 3 segments
            "com.young.recent"             // <30 days old
        ]
        for name in rejectedCacheNames {
            let dir = cachesDir.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("cache.bin")
            try Data(repeating: 0x55, count: 4_096).write(to: file)
            let mtime = name == "com.young.recent" ? recentDate : oldDate
            try setMtime(mtime, on: file)
            try setMtime(mtime, on: dir)
        }

        // Directory with old folder mtime (60d) but fresh child file (10d) must also be rejected!
        let deceptiveDir = cachesDir.appendingPathComponent("com.deceptive.freshchild", isDirectory: true)
        try FileManager.default.createDirectory(at: deceptiveDir, withIntermediateDirectories: true)
        let freshChild = deceptiveDir.appendingPathComponent("recent.dat")
        try Data(repeating: 0x66, count: 4_096).write(to: freshChild)
        try setMtime(recentDate, on: freshChild)
        try setMtime(oldDate, on: deceptiveDir)

        // Symlink entry must be rejected
        let symlinkEntry = cachesDir.appendingPathComponent("com.symlink.escape", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkEntry, withDestinationURL: appsDir)

        // One genuinely orphaned >30d item to confirm scanner still finds real orphans
        let realOrphan = cachesDir.appendingPathComponent("com.real.orphan", isDirectory: true)
        try FileManager.default.createDirectory(at: realOrphan, withIntermediateDirectories: true)
        let orphanFile = realOrphan.appendingPathComponent("old.bin")
        try Data(repeating: 0x77, count: 4_096).write(to: orphanFile)
        try setMtime(oldDate, on: orphanFile)
        try setMtime(oldDate, on: realOrphan)

        let env = OrphanedLeftoverEnvironment(
            applicationRoots: [appsDir, userAppsDir, systemAppsDir],
            launchAgentRoots: [launchAgentsDir],
            launchServicesLookup: { bundleID in
                bundleID == "com.ls.registered" ? [appsDir.appendingPathComponent("Registered.app")] : []
            },
            runningBundleIDsProbe: { ["com.running.process"] }
        )

        let scanner = OrphanedLeftoverScanner(homeDirectory: home, minimumAgeDays: 30, environment: env)
        let result = await scanner.scan(now: now)

        XCTAssertEqual(result.items.map(\.bundleIdentifier), ["com.real.orphan"])
        XCTAssertGreaterThanOrEqual(result.rejectedInstalledCount, 7)
        XCTAssertGreaterThanOrEqual(result.rejectedAppleOrSystemCount, 2)
        XCTAssertGreaterThanOrEqual(result.rejectedRecentCount, 2)
        XCTAssertGreaterThanOrEqual(result.rejectedFormatOrSymlinkCount, 4)
    }

    func testNestedAppBundlesAndExecutablePathsAreCollectedAndNeverFlagged() async throws {
        let sandbox = try makeTempDir("CleanNest-NestedBundles")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let appsDir = sandbox.appendingPathComponent("Applications", isDirectory: true)
        let cachesDir = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let prefsDir = home.appendingPathComponent("Library/Preferences", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oldDate = now.addingTimeInterval(-90 * 86_400)

        for dir in [appsDir, cachesDir, prefsDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        // Simulate /Applications/Docker.app with nested .app, .appex, .xpc, .framework, and .bundle
        let dockerApp = appsDir.appendingPathComponent("Docker.app", isDirectory: true)
        try makeAppBundle(at: dockerApp, bundleIdentifier: "com.docker.docker")
        let nestedDesktop = dockerApp.appendingPathComponent("Contents/MacOS/Docker Desktop.app", isDirectory: true)
        try makeAppBundle(at: nestedDesktop, bundleIdentifier: "com.electron.dockerdesktop")
        let nestedExt = dockerApp.appendingPathComponent("Contents/PlugIns/DockerExt.appex", isDirectory: true)
        try makeAppBundle(at: nestedExt, bundleIdentifier: "com.docker.ext")
        let nestedXPC = dockerApp.appendingPathComponent("Contents/XPCServices/DockerHelper.xpc", isDirectory: true)
        try makeAppBundle(at: nestedXPC, bundleIdentifier: "com.docker.xpc")
        let nestedBundle = dockerApp.appendingPathComponent("Contents/Resources/Support.bundle", isDirectory: true)
        try makeAppBundle(at: nestedBundle, bundleIdentifier: "com.docker.support.bundle")

        let nestedFrameworkVersion = dockerApp.appendingPathComponent(
            "Contents/Frameworks/HelperKit.framework/Versions/A/Resources",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: nestedFrameworkVersion, withIntermediateDirectories: true)
        let fwPlist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.docker.framework.helper"],
            format: .xml,
            options: 0
        )
        try fwPlist.write(to: nestedFrameworkVersion.appendingPathComponent("Info.plist"))

        let collected = ApplicationScanner.collectInstalledBundleIdentifiers(roots: [appsDir])
        XCTAssertTrue(collected.contains("com.docker.docker"))
        XCTAssertTrue(collected.contains("com.electron.dockerdesktop"))
        XCTAssertTrue(collected.contains("com.docker.ext"))
        XCTAssertTrue(collected.contains("com.docker.xpc"))
        XCTAssertTrue(collected.contains("com.docker.support.bundle"))
        XCTAssertTrue(collected.contains("com.docker.framework.helper"))

        // Verify running executable path extraction catches EVERY nested .app segment
        let nestedExecPath = nestedDesktop.appendingPathComponent("Contents/MacOS/Docker Desktop").path
        let extractedFromExec = OrphanedLeftoverScanner.extractBundleIdentifiers(fromExecutablePath: nestedExecPath)
        XCTAssertEqual(extractedFromExec, ["com.docker.docker", "com.electron.dockerdesktop"])

        // Create old leftover entries matching nested components — none may be flagged!
        for nestedID in ["com.electron.dockerdesktop", "com.docker.ext", "com.docker.xpc", "com.docker.framework.helper", "com.docker.support.bundle"] {
            let cacheEntry = cachesDir.appendingPathComponent(nestedID, isDirectory: true)
            try FileManager.default.createDirectory(at: cacheEntry, withIntermediateDirectories: true)
            let dataFile = cacheEntry.appendingPathComponent("state.bin")
            try Data(repeating: 0x22, count: 4_096).write(to: dataFile)
            try setMtime(oldDate, on: dataFile)
            try setMtime(oldDate, on: cacheEntry)

            let prefFile = prefsDir.appendingPathComponent("\(nestedID).plist")
            try Data(repeating: 0x33, count: 4_096).write(to: prefFile)
            try setMtime(oldDate, on: prefFile)
        }

        let env = OrphanedLeftoverEnvironment(
            applicationRoots: [appsDir],
            launchAgentRoots: [],
            launchServicesLookup: { _ in [] },
            runningBundleIDsProbe: { [] }
        )
        let result = await OrphanedLeftoverScanner(homeDirectory: home, minimumAgeDays: 30, environment: env).scan(now: now)
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertTrue(result.standalonePreferenceItems.isEmpty)
        XCTAssertGreaterThanOrEqual(result.rejectedInstalledCount, 10)
    }

    func testEmbeddedSDKDomainsAndActiveRuntimeCachesAreExcluded() async throws {
        let sandbox = try makeTempDir("CleanNest-SDKAndRuntime")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let cachesDir = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let prefsDir = home.appendingPathComponent("Library/Preferences", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oldDate = now.addingTimeInterval(-120 * 86_400)

        for dir in [cachesDir, prefsDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let sdkDomains = [
            "com.firebase.FIRInstallations",
            "com.google.gmp.measurement.monitor",
            "com.segment.storage.oai",
            "com.github.Electron",
            "com.unisdk.sdkversion",
            "org.sparkle-project.Sparkle"
        ]
        for domain in sdkDomains {
            let cacheDir = cachesDir.appendingPathComponent(domain, isDirectory: true)
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            let payload = cacheDir.appendingPathComponent("sdk.bin")
            try Data(repeating: 0x11, count: 4_096).write(to: payload)
            try setMtime(oldDate, on: payload)
            try setMtime(oldDate, on: cacheDir)

            let plist = prefsDir.appendingPathComponent("\(domain).plist")
            try Data(repeating: 0x22, count: 4_096).write(to: plist)
            try setMtime(oldDate, on: plist)
        }

        // Playwright cache + prefs while ~/Library/Caches/ms-playwright is populated
        let pwCache = cachesDir.appendingPathComponent("org.webkit.Playwright", isDirectory: true)
        try FileManager.default.createDirectory(at: pwCache, withIntermediateDirectories: true)
        let pwFile = pwCache.appendingPathComponent("old.bin")
        try Data(repeating: 0x33, count: 4_096).write(to: pwFile)
        try setMtime(oldDate, on: pwFile)
        try setMtime(oldDate, on: pwCache)

        let pwPref = prefsDir.appendingPathComponent("org.webkit.Playwright.plist")
        try Data(repeating: 0x44, count: 4_096).write(to: pwPref)
        try setMtime(oldDate, on: pwPref)

        let msPlaywright = cachesDir.appendingPathComponent("ms-playwright/chromium-1148", isDirectory: true)
        try FileManager.default.createDirectory(at: msPlaywright, withIntermediateDirectories: true)
        try Data(repeating: 0x55, count: 1_024).write(to: msPlaywright.appendingPathComponent("chrome"))

        let env = OrphanedLeftoverEnvironment(
            applicationRoots: [],
            launchAgentRoots: [],
            launchServicesLookup: { _ in [] },
            runningBundleIDsProbe: { [] }
        )
        let scanner = OrphanedLeftoverScanner(homeDirectory: home, minimumAgeDays: 30, environment: env)
        let result = await scanner.scan(now: now)

        XCTAssertTrue(result.items.isEmpty)
        XCTAssertTrue(result.standalonePreferenceItems.isEmpty)
        XCTAssertGreaterThanOrEqual(result.rejectedEmbeddedSDKOrRuntimeCount, 14)

        // Removing ms-playwright proves the cross-check is live rather than hardcoded
        try FileManager.default.removeItem(at: cachesDir.appendingPathComponent("ms-playwright"))
        let afterRemoval = await scanner.scan(now: now)
        XCTAssertEqual(Set(afterRemoval.items.map(\.bundleIdentifier)), ["org.webkit.Playwright"])
    }

    func testOrphanedLeftoverMovesRecordInExecutionLedgerAndSupportRestore() async throws {
        let sandbox = try makeTempDir("CleanNest-OrphanLedger")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let trash = home.appendingPathComponent(".Trash", isDirectory: true)
        let orphanCache = home.appendingPathComponent("Library/Caches/com.removed.ledgerapp", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let oldDate = now.addingTimeInterval(-60 * 86_400)

        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: orphanCache, withIntermediateDirectories: true)
        let payload = orphanCache.appendingPathComponent("cache.dat")
        try Data(repeating: 0xAB, count: 8_192).write(to: payload)
        try setMtime(oldDate, on: payload)
        try setMtime(oldDate, on: orphanCache)

        let env = OrphanedLeftoverEnvironment(
            applicationRoots: [],
            launchAgentRoots: [],
            launchServicesLookup: { _ in [] },
            runningBundleIDsProbe: { [] }
        )
        let scan = await OrphanedLeftoverScanner(homeDirectory: home, minimumAgeDays: 30, environment: env).scan(now: now)
        let item = try XCTUnwrap(scan.items.first)
        let candidate = item.asCleanupCandidate

        let record = CleanupExecutionRecord(
            candidates: [candidate],
            freeBytesBefore: 100_000_000,
            now: now
        )
        let service = TrashService(
            policy: SafePathPolicy(homeDirectory: home),
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
            },
            cleanupRecycler: { source in
                let dest = trash.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )
        let outcomes = await service.trashCleanupCandidates([candidate])
        XCTAssertEqual(outcomes.count, 1)
        XCTAssertTrue(outcomes[0].succeeded)

        let completed = record.applying(
            outcomes: outcomes,
            trashDirectory: trash,
            freeBytesAfter: 100_008_192,
            now: now
        )
        let completedItem = try XCTUnwrap(completed.items.first)
        XCTAssertEqual(completedItem.status, CleanupExecutionItemStatus.movedToTrash)
        XCTAssertEqual(completed.liveRestorableItems().count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanCache.path))

        let restoreService = CleanupRestoreService(homeDirectory: home, trashDirectory: trash)
        let restored = restoreService.restore(completedItem, now: now)
        XCTAssertEqual(restored.status, CleanupExecutionItemStatus.restored)
        XCTAssertTrue(FileManager.default.fileExists(atPath: payload.path))
    }

    private func makeTempDir(_ prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempDirs.append(url)
        return url
    }

    private func makeAppBundle(at url: URL, bundleIdentifier: String) throws {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleIdentifier,
            "CFBundleName": url.deletingPathExtension().lastPathComponent,
            "CFBundleShortVersionString": "1.0"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
    }

    private func setMtime(_ date: Date, on url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}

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

        // Valid orphaned leftovers in all 4 allowed roots
        let oldCache = home.appendingPathComponent("Library/Caches/com.removed.widget", isDirectory: true)
        let oldSavedState = home.appendingPathComponent("Library/Saved Application State/org.gone.editor.savedState", isDirectory: true)
        let oldHTTP = home.appendingPathComponent("Library/HTTPStorages/io.oldvendor.client", isDirectory: true)
        let oldPref = home.appendingPathComponent("Library/Preferences/net.former.tool.plist", isDirectory: false)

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
        try FileManager.default.createDirectory(at: oldPref.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x44, count: 4_096).write(to: oldPref)
        try setMtime(oldDate, on: oldPref)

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
            ["com.removed.widget", "org.gone.editor", "io.oldvendor.client", "net.former.tool"]
        )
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

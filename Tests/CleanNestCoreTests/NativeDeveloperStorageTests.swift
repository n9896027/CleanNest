import Foundation
import XCTest
@testable import CleanNestCore

final class NativeDeveloperStorageTests: XCTestCase {
    func testParseUnavailableSimulatorsRequiresShutdownStateForCleanup() throws {
        let shutdownJSON = """
        {
          "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [
              {
                "name": "iPhone 15 Pro",
                "udid": "11111111-2222-3333-4444-555555555555",
                "state": "Shutdown",
                "isAvailable": false,
                "dataPathSize": 2147483648
              }
            ]
          }
        }
        """
        let preview = try XCTUnwrap(
            NativeDeveloperStorageInspector.parseUnavailableSimulators(jsonData: Data(shutdownJSON.utf8))
        )
        XCTAssertEqual(preview.deviceCount, 1)
        XCTAssertEqual(preview.shutdownCount, 1)
        XCTAssertEqual(preview.estimatedDataBytes, 2_147_483_648)
        XCTAssertTrue(preview.canSafelyDeleteUnavailable)

        let bootedJSON = """
        {
          "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [
              {
                "name": "iPhone 15 Pro",
                "state": "Booted",
                "isAvailable": false,
                "dataPathSize": 1048576
              }
            ]
          }
        }
        """
        let bootedPreview = try XCTUnwrap(
            NativeDeveloperStorageInspector.parseUnavailableSimulators(jsonData: Data(bootedJSON.utf8))
        )
        XCTAssertEqual(bootedPreview.deviceCount, 1)
        XCTAssertFalse(bootedPreview.canSafelyDeleteUnavailable)
    }

    func testDiscoverGitRepositoriesSupportsWorkspaceParentAndSkipsSymlinks() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestGitScope-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let repoA = root.appendingPathComponent("RepoA", isDirectory: true)
        let repoB = root.appendingPathComponent("RepoB", isDirectory: true)
        let outsideRepo = FileManager.default.temporaryDirectory
            .appendingPathComponent("OutsideRepo-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: outsideRepo) }

        try FileManager.default.createDirectory(at: repoA.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repoB.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideRepo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("LinkedOutside"),
            withDestinationURL: outsideRepo
        )

        let discovered = NativeDeveloperStorageInspector.discoverGitRepositories(in: root)
        XCTAssertEqual(discovered.map(\.lastPathComponent), ["RepoA", "RepoB"])
        XCTAssertEqual(NativeDeveloperStorageInspector.discoverGitRepositories(in: repoA), [repoA.standardizedFileURL])
    }

    func testCleanupScannerFindsStalePlaywrightAndCargoCachesOnlyAfterAgeGate() async throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestCleanupExpand-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let oldPlaywright = home.appendingPathComponent("Library/Caches/ms-playwright/chromium-1140/chrome.bin")
        let freshPlaywright = home.appendingPathComponent("Library/Caches/ms-playwright/webkit-2100/webkit.bin")
        let oldCargo = home.appendingPathComponent(".cargo/registry/cache/index.crates.io-1/serde-1.0.crate")

        for file in [oldPlaywright, freshPlaywright, oldCargo] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 0xAB, count: 16_384).write(to: file)
        }
        let twentyDaysAgo = Date().addingTimeInterval(-20 * 86_400)
        try FileManager.default.setAttributes(
            [.modificationDate: twentyDaysAgo],
            ofItemAtPath: oldPlaywright.deletingLastPathComponent().path
        )
        try FileManager.default.setAttributes([.modificationDate: twentyDaysAgo], ofItemAtPath: oldCargo.deletingLastPathComponent().path)
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: freshPlaywright.deletingLastPathComponent().path)

        let candidates = await CleanupScanner(homeDirectory: home).scan()
        let paths = Set(candidates.map { $0.url.standardizedFileURL.path })
        XCTAssertTrue(paths.contains(oldPlaywright.deletingLastPathComponent().standardizedFileURL.path))
        XCTAssertFalse(paths.contains(freshPlaywright.deletingLastPathComponent().standardizedFileURL.path))
        XCTAssertTrue(paths.contains(oldCargo.deletingLastPathComponent().standardizedFileURL.path))
    }

    func testParseSimulatorRuntimesAuditsMultiPlatformJSONReadOnly() throws {
        let json = """
        {
          "D574FB2D-04AB-4A6A-95C0-8100A43E29F1": {
            "build": "22C150",
            "deletable": true,
            "identifier": "D574FB2D-04AB-4A6A-95C0-8100A43E29F1",
            "kind": "Disk Image",
            "lastUsedAt": "2026-10-12T08:15:30.123Z",
            "platformIdentifier": "com.apple.platform.iphonesimulator",
            "runtimeIdentifier": "com.apple.CoreSimulator.SimRuntime.iOS-18-2",
            "sizeBytes": 8160437862,
            "state": "Ready",
            "version": "18.2"
          },
          "A1111111-2222-3333-4444-555555555555": {
            "build": "22R575",
            "deletable": false,
            "identifier": "A1111111-2222-3333-4444-555555555555",
            "kind": "Bundled with Xcode",
            "lastUsedAt": "2026-11-01T10:00:00Z",
            "platformIdentifier": "com.apple.platform.watchsimulator",
            "runtimeIdentifier": "com.apple.CoreSimulator.SimRuntime.watchOS-11-2",
            "sizeBytes": 3221225472,
            "state": "Ready",
            "version": "11.2"
          },
          "B9999999-8888-7777-6666-555555555555": {
            "build": "22N842",
            "deletable": true,
            "identifier": "B9999999-8888-7777-6666-555555555555",
            "kind": "Disk Image",
            "platformIdentifier": "com.apple.platform.xrsimulator",
            "runtimeIdentifier": "com.apple.CoreSimulator.SimRuntime.xrOS-2-2",
            "sizeBytes": 9663676416,
            "state": "Ready",
            "version": "2.2"
          }
        }
        """

        let audit = try XCTUnwrap(
            NativeDeveloperStorageInspector.parseSimulatorRuntimes(jsonData: Data(json.utf8))
        )
        XCTAssertEqual(audit.runtimes.count, 3)
        // Sorted by sizeBytes descending: visionOS (9.66GB) -> iOS (8.16GB) -> watchOS (3.22GB)
        XCTAssertEqual(audit.runtimes.map(\.platformName), ["visionOS", "iOS", "watchOS"])
        XCTAssertEqual(audit.runtimes.map(\.version), ["2.2", "18.2", "11.2"])
        XCTAssertEqual(audit.totalBytes, 8_160_437_862 + 3_221_225_472 + 9_663_676_416)
        XCTAssertEqual(audit.deletableCount, 2)
        XCTAssertEqual(audit.deletableBytes, 8_160_437_862 + 9_663_676_416)
        XCTAssertNotNil(audit.runtimes[1].lastUsedAt)
        XCTAssertNotNil(audit.runtimes[2].lastUsedAt)
        XCTAssertNil(audit.runtimes[0].lastUsedAt)
        XCTAssertEqual(audit.previewLines.count, 3)
        XCTAssertTrue(audit.previewLines[0].contains("visionOS 2.2 (22N842)"))
        XCTAssertTrue(audit.previewLines[0].contains("可在 Xcode 移除"))
        XCTAssertTrue(audit.previewLines[2].contains("系统/随 Xcode 绑定"))
    }

    func testParseSimulatorRuntimesHandlesEmptyAndInvalidJSONFailClosed() {
        let emptyAudit = NativeDeveloperStorageInspector.parseSimulatorRuntimes(jsonData: Data("{}".utf8))
        XCTAssertNotNil(emptyAudit)
        XCTAssertEqual(emptyAudit?.runtimes.count, 0)
        XCTAssertEqual(emptyAudit?.totalBytes, 0)
        XCTAssertEqual(emptyAudit?.deletableCount, 0)
        XCTAssertEqual(emptyAudit?.deletableBytes, 0)

        XCTAssertNil(NativeDeveloperStorageInspector.parseSimulatorRuntimes(jsonData: Data("not-json".utf8)))
        XCTAssertNil(NativeDeveloperStorageInspector.parseSimulatorRuntimes(jsonData: Data("[]".utf8)))
    }

    func testXcodeSimRuntimeToolRemainsStrictlyReadOnlyNeverNativeCleanup() async {
        let inspector = NativeDeveloperStorageInspector()
        let entry = await inspector.inspectXcodeSimRuntimes()
        XCTAssertEqual(entry.tool, .xcodeSimRuntime)
        XCTAssertFalse(entry.supportsNativeCleanup, "Xcode Simulator runtimes must never expose privileged or native deletion from CleanNest")
    }
}

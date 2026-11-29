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
}

import Foundation
import XCTest
@testable import CleanNestCore

final class CleanupSafetyTests: XCTestCase {
    func testCleanupScannerAndSafePathPolicyCoverNewDeveloperRootsWithFullParity() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-DevParity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let scanner = CleanupScanner(homeDirectory: home)
        let policy = SafePathPolicy(homeDirectory: home)
        let ruleRoots = scanner.ruleRoots(includeApplicationCaches: true)
        let ruleRootPaths = Set(ruleRoots.map { $0.standardizedFileURL.path })

        let requiredRelativeRoots = [
            "Library/Developer/Xcode/iOS DeviceSupport",
            "Library/Developer/Xcode/watchOS DeviceSupport",
            "Library/Developer/Xcode/tvOS DeviceSupport",
            "Library/Developer/Xcode/Archives",
            "Library/Caches/org.swift.swiftpm",
            ".bun/install/cache",
            "Library/Caches/Yarn"
        ]
        for relative in requiredRelativeRoots {
            let expected = home.appendingPathComponent(relative, isDirectory: true).standardizedFileURL.path
            XCTAssertTrue(
                ruleRootPaths.contains(expected),
                "CleanupScanner.ruleRoots must cover \(relative)"
            )
        }

        // Every CleanupScanner root must pass SafePathPolicy descendant validation and reject the root itself + symlinks.
        let outsideFile = home.appendingPathComponent("Documents/protected.txt", isDirectory: false)
        try FileManager.default.createDirectory(at: outsideFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: outsideFile)

        let standaloneRoots = Set([
            "Library/Caches",
            "Library/Logs",
            "Library/Developer/Xcode/DerivedData",
            "Library/Developer/Xcode/iOS DeviceSupport",
            "Library/Developer/Xcode/watchOS DeviceSupport",
            "Library/Developer/Xcode/tvOS DeviceSupport",
            "Library/Developer/Xcode/Archives",
            ".npm/_cacache",
            ".cache/pip",
            ".cargo/registry/cache",
            ".bun/install/cache"
        ].map { home.appendingPathComponent($0, isDirectory: true).standardizedFileURL.path })

        for root in ruleRoots {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let sampleChild = root.appendingPathComponent("entry-\(UUID().uuidString)", isDirectory: false)
            try Data("payload".utf8).write(to: sampleChild)

            XCTAssertNoThrow(
                try policy.validateCleanupTarget(sampleChild),
                "SafePathPolicy must permit descendants of \(root.path)"
            )
            if standaloneRoots.contains(root.standardizedFileURL.path) {
                XCTAssertThrowsError(try policy.validateCleanupTarget(root)) { error in
                    XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
                }
            }

            let symlink = root.appendingPathComponent("escape-\(UUID().uuidString)", isDirectory: false)
            try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outsideFile)
            XCTAssertThrowsError(try policy.validateCleanupTarget(symlink)) { error in
                XCTAssertEqual(error as? SafePathError, .symbolicLink)
            }
        }

        // Sibling directories next to new developer cache roots must stay strictly outside cleanupRoots.
        let bunBinary = home.appendingPathComponent(".bun/bin/bun", isDirectory: false)
        let xcodeUserData = home.appendingPathComponent("Library/Developer/Xcode/UserData/FontAndColorThemes/Custom.xccolortheme", isDirectory: false)
        for forbidden in [bunBinary, xcodeUserData] {
            try FileManager.default.createDirectory(at: forbidden.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("protected".utf8).write(to: forbidden)
            XCTAssertThrowsError(try policy.validateCleanupTarget(forbidden)) { error in
                XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
            }
        }
    }

    func testDeviceSupportAndModernToolchainCachesRespectAgeGatesNestedMtimeAndRejectSymlinks() async throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-DevCaches-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let fortyDaysAgo = Date().addingTimeInterval(-40 * 86_400)
        let twentyDaysAgo = Date().addingTimeInterval(-20 * 86_400)
        let now = Date()

        func writeFixture(relativeDir: String, fileName: String, dirDate: Date, fileDate: Date) throws -> URL {
            let dir = home.appendingPathComponent(relativeDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent(fileName, isDirectory: false)
            try Data(repeating: 0x5A, count: 16_384).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: fileDate], ofItemAtPath: file.path)
            try FileManager.default.setAttributes([.modificationDate: dirDate], ofItemAtPath: dir.path)
            return dir.standardizedFileURL
        }

        let oldIOS = try writeFixture(
            relativeDir: "Library/Developer/Xcode/iOS DeviceSupport/17.5 (21F79)",
            fileName: "Symbols.bin",
            dirDate: fortyDaysAgo,
            fileDate: fortyDaysAgo
        )
        let freshIOS = try writeFixture(
            relativeDir: "Library/Developer/Xcode/iOS DeviceSupport/18.2 (22C150)",
            fileName: "Symbols.bin",
            dirDate: twentyDaysAgo, // < 30 day DeviceSupport gate
            fileDate: twentyDaysAgo
        )
        let oldWatchOS = try writeFixture(
            relativeDir: "Library/Developer/Xcode/watchOS DeviceSupport/10.5 (21T576)",
            fileName: "Symbols.bin",
            dirDate: fortyDaysAgo,
            fileDate: fortyDaysAgo
        )
        let oldTVOS = try writeFixture(
            relativeDir: "Library/Developer/Xcode/tvOS DeviceSupport/17.5 (21L569)",
            fileName: "Symbols.bin",
            dirDate: fortyDaysAgo,
            fileDate: fortyDaysAgo
        )
        let oldSwiftPM = try writeFixture(
            relativeDir: "Library/Caches/org.swift.swiftpm/repositories-old",
            fileName: "pack.idx",
            dirDate: twentyDaysAgo,
            fileDate: twentyDaysAgo
        )
        let nestedFreshSwiftPM = try writeFixture(
            relativeDir: "Library/Caches/org.swift.swiftpm/repositories-active",
            fileName: "pack.idx",
            dirDate: twentyDaysAgo, // parent looks old, nested file is fresh!
            fileDate: now
        )
        let oldBun = try writeFixture(
            relativeDir: ".bun/install/cache/typescript@5.6.3",
            fileName: "package.tgz",
            dirDate: twentyDaysAgo,
            fileDate: twentyDaysAgo
        )
        let oldYarn = try writeFixture(
            relativeDir: "Library/Caches/Yarn/v6",
            fileName: "npm-lodash-4.17.21.tgz",
            dirDate: twentyDaysAgo,
            fileDate: twentyDaysAgo
        )
        let nestedFreshYarn = try writeFixture(
            relativeDir: "Library/Caches/Yarn/berry-active",
            fileName: "cache.zip",
            dirDate: twentyDaysAgo,
            fileDate: now
        )

        // Symlink inside Bun cache must be skipped and never returned as a candidate.
        let outside = home.appendingPathComponent("OutsideSecret", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let symlinkEntry = home.appendingPathComponent(".bun/install/cache/linked-escape", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkEntry, withDestinationURL: outside)

        let result = await CleanupScanner(homeDirectory: home).scanWithEvidence()
        let paths = Set(result.candidates.map { $0.url.standardizedFileURL.path })

        XCTAssertTrue(paths.contains(oldIOS.path))
        XCTAssertFalse(paths.contains(freshIOS.path))
        XCTAssertTrue(paths.contains(oldWatchOS.path))
        XCTAssertTrue(paths.contains(oldTVOS.path))
        XCTAssertTrue(paths.contains(oldSwiftPM.path))
        XCTAssertFalse(paths.contains(nestedFreshSwiftPM.path), "Nested recent file must protect cache directory from cleanup")
        XCTAssertTrue(paths.contains(oldBun.path))
        XCTAssertTrue(paths.contains(oldYarn.path))
        XCTAssertFalse(paths.contains(nestedFreshYarn.path))
        XCTAssertFalse(paths.contains(symlinkEntry.standardizedFileURL.path))
        XCTAssertTrue(result.insights.skippedSymbolicLinkCount >= 1)
    }

    func testStructuredXcodeArchiveScanParsesMetadataEnforcesManualReviewAndRejectsSymlinks() async throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-Archives-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let archivesRoot = home.appendingPathComponent("Library/Developer/Xcode/Archives", isDirectory: true)
        let dateFolder = archivesRoot.appendingPathComponent("2026-10-01", isDirectory: true)
        let validArchive = dateFolder.appendingPathComponent("CleanNestDemo 2026-10-01, 10.00.xcarchive", isDirectory: true)
        try FileManager.default.createDirectory(
            at: validArchive.appendingPathComponent("Products/Applications/CleanNestDemo.app", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: validArchive.appendingPathComponent("dSYMs/CleanNestDemo.app.dSYM/Contents/Resources/DWARF", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Data(repeating: 0xAA, count: 32_768).write(
            to: validArchive.appendingPathComponent("Products/Applications/CleanNestDemo.app/CleanNestDemo")
        )
        try Data(repeating: 0xBB, count: 16_384).write(
            to: validArchive.appendingPathComponent("dSYMs/CleanNestDemo.app.dSYM/Contents/Resources/DWARF/CleanNestDemo")
        )

        let buildDate = Date(timeIntervalSince1970: 1_790_848_800)
        let plist: [String: Any] = [
            "Name": "CleanNestDemo",
            "SchemeName": "CleanNestDemo-Release",
            "CreationDate": buildDate,
            "ApplicationProperties": [
                "CFBundleIdentifier": "com.example.CleanNestDemo",
                "CFBundleShortVersionString": "2.4.1",
                "CFBundleVersion": "241"
            ]
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: validArchive.appendingPathComponent("Info.plist"))

        // Symlink .xcarchive at top level must be skipped by scanner and rejected by SafePathPolicy.
        let externalArchive = home.appendingPathComponent("External.xcarchive", isDirectory: true)
        try FileManager.default.createDirectory(at: externalArchive, withIntermediateDirectories: true)
        try plistData.write(to: externalArchive.appendingPathComponent("Info.plist"))
        try Data(repeating: 0xCC, count: 8_192).write(to: externalArchive.appendingPathComponent("payload.bin"))
        let symlinkArchive = dateFolder.appendingPathComponent("Linked.xcarchive", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkArchive, withDestinationURL: externalArchive)

        // Symlink date-folder inside Archives pointing outside must be skipped by scanner and rejected by SafePathPolicy.
        let externalDateFolder = home.appendingPathComponent("ExternalDateFolder", isDirectory: true)
        let escapedArchive = externalDateFolder.appendingPathComponent("Escaped.xcarchive", isDirectory: true)
        try FileManager.default.createDirectory(at: escapedArchive, withIntermediateDirectories: true)
        try plistData.write(to: escapedArchive.appendingPathComponent("Info.plist"))
        try Data(repeating: 0xDD, count: 8_192).write(to: escapedArchive.appendingPathComponent("payload.bin"))
        let symlinkDateFolder = archivesRoot.appendingPathComponent("2026-10-02", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkDateFolder, withDestinationURL: externalDateFolder)

        let result = await CleanupScanner(homeDirectory: home).scanWithEvidence()
        let archives = result.candidates.filter { $0.kind == .xcodeArchive }
        let validCandidate = try XCTUnwrap(
            archives.first { $0.url.standardizedFileURL == validArchive.standardizedFileURL }
        )

        XCTAssertFalse(validCandidate.isRecommended, "Xcode archives must NEVER be marked recommended or selected by default")
        XCTAssertGreaterThan(validCandidate.allocatedBytes, 0)
        XCTAssertNotNil(validCandidate.fileIdentity)

        let evidence = try XCTUnwrap(validCandidate.xcodeArchiveEvidence)
        XCTAssertEqual(evidence.appName, "CleanNestDemo")
        XCTAssertEqual(evidence.bundleIdentifier, "com.example.CleanNestDemo")
        XCTAssertEqual(evidence.formattedVersion, "2.4.1 (241)")
        XCTAssertEqual(evidence.schemeName, "CleanNestDemo-Release")
        XCTAssertNotNil(evidence.creationDate)
        XCTAssertTrue(evidence.containsDSYMs)
        XCTAssertTrue(evidence.dsymWarning.contains("dSYM"))

        // Symlink .xcarchive and symlink date-folder archives must not appear in candidates
        XCTAssertFalse(archives.contains { $0.url.standardizedFileURL == symlinkArchive.standardizedFileURL })
        XCTAssertFalse(archives.contains { $0.url.lastPathComponent == "Escaped.xcarchive" })

        let policy = SafePathPolicy(homeDirectory: home)
        XCTAssertNoThrow(try policy.validateCleanupCandidate(validCandidate))

        // Forged candidate without structured evidence fails closed
        let forged = CleanupCandidate(
            name: "Forged",
            url: validArchive,
            kind: .xcodeArchive,
            allocatedBytes: validCandidate.allocatedBytes,
            modifiedAt: buildDate,
            isRecommended: false,
            detail: "",
            fileIdentity: validCandidate.fileIdentity,
            xcodeArchiveEvidence: nil
        )
        XCTAssertThrowsError(try policy.validateCleanupCandidate(forged)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }

        // Direct symlink .xcarchive fails closed at SafePathPolicy validation
        let symlinkCandidate = CleanupCandidate(
            name: "Linked",
            url: symlinkArchive,
            kind: .xcodeArchive,
            allocatedBytes: 8_192,
            modifiedAt: buildDate,
            isRecommended: false,
            detail: "",
            fileIdentity: validCandidate.fileIdentity,
            xcodeArchiveEvidence: evidence
        )
        XCTAssertThrowsError(try policy.validateCleanupCandidate(symlinkCandidate)) { error in
            XCTAssertEqual(error as? SafePathError, .symbolicLink)
        }

        // Archive traversed through a symlink date folder fails closed at SafePathPolicy validation
        let escapedThroughSymlink = symlinkDateFolder.appendingPathComponent("Escaped.xcarchive", isDirectory: true)
        let escapedCandidate = CleanupCandidate(
            name: "Escaped",
            url: escapedThroughSymlink,
            kind: .xcodeArchive,
            allocatedBytes: 8_192,
            modifiedAt: buildDate,
            isRecommended: false,
            detail: "",
            fileIdentity: try CleanupFileIdentity.captureDirectory(at: escapedArchive),
            xcodeArchiveEvidence: evidence
        )
        XCTAssertThrowsError(try policy.validateCleanupCandidate(escapedCandidate)) { error in
            XCTAssertTrue(error as? SafePathError == .outsideAllowedRoots || error as? SafePathError == .symbolicLink)
        }
    }

    func testActiveFilePreflightAndTrashFirstLedgerRestoreRoundTripForNewRootsAndArchives() async throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-TrashRestore-\(UUID().uuidString)", isDirectory: true)
        let trash = home.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let policy = SafePathPolicy(homeDirectory: home)

        // 1. SwiftPM cache directory + Bun cache directory + .xcarchive bundle
        let swiftPMDir = home.appendingPathComponent("Library/Caches/org.swift.swiftpm/old-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: swiftPMDir, withIntermediateDirectories: true)
        let swiftPMFile = swiftPMDir.appendingPathComponent("cache.bin")
        try Data("swiftpm-bytes".utf8).write(to: swiftPMFile)

        let bunDir = home.appendingPathComponent(".bun/install/cache/active-pkg", isDirectory: true)
        try FileManager.default.createDirectory(at: bunDir, withIntermediateDirectories: true)
        let bunFile = bunDir.appendingPathComponent("index.tgz")
        try Data("bun-bytes".utf8).write(to: bunFile)

        let archiveDir = home.appendingPathComponent("Library/Developer/Xcode/Archives/2026-10-01/App.xcarchive", isDirectory: true)
        try FileManager.default.createDirectory(
            at: archiveDir.appendingPathComponent("dSYMs/App.app.dSYM", isDirectory: true),
            withIntermediateDirectories: true
        )
        let plist: [String: Any] = [
            "Name": "App",
            "CreationDate": Date(timeIntervalSince1970: 1_790_000_000),
            "ApplicationProperties": [
                "CFBundleShortVersionString": "1.0.0",
                "CFBundleVersion": "10"
            ]
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: archiveDir.appendingPathComponent("Info.plist"))

        let twentyDaysAgo = Date().addingTimeInterval(-20 * 86_400)
        for url in [swiftPMFile, swiftPMDir, bunFile, bunDir] {
            try FileManager.default.setAttributes([.modificationDate: twentyDaysAgo], ofItemAtPath: url.path)
        }

        let scanned = await CleanupScanner(homeDirectory: home).scanWithEvidence()
        let swiftPMCandidate = try XCTUnwrap(scanned.candidates.first { $0.url.standardizedFileURL == swiftPMDir.standardizedFileURL })
        let bunCandidate = try XCTUnwrap(scanned.candidates.first { $0.url.standardizedFileURL == bunDir.standardizedFileURL })
        let archiveCandidate = try XCTUnwrap(scanned.candidates.first { $0.url.standardizedFileURL == archiveDir.standardizedFileURL })

        let isolatedRecycler: TrashService.CleanupRecycler = { source in
            let dest = trash.appendingPathComponent("\(UUID().uuidString)-\(source.lastPathComponent)")
            try FileManager.default.moveItem(at: source, to: dest)
            return dest
        }

        // Case A: lsof probe unavailable fails closed — nothing moves.
        let unavailableMover = TrashService(
            policy: policy,
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: false, diagnostic: "lsof unavailable")
            },
            cleanupRecycler: isolatedRecycler
        )
        let blockedAll = await unavailableMover.trashCleanupCandidates([swiftPMCandidate, bunCandidate])
        XCTAssertEqual(blockedAll.map(\.failureKind), [.activityProbeUnavailable, .activityProbeUnavailable])
        XCTAssertTrue(FileManager.default.fileExists(atPath: swiftPMDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bunDir.path))

        // Case B: active file inside bunDir blocks bunCandidate only; swiftPMCandidate and archiveCandidate move to Trash.
        let activeBunPath = bunFile.resolvingSymlinksInPath().standardizedFileURL.path
        let selectiveMover = TrashService(
            policy: policy,
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: {
                AgentWorkspaceOpenFileProbe.Result(
                    records: [
                        AgentWorkspaceOpenFile(
                            processID: 4242,
                            commandName: "bun",
                            path: activeBunPath
                        )
                    ],
                    succeeded: true,
                    diagnostic: "ok"
                )
            },
            cleanupRecycler: isolatedRecycler
        )

        let pendingRecord = CleanupExecutionRecord(
            candidates: [swiftPMCandidate, bunCandidate, archiveCandidate],
            freeBytesBefore: 10_000
        )
        let outcomes = await selectiveMover.trashCleanupCandidates([swiftPMCandidate, bunCandidate, archiveCandidate])
        XCTAssertEqual(outcomes.count, 3)
        XCTAssertTrue(outcomes[0].succeeded)
        XCTAssertEqual(outcomes[1].failureKind, .activeFile)
        XCTAssertTrue(outcomes[2].succeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: swiftPMDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bunDir.path), "Active Bun cache must remain untouched")
        XCTAssertFalse(FileManager.default.fileExists(atPath: archiveDir.path))

        // Record in CleanupExecutionLedger and restore BOTH SwiftPM cache and .xcarchive via CleanupRestoreService.
        let completedRecord = pendingRecord.applying(
            outcomes: outcomes,
            trashDirectory: trash,
            freeBytesAfter: 10_000
        )
        XCTAssertEqual(completedRecord.items[0].status, .movedToTrash)
        XCTAssertEqual(completedRecord.items[1].status, .failed)
        XCTAssertEqual(completedRecord.items[2].status, .movedToTrash)

        let restoreService = CleanupRestoreService(homeDirectory: home, trashDirectory: trash)
        let restoredSwiftPM = restoreService.restore(completedRecord.items[0])
        XCTAssertEqual(restoredSwiftPM.status, .restored, restoredSwiftPM.errorDescription ?? "")
        XCTAssertEqual(try Data(contentsOf: swiftPMFile), Data("swiftpm-bytes".utf8))

        let restoredArchive = restoreService.restore(completedRecord.items[2])
        XCTAssertEqual(restoredArchive.status, .restored, restoredArchive.errorDescription ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: archiveDir.appendingPathComponent("Info.plist").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: archiveDir.appendingPathComponent("dSYMs/App.app.dSYM").path))
    }
}

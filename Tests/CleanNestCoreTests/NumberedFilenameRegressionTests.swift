import Foundation
import XCTest
@testable import CleanNestCore

final class NumberedFilenameRegressionTests: XCTestCase {
    private func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-NumberedNames-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".Trash", isDirectory: true), withIntermediateDirectories: true
        )
        addTeardownBlock { try? FileManager.default.removeItem(at: home) }
        return home
    }

    func testNestedNumberedInstallerAndArchiveKeepFullNamesAcrossScanAndRestore() async throws {
        let home = try makeHome()
        let parent = home.appendingPathComponent("Downloads/1.测试目录", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let expected: [String: CleanupKind] = [
            "01.归档安装包_v1.2.3.pkg": .installer,
            "02-02 导出快照.tar.gz": .archive
        ]
        for name in expected.keys {
            try Data(name.utf8).write(to: parent.appendingPathComponent(name))
        }

        let result = await DownloadMediaScanner(homeDirectory: home).scan(includeMediaAndDuplicates: true)
        XCTAssertEqual(result.candidates.count, expected.count)
        for (name, kind) in expected {
            let candidate = try XCTUnwrap(result.candidates.first { $0.kind == kind })
            let original = parent.appendingPathComponent(name)
            XCTAssertFalse(candidate.isRecommended)
            XCTAssertEqual(candidate.name, name)
            XCTAssertEqual(candidate.url.path, original.path)
            XCTAssertEqual(candidate.url.deletingLastPathComponent().lastPathComponent, "1.测试目录")
            try await moveAndRestore(candidate, home: home)
            XCTAssertEqual(try Data(contentsOf: original), Data(name.utf8))
        }
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: parent.path)), Set(expected.keys))
    }

    func testNumberedDirectoryPreservesLeadingDigitAndDotWhenRestoredFromRenamedTrashEntry() async throws {
        let home = try makeHome()
        let folder = home.appendingPathComponent("Library/Caches/org.swift.swiftpm/1.测试目录", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let child = folder.appendingPathComponent("data.bin")
        try Data([1, 2, 3]).write(to: child)
        let oldDate = Date().addingTimeInterval(-20 * 86_400)
        for url in [child, folder] {
            try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: url.path)
        }
        let scan = await CleanupScanner(homeDirectory: home).scanWithEvidence()
        let candidate = try XCTUnwrap(scan.candidates.first { $0.url.path == folder.path })
        XCTAssertEqual(candidate.name, "1.测试目录")
        try await moveAndRestore(candidate, home: home)
        XCTAssertEqual(try Data(contentsOf: child), Data([1, 2, 3]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.deletingLastPathComponent().path),
                       ["1.测试目录"])
    }

    private func moveAndRestore(_ candidate: CleanupCandidate, home: URL) async throws {
        let trash = home.appendingPathComponent(".Trash", isDirectory: true)
        let mover = TrashService(
            policy: SafePathPolicy(homeDirectory: home),
            applicationRecycler: { _ in nil }, dependencyRecycler: { _ in nil },
            cleanupActivityProbe: { .init(records: [], succeeded: true, diagnostic: "fixture") },
            cleanupRecycler: { source in
                // Simulate a collision in Trash. Restoration must use the recorded source URL.
                let dest = trash.appendingPathComponent("renamed-\(source.lastPathComponent)")
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )
        let record = CleanupExecutionRecord(candidates: [candidate], freeBytesBefore: 100)
        let outcomes = await mover.trashCleanupCandidates([candidate])
        let moved = record.applying(outcomes: outcomes, trashDirectory: trash, freeBytesAfter: 100)
        XCTAssertFalse(FileManager.default.fileExists(atPath: candidate.url.path))
        let ledger = home.appendingPathComponent("ledger.json")
        try CleanupExecutionLedgerPersistence.save(.init(records: [moved]), to: ledger)
        let loaded = try CleanupExecutionLedgerPersistence.load(from: ledger)
        let item = try XCTUnwrap(loaded.snapshot.records.first?.items.first)
        XCTAssertEqual(item.status, .movedToTrash, item.errorDescription ?? "")
        XCTAssertEqual(item.name, candidate.url.lastPathComponent)
        XCTAssertEqual(item.sourceURL.path, candidate.url.path)
        XCTAssertEqual(item.trashURL?.lastPathComponent, "renamed-\(candidate.name)")
        XCTAssertNotNil(item.sourceIdentity)
        XCTAssertEqual(item.sourceIdentity, item.trashIdentity)
        let restored = CleanupRestoreService(homeDirectory: home, trashDirectory: trash).restore(item)
        XCTAssertEqual(restored.status, .restored, restored.errorDescription ?? "")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path), [])
    }
}

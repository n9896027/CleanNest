import Foundation
import XCTest
@testable import CleanNestCore

final class LaunchAgentTrashSafetyTests: XCTestCase {
    private var tempRoot: URL!
    private var fakeHome: URL!
    private var userLaunchAgentsDir: URL!
    private var trashDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-LaunchAgentTrash-\(UUID().uuidString)", isDirectory: true)
        fakeHome = tempRoot.appendingPathComponent("Home", isDirectory: true)
        userLaunchAgentsDir = fakeHome.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        trashDir = fakeHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: userLaunchAgentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    private func writePlist(named name: String, in directory: URL, programPath: String) throws -> URL {
        let url = directory.appendingPathComponent(name, isDirectory: false)
        let dict: [String: Any] = [
            "Label": name.replacingOccurrences(of: ".plist", with: ""),
            "ProgramArguments": [programPath],
            "RunAtLoad": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: url, options: .atomic)
        return url
    }

    private func makeTrashService() -> TrashService {
        let policy = SafePathPolicy(homeDirectory: fakeHome)
        let targetTrashDir = trashDir!
        return TrashService(
            policy: policy,
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: { AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "") },
            cleanupRecycler: { source in
                let destination = targetTrashDir.appendingPathComponent(source.lastPathComponent, isDirectory: false)
                try FileManager.default.moveItem(at: source, to: destination)
                return destination
            }
        )
    }

    func testSafePathPolicyAllowsOnlyDirectUserLaunchAgentRegularPlist() throws {
        let policy = SafePathPolicy(homeDirectory: fakeHome)
        let validPlist = try writePlist(
            named: "com.example.broken.plist",
            in: userLaunchAgentsDir,
            programPath: "/Applications/MissingApp.app/Contents/MacOS/MissingApp"
        )
        let resolved = try policy.resolvedOrphanedUserLaunchAgentPlistTarget(validPlist)
        XCTAssertEqual(resolved.lastPathComponent, "com.example.broken.plist")

        // Non-.plist file is rejected
        let txtFile = userLaunchAgentsDir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: txtFile)
        XCTAssertThrowsError(try policy.resolvedOrphanedUserLaunchAgentPlistTarget(txtFile))

        // Subdirectory .plist is rejected
        let subDir = userLaunchAgentsDir.appendingPathComponent("Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let nestedPlist = try writePlist(named: "com.example.nested.plist", in: subDir, programPath: "/missing")
        XCTAssertThrowsError(try policy.resolvedOrphanedUserLaunchAgentPlistTarget(nestedPlist))

        // Symlink .plist is rejected
        let externalFile = tempRoot.appendingPathComponent("external.plist")
        try Data("x".utf8).write(to: externalFile)
        let symlinkPlist = userLaunchAgentsDir.appendingPathComponent("com.example.link.plist")
        try FileManager.default.createSymbolicLink(at: symlinkPlist, withDestinationURL: externalFile)
        XCTAssertThrowsError(try policy.resolvedOrphanedUserLaunchAgentPlistTarget(symlinkPlist))

        // System /Library/LaunchAgents path is ALWAYS rejected
        let systemPlist = URL(fileURLWithPath: "/Library/LaunchAgents/com.apple.example.plist")
        XCTAssertThrowsError(try policy.resolvedOrphanedUserLaunchAgentPlistTarget(systemPlist))
    }

    func testTrashAndRestoreOrphanedUserLaunchAgentEndToEnd() async throws {
        let missingProgram = tempRoot.appendingPathComponent("DoesNotExist/MissingBinary").path
        let plistURL = try writePlist(
            named: "com.example.orphan.plist",
            in: userLaunchAgentsDir,
            programPath: missingProgram
        )

        let audited = try XCTUnwrap(
            MacDevDoctorScanner.inspectLaunchAgentPlist(
                at: plistURL,
                scope: .userAgent,
                homeDirectory: fakeHome,
                inspectCodeSigning: false
            )
        )
        XCTAssertEqual(audited.status, .orphanedBrokenPlist)
        XCTAssertTrue(audited.canSafelyMoveToTrash)

        let candidate = CleanupCandidate(
            id: "launchagent:\(plistURL.path)",
            name: plistURL.lastPathComponent,
            url: plistURL,
            kind: .leftover,
            allocatedBytes: audited.fileIdentity?.logicalBytes ?? 0,
            modifiedAt: audited.fileIdentity?.modifiedAt,
            isRecommended: false,
            detail: audited.detail,
            fileIdentity: audited.fileIdentity
        )
        let record = CleanupExecutionRecord(candidates: [candidate], freeBytesBefore: 10_000)

        let service = makeTrashService()
        let outcome = await service.trashOrphanedUserLaunchAgent(audited)
        XCTAssertTrue(outcome.succeeded, outcome.errorDescription ?? "")
        XCTAssertFalse(FileManager.default.fileExists(atPath: plistURL.path))
        let trashedURL = try XCTUnwrap(outcome.trashedURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashedURL.path))

        let completed = record.applying(
            outcomes: [outcome],
            trashDirectory: trashDir,
            freeBytesAfter: 10_000
        )
        let item = try XCTUnwrap(completed.items.first)
        XCTAssertEqual(item.status, .movedToTrash)

        // Restore through CleanupRestoreService back to ~/Library/LaunchAgents
        let restoreService = CleanupRestoreService(homeDirectory: fakeHome, trashDirectory: trashDir)
        let restored = restoreService.restore(item)
        XCTAssertEqual(restored.status, .restored, restored.errorDescription ?? "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: plistURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: trashedURL.path))
    }

    func testTrashRefusesSystemAgentHealthyPlistAndTOCTOUReappearedBinary() async throws {
        let missingProgramURL = tempRoot.appendingPathComponent("ReappearingBinary")
        let plistURL = try writePlist(
            named: "com.example.reappear.plist",
            in: userLaunchAgentsDir,
            programPath: missingProgramURL.path
        )

        let audited = try XCTUnwrap(
            MacDevDoctorScanner.inspectLaunchAgentPlist(
                at: plistURL,
                scope: .userAgent,
                homeDirectory: fakeHome,
                inspectCodeSigning: false
            )
        )
        XCTAssertEqual(audited.status, .orphanedBrokenPlist)

        // System-scope entry must always be refused
        let systemEntry = LaunchAgentAuditEntry(
            label: "com.example.system",
            plistPath: plistURL.path,
            scope: .systemAgent,
            status: .orphanedBrokenPlist,
            programPath: missingProgramURL.path,
            programExists: false,
            runAtLoad: true,
            keepAlive: false,
            detail: "system",
            fileIdentity: audited.fileIdentity
        )
        XCTAssertFalse(systemEntry.canSafelyMoveToTrash)
        let service = makeTrashService()
        let systemOutcome = await service.trashOrphanedUserLaunchAgent(systemEntry)
        XCTAssertFalse(systemOutcome.succeeded)
        XCTAssertTrue(FileManager.default.fileExists(atPath: plistURL.path))

        // TOCTOU: if target binary reappears before trashing, trash must fail closed!
        try Data("#!/bin/sh\n".utf8).write(to: missingProgramURL)
        let reappearedOutcome = await service.trashOrphanedUserLaunchAgent(audited)
        XCTAssertFalse(reappearedOutcome.succeeded)
        XCTAssertTrue(FileManager.default.fileExists(atPath: plistURL.path))
    }

    func testRestoreRefusesSystemLaunchAgentsDestination() throws {
        let fakeSystemSource = URL(fileURLWithPath: "/Library/LaunchAgents/com.example.system.plist")
        let trashedFile = trashDir.appendingPathComponent("com.example.system.plist")
        try Data("<plist/>".utf8).write(to: trashedFile)

        let candidate = CleanupCandidate(
            name: "com.example.system.plist",
            url: fakeSystemSource,
            kind: .leftover,
            allocatedBytes: 8,
            modifiedAt: nil,
            isRecommended: false,
            detail: "system"
        )
        let record = CleanupExecutionRecord(candidates: [candidate], freeBytesBefore: 0)
            .applying(
                outcomes: [TrashOutcome(source: fakeSystemSource, trashedURL: trashedFile, errorDescription: nil)],
                trashDirectory: trashDir,
                freeBytesAfter: 0
            )
        let item = try XCTUnwrap(record.items.first)
        let restoreService = CleanupRestoreService(homeDirectory: fakeHome, trashDirectory: trashDir)
        let result = restoreService.restore(item)
        XCTAssertEqual(result.status, .restoreFailed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashedFile.path))
    }
}

import Darwin
import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNestMutation

private final class LockedPathRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []

    func append(_ path: String) {
        lock.lock()
        items.append(path)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

private struct MockRecyclerFailure: LocalizedError, Equatable {
    let reason: String
    var errorDescription: String? { reason }
}

final class MutationFailClosedAudit0147Tests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestFailClosed0147-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    // MARK: - 1. HiddenSpaceTrapMutator Fail-Closed Suite (10 tests)

    func testHiddenTrapCodeSignCloneAbortsWhenOpenFilesProbeFails() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let darwin = try makeDir("darwin")
        let cloneDir = darwin.appendingPathComponent("X/com.google.Chrome.code_sign_clone/code_sign_clone.stale", isDirectory: true)
        try writeAgedFile(in: cloneDir, name: "Chrome", bytes: 8_192, date: now.addingTimeInterval(-86_400))

        let group = CodeSignCloneTrapGroup(
            id: cloneDir.deletingLastPathComponent().path,
            bundleIdentifier: "com.google.Chrome",
            appDisplayName: "Google Chrome",
            containerPath: cloneDir.deletingLastPathComponent().path,
            totalCloneCount: 1,
            staleClonePaths: [cloneDir.path],
            reclaimableBytes: 8_192,
            oldestModifiedAt: nil,
            latestModifiedAt: nil
        )
        let recorder = LockedPathRecorder()
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customDarwinUserRoot: darwin,
            openFilesProbe: { AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: false, diagnostic: "lsof failed") },
            itemRecycler: { recorder.append($0.path); return nil }
        )

        do {
            _ = try await mutator.trashStaleCodeSignClones(groups: [group], now: now)
            XCTFail("Expected activityProbeUnavailable when openFilesProbe fails")
        } catch let error as HiddenSpaceTrapMutationError {
            guard case .activityProbeUnavailable = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertTrue(recorder.values.isEmpty)
    }

    func testHiddenTrapCodeSignCloneRejectsCloneOutsideDarwinXRoot() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let darwin = try makeDir("darwin")
        try FileManager.default.createDirectory(at: darwin.appendingPathComponent("X"), withIntermediateDirectories: true)
        let bogusClone = home.appendingPathComponent("X/com.google.Chrome.code_sign_clone/code_sign_clone.evil", isDirectory: true)
        try writeAgedFile(in: bogusClone, name: "payload", bytes: 4_096, date: now.addingTimeInterval(-86_400))

        let group = CodeSignCloneTrapGroup(
            id: "bogus",
            bundleIdentifier: "com.google.Chrome",
            appDisplayName: "Google Chrome",
            containerPath: bogusClone.deletingLastPathComponent().path,
            totalCloneCount: 1,
            staleClonePaths: [bogusClone.path],
            reclaimableBytes: 4_096,
            oldestModifiedAt: nil,
            latestModifiedAt: nil
        )
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customDarwinUserRoot: darwin,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must never recycle outside Darwin X/"); return nil }
        )

        do {
            _ = try await mutator.trashStaleCodeSignCloneGroupHelper(mutator: mutator, group: group, now: now)
            XCTFail("Expected outsideVerifiedBoundary")
        } catch let error as HiddenSpaceTrapMutationError {
            guard case .outsideVerifiedBoundary = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testHiddenTrapCodeSignCloneSkipsRecentlyCreatedCloneUnderAgeWindow() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let darwin = try makeDir("darwin")
        let freshClone = darwin.appendingPathComponent("X/com.brave.Browser.code_sign_clone/code_sign_clone.fresh", isDirectory: true)
        try writeAgedFile(in: freshClone, name: "Brave", bytes: 4_096, date: now.addingTimeInterval(-60))
        try setMtime(freshClone, date: now.addingTimeInterval(-60))

        let group = CodeSignCloneTrapGroup(
            id: freshClone.deletingLastPathComponent().path,
            bundleIdentifier: "com.brave.Browser",
            appDisplayName: "Brave",
            containerPath: freshClone.deletingLastPathComponent().path,
            totalCloneCount: 1,
            staleClonePaths: [freshClone.path],
            reclaimableBytes: 4_096,
            oldestModifiedAt: nil,
            latestModifiedAt: nil
        )
        let recorder = LockedPathRecorder()
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customDarwinUserRoot: darwin,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { recorder.append($0.path); return nil }
        )
        let outcome = try await mutator.trashStaleCodeSignClones(groups: [group], minimumCloneAgeSeconds: 7_200, now: now)
        XCTAssertEqual(outcome.movedItemCount, 0)
        XCTAssertEqual(outcome.skippedActiveCount, 1)
        XCTAssertTrue(recorder.values.isEmpty)
    }

    func testHiddenTrapProjectBuildCacheRejectsIntermediateSymlinkEscape() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let outside = try makeDir("outside-secret")
        try writeAgedFile(in: outside.appendingPathComponent("cache"), name: "secret.txt", bytes: 4_096, date: now.addingTimeInterval(-86_400))

        let project = home.appendingPathComponent("Documents/demo-app", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: project.appendingPathComponent(".turbo"),
            withDestinationURL: outside
        )

        let item = ProjectBuildCacheTrapItem(
            id: "symlink-escape",
            projectName: "demo-app",
            projectPath: project.path,
            cachePath: project.appendingPathComponent(".turbo/cache").path,
            kind: .turborepoCache,
            allocatedBytes: 4_096,
            lastModifiedAt: now.addingTimeInterval(-86_400)
        )
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customWorkspaceRoots: [home.appendingPathComponent("Documents")],
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must reject intermediate symlink"); return nil }
        )
        do {
            _ = try await mutator.trashProjectBuildCaches(items: [item], now: now)
            XCTFail("Expected outsideVerifiedBoundary for symlinked .turbo")
        } catch let error as HiddenSpaceTrapMutationError {
            guard case .outsideVerifiedBoundary = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testHiddenTrapProjectBuildCacheRejectsNonAllowlistedSuffix() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let project = home.appendingPathComponent("Documents/demo-app", isDirectory: true)
        let srcDir = project.appendingPathComponent("src", isDirectory: true)
        try writeAgedFile(in: srcDir, name: "main.ts", bytes: 2_048, date: now.addingTimeInterval(-86_400))

        let bogusItem = ProjectBuildCacheTrapItem(
            id: "bogus-src",
            projectName: "demo-app",
            projectPath: project.path,
            cachePath: srcDir.path,
            kind: .nextjsCache,
            allocatedBytes: 2_048,
            lastModifiedAt: now.addingTimeInterval(-86_400)
        )
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customWorkspaceRoots: [home.appendingPathComponent("Documents")],
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must never touch src/"); return nil }
        )
        do {
            _ = try await mutator.trashProjectBuildCaches(items: [bogusItem], now: now)
            XCTFail("Expected outsideVerifiedBoundary for src/")
        } catch let error as HiddenSpaceTrapMutationError {
            guard case .outsideVerifiedBoundary = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testHiddenTrapProjectBuildCacheSkipsWhenNestedFileRecentlyModified() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let project = home.appendingPathComponent("Documents/web-app", isDirectory: true)
        let nextCache = project.appendingPathComponent(".next/cache", isDirectory: true)
        let deepDir = nextCache.appendingPathComponent("webpack/client-production", isDirectory: true)
        // Parent dir looks old, but deep nested pack file was written 10 seconds ago (TOCTOU active build!)
        try writeAgedFile(in: deepDir, name: "0.pack", bytes: 8_192, date: now.addingTimeInterval(-10))
        try setMtime(nextCache, date: now.addingTimeInterval(-10 * 86_400))

        let item = ProjectBuildCacheTrapItem(
            id: nextCache.path,
            projectName: "web-app",
            projectPath: project.path,
            cachePath: nextCache.path,
            kind: .nextjsCache,
            allocatedBytes: 8_192,
            lastModifiedAt: now.addingTimeInterval(-10 * 86_400)
        )
        let recorder = LockedPathRecorder()
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            customWorkspaceRoots: [home.appendingPathComponent("Documents")],
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { recorder.append($0.path); return nil }
        )
        let outcome = try await mutator.trashProjectBuildCaches(items: [item], minimumIdleSeconds: 1_800, now: now)
        XCTAssertEqual(outcome.movedItemCount, 0)
        XCTAssertEqual(outcome.skippedActiveCount, 1)
        XCTAssertTrue(recorder.values.isEmpty)
    }

    func testHiddenTrapOrphanedAppSupportRejectsProtectedAppleAndSteamFolders() async throws {
        let home = try makeDir("home")
        let appSupport = home.appendingPathComponent("Library/Application Support", isDirectory: true)
        for protectedName in ["com.apple.Safari", "group.com.apple.notes", "Steam", "Claude", "CloudDocs"] {
            let dir = appSupport.appendingPathComponent(protectedName, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let item = OrphanedAppSupportTrapItem(
                id: dir.path,
                folderName: protectedName,
                displayName: protectedName,
                directoryPath: dir.path,
                allocatedBytes: 1_000_000,
                lastModifiedAt: nil,
                isConfirmedUninstalled: true
            )
            let mutator = HiddenSpaceTrapMutator(
                homeDirectory: home,
                openFilesProbe: { Self.emptyOpenFiles() },
                itemRecycler: { _ in XCTFail("Must reject \(protectedName)"); return nil }
            )
            do {
                _ = try await mutator.trashOrphanedAppSupport(item)
                XCTFail("Expected outsideVerifiedBoundary for \(protectedName)")
            } catch let error as HiddenSpaceTrapMutationError {
                guard case .outsideVerifiedBoundary = error else {
                    return XCTFail("Unexpected error for \(protectedName): \(error)")
                }
            }
        }
    }

    func testHiddenTrapOrphanedAppSupportLocksWhenOpenFileHandleDetected() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let gameDir = home.appendingPathComponent("Library/Application Support/com.example.oldgame", isDirectory: true)
        try writeAgedFile(in: gameDir, name: "data.pak", bytes: 16_384, date: now.addingTimeInterval(-90 * 86_400))
        let openFile = gameDir.appendingPathComponent("data.pak").path

        let item = OrphanedAppSupportTrapItem(
            id: gameDir.path,
            folderName: "com.example.oldgame",
            displayName: "Old Game",
            directoryPath: gameDir.path,
            allocatedBytes: 16_384,
            lastModifiedAt: nil,
            isConfirmedUninstalled: true
        )
        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            openFilesProbe: {
                AgentWorkspaceOpenFileProbe.Result(
                    records: [AgentWorkspaceOpenFile(processID: 4321, commandName: "launcher", path: openFile)],
                    succeeded: true,
                    diagnostic: ""
                )
            },
            itemRecycler: { _ in XCTFail("Must lock when file is open"); return nil }
        )

        do {
            _ = try await mutator.trashOrphanedAppSupport(item)
            XCTFail("Expected activeWorkloadLocked")
        } catch let error as HiddenSpaceTrapMutationError {
            guard case .activeWorkloadLocked = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testHiddenTrapLocalModelRejectsPrefixCollisionAndNonModelsHuggingFaceSubdir() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let prefixCollision = home.appendingPathComponent(".mlx-serve/models-evil/ModelA", isDirectory: true)
        try writeAgedFile(in: prefixCollision, name: "model.safetensors", bytes: 4_096, date: now.addingTimeInterval(-86_400))

        let hfTokenFile = home.appendingPathComponent(".cache/huggingface/hub/version.txt", isDirectory: false)
        let hfDatasets = home.appendingPathComponent(".cache/huggingface/hub/datasets--demo", isDirectory: true)
        try writeAgedFile(in: hfDatasets, name: "config.json", bytes: 1_024, date: now.addingTimeInterval(-86_400))
        try Data("1".utf8).write(to: hfTokenFile)

        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must reject boundary escape"); return nil }
        )

        for invalidPath in [prefixCollision.path, hfDatasets.path] {
            do {
                _ = try await mutator.trashLocalModelDirectory(path: invalidPath, displayName: "Invalid", estimatedBytes: 4_096)
                XCTFail("Expected outsideVerifiedBoundary for \(invalidPath)")
            } catch let error as HiddenSpaceTrapMutationError {
                guard case .outsideVerifiedBoundary = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
        }
    }

    func testHiddenTrapLocalModelPropagatesRecyclerFailureWithoutSilentDrop() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let hfModel = home.appendingPathComponent(".cache/huggingface/hub/models--Qwen--Qwen2.5-7B", isDirectory: true)
        try writeAgedFile(in: hfModel, name: "config.json", bytes: 2_048, date: now.addingTimeInterval(-86_400))

        let mutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in throw MockRecyclerFailure(reason: "Trash permission denied") }
        )

        do {
            _ = try await mutator.trashLocalModelDirectory(path: hfModel.path, displayName: "Qwen2.5-7B", estimatedBytes: 2_048)
            XCTFail("Expected recycler error to propagate")
        } catch let error as MockRecyclerFailure {
            XCTAssertEqual(error.reason, "Trash permission denied")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: hfModel.path))
    }

    // MARK: - 2. AgentSafeCacheMutator Fail-Closed Suite (10 tests)

    func testAgentSafeCacheAbortsFailClosedWhenOpenFilesProbeFails() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let cacheDir = home.appendingPathComponent("Library/Caches/kimi-code/http-cache", isDirectory: true)
        try writeAgedFile(in: cacheDir, name: "entry.bin", bytes: 4_096, date: now.addingTimeInterval(-86_400))

        let snapshot = makeSingleArtifactAgentSnapshot(
            provider: .kimi,
            kind: .caches,
            disposition: .regenerable,
            sourcePaths: [home.appendingPathComponent("Library/Caches/kimi-code").path],
            bytes: 4_096,
            now: now
        )
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: false, diagnostic: "probe error") },
            itemRecycler: { _ in XCTFail("Must never recycle when probe fails"); return nil }
        )

        do {
            _ = try await mutator.trashSafeAgentCaches(snapshot: snapshot, now: now)
            XCTFail("Expected activityProbeUnavailable")
        } catch let error as AgentSafeCacheMutationError {
            guard case .activityProbeUnavailable = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testAgentSafeCachePreservesTopLevelRootAndSkipsBlockedCredentialAndMemoryNames() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let kimiCacheRoot = home.appendingPathComponent("Library/Caches/kimi-code", isDirectory: true)
        let safeSubdir = kimiCacheRoot.appendingPathComponent("wheel-http-cache", isDirectory: true)
        let blockedAuth = kimiCacheRoot.appendingPathComponent("oauth_tokens.json", isDirectory: false)
        let blockedMemory = kimiCacheRoot.appendingPathComponent("user_memory_store", isDirectory: true)
        let blockedSession = kimiCacheRoot.appendingPathComponent("active_session_dump", isDirectory: true)
        let blockedSQLite = kimiCacheRoot.appendingPathComponent("state.sqlite", isDirectory: false)

        try writeAgedFile(in: safeSubdir, name: "pkg.whl", bytes: 8_192, date: now.addingTimeInterval(-86_400))
        try writeAgedFile(in: kimiCacheRoot, name: blockedAuth.lastPathComponent, bytes: 512, date: now.addingTimeInterval(-86_400))
        try writeAgedFile(in: blockedMemory, name: "mem.md", bytes: 1_024, date: now.addingTimeInterval(-86_400))
        try writeAgedFile(in: blockedSession, name: "chat.jsonl", bytes: 1_024, date: now.addingTimeInterval(-86_400))
        try writeAgedFile(in: kimiCacheRoot, name: blockedSQLite.lastPathComponent, bytes: 1_024, date: now.addingTimeInterval(-86_400))

        let snapshot = makeSingleArtifactAgentSnapshot(
            provider: .kimi,
            kind: .caches,
            disposition: .regenerable,
            sourcePaths: [kimiCacheRoot.path],
            bytes: 12_000,
            now: now
        )
        let recorder = LockedPathRecorder()
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { url in
                recorder.append(url.standardizedFileURL.path)
                try FileManager.default.removeItem(at: url)
                return nil
            }
        )

        let outcome = try await mutator.trashSafeAgentCaches(snapshot: snapshot, now: now)
        XCTAssertEqual(outcome.movedItemCount, 1)
        XCTAssertEqual(outcome.skippedActiveCount, 4)
        XCTAssertEqual(recorder.values, [safeSubdir.standardizedFileURL.path])
        // Top-level cache root and all 4 sensitive siblings remain untouched!
        XCTAssertTrue(FileManager.default.fileExists(atPath: kimiCacheRoot.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: blockedAuth.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: blockedMemory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: blockedSession.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: blockedSQLite.path))
    }

    func testAgentSafeCacheSkipsSymlinkInsideVerifiedCacheSubtree() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let externalSecret = try makeDir("external-secret")
        try writeAgedFile(in: externalSecret, name: "keys.pem", bytes: 2_048, date: now.addingTimeInterval(-86_400))

        let cacheSubdir = home.appendingPathComponent("Library/Caches/kimi-code/blob-cache", isDirectory: true)
        try writeAgedFile(in: cacheSubdir, name: "chunk.bin", bytes: 4_096, date: now.addingTimeInterval(-86_400))
        try FileManager.default.createSymbolicLink(
            at: cacheSubdir.appendingPathComponent("escape"),
            withDestinationURL: externalSecret
        )

        let snapshot = makeSingleArtifactAgentSnapshot(
            provider: .kimi,
            kind: .caches,
            disposition: .regenerable,
            sourcePaths: [cacheSubdir.path],
            bytes: 4_096,
            now: now
        )
        let recorder = LockedPathRecorder()
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { recorder.append($0.path); return nil }
        )

        let outcome = try await mutator.trashSafeAgentCaches(snapshot: snapshot, now: now)
        XCTAssertEqual(outcome.movedItemCount, 0)
        XCTAssertEqual(outcome.skippedActiveCount, 1)
        XCTAssertTrue(recorder.values.isEmpty)
    }

    func testAgentSafeCacheSkipsRecentlyModifiedCacheFilesWithinSettleWindow() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let recentSubdir = home.appendingPathComponent("Library/Caches/kimi-code/live-download", isDirectory: true)
        try writeAgedFile(in: recentSubdir, name: "part.tmp", bytes: 4_096, date: now.addingTimeInterval(-120))

        let snapshot = makeSingleArtifactAgentSnapshot(
            provider: .kimi,
            kind: .caches,
            disposition: .regenerable,
            sourcePaths: [recentSubdir.path],
            bytes: 4_096,
            now: now
        )
        let recorder = LockedPathRecorder()
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            minimumSettleSeconds: 900,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { recorder.append($0.path); return nil }
        )

        let outcome = try await mutator.trashSafeAgentCaches(snapshot: snapshot, now: now)
        XCTAssertEqual(outcome.movedItemCount, 0)
        XCTAssertEqual(outcome.skippedActiveCount, 1)
        XCTAssertTrue(recorder.values.isEmpty)
    }

    func testAgentSafeCacheSkipsDirectoryContainingOpenFileHandle() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let logDir = home.appendingPathComponent("Library/Application Support/Claude/logs/old-batch", isDirectory: true)
        try writeAgedFile(in: logDir, name: "mcp.log", bytes: 4_096, date: now.addingTimeInterval(-86_400))
        let openFile = logDir.appendingPathComponent("mcp.log").path

        let snapshot = makeSingleArtifactAgentSnapshot(
            provider: .claude,
            kind: .logs,
            disposition: .regenerable,
            sourcePaths: [logDir.path],
            bytes: 4_096,
            now: now
        )
        let recorder = LockedPathRecorder()
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: {
                AgentWorkspaceOpenFileProbe.Result(
                    records: [AgentWorkspaceOpenFile(processID: 88, commandName: "Claude", path: openFile)],
                    succeeded: true,
                    diagnostic: ""
                )
            },
            itemRecycler: { recorder.append($0.path); return nil }
        )

        let outcome = try await mutator.trashSafeAgentCaches(snapshot: snapshot, now: now)
        XCTAssertEqual(outcome.movedItemCount, 0)
        XCTAssertEqual(outcome.skippedActiveCount, 1)
        XCTAssertTrue(recorder.values.isEmpty)
    }

    func testAgentSafeCacheRejectsSourcePathOutsideBuiltInVerifiedRoot() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let unverifiedDir = home.appendingPathComponent("Documents/NotAnAgentCache", isDirectory: true)
        try writeAgedFile(in: unverifiedDir, name: "doc.pdf", bytes: 4_096, date: now.addingTimeInterval(-86_400))

        let snapshot = makeSingleArtifactAgentSnapshot(
            provider: .claude,
            kind: .caches,
            disposition: .regenerable,
            sourcePaths: [unverifiedDir.path],
            bytes: 4_096,
            now: now
        )
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must reject path outside AgentRuleCatalog"); return nil }
        )

        do {
            _ = try await mutator.trashSafeAgentCaches(snapshot: snapshot, now: now)
            XCTFail("Expected outsideVerifiedRoot")
        } catch let error as AgentSafeCacheMutationError {
            guard case .outsideVerifiedRoot = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testAgentOptionalItemRejectsUnsupportedActiveSessionsAndCredentialsKinds() async throws {
        let home = try makeDir("home")
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must reject activeSessions/credentials"); return nil }
        )

        for forbiddenKind in [AgentArtifactKind.activeSessions, .credentials, .memoryAndPlans, .stateAndIndexes] {
            let item = AgentOptionalTrashItem(
                id: "forbidden-\(forbiddenKind.rawValue)",
                provider: .codex,
                kind: forbiddenKind,
                title: "Forbidden",
                whatIsIt: "",
                deletionImpact: "",
                allocatedBytes: 1_000_000,
                sourcePaths: [home.appendingPathComponent(".codex/sessions").path],
                idleDays: 90,
                isLockedByActivity: false
            )
            do {
                _ = try await mutator.trashOptionalAgentItem(item)
                XCTFail("Expected unsupportedArtifactKind for \(forbiddenKind)")
            } catch let error as AgentSafeCacheMutationError {
                guard case .unsupportedArtifactKind = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
        }
    }

    func testAgentOptionalItemLocksWhenArchivedSessionHasOpenHandle() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let archivedDir = home.appendingPathComponent(".codex/archived_sessions/2025-q4", isDirectory: true)
        try writeAgedFile(in: archivedDir, name: "old.jsonl", bytes: 8_192, date: now.addingTimeInterval(-60 * 86_400))
        let openPath = archivedDir.appendingPathComponent("old.jsonl").path

        let item = AgentOptionalTrashItem(
            id: "codex-archived",
            provider: .codex,
            kind: .archivedSessions,
            title: "Codex Archived",
            whatIsIt: "",
            deletionImpact: "",
            allocatedBytes: 8_192,
            sourcePaths: [archivedDir.path],
            idleDays: 60,
            isLockedByActivity: false
        )
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: {
                AgentWorkspaceOpenFileProbe.Result(
                    records: [AgentWorkspaceOpenFile(processID: 55, commandName: "codex", path: openPath)],
                    succeeded: true,
                    diagnostic: ""
                )
            },
            itemRecycler: { _ in XCTFail("Must lock open archived session"); return nil }
        )

        do {
            _ = try await mutator.trashOptionalAgentItem(item, now: now)
            XCTFail("Expected activeOrRecentWorkloadLocked")
        } catch let error as AgentSafeCacheMutationError {
            guard case .activeOrRecentWorkloadLocked = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testAgentOptionalItemAllowsArchivedSessionKeywordOnlyForArchivedSessionsKind() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let archivedFile = home.appendingPathComponent(".codex/archived_sessions/session_2025_01.jsonl", isDirectory: false)
        try writeAgedFile(
            in: archivedFile.deletingLastPathComponent(),
            name: archivedFile.lastPathComponent,
            bytes: 8_192,
            date: now.addingTimeInterval(-60 * 86_400)
        )

        let item = AgentOptionalTrashItem(
            id: "codex-archived-ok",
            provider: .codex,
            kind: .archivedSessions,
            title: "Codex Archived",
            whatIsIt: "",
            deletionImpact: "",
            allocatedBytes: 8_192,
            sourcePaths: [archivedFile.path],
            idleDays: 60,
            isLockedByActivity: false
        )
        let recorder = LockedPathRecorder()
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { recorder.append($0.standardizedFileURL.path); return nil }
        )

        let outcome = try await mutator.trashOptionalAgentItem(item, now: now)
        XCTAssertEqual(outcome.movedItemCount, 1)
        XCTAssertEqual(recorder.values, [archivedFile.standardizedFileURL.path])
    }

    func testAgentOptionalItemPropagatesRecyclerErrorFailClosed() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let home = try makeDir("home")
        let vmDir = home.appendingPathComponent("Library/Application Support/Claude/claude-code-vm/bundle-1", isDirectory: true)
        try writeAgedFile(in: vmDir, name: "rootfs.img", bytes: 16_384, date: now.addingTimeInterval(-45 * 86_400))

        let item = AgentOptionalTrashItem(
            id: "claude-vm",
            provider: .claude,
            kind: .virtualMachines,
            title: "Claude VM",
            whatIsIt: "",
            deletionImpact: "",
            allocatedBytes: 16_384,
            sourcePaths: [vmDir.path],
            idleDays: 45,
            isLockedByActivity: false
        )
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in throw MockRecyclerFailure(reason: "Disk full") }
        )

        do {
            _ = try await mutator.trashOptionalAgentItem(item, now: now)
            XCTFail("Expected recycler error to propagate")
        } catch let error as MockRecyclerFailure {
            XCTAssertEqual(error.reason, "Disk full")
        }
    }

    // MARK: - 3. ContainerSimulatorMutator Fail-Closed Suite (9 tests)

    func testSimulatorRuntimeTokenValidatorRejectsFlagsAllAndMetacharacters() {
        for bad in ["", "   ", "all", "ALL", "-f", "--all", "com.apple;rm -rf /", "../escape", "id with space", String(repeating: "a", count: 129)] {
            XCTAssertFalse(
                ContainerSimulatorMutator.isValidSimulatorRuntimeToken(bad),
                "Token '\(bad)' must be rejected"
            )
        }
    }

    func testSimulatorRuntimeTokenValidatorAcceptsValidUUIDAndReverseDNSIdentifiers() {
        for good in [
            "6A9F0B12-3456-7890-ABCD-EF1234567890",
            "com.apple.CoreSimulator.SimRuntime.iOS-18-2",
            "22C150_ios_runtime.1"
        ] {
            XCTAssertTrue(ContainerSimulatorMutator.isValidSimulatorRuntimeToken(good))
        }
    }

    func testTrashCoreSimulatorCachesRejectsIntermediateSymlinkInDeveloperPath() async throws {
        let home = try makeDir("home")
        let external = try makeDir("external-sim")
        try FileManager.default.createDirectory(at: external.appendingPathComponent("Caches/dyld"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Developer"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: home.appendingPathComponent("Library/Developer/CoreSimulator"),
            withDestinationURL: external
        )

        let mutator = ContainerSimulatorMutator(
            homeDirectory: home,
            bootedSimulatorProbe: { 0 },
            itemRecycler: { _ in XCTFail("Must reject intermediate symlink"); return nil }
        )
        do {
            _ = try await mutator.execute(.trashCoreSimulatorCaches)
            XCTFail("Expected invalidTargetIdentity")
        } catch let error as ContainerSimulatorMutationError {
            guard case .invalidTargetIdentity = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testTrashStoppedVirtualDiskRejectsRunningContainerEngine() async throws {
        let home = try makeDir("home")
        let orbRoot = ContainerEngineKind.orbStack.defaultStorageURL(homeDirectory: home)
        try writeAgedFile(in: orbRoot, name: "data.img", bytes: 8_192, date: Date().addingTimeInterval(-86_400))

        let mutator = ContainerSimulatorMutator(
            homeDirectory: home,
            activeEnginesProbe: { [.orbStack] },
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must never trash running VM"); return nil }
        )
        do {
            _ = try await mutator.trashStoppedVirtualDisk(engine: .orbStack)
            XCTFail("Expected activeWorkloadLocked")
        } catch let error as ContainerSimulatorMutationError {
            guard case .activeWorkloadLocked = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testTrashStoppedVirtualDiskAbortsWhenOpenFilesProbeFails() async throws {
        let home = try makeDir("home")
        let colimaRoot = ContainerEngineKind.colima.defaultStorageURL(homeDirectory: home)
        try writeAgedFile(in: colimaRoot, name: "disk.qcow2", bytes: 8_192, date: Date().addingTimeInterval(-86_400))

        let mutator = ContainerSimulatorMutator(
            homeDirectory: home,
            activeEnginesProbe: { [] },
            openFilesProbe: { AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: false, diagnostic: "lsof timeout") },
            itemRecycler: { _ in XCTFail("Must abort when openFilesProbe fails"); return nil }
        )
        do {
            _ = try await mutator.trashStoppedVirtualDisk(engine: .colima)
            XCTFail("Expected activeWorkloadLocked")
        } catch let error as ContainerSimulatorMutationError {
            guard case .activeWorkloadLocked = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testTrashStoppedVirtualDiskLocksWhenVirtualDiskFileIsOpen() async throws {
        let home = try makeDir("home")
        let limaRoot = ContainerEngineKind.lima.defaultStorageURL(homeDirectory: home)
        let diskFile = limaRoot.appendingPathComponent("default/diffdisk")
        try writeAgedFile(in: diskFile.deletingLastPathComponent(), name: "diffdisk", bytes: 8_192, date: Date().addingTimeInterval(-86_400))

        let mutator = ContainerSimulatorMutator(
            homeDirectory: home,
            activeEnginesProbe: { [] },
            openFilesProbe: {
                AgentWorkspaceOpenFileProbe.Result(
                    records: [AgentWorkspaceOpenFile(processID: 777, commandName: "qemu", path: diskFile.standardizedFileURL.path)],
                    succeeded: true,
                    diagnostic: ""
                )
            },
            itemRecycler: { _ in XCTFail("Must lock when diffdisk is open"); return nil }
        )
        do {
            _ = try await mutator.trashStoppedVirtualDisk(engine: .lima)
            XCTFail("Expected activeWorkloadLocked")
        } catch let error as ContainerSimulatorMutationError {
            guard case .activeWorkloadLocked = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testTrashStoppedVirtualDiskRejectsSymlinkVirtualDiskRoot() async throws {
        let home = try makeDir("home")
        let outside = try makeDir("outside-vm")
        let colimaRoot = ContainerEngineKind.colima.defaultStorageURL(homeDirectory: home)
        try FileManager.default.createDirectory(at: colimaRoot.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: colimaRoot, withDestinationURL: outside)

        let mutator = ContainerSimulatorMutator(
            homeDirectory: home,
            activeEnginesProbe: { [] },
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must reject symlink root"); return nil }
        )
        do {
            _ = try await mutator.trashStoppedVirtualDisk(engine: .colima)
            XCTFail("Expected invalidTargetIdentity")
        } catch let error as ContainerSimulatorMutationError {
            guard case .invalidTargetIdentity = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testTrashStoppedVirtualDiskRejectsIntermediateSymlinkComponent() async throws {
        let home = try makeDir("home")
        let outside = try makeDir("outside-docker")
        try FileManager.default.createDirectory(at: outside.appendingPathComponent("Data/vms"), withIntermediateDirectories: true)
        let containersParent = home.appendingPathComponent("Library/Containers", isDirectory: true)
        try FileManager.default.createDirectory(at: containersParent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: containersParent.appendingPathComponent("com.docker.docker"),
            withDestinationURL: outside
        )

        let mutator = ContainerSimulatorMutator(
            homeDirectory: home,
            activeEnginesProbe: { [] },
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must reject intermediate symlink in Docker container path"); return nil }
        )
        do {
            _ = try await mutator.trashStoppedVirtualDisk(engine: .dockerDesktop)
            XCTFail("Expected invalidTargetIdentity")
        } catch let error as ContainerSimulatorMutationError {
            guard case .invalidTargetIdentity = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testTrashStoppedVirtualDiskRecyclesCleanlyWhenStoppedAndUnlocked() async throws {
        let home = try makeDir("home")
        let podmanRoot = ContainerEngineKind.podmanMachine.defaultStorageURL(homeDirectory: home)
        try writeAgedFile(in: podmanRoot, name: "machine.raw", bytes: 16_384, date: Date().addingTimeInterval(-86_400))

        let recorder = LockedPathRecorder()
        let fakeTrashURL = home.appendingPathComponent(".Trash/podman")
        let mutator = ContainerSimulatorMutator(
            homeDirectory: home,
            activeEnginesProbe: { [] },
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { url in
                recorder.append(url.standardizedFileURL.path)
                return fakeTrashURL
            }
        )
        let outcome = try await mutator.trashStoppedVirtualDisk(engine: .podmanMachine)
        XCTAssertEqual(recorder.values, [podmanRoot.standardizedFileURL.path])
        XCTAssertEqual(outcome.trashedURL, fakeTrashURL)
    }

    // MARK: - 4. SpaceSavingAdvisor Deduplication & Path-Containment Invariants (5 tests)

    func testSpaceSavingAdvisorNeverDoubleCountsTrapBuildCacheOverlappingRecommendedCleanup() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let projectPath = "/Users/tester/Documents/app-one"
        let turboPath = "/Users/tester/Documents/app-one/.turbo/cache"

        let recommendedCandidate = CleanupCandidate(
            id: turboPath,
            name: "app-one .turbo/cache",
            url: URL(fileURLWithPath: turboPath),
            kind: .developer,
            allocatedBytes: 3_000_000_000,
            modifiedAt: now.addingTimeInterval(-20 * 86_400),
            isRecommended: true,
            detail: "Turborepo cache"
        )
        let trapSnapshot = HiddenSpaceTrapSnapshot(
            capturedAt: now,
            codeSignCloneGroups: [],
            projectBuildCaches: [
                ProjectBuildCacheTrapItem(
                    id: turboPath,
                    projectName: "app-one",
                    projectPath: projectPath,
                    cachePath: turboPath,
                    kind: .turborepoCache,
                    allocatedBytes: 3_000_000_000,
                    lastModifiedAt: now.addingTimeInterval(-20 * 86_400)
                )
            ],
            orphanedAppSupportItems: [],
            trashEvidence: TrashPendingSpaceEvidence()
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [recommendedCandidate],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            hiddenTraps: trapSnapshot,
            now: now
        )

        // Must equal 3.0 GB ONCE, NOT 6.0 GB!
        XCTAssertEqual(report.safeImmediateBytes, 3_000_000_000)
        XCTAssertEqual(report.safeCleanupPlan.projectBuildCacheBytes, 0)
        XCTAssertTrue(report.safeTrapHighlights.isEmpty)
    }

    func testSpaceSavingAdvisorSubtractsTrapBuildCacheFromOverlappingReviewCleanup() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let monoRoot = "/Users/tester/Downloads/archived-monorepo"
        let nestedNextCache = "/Users/tester/Downloads/archived-monorepo/web/.next/cache"

        let reviewCandidate = CleanupCandidate(
            id: monoRoot,
            name: "archived-monorepo",
            url: URL(fileURLWithPath: monoRoot),
            kind: .archive,
            allocatedBytes: 5_000_000_000,
            modifiedAt: now.addingTimeInterval(-40 * 86_400),
            isRecommended: false,
            detail: "Folder"
        )
        let trapSnapshot = HiddenSpaceTrapSnapshot(
            capturedAt: now,
            codeSignCloneGroups: [],
            projectBuildCaches: [
                ProjectBuildCacheTrapItem(
                    id: nestedNextCache,
                    projectName: "web",
                    projectPath: "/Users/tester/Downloads/archived-monorepo/web",
                    cachePath: nestedNextCache,
                    kind: .nextjsCache,
                    allocatedBytes: 2_000_000_000,
                    lastModifiedAt: now.addingTimeInterval(-40 * 86_400)
                )
            ],
            orphanedAppSupportItems: [],
            trashEvidence: TrashPendingSpaceEvidence()
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [reviewCandidate],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: nil,
            diskReport: nil,
            hiddenTraps: trapSnapshot,
            now: now
        )

        // 2.0 GB in safeImmediate (.next/cache) + (5.0 - 2.0 = 3.0 GB) in reviewable = 5.0 GB total (zero double-counting!)
        XCTAssertEqual(report.safeImmediateBytes, 2_000_000_000)
        XCTAssertEqual(report.reviewableAssetBytes, 3_000_000_000)
    }

    func testSpaceSavingAdvisorDeduplicatesSystemDataAgainstCleanupAndCoveredIDs() throws {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        let iosBackups = try XCTUnwrap(SystemDataCatalog.locations.first { $0.id == "ios-backups" })
        let xcodeBuild = try XCTUnwrap(SystemDataCatalog.locations.first { $0.id == "xcode-build" })
        let mavenLoc = try XCTUnwrap(SystemDataCatalog.locations.first { $0.id == "maven" })

        let mavenCandidate = CleanupCandidate(
            id: mavenLoc.url(in: home).path,
            name: "maven",
            url: mavenLoc.url(in: home),
            kind: .developer,
            allocatedBytes: 1_200_000_000,
            modifiedAt: Date(),
            isRecommended: false,
            detail: "Maven"
        )
        let sysReport = SystemDataReport(
            items: [
                SystemDataItem(location: iosBackups, url: iosBackups.url(in: home), status: .measured, allocatedBytes: 12_000_000_000),
                SystemDataItem(location: xcodeBuild, url: xcodeBuild.url(in: home), status: .measured, allocatedBytes: 9_000_000_000),
                SystemDataItem(location: mavenLoc, url: mavenLoc.url(in: home), status: .measured, allocatedBytes: 1_200_000_000)
            ],
            volume: nil
        )

        let report = SpaceSavingAdvisor.evaluate(
            volume: nil,
            cleanupCandidates: [mavenCandidate],
            containerSnapshot: nil,
            nativeTools: nil,
            agentSnapshot: nil,
            modelLedger: nil,
            applications: [],
            systemData: sysReport,
            diskReport: nil
        )

        // Maven (1.2 GB) counted in cleanup-review; xcode-build skipped via coveredSystemDataLocationIDs; ios-backups (12.0 GB) counted once in system-data-extra = 13.2 GB!
        XCTAssertEqual(report.reviewableAssetBytes, 13_200_000_000)
    }

    func testMutatorsRejectDotDotTraversalAndSiblingPrefixCollisionTable() async throws {
        let home = try makeDir("userhome")
        let siblingHome = try makeDir("userhome-evil")
        try writeAgedFile(in: siblingHome.appendingPathComponent("Library/Application Support/VictimApp"), name: "db", bytes: 1_024, date: Date().addingTimeInterval(-86_400))

        let trapMutator = HiddenSpaceTrapMutator(
            homeDirectory: home,
            openFilesProbe: { Self.emptyOpenFiles() },
            itemRecycler: { _ in XCTFail("Must never touch path outside home"); return nil }
        )

        let evilPaths = [
            siblingHome.appendingPathComponent("Library/Application Support/VictimApp").path,
            home.path + "/Library/Application Support/../../OutsideVictim",
            "/etc/hosts",
            home.path + "/Library/Application Support"
        ]
        for raw in evilPaths {
            let item = OrphanedAppSupportTrapItem(
                id: raw,
                folderName: "VictimApp",
                displayName: "VictimApp",
                directoryPath: raw,
                allocatedBytes: 1_024,
                lastModifiedAt: nil,
                isConfirmedUninstalled: true
            )
            do {
                _ = try await trapMutator.trashOrphanedAppSupport(item)
                XCTFail("Expected outsideVerifiedBoundary for \(raw)")
            } catch let error as HiddenSpaceTrapMutationError {
                guard case .outsideVerifiedBoundary = error else {
                    return XCTFail("Unexpected error for \(raw): \(error)")
                }
            }
        }
    }

    func testDeleteSimulatorRuntimeRejectsInvalidTokenBeforeInvokingSimctl() async throws {
        let home = try makeDir("home")
        let mutator = ContainerSimulatorMutator(homeDirectory: home)
        do {
            _ = try await mutator.deleteSimulatorRuntime(id: "all", displayName: "All Runtimes", allowShutdownBooted: false)
            XCTFail("Expected invalidTargetIdentity for 'all'")
        } catch let error as ContainerSimulatorMutationError {
            guard case .invalidTargetIdentity = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    // MARK: - Helpers

    private func makeDir(_ relative: String) throws -> URL {
        let url = tempRoot.appendingPathComponent(relative, isDirectory: true).standardizedFileURL
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writeAgedFile(in dir: URL, name: String, bytes: Int, date: Date) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(name, isDirectory: false)
        try Data(repeating: 0x5A, count: bytes).write(to: file)
        try setMtime(file, date: date)
    }

    private func setMtime(_ url: URL, date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private static func emptyOpenFiles() -> AgentWorkspaceOpenFileProbe.Result {
        AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "")
    }

    private func makeSingleArtifactAgentSnapshot(
        provider: AgentWorkspaceProvider,
        kind: AgentArtifactKind,
        disposition: AgentArtifactDisposition,
        sourcePaths: [String],
        bytes: Int64,
        now: Date
    ) -> AgentWorkspaceSnapshot {
        let artifact = AgentWorkspaceArtifact(
            id: "\(provider.rawValue):\(kind.rawValue)",
            provider: provider,
            kind: kind,
            sourcePaths: sourcePaths,
            allocatedBytes: bytes,
            logicalBytes: bytes,
            fileCount: 1,
            directoryCount: 1,
            activeFileCount: 0,
            recentlyModifiedFileCount: 0,
            oldFileCount: 1,
            previewBytes: bytes,
            largestFileBytes: bytes,
            largestFilePath: nil,
            latestModificationDate: now.addingTimeInterval(-30 * 86_400),
            disposition: disposition,
            protectionReasons: [],
            isComplete: true,
            diagnostic: nil
        )
        let agent = AgentWorkspaceAgentSnapshot(
            provider: provider,
            detected: true,
            artifacts: [artifact]
        )
        return AgentWorkspaceSnapshot(
            capturedAt: now,
            previousCapturedAt: nil,
            agents: [agent],
            alerts: [],
            openFileProbeSucceeded: true,
            diagnostic: "ok"
        )
    }
}

private extension HiddenSpaceTrapMutator {
    func trashStaleCodeSignCloneGroupHelper(
        mutator: HiddenSpaceTrapMutator,
        group: CodeSignCloneTrapGroup,
        now: Date
    ) async throws -> HiddenSpaceTrapExecutionOutcome {
        try await mutator.trashStaleCodeSignClones(groups: [group], now: now)
    }
}

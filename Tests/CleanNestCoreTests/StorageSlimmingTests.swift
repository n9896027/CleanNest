import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class StorageSlimmingTests: XCTestCase {
    private let fm = FileManager.default
    private let home = FileManager.default.temporaryDirectory
        .appendingPathComponent("Storage-\(UUID())/CGK混打/项目v0.19.0-rc.1", isDirectory: true)
    private let later = Date().addingTimeInterval(40 * 86400)
    private var root: URL { home.appendingPathComponent("orca/workspaces/project/check.out", isDirectory: true) }
    private var hub: URL { home.appendingPathComponent(".cache/huggingface/hub", isDirectory: true) }
    private var browsers: URL { home.appendingPathComponent("Library/Caches/ms-playwright", isDirectory: true) }

    override func setUpWithError() throws {
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try fm.removeItem(at: home.deletingLastPathComponent().deletingLastPathComponent())
    }

    @discardableResult
    private func file(_ path: String, in directory: URL, data: Data = Data(repeating: 27, count: 8192)) throws -> URL {
        let url = directory.appendingPathComponent(path, isDirectory: false)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    private func link(_ path: String, in directory: URL, to target: String) throws {
        let url = directory.appendingPathComponent(path, isDirectory: false)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: url.path, withDestinationPath: target)
    }

    private func allocated(_ url: URL) throws -> Int64 {
        var info = stat()
        XCTAssertEqual(lstat(url.path, &info), 0)
        return Int64(info.st_blocks) * 512
    }

    private func git(_ directory: URL, _ args: [String]) async throws {
        let result = await ReadOnlyGitSubprocess.run(
            executablePath: "/usr/bin/git",
            arguments: ["-C", directory.path, "-c", "core.hooksPath=/dev/null",
                        "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid"] + args,
            timeout: 4, maximumStdoutBytes: 65536
        )
        guard case .succeeded = result else {
            XCTFail("Could not prepare local fixture \(args.first ?? "") \(result)")
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private func checkout(_ directory: URL, caches: [String] = ["target"]) async throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try await git(directory, ["init", "-q"])
        try file(".gitignore", in: directory, data: Data(caches.map { "\($0)/\n" }.joined().utf8))
        for marker in ["Cargo.toml", "Package.swift", "pyproject.toml", "package.json", "src/main.rs"] {
            try file(marker, in: directory)
        }
        for name in caches { try file("\(name)/generated.bin", in: directory) }
        try await git(directory, ["add", "."])
        try await git(directory, ["commit", "-qm", "Prepare fixture"])
    }

    private func scan(_ paths: [String]? = [], at date: Date? = nil) async -> [WorktreeArtifact] {
        await AgentWorktreeSlimmer(homeDirectory: home, openFileProbe: { paths }).scan(now: date ?? later)
    }

    func testIgnoredWorktreeArtifactsHaveExplicitTiersAndDoNotExposeSources() async throws {
        let immediate = ["target", ".build", "node_modules", ".next", ".turbo", ".parcel-cache", "__pycache__", ".pytest_cache"]
        try await checkout(root, caches: immediate + ["dist", "out", ".venv"])
        try file("uncommitted.swift", in: root)
        let entries = await scan()
        XCTAssertEqual(Set(entries.filter { $0.tier == .safeRebuildable }.map(\.kind)), Set(immediate))
        XCTAssertEqual(Set(entries.filter { $0.tier == .reviewableAssets }.map(\.kind)), ["dist", "out"])
        XCTAssertEqual(entries.filter { $0.tier == .accountingDisclosure }.map(\.kind), [".venv"])
        XCTAssertEqual(entries.count, 11)
        XCTAssertTrue(entries.allSatisfy { $0.directory.deletingLastPathComponent().path == root.path })
        XCTAssertTrue(entries.allSatisfy { !$0.directory.pathComponents.contains(".git") })
    }

    func testGeneratedMetadataAndCompilerOutputKeepCacheEvidence() async throws {
        let caches = ["target", ".build", "node_modules", ".next", ".pytest_cache", ".venv"]
        for index in 1...3 {
            let tree = root.deletingLastPathComponent().appendingPathComponent("item.\(index)", isDirectory: true)
            try await checkout(tree, caches: caches)
            for path in [
                ".build/debug.yaml", ".build/release.yaml", ".build/arm/DerivedSources/test_entry_point.swift",
                ".build/arm/Entitlements.plist", ".build/arm/Generated-Swift.h", ".build/arm/target-graph.txt",
                "node_modules/.modules.yaml", "node_modules/.package-lock.json", "node_modules/.yarn-integrity",
                ".venv/.gitignore", ".pytest_cache/.gitignore", ".pytest_cache/README.md",
                ".next/package.json", ".next/types/app.ts", "target/debug/build/pkg/out/gen.rs"
            ] { try file(path, in: tree) }
        }
        let artifacts = await scan()
        XCTAssertEqual(artifacts.count, caches.count * 3)
        XCTAssertEqual(Set(artifacts.map(\.kind)), Set(caches))
        XCTAssertEqual(SpaceSavingAdvisor.prescriptions(for: artifacts).map(\.tool), [.cargo, .uv, .pnpm])
    }

    func testSensitiveNestedFilesBlockEachOwningCache() async throws {
        let caches = ["target", ".build", "node_modules", ".next", ".venv", ".pytest_cache", ".turbo", "venv", "out", "dist"]
        let names = [".env", ".env.test", "server.key", "auth.json", ".npmrc", ".gitmodules", "local.pem",
                     "archive.p12", "archive.pfx", "config.json"]
        try await checkout(root, caches: caches)
        for (kind, name) in zip(caches, names) { try file("\(kind)/generated/nested/\(name)", in: root) }
        let artifacts = await scan()
        XCTAssertTrue(artifacts.isEmpty)
    }

    func testLooseSourcesAndNestedReleaseDocumentsStayProtected() async throws {
        try await checkout(root, caches: ["target", ".build", ".next", "dist", "out"])
        for path in ["target/main.rs", ".build/manual.swift", ".next/custom.yaml", "dist/site/README.md", "out/app/index.ts"] {
            try file(path, in: root)
        }
        let artifacts = await scan()
        XCTAssertTrue(artifacts.isEmpty)
    }

    func testIndexBuildAndOpenFileLocksFailClosed() async throws {
        try await checkout(root)
        for lock in [".git/index.lock", "target/build.lock", ".build/.lock", "target/debug/.cargo-lock"] {
            let url = try file(lock, in: root)
            let results = await scan()
            XCTAssertTrue(results.isEmpty, lock)
            try fm.removeItem(at: url)
        }
        let active = await scan([root.path + "/src/main.rs"])
        let unavailable = await scan(nil)
        let sibling = await scan([root.path + "-copy/src/main.rs"])
        XCTAssertTrue(active.isEmpty)
        XCTAssertTrue(unavailable.isEmpty)
        XCTAssertEqual(sibling.map(\.kind), ["target"])
    }

    func testOpenFileFieldBoundariesAndSystemAliases() throws {
        let data = Data("p1\0\nn/var/tmp/a\nb\0\np2\0\nf1\0n/private/tmp/repo/file\0\n".utf8)
        let files = try XCTUnwrap(IdleStorageProbe.parseOpenPaths(data))
        XCTAssertEqual(files, ["/var/tmp/a\nb", "/private/tmp/repo/file"])
        XCTAssertTrue(IdleStorageProbe.containsOpenFile(files, under: URL(fileURLWithPath: "/tmp/repo")))
        XCTAssertFalse(IdleStorageProbe.containsOpenFile(files, under: URL(fileURLWithPath: "/tmp/rep")))
        XCTAssertNil(IdleStorageProbe.parseOpenPaths(Data("p1\0\n".utf8)))
        XCTAssertNil(IdleStorageProbe.parseOpenPaths(Data([0xff])))
    }

    func testNestedRecentWriteProtectsWholeWorktreeAndThresholdIsConfigurable() async throws {
        try await checkout(root)
        let url = try file("src/lib/nested.rs", in: root)
        try fm.setAttributes([.modificationDate: later.addingTimeInterval(-5 * 3600)], ofItemAtPath: url.path)
        let normal = await scan()
        let shorter = await AgentWorktreeSlimmer(homeDirectory: home, idleInterval: 4 * 3600,
                                                 openFileProbe: { [] }).scan(now: later)
        XCTAssertTrue(normal.isEmpty)
        XCTAssertEqual(shorter.map(\.kind), ["target"])
    }

    func testTrackedUntrackedAndIgnoredSourcesAndSymlinksAreExcluded() async throws {
        try await checkout(root, caches: ["target", "dist", "out", ".build", ".next"])
        try file("dist/notes.txt", in: root)
        try await git(root, ["add", "-f", "dist/notes.txt"])
        try file("target/main.rs", in: root)
        try file("out/config.json", in: root)
        try file("node_modules/manual.data", in: root)
        try file("outside/target/secret.bin", in: home)
        try link("alias", in: root, to: home.appendingPathComponent("outside").path)
        try link(".build/link", in: root, to: home.appendingPathComponent("outside").path)
        try link("node", in: home, to: root.path)
        let results = await scan()
        XCTAssertEqual(Set(results.map(\.kind)), [".build", ".next"])
        XCTAssertEqual(results.first?.allocatedBytes, try allocated(root.appendingPathComponent(".build/generated.bin")))
        let escaped = await AgentWorktreeSlimmer(homeDirectory: home, workspaceRoots: [home.appendingPathComponent("node")],
                                                 openFileProbe: { [] }).scan(now: later)
        XCTAssertTrue(escaped.isEmpty)
        try file(".next/nested/.git/config", in: root)
        let nested = await scan()
        XCTAssertTrue(nested.isEmpty)
    }

    func testLinkedWorktreeDiscoverySkipsPrimaryAndRespectsExternalMetadataLock() async throws {
        let repo = home.appendingPathComponent("primary")
        let linked = home.appendingPathComponent("linked tree")
        try await checkout(repo)
        try await git(repo, ["worktree", "add", "--detach", linked.path, "HEAD"])
        try file("target/generated.bin", in: linked)
        let scanner = AgentWorktreeSlimmer(homeDirectory: home, workspaceRoots: [], repositoryRoots: [repo],
                                           openFileProbe: { [] })
        let result = await scanner.scan(now: later)
        XCTAssertEqual(result.map(\.kind), ["target"])
        XCTAssertEqual(result.first?.worktree.lastPathComponent, "linked tree")
        let metadata = repo.appendingPathComponent(".git/worktrees")
        let location = try XCTUnwrap(fm.contentsOfDirectory(at: metadata, includingPropertiesForKeys: nil).first)
        try file("index.lock", in: location)
        let locked = await scanner.scan(now: later)
        XCTAssertTrue(locked.isEmpty)
    }

    func testAllDefaultRootsAndInjectedRootAreDiscoveredOnlyOnce() async throws {
        for prefix in [".orca/workspace", ".cursor/worktrees", ".codex/worktrees", "orca/workspaces"] {
            try await checkout(home.appendingPathComponent(prefix + "/worktree"))
        }
        let result = await scan()
        XCTAssertEqual(result.count, 4)
        let injected = await AgentWorktreeSlimmer(homeDirectory: home, workspaceRoots: [home, home],
                                                  openFileProbe: { [] }).scan(now: later)
        XCTAssertEqual(injected.count, 1)
    }

    private func inspect(commands: [String] = [], associated: Set<String> = []) -> LocalModelStorageLedgerSnapshot {
        LocalModelStorageInspector().inspect(homeDirectory: home, configurationRoots: [],
                                             processCommands: commands, associatedKVHashes: associated, now: later)
    }

    func testBucketedSnapshotChainsAndHardLinksCountOnceAndOrphanIsReviewOnly() throws {
        let repo = hub.appendingPathComponent("models--org--model-1.5-8bit")
        let blob = try file("blobs/aa/bb/payload", in: repo)
        let unused = try file("blobs/xx/yy/unused", in: repo)
        try link("snapshots/first/model.gguf", in: repo, to: "../../blobs/aa/bb/payload")
        try link("snapshots/second/nested/model.gguf", in: repo, to: "../../first/model.gguf")
        try fm.linkItem(at: blob, to: repo.appendingPathComponent("blobs/second-name"))
        let ledger = inspect()
        let entry = try XCTUnwrap(ledger.entries.first)
        XCTAssertEqual(entry.format, .gguf)
        XCTAssertEqual(entry.familyKey, "model-1.5-8bit")
        XCTAssertEqual(entry.logicalBytes, try allocated(blob) + allocated(unused))
        XCTAssertEqual(ledger.totalPhysicalBytes, entry.logicalBytes)
        XCTAssertEqual(ledger.cacheReview?.orphanedHubBlobs.map(\.displayLocation),
                       ["~/.cache/huggingface/hub/models--org--model-1.5-8bit/blobs/xx/yy/unused"])
        XCTAssertTrue(ledger.orphanBlobs.isEmpty)
        XCTAssertTrue(ledger.issues.isEmpty)
    }

    func testEscapesCyclesAndDanglingReferencesSuppressOrphansWithoutReadingOutside() throws {
        let outside = try file("foreign/weights.gguf", in: home)
        let repo = hub.appendingPathComponent("models--org--incomplete")
        let local = try file("blobs/00/11/local", in: repo)
        try link("snapshots/rev/a", in: repo, to: "b")
        try link("snapshots/rev/b", in: repo, to: "a")
        try link("snapshots/rev/config.json", in: repo, to: outside.path)
        try link("snapshots/rev/weight", in: repo, to: "../../../foreign/weights.gguf")
        try link("snapshots/rev/dangling", in: repo, to: "../../blobs/missing")
        let ledger = inspect()
        XCTAssertEqual(ledger.totalPhysicalBytes, try allocated(local))
        XCTAssertEqual(ledger.cacheReview?.orphanedHubBlobs, [])
        XCTAssertTrue(ledger.entries.first?.isLocked == true)
        XCTAssertFalse(ledger.issues.isEmpty)
    }

    func testResidentProcessAndBuiltInShieldsGroupWhisperWithoutMatchingUnrelatedNames() throws {
        let model = "models--org--model-1.5-8bit"
        let path = hub.appendingPathComponent(model)
        try file("\(model)/blobs/data", in: hub)
        try file("models--org--whisper-large-v3-turbo/blobs/data", in: hub)
        try file("models--org--model-1.5-8bit-extra/blobs/data", in: hub)
        try file("Library/Application Support/orca/speech-models/whisper/model.bin", in: home)
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "ProgramArguments": ["server", "--model", "org/whisper-large-v3-turbo"]
        ], format: .binary, options: 0)
        try file("Library/LaunchAgents/speech.plist", in: home, data: plist)
        let ledger = inspect(commands: ["server --model-path=\"\(path.path)\""])
        XCTAssertEqual(ledger.entries.filter { $0.shield == .inUse }.count, 3)
        XCTAssertEqual(ledger.entries.filter { !$0.isLocked }.map(\.displayName), ["org/model-1.5-8bit-extra"])
        XCTAssertEqual(ledger.cacheReview?.duplicateFamilies.map(\.key), ["whisper"])
        XCTAssertEqual(ledger.cacheReview?.duplicateFamilies.first?.locations.count, 2)
        XCTAssertEqual(ledger.cacheReview?.protectedBytes,
                       ledger.entries.filter(\.isLocked).reduce(0) { $0 + $1.exclusiveBytes })
        XCTAssertEqual(ledger.cacheReview?.orphanedHubBlobs.count, 1)
    }

    func testShellLaunchAgentAndFilteredCommandsProtectReferences() throws {
        try file("models--org--speech/blobs/data", in: hub)
        try file("models--org--text/blobs/data", in: hub)
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "ProgramArguments": ["/bin/zsh", "-lc", "exec mlx_lm.server --hf-repo 'org/speech'"]
        ], format: .binary, options: 0)
        try file("Library/LaunchAgents/service.plist", in: home, data: plist)
        let commands = ["/bin/sh -c 'server --hf-repo org/text'", "unrelated task"]
            .filter(LocalModelReferences.mayReferenceModel)
        XCTAssertEqual(commands.count, 1)
        let resident = inspect()
        XCTAssertEqual(resident.entries.filter { $0.shield == .inUse }.map(\.displayName), ["org/speech"])
        let active = inspect(commands: commands)
        XCTAssertEqual(active.entries.filter { $0.shield == .inUse }.count, 2)
    }

    func testLiveCommandFilterIsCaseInsensitive() {
        for line in ["client --MODEL item", "tool -M here", "tool -M=here", "tool --HF-repo here",
                     "tool item.GGUF", "tool item.SAFETENSORS", "MLX_lm.server", "Ollama RUN x", "vLLM serve x"] {
            XCTAssertTrue(LocalModelReferences.mayReferenceModel(line), line)
        }
        XCTAssertFalse(LocalModelReferences.mayReferenceModel("editor README.md"))
    }

    func testSharedInUsePhysicalBytesAndPlistPathWithSpaces() throws {
        let first = hub.appendingPathComponent("models--org--a b")
        let second = hub.appendingPathComponent("models--org--other")
        let blob = try file("blobs/data", in: first)
        try fm.createDirectory(at: second.appendingPathComponent("blobs"), withIntermediateDirectories: true)
        try fm.linkItem(at: blob, to: second.appendingPathComponent("blobs/data"))
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "ProgramArguments": ["runtime", "--model-path", first.path]
        ], format: .xml, options: 0)
        try file("Library/LaunchAgents/runtime.plist", in: home, data: data)
        let ledger = inspect(commands: ["runtime --model=org/other"])
        XCTAssertEqual(ledger.entries.filter(\.isLocked).count, 2)
        XCTAssertEqual(ledger.totalPhysicalBytes, try allocated(blob))
        XCTAssertEqual(ledger.cacheReview?.protectedBytes, ledger.totalPhysicalBytes)
    }

    func testRetiredKVRequiresOldUnassociatedHashAndSafeContents() throws {
        let base = home.appendingPathComponent(".mlx-serve/kv-cache")
        for name in ["abcdef01", "abcdef02", "abcdef03", "abcdef04", "unrelated"] {
            try file("\(name)/segment.bin", in: base)
        }
        try fm.setAttributes([.modificationDate: later], ofItemAtPath: base.appendingPathComponent("abcdef02/segment.bin").path)
        try link("abcdef03/external", in: base, to: home.path)
        let ledger = inspect(associated: ["abcdef04"])
        XCTAssertEqual(ledger.cacheReview?.retiredKVDirectories.map(\.displayLocation), ["kv-cache/abcdef01"])
        XCTAssertEqual(ledger.totalPhysicalBytes, try allocated(base.appendingPathComponent("abcdef01/segment.bin")))
    }

    func testOpenWeightAndKVFilesAreProtectedWithoutProcessFlags() throws {
        let blob = try file("models--test--voice/blobs/weights", in: hub)
        let base = home.appendingPathComponent("sandbox/kv-cache")
        let active = try file("aaaabbbb/segment", in: base)
        try file("aaaacccc/segment", in: base)
        let ledger = LocalModelStorageInspector().inspect(
            homeDirectory: home, configurationRoots: [], openFilePaths: [blob.path, active.path],
            kvCacheRoot: base, now: later
        )
        XCTAssertEqual(ledger.entries.first?.shield, .inUse)
        XCTAssertEqual(ledger.cacheReview?.orphanedHubBlobs, [])
        XCTAssertEqual(ledger.cacheReview?.retiredKVDirectories.map(\.displayLocation), ["kv-cache/aaaacccc"])
    }

    func testNumericKeepLatestByFamilyAndConfigurableCount() async throws {
        for name in ["chromium-1228", "chromium-1234", "chromium-1255", "webkit-99", "webkit-100",
                     "chromium-headless-shell-70", "chromium-current", "README"] {
            try file("\(name)/browser", in: browsers)
        }
        try link("chromium-8888", in: browsers, to: root.path)
        let one = await ToolchainCacheSlimmer(homeDirectory: home, openFileProbe: { [] }).scan(now: later)
        XCTAssertEqual(one.filter { $0.tier == .safeRebuildable }.map(\.revision), [1234, 1228, 99])
        XCTAssertEqual(one.filter { $0.disposition == .keepLatest }.map(\.revision), [1255, 70, 100])
        let two = await ToolchainCacheSlimmer(homeDirectory: home, keepLatest: 2, openFileProbe: { [] }).scan(now: later)
        XCTAssertEqual(two.filter { $0.tier == .safeRebuildable }.map(\.revision), [1228])
    }

    func testRecentActiveOrUnknownRevisionsAreNeverRecommended() async throws {
        let active = try file("chromium-1/browser", in: browsers)
        let recent = try file("chromium-2/browser", in: browsers)
        try file("chromium-3/browser", in: browsers)
        try file("chromium-3/SingletonLock", in: browsers)
        try file("chromium-4/browser", in: browsers)
        try fm.setAttributes([.modificationDate: later], ofItemAtPath: recent.path)
        let result = await ToolchainCacheSlimmer(homeDirectory: home, openFileProbe: { [active.path] }).scan(now: later)
        XCTAssertEqual(result.map(\.disposition), [.keepLatest, .active, .recent, .active])
        let failed = await ToolchainCacheSlimmer(homeDirectory: home, openFileProbe: { nil }).scan(now: later)
        XCTAssertFalse(failed.contains { $0.tier == .safeRebuildable })
    }

    func testPrescriptionsUseDistinctWorktreesAndDoNotModifyConfiguration() throws {
        let contents = Data("preserve\n".utf8)
        let files = try [".cargo/config.toml", "uv.toml", ".npmrc"].map { try file($0, in: home, data: contents) }
        let before = try files.map { try $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        var artifacts: [WorktreeArtifact] = []
        for index in 1...3 {
            let project = home.appendingPathComponent("repo.\(index)")
            artifacts += ["target", ".venv", "node_modules"].map {
                WorktreeArtifact(worktree: project, directory: project.appendingPathComponent($0), allocatedBytes: 1024)
            }
        }
        let cards = SpaceSavingAdvisor.prescriptions(for: artifacts)
        XCTAssertEqual(cards.map(\.tool), [.cargo, .uv, .pnpm])
        XCTAssertTrue(cards[0].snippet.contains("target-dir"))
        XCTAssertTrue(cards[0].snippet.contains("~/.cache/cargo-target"))
        XCTAssertEqual(cards[1].snippet, "link-mode = \"clone\"")
        XCTAssertEqual(cards[2].snippet, "package-import-method = clone-or-copy")
        XCTAssertTrue(cards.allSatisfy { $0.worktreeCount == 3 && $0.potentialAvoidedBytes == 2048 })
        XCTAssertTrue(SpaceSavingAdvisor.prescriptions(for: Array(artifacts.prefix(3))).isEmpty)
        XCTAssertEqual(SpaceSavingAdvisor.prescriptions(for: Array(artifacts.prefix(6))).map(\.tool), [.uv, .pnpm])
        XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, [contents, contents, contents])
        XCTAssertEqual(try files.map { try $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }, before)
    }

    func testStageTotalsAreDeterministicAndExcludeProtectedReviewAndOverlappingBytes() throws {
        let items = ["target", "dist"].map {
            WorktreeArtifact(worktree: root, directory: root.appendingPathComponent($0), allocatedBytes: 100)
        }
        let version = ToolchainRevision(directory: browsers.appendingPathComponent("chromium-10"), family: "chromium",
                                        revision: 10, allocatedBytes: 70, disposition: .recommended)
        let caches = [home.appendingPathComponent("cache"), version.directory].map {
            CleanupCandidate(name: "cache", url: $0, kind: .developer, allocatedBytes: 20,
                             modifiedAt: nil, isRecommended: true, detail: "")
        }
        let speech = try file("Library/Application Support/orca/speech-models/whisper.bin", in: home)
        let models = inspect()
        let stage = StorageSlimmingReport(regularCaches: caches, artifacts: items, models: models, revisions: [version]).stage
        let protected = try allocated(speech)
        try fm.removeItem(at: speech)
        let second = StorageSlimmingReport(regularCaches: caches, artifacts: items.reversed(), models: models, revisions: [version]).stage
        XCTAssertEqual(stage, second)
        XCTAssertEqual(stage.allocatedBytes, 290 + protected)
        XCTAssertEqual(stage.reclaimableBytes, 190)
        XCTAssertEqual(stage.protectedBytes, protected)
        XCTAssertEqual(stage.layers.reduce(0) { $0 + $1.allocatedBytes }, stage.allocatedBytes)
        XCTAssertTrue(stage.layers.allSatisfy { $0.reclaimableBytes + $0.protectedBytes <= $0.allocatedBytes })
        XCTAssertEqual(stage.layers.first { $0.category == .localModels }?.destination, .localModels)
    }

    func testToolchainParentsAndDescendantsAreNotCountedAsRegularCaches() {
        let version = ToolchainRevision(directory: browsers.appendingPathComponent("chromium-10"), family: "chromium",
                                        revision: 10, allocatedBytes: 70, disposition: .recommended)
        let candidates = [browsers, browsers.deletingLastPathComponent(), version.directory,
                          version.directory.appendingPathComponent("bin"), browsers.appendingPathComponent("chromium-100")]
            .map { CleanupCandidate(name: "cache", url: $0, kind: .appCache, allocatedBytes: 20,
                                    modifiedAt: nil, isRecommended: true, detail: "") }
        let stage = StorageSlimmingReport(regularCaches: candidates, artifacts: [], models: .empty, revisions: [version]).stage
        XCTAssertEqual(stage.allocatedBytes, 90)
        XCTAssertEqual(stage.reclaimableBytes, 90)
    }

    func testApplicationCacheParentDoesNotSwallowDedicatedChildRules() async throws {
        let cacheRoot = home.appendingPathComponent("Library/Caches", isDirectory: true)
        try fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        try file("Homebrew/downloads/archive.tar", in: cacheRoot, data: Data(repeating: 7, count: 32_768))
        try file("OtherApp/old.cache", in: cacheRoot, data: Data(repeating: 8, count: 16_384))
        for path in [cacheRoot, cacheRoot.appendingPathComponent("Homebrew"), cacheRoot.appendingPathComponent("Homebrew/downloads"), cacheRoot.appendingPathComponent("OtherApp")] {
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-40 * 86_400)], ofItemAtPath: path.path)
        }
        let result = await CleanupScanner(homeDirectory: home).scanWithEvidence(includeApplicationCaches: true)
        let paths = Set(result.candidates.map { $0.url.standardizedFileURL.path })
        XCTAssertFalse(paths.contains(cacheRoot.path))
        XCTAssertFalse(paths.contains(cacheRoot.appendingPathComponent("Homebrew").path))
        XCTAssertTrue(paths.contains(cacheRoot.appendingPathComponent("Homebrew/downloads").path))
        XCTAssertTrue(paths.contains(cacheRoot.appendingPathComponent("OtherApp").path))
    }

    func testRegularCacheParentAndChildCandidatesKeepOnlySpecificDescendants() {
        let cacheRoot = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let homebrew = cacheRoot.appendingPathComponent("Homebrew", isDirectory: true)
        let downloads = homebrew.appendingPathComponent("downloads", isDirectory: true)
        let candidates = [cacheRoot, homebrew, downloads].map {
            CleanupCandidate(name: "cache", url: $0, kind: .appCache, allocatedBytes: 20,
                             modifiedAt: nil, isRecommended: true, detail: "")
        }
        let stage = StorageSlimmingReport(regularCaches: candidates, artifacts: [], models: .empty, revisions: []).stage
        XCTAssertEqual(stage.allocatedBytes, 20)
        XCTAssertEqual(stage.reclaimableBytes, 20)
    }

    private func tool(_ name: String, on server: ReadOnlyMCPServer) async throws -> [String: JSONValue] {
        let input = """
        {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\(name)","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}
        """
        let response = await server.response(to: Data(input.utf8))
        let envelope = try JSONDecoder().decode(JSONValue.self, from: XCTUnwrap(response))
        let result = try XCTUnwrap(envelope.objectValue?["result"]?.objectValue)
        XCTAssertEqual(result["isError"], .bool(false))
        XCTAssertFalse(String(describing: result).contains(home.path))
        return try XCTUnwrap(result["structuredContent"]?.objectValue)
    }

    func testCLIAndMCPRedactHomeAndShareLiveAdvisorStageWithoutHostScans() async throws {
        try await checkout(root, caches: ["target", "dist"])
        try file("chromium-9/browser", in: browsers)
        try file("chromium-10/browser", in: browsers)
        try file("models--org--whisper/blobs/aa/bb/data", in: hub)
        try file("Library/Application Support/orca/speech-models/whisper/model.bin", in: home)
        let old = Date().addingTimeInterval(-48 * 3600)
        for path in try fm.subpathsOfDirectory(atPath: home.path) {
            try fm.setAttributes([.modificationDate: old], ofItemAtPath: home.appendingPathComponent(path).path)
        }
        let missing = home.appendingPathComponent("absent")
        let report = await CleanNestCLIRunner.captureLiveAdvisor(homeDirectory: home, systemDataURL: missing,
                                                                runtimeDiscoveryProvider: { .empty },
                                                                hostScannerOverrides: .emptyHostScans)
        let runner = CleanNestCLIRunner(homeDirectory: home, advisorProvider: { _ in report },
                                        cleanupPreviewURL: missing, systemDataURL: missing)
        let cli = await runner.run(arguments: ["advisor", "--json"])
        XCTAssertEqual(cli.exitCode, 0)
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(cli.stdout.utf8))
        XCTAssertFalse(String(describing: json).contains(home.path))
        XCTAssertEqual(json.objectValue?["read_only"], .bool(true))
        let storage = try XCTUnwrap(json.objectValue?["storage_slimming"]?.objectValue)
        guard case .array(let artifacts) = storage["artifacts"] else { return XCTFail("Missing worktree evidence") }
        XCTAssertEqual(artifacts.count, 2)
        XCTAssertTrue(artifacts.allSatisfy { $0.objectValue?["path"]?.stringValue?.hasPrefix("~/") == true })
        XCTAssertEqual(storage["stage"]?.objectValue?["allocated_bytes"]?.numberValue,
                       Double(try XCTUnwrap(report.storageSlimming?.stage.allocatedBytes)))
        let server = ReadOnlyMCPServer(metricsDatabaseURL: missing, evidenceURL: missing, cleanupURL: missing,
                                       activityURL: missing, localModelLedgerURL: missing, systemDataURL: missing,
                                       incidentSnapshotsURL: missing, widgetSnapshotURL: missing, homeDirectory: home,
                                       localModelRuntimeProvider: { .empty }, liveAdvisorHostOverrides: .emptyHostScans)
        let mcp = try await tool("cleannest.space_advisor_report", on: server)
        XCTAssertEqual(mcp["read_only"], .bool(true))
        XCTAssertEqual(mcp["storage_slimming"], .object(storage))
        let models = try await tool("cleannest.local_models", on: server)
        XCTAssertEqual(models["cache_review"], storage["cache_review"])
        XCTAssertEqual(models["read_only"], .bool(true))
        XCTAssertEqual(ReadOnlyMCPServer.toolDescriptors.count, 17)
        XCTAssertTrue(ReadOnlyMCPServer.toolDescriptors.allSatisfy(\.isReadOnly))
    }
}

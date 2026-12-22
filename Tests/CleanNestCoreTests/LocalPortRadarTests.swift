import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class LocalPortRadarTests: XCTestCase {
    // MARK: - Binding Scope & LAN Exposure Classification

    func testBindingScopeClassifiesIPv4IPv6AndMappedAddressesAccurately() throws {
        let loopbackAddresses = [
            "127.0.0.1",
            "127.0.0.2",
            "127.255.255.254",
            "::1",
            "[::1]",
            "0:0:0:0:0:0:0:1",
            "::ffff:127.0.0.1",
            "::ffff:7f00:1",
            "localhost",
            "LOCALHOST"
        ]
        for address in loopbackAddresses {
            let scope = LocalPortBindingScope.classify(address: address)
            XCTAssertEqual(scope, .loopback, "Expected loopback for \(address)")
            XCTAssertTrue(scope.isLoopback)
            XCTAssertFalse(scope.isExposedToLAN)
            XCTAssertEqual(scope.exposure, .localOnly)
        }

        let wildcardAddresses = [
            "0.0.0.0",
            "::",
            "[::]",
            "0:0:0:0:0:0:0:0",
            "*",
            "::ffff:0.0.0.0",
            ""
        ]
        for address in wildcardAddresses {
            let scope = LocalPortBindingScope.classify(address: address)
            XCTAssertEqual(scope, .allInterfaces, "Expected allInterfaces for \(address)")
            XCTAssertFalse(scope.isLoopback)
            XCTAssertTrue(scope.isExposedToLAN)
            XCTAssertEqual(scope.exposure, .localNetwork)
        }

        let specificAddresses = [
            "192.168.1.42",
            "10.0.0.8",
            "fe80::1%en0",
            "fd12:3456:789a::1",
            "::ffff:192.168.1.42"
        ]
        for address in specificAddresses {
            let scope = LocalPortBindingScope.classify(address: address)
            XCTAssertEqual(scope, .specificInterface(address), "Expected specificInterface for \(address)")
            XCTAssertFalse(scope.isLoopback)
            XCTAssertTrue(scope.isExposedToLAN)
            XCTAssertEqual(scope.exposure, .localNetwork)
        }

        // Codable round-trip across all enum cases
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for scope in [
            LocalPortBindingScope.loopback,
            .allInterfaces,
            .specificInterface("192.168.1.42")
        ] {
            let encoded = try encoder.encode(scope)
            let decoded = try decoder.decode(LocalPortBindingScope.self, from: encoded)
            XCTAssertEqual(decoded, scope)
        }
    }

    func testCommonDevPortsAndLoopbackURLGuard() {
        let expectedDevPorts = [3_000, 3_001, 4_321, 5_173, 5_174, 8_000, 8_080, 8_888, 11_434, 1_234]
        for port in expectedDevPorts {
            let entry = ListeningPortEntry(
                port: port,
                bindAddress: "127.0.0.1",
                addressFamily: .ipv4,
                pid: 42,
                processName: "node"
            )
            XCTAssertTrue(entry.isCommonDevPort, "Expected \(port) to be highlighted as common dev port")
            XCTAssertNotNil(entry.serviceHint)
            XCTAssertFalse(entry.isExposedToLAN)
            XCTAssertEqual(entry.loopbackAddress, "127.0.0.1:\(port)")
            XCTAssertEqual(entry.loopbackURLString, "http://127.0.0.1:\(port)")
        }

        let ipv6Loopback = ListeningPortEntry(
            port: 5_173,
            bindAddress: "::1",
            addressFamily: .ipv6,
            pid: 43,
            processName: "vite"
        )
        XCTAssertEqual(ipv6Loopback.displayAddress, "[::1]:5173")
        XCTAssertEqual(ipv6Loopback.loopbackAddress, "[::1]:5173")
        XCTAssertEqual(ipv6Loopback.loopbackURLString, "http://[::1]:5173")
        XCTAssertFalse(ipv6Loopback.isExposedToLAN)

        let lanWildcard = ListeningPortEntry(
            port: 8_000,
            bindAddress: "0.0.0.0",
            addressFamily: .ipv4,
            pid: 44,
            processName: "python3"
        )
        XCTAssertTrue(lanWildcard.isExposedToLAN)
        XCTAssertEqual(lanWildcard.exposure, .localNetwork)
        XCTAssertNil(lanWildcard.loopbackAddress, "LAN-exposed listeners must not expose copyable loopback address")
        XCTAssertNil(lanWildcard.loopbackURLString)

        let customPort = ListeningPortEntry(
            port: 54_321,
            bindAddress: "192.168.1.9",
            addressFamily: .ipv4,
            pid: 45,
            processName: "customd"
        )
        XCTAssertFalse(customPort.isCommonDevPort)
        XCTAssertNil(customPort.serviceHint)
        XCTAssertTrue(customPort.isExposedToLAN)
        XCTAssertNil(customPort.loopbackURLString)
    }

    // MARK: - Git Repository & Worktree Attribution Fixtures

    func testPrimaryGitRepositoryAttributionReadsBranchAndDetachedHead() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let repoRoot = root.appendingPathComponent("CleanNest", isDirectory: true)
        let dotGit = repoRoot.appendingPathComponent(".git", isDirectory: true)
        let nestedCwd = repoRoot
            .appendingPathComponent("Sources", isDirectory: true)
            .appendingPathComponent("CleanNestCore", isDirectory: true)
        try FileManager.default.createDirectory(at: dotGit, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: nestedCwd, withIntermediateDirectories: true)

        let headFile = dotGit.appendingPathComponent("HEAD")
        try "ref: refs/heads/agent/0.13.0-runtime-control-plane\n".write(
            to: headFile,
            atomically: true,
            encoding: .utf8
        )

        let resolver = GitWorktreeResolver(homeDirectory: root)
        let primary = try XCTUnwrap(resolver.resolve(workingDirectory: nestedCwd.path))
        XCTAssertEqual(primary.repoName, "CleanNest")
        XCTAssertEqual(primary.branchName, "agent/0.13.0-runtime-control-plane")
        XCTAssertFalse(primary.isDetachedHead)
        XCTAssertEqual(primary.rootPath, repoRoot.path)
        XCTAssertEqual(primary.redactedRootPath, "~/CleanNest")
        XCTAssertFalse(primary.isWorktree)
        XCTAssertNil(primary.worktreeName)
        XCTAssertNil(primary.agentHint)

        // Switch HEAD to a detached commit SHA
        try "C7265FB2CC9198FC9AC3C3864B99DA8D2D467BA1\n".write(
            to: headFile,
            atomically: true,
            encoding: .utf8
        )
        let detached = try XCTUnwrap(resolver.resolve(workingDirectory: nestedCwd.path))
        XCTAssertEqual(detached.branchName, "c7265fb")
        XCTAssertTrue(detached.isDetachedHead)
        XCTAssertEqual(detached.displayBranchLabel, "detached@c7265fb")
    }

    func testGitWorktreeAttributionWithAbsoluteRelativeBareAndAgentHints() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        // Main repository with two linked worktree admin directories
        let mainRepo = root.appendingPathComponent("CleanNest", isDirectory: true)
        let mainDotGit = mainRepo.appendingPathComponent(".git", isDirectory: true)
        let wtAdmin1 = mainDotGit
            .appendingPathComponent("worktrees", isDirectory: true)
            .appendingPathComponent("CleanNest-0.13.0", isDirectory: true)
        let wtAdmin2 = mainDotGit
            .appendingPathComponent("worktrees", isDirectory: true)
            .appendingPathComponent("codex-port-radar", isDirectory: true)
        try FileManager.default.createDirectory(at: wtAdmin1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: wtAdmin2, withIntermediateDirectories: true)

        try "ref: refs/heads/main\n".write(
            to: mainDotGit.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )
        try "ref: refs/heads/agent/0.13.0-runtime-control-plane\n".write(
            to: wtAdmin1.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )
        try "ref: refs/heads/feat/port-radar\n".write(
            to: wtAdmin2.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )

        // Worktree 1: absolute gitdir under `.worktrees/`
        let worktree1Root = root
            .appendingPathComponent(".worktrees", isDirectory: true)
            .appendingPathComponent("CleanNest-0.13.0", isDirectory: true)
        let worktree1Subdir = worktree1Root.appendingPathComponent("Sources/CleanNestCore", isDirectory: true)
        try FileManager.default.createDirectory(at: worktree1Subdir, withIntermediateDirectories: true)
        try "gitdir: \(wtAdmin1.path)\n".write(
            to: worktree1Root.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )

        // Worktree 2: relative gitdir under `.codex/.worktrees/` (specific agent beats generic `.worktrees`)
        let worktree2Root = root
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent(".worktrees", isDirectory: true)
            .appendingPathComponent("codex-port-radar", isDirectory: true)
        try FileManager.default.createDirectory(at: worktree2Root, withIntermediateDirectories: true)
        try "gitdir: ../../../CleanNest/.git/worktrees/codex-port-radar\r\n".write(
            to: worktree2Root.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )

        let resolver = GitWorktreeResolver(homeDirectory: root)

        let attr1 = try XCTUnwrap(resolver.resolve(workingDirectory: worktree1Subdir.path))
        XCTAssertEqual(attr1.repoName, "CleanNest")
        XCTAssertEqual(attr1.branchName, "agent/0.13.0-runtime-control-plane")
        XCTAssertEqual(attr1.rootPath, worktree1Root.path)
        XCTAssertEqual(attr1.redactedRootPath, "~/.worktrees/CleanNest-0.13.0")
        XCTAssertTrue(attr1.isWorktree)
        XCTAssertEqual(attr1.worktreeName, "CleanNest-0.13.0")
        XCTAssertEqual(attr1.primaryRepoPath, mainRepo.path)
        XCTAssertEqual(attr1.agentHint, "Worktrees")

        let attr2 = try XCTUnwrap(resolver.resolve(workingDirectory: worktree2Root.path))
        XCTAssertEqual(attr2.repoName, "CleanNest")
        XCTAssertEqual(attr2.branchName, "feat/port-radar")
        XCTAssertTrue(attr2.isWorktree)
        XCTAssertEqual(attr2.worktreeName, "codex-port-radar")
        XCTAssertEqual(attr2.agentHint, "Codex")

        // Verify all documented Agent workspace hint markers
        XCTAssertEqual(GitWorktreeResolver.detectAgentHint(forPaths: ["/Users/dev/.claude/worktrees/fix"]), "Claude Code")
        XCTAssertEqual(GitWorktreeResolver.detectAgentHint(forPaths: ["/Users/dev/.t3/worktrees/run-1"]), "T3 Code")
        XCTAssertEqual(GitWorktreeResolver.detectAgentHint(forPaths: ["/Users/dev/.cursor/worktrees/ui"]), "Cursor")
        XCTAssertEqual(GitWorktreeResolver.detectAgentHint(forPaths: ["/Users/dev/Code/.worktrees/w1"]), "Worktrees")
        XCTAssertNil(GitWorktreeResolver.detectAgentHint(forPaths: ["/Users/dev/Code/MyApp"]))

        // Bare repo worktree (`MyService.git/worktrees/hotfix-1`)
        let bareAdmin = root
            .appendingPathComponent("MyService.git", isDirectory: true)
            .appendingPathComponent("worktrees", isDirectory: true)
            .appendingPathComponent("hotfix-1", isDirectory: true)
        try FileManager.default.createDirectory(at: bareAdmin, withIntermediateDirectories: true)
        try "ref: refs/heads/hotfix/1\n".write(
            to: bareAdmin.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )
        let bareWorktree = root.appendingPathComponent("hotfix-checkout", isDirectory: true)
        try FileManager.default.createDirectory(at: bareWorktree, withIntermediateDirectories: true)
        try "gitdir: \(bareAdmin.path)\n".write(
            to: bareWorktree.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )
        let bareAttr = try XCTUnwrap(resolver.resolve(workingDirectory: bareWorktree.path))
        XCTAssertEqual(bareAttr.repoName, "MyService")
        XCTAssertEqual(bareAttr.worktreeName, "hotfix-1")
        XCTAssertEqual(bareAttr.branchName, "hotfix/1")
        XCTAssertTrue(bareAttr.isWorktree)
    }

    func testGitWorktreeResolverEnforcesParentDepthLimitAndRejectsSymlinks() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let repoRoot = root.appendingPathComponent("DeepRepo", isDirectory: true)
        let dotGit = repoRoot.appendingPathComponent(".git", isDirectory: true)
        try FileManager.default.createDirectory(at: dotGit, withIntermediateDirectories: true)
        try "ref: refs/heads/main\n".write(
            to: dotGit.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )

        var depth8 = repoRoot
        for level in 1...8 {
            depth8 = depth8.appendingPathComponent("d\(level)", isDirectory: true)
        }
        let depth9 = depth8.appendingPathComponent("d9", isDirectory: true)
        try FileManager.default.createDirectory(at: depth9, withIntermediateDirectories: true)

        let resolver = GitWorktreeResolver(maxParentLevels: 8, homeDirectory: root)
        XCTAssertEqual(resolver.resolve(workingDirectory: depth8.path)?.repoName, "DeepRepo")
        XCTAssertNil(resolver.resolve(workingDirectory: depth9.path), "Must not traverse beyond 8 parent levels")
        XCTAssertNil(resolver.resolve(workingDirectory: "/"))
        XCTAssertNil(resolver.resolve(workingDirectory: "relative/path"))

        // Symlinked cwd pointing into a real git repo must be rejected (fail-closed)
        let symlinkCwd = root.appendingPathComponent("symlink-cwd")
        try FileManager.default.createSymbolicLink(at: symlinkCwd, withDestinationURL: repoRoot)
        XCTAssertNil(resolver.resolve(workingDirectory: symlinkCwd.path))

        // Symlinked `.git` must be rejected (fail-closed)
        let fakeRepo = root.appendingPathComponent("SymlinkDotGitRepo", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeRepo, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: fakeRepo.appendingPathComponent(".git"),
            withDestinationURL: dotGit
        )
        XCTAssertNil(resolver.resolve(workingDirectory: fakeRepo.path))

        // Symlinked `.git/HEAD` must not be followed
        let symlinkHeadRepo = root.appendingPathComponent("SymlinkHeadRepo", isDirectory: true)
        let symlinkHeadDotGit = symlinkHeadRepo.appendingPathComponent(".git", isDirectory: true)
        try FileManager.default.createDirectory(at: symlinkHeadDotGit, withIntermediateDirectories: true)
        let externalFile = root.appendingPathComponent("secret-head.txt")
        try "ref: refs/heads/leaked\n".write(to: externalFile, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: symlinkHeadDotGit.appendingPathComponent("HEAD"),
            withDestinationURL: externalFile
        )
        let symlinkHeadAttr = try XCTUnwrap(resolver.resolve(workingDirectory: symlinkHeadRepo.path))
        XCTAssertNil(symlinkHeadAttr.branchName, "Must refuse symlinked .git/HEAD via O_NOFOLLOW")
    }

    // MARK: - Conflict Grouping, Filtering & Redaction

    func testConflictGroupingDistinguishesSingleProcessDualStackFromMultiProcessConflicts() {
        let wtA = GitCheckoutAttribution(
            repoName: "CleanNest",
            branchName: "feat/a",
            rootPath: "/Users/alice/.worktrees/wt-a",
            redactedRootPath: "~/.worktrees/wt-a",
            isWorktree: true,
            worktreeName: "wt-a",
            agentHint: "Worktrees"
        )
        let wtB = GitCheckoutAttribution(
            repoName: "CleanNest",
            branchName: "feat/b",
            rootPath: "/Users/alice/.worktrees/wt-b",
            redactedRootPath: "~/.worktrees/wt-b",
            isWorktree: true,
            worktreeName: "wt-b",
            agentHint: "Worktrees"
        )

        // Same PID listening on IPv4 + IPv6 on port 5173 is normal dual-stack, NOT a conflict.
        let singlePIDv4 = ListeningPortEntry(
            port: 5_173,
            bindAddress: "127.0.0.1",
            addressFamily: .ipv4,
            pid: 100,
            processName: "vite",
            gitAttribution: wtA
        )
        let singlePIDv6 = ListeningPortEntry(
            port: 5_173,
            bindAddress: "::1",
            addressFamily: .ipv6,
            pid: 100,
            processName: "vite",
            gitAttribution: wtA
        )

        // Two distinct PIDs on port 3000 across two worktrees with mixed exposure IS a conflict.
        let conflictPID1 = ListeningPortEntry(
            port: 3_000,
            bindAddress: "127.0.0.1",
            addressFamily: .ipv4,
            pid: 201,
            processName: "node",
            gitAttribution: wtA
        )
        let conflictPID2 = ListeningPortEntry(
            port: 3_000,
            bindAddress: "::",
            addressFamily: .dualStack,
            pid: 202,
            processName: "node",
            gitAttribution: wtB
        )

        let snapshot = LocalPortRadarScanner.buildSnapshot(
            from: [singlePIDv4, singlePIDv6, conflictPID1, conflictPID2],
            inspectedProcessCount: 120
        )

        XCTAssertEqual(snapshot.conflictGroups.count, 1)
        let conflict = snapshot.conflictGroups[0]
        XCTAssertEqual(conflict.port, 3_000)
        XCTAssertEqual(conflict.distinctProcessIDs, [201, 202])
        XCTAssertTrue(conflict.involvesMultipleWorktrees)
        XCTAssertTrue(conflict.hasMixedExposure)
        XCTAssertTrue(conflict.isCommonDevPort)

        XCTAssertEqual(snapshot.filteredEntries(by: .all).count, 4)
        XCTAssertEqual(snapshot.filteredEntries(by: .commonDevPorts).count, 4)
        XCTAssertEqual(snapshot.filteredEntries(by: .gitWorktrees).count, 4)
        XCTAssertEqual(snapshot.filteredEntries(by: .lanExposed).count, 1)
        XCTAssertEqual(snapshot.filteredEntries(by: .all, port: 5_173).count, 2)
    }

    func testPathRedactionAndExternalExportStripHomeDirectorySafely() throws {
        let fakeHome = URL(fileURLWithPath: "/Users/alice", isDirectory: true)
        XCTAssertEqual(
            LocalPortPathRedactor.redact("/Users/alice/Projects/App", homeDirectory: fakeHome),
            "~/Projects/App"
        )
        XCTAssertEqual(
            LocalPortPathRedactor.redact("/Users/alice", homeDirectory: fakeHome),
            "~"
        )
        // Must not corrupt sibling usernames sharing a prefix
        let siblingPath = fakeHome.path + "2/Projects/App"
        XCTAssertEqual(
            LocalPortPathRedactor.redact(siblingPath, homeDirectory: fakeHome),
            siblingPath
        )

        let entry = ListeningPortEntry(
            port: 3_000,
            bindAddress: "127.0.0.1",
            addressFamily: .ipv4,
            pid: 555,
            processName: "node",
            executablePath: "/Users/alice/.nvm/versions/node/v22/bin/node",
            workingDirectory: "/Users/alice/.t3/worktrees/demo",
            gitAttribution: GitCheckoutAttribution(
                repoName: "demo",
                branchName: "main",
                rootPath: "/Users/alice/.t3/worktrees/demo",
                redactedRootPath: "~/.t3/worktrees/demo",
                isWorktree: true,
                worktreeName: "demo",
                primaryRepoPath: "/Users/alice/Code/demo",
                agentHint: "T3 Code"
            ),
            homeDirectory: fakeHome
        )
        let snapshot = LocalPortRadarScanner.buildSnapshot(from: [entry], inspectedProcessCount: 1)
        let exported = snapshot.redactedForExternalExport(homeDirectory: fakeHome)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        let data = try encoder.encode(exported)
        let jsonString = try XCTUnwrap(String(data: data, encoding: .utf8))

        XCTAssertFalse(jsonString.contains("/Users/alice"), "External export JSON must never leak raw home directory")
        XCTAssertTrue(jsonString.contains("~/.t3/worktrees/demo"))
        XCTAssertTrue(jsonString.contains("~/Code/demo"))

        let decoded = try JSONDecoder().decode(LocalPortRadarSnapshot.self, from: data)
        XCTAssertEqual(decoded, exported)
        XCTAssertEqual(decoded.entries.first?.workingDirectory, "~/.t3/worktrees/demo")
        XCTAssertEqual(decoded.entries.first?.redactedWorkingDirectory, "~/.t3/worktrees/demo")
        XCTAssertEqual(decoded.entries.first?.executablePath, "~/.nvm/versions/node/v22/bin/node")
        XCTAssertEqual(decoded.entries.first?.gitAttribution?.rootPath, "~/.t3/worktrees/demo")
        XCTAssertEqual(decoded.entries.first?.gitAttribution?.primaryRepoPath, "~/Code/demo")
    }

    func testSubmoduleAndCommondirFallbackFixtures() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        // 1. Submodule `.git` regular file pointing to `.git/modules/<name>` -> NOT a worktree
        let superRepo = root.appendingPathComponent("SuperRepo", isDirectory: true)
        let moduleAdmin = superRepo
            .appendingPathComponent(".git", isDirectory: true)
            .appendingPathComponent("modules", isDirectory: true)
            .appendingPathComponent("vendor-sdk", isDirectory: true)
        let submoduleCheckout = superRepo.appendingPathComponent("vendor/sdk", isDirectory: true)
        try FileManager.default.createDirectory(at: moduleAdmin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: submoduleCheckout, withIntermediateDirectories: true)
        try "ref: refs/heads/release/v2\n".write(
            to: moduleAdmin.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )
        try "gitdir: ../../.git/modules/vendor-sdk\n".write(
            to: submoduleCheckout.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )

        let resolver = GitWorktreeResolver(homeDirectory: root)
        let submoduleAttr = try XCTUnwrap(resolver.resolve(workingDirectory: submoduleCheckout.path))
        XCTAssertFalse(submoduleAttr.isWorktree)
        XCTAssertNil(submoduleAttr.worktreeName)
        XCTAssertEqual(submoduleAttr.repoName, "sdk")
        XCTAssertEqual(submoduleAttr.branchName, "release/v2")

        // 2. Custom worktree directory discovered via `<gitdir>/commondir` fallback
        let customRepo = root.appendingPathComponent("CustomRepo", isDirectory: true)
        let customCommon = customRepo.appendingPathComponent(".git", isDirectory: true)
        let customAdmin = customCommon.appendingPathComponent("custom-wt-admin/worker-7", isDirectory: true)
        let customCheckout = root.appendingPathComponent(".claude/worker-7", isDirectory: true)
        try FileManager.default.createDirectory(at: customAdmin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: customCheckout, withIntermediateDirectories: true)
        try "ref: refs/heads/claude/fix-ports\n".write(
            to: customAdmin.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )
        try "../..\n".write(
            to: customAdmin.appendingPathComponent("commondir"),
            atomically: true,
            encoding: .utf8
        )
        try "gitdir: \(customAdmin.path)\n".write(
            to: customCheckout.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )

        let commondirAttr = try XCTUnwrap(resolver.resolve(workingDirectory: customCheckout.path))
        XCTAssertTrue(commondirAttr.isWorktree)
        XCTAssertEqual(commondirAttr.repoName, "CustomRepo")
        XCTAssertEqual(commondirAttr.worktreeName, "worker-7")
        XCTAssertEqual(commondirAttr.branchName, "claude/fix-ports")
        XCTAssertEqual(commondirAttr.agentHint, "Claude Code")
    }

    // MARK: - Live Native Darwin POSIX Listening Socket Discovery

    func testLiveScannerDiscoversSelfBoundIPv4AndIPv6LoopbackSocketsNatively() async throws {
        let (ipv4FD, ipv4Port) = try bindLoopbackIPv4Listener()
        defer { Darwin.close(ipv4FD) }

        let (ipv6FD, ipv6Port) = try bindLoopbackIPv6Listener()
        defer { Darwin.close(ipv6FD) }

        let selfPID = getpid()
        let scanner = LocalPortRadarScanner()
        let snapshot = await scanner.scanAsync(currentUserOnly: true)

        XCTAssertGreaterThan(snapshot.inspectedProcessCount, 0)

        let foundV4 = try XCTUnwrap(
            snapshot.entries.first(where: { $0.pid == selfPID && $0.port == ipv4Port }),
            "Native Darwin scanner must detect our live IPv4 loopback listening socket on port \(ipv4Port)"
        )
        XCTAssertEqual(foundV4.bindAddress, "127.0.0.1")
        XCTAssertEqual(foundV4.addressFamily, .ipv4)
        XCTAssertEqual(foundV4.bindingScope, .loopback)
        XCTAssertFalse(foundV4.isExposedToLAN)
        XCTAssertEqual(foundV4.exposure, .localOnly)
        XCTAssertEqual(foundV4.loopbackURLString, "http://127.0.0.1:\(ipv4Port)")
        XCTAssertFalse(foundV4.processName.isEmpty)
        XCTAssertEqual(foundV4.ownerUserID, UInt32(getuid()))

        let expectedCwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .resolvingSymlinksInPath()
            .standardizedFileURL.path
        let observedCwd = try XCTUnwrap(foundV4.workingDirectory)
        let resolvedObservedCwd = URL(fileURLWithPath: observedCwd)
            .resolvingSymlinksInPath()
            .standardizedFileURL.path
        XCTAssertEqual(resolvedObservedCwd, expectedCwd)

        let foundV6 = try XCTUnwrap(
            snapshot.entries.first(where: { $0.pid == selfPID && $0.port == ipv6Port }),
            "Native Darwin scanner must detect our live IPv6 loopback listening socket on port \(ipv6Port)"
        )
        XCTAssertEqual(foundV6.bindAddress, "::1")
        XCTAssertEqual(foundV6.addressFamily, .ipv6)
        XCTAssertEqual(foundV6.bindingScope, .loopback)
        XCTAssertFalse(foundV6.isExposedToLAN)
        XCTAssertEqual(foundV6.exposure, .localOnly)
        XCTAssertEqual(foundV6.loopbackURLString, "http://[::1]:\(ipv6Port)")
    }

    func testClosedSocketDisappearsOnSubsequentNativeScan() throws {
        let (fd, port) = try bindLoopbackIPv4Listener()
        let selfPID = getpid()
        let scanner = LocalPortRadarScanner()

        let active = scanner.scan(currentUserOnly: true)
        XCTAssertTrue(active.entries.contains(where: { $0.pid == selfPID && $0.port == port }))

        Darwin.close(fd)

        let afterClose = scanner.scan(currentUserOnly: true)
        XCTAssertFalse(afterClose.entries.contains(where: { $0.pid == selfPID && $0.port == port }))
    }

    // MARK: - Helpers

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestPortRadarTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func bindLoopbackIPv4Listener() throws -> (fd: Int32, port: Int) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0, "socket(AF_INET) failed with errno \(errno)")
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }

        var reuse: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)

        let bindResult = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        guard Darwin.listen(fd, 4) == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        var boundAddr = sockaddr_in()
        var boundLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &boundLength)
            }
        }
        guard nameResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        let assignedPort = Int(UInt16(bigEndian: boundAddr.sin_port))
        XCTAssertGreaterThan(assignedPort, 0)
        return (fd, assignedPort)
    }

    private func bindLoopbackIPv6Listener() throws -> (fd: Int32, port: Int) {
        let fd = Darwin.socket(AF_INET6, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0, "socket(AF_INET6) failed with errno \(errno)")
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }

        var reuse: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var v6Only: Int32 = 1
        _ = setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &v6Only, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = 0
        addr.sin6_addr = in6addr_loopback

        let bindResult = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        guard Darwin.listen(fd, 4) == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        var boundAddr = sockaddr_in6()
        var boundLength = socklen_t(MemoryLayout<sockaddr_in6>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &boundLength)
            }
        }
        guard nameResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        let assignedPort = Int(UInt16(bigEndian: boundAddr.sin6_port))
        XCTAssertGreaterThan(assignedPort, 0)
        return (fd, assignedPort)
    }
}

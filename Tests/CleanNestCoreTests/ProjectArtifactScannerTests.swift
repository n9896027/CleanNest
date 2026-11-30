import Foundation
import XCTest
@testable import CleanNestCore

final class ProjectArtifactScannerTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs = []
        super.tearDown()
    }

    func testManifestPairingAcrossAllEcosystemsAndUnanchoredRejection() async throws {
        let sandbox = try makeTempDir("CleanNest-ProjectArtifacts")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-35 * 86_400)

        // 1. Node project with node_modules, .next, dist
        try createProject(
            at: workspace.appendingPathComponent("node-app"),
            manifest: "package.json",
            artifacts: ["node_modules", ".next", "dist"],
            sourceFiles: ["src/index.ts"],
            modifiedAt: staleDate
        )
        // 2. Rust project with target
        try createProject(
            at: workspace.appendingPathComponent("rust-cli"),
            manifest: "Cargo.toml",
            artifacts: ["target"],
            sourceFiles: ["src/main.rs"],
            modifiedAt: staleDate
        )
        // 3. Swift package with .build
        try createProject(
            at: workspace.appendingPathComponent("swift-lib"),
            manifest: "Package.swift",
            artifacts: [".build"],
            sourceFiles: ["Sources/Lib.swift"],
            modifiedAt: staleDate
        )
        // 4. Python project with .venv and __pycache__
        try createProject(
            at: workspace.appendingPathComponent("py-service"),
            manifest: "pyproject.toml",
            artifacts: [".venv", "__pycache__"],
            sourceFiles: ["app.py"],
            modifiedAt: staleDate
        )
        // 5. Gradle project with build and .gradle (build.gradle.kts)
        try createProject(
            at: workspace.appendingPathComponent("android-app"),
            manifest: "build.gradle.kts",
            artifacts: ["build", ".gradle"],
            sourceFiles: ["src/Main.kt"],
            modifiedAt: staleDate
        )
        // 6. Unanchored directories (NO sibling manifest) must NEVER match
        let unanchored = workspace.appendingPathComponent("random-folder", isDirectory: true)
        for name in ["node_modules", "target", "build", "dist", "src"] {
            let dir = unanchored.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("junk.bin")
            try Data(repeating: 0x11, count: 4_096).write(to: file)
            try setMtime(staleDate, on: file)
            try setMtime(staleDate, on: dir)
        }

        let cleanProbe = AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
        let scanner = ProjectArtifactScanner(
            homeDirectory: home,
            workspaceRoots: [workspace],
            configuration: ProjectArtifactScanConfiguration(minimumInactiveDays: 14),
            openFileProbe: { cleanProbe },
            gitStatusProbe: { _ in .notGitRepository }
        )
        let result = await scanner.scanWithEvidence(now: now)

        let matchedRelPaths = Set(
            result.candidates.map {
                $0.url.standardizedFileURL.path.replacingOccurrences(of: workspace.standardizedFileURL.path + "/", with: "")
            }
        )
        XCTAssertEqual(
            matchedRelPaths,
            [
                "node-app/node_modules",
                "node-app/.next",
                "node-app/dist",
                "rust-cli/target",
                "swift-lib/.build",
                "py-service/.venv",
                "py-service/__pycache__",
                "android-app/build",
                "android-app/.gradle"
            ]
        )
        // Every project artifact must default to unchecked (isRecommended == false) and carry identity + evidence.
        XCTAssertTrue(result.candidates.allSatisfy { !$0.isRecommended })
        XCTAssertTrue(result.candidates.allSatisfy { $0.fileIdentity != nil && $0.projectArtifactEvidence != nil })
        XCTAssertTrue(result.candidates.allSatisfy { $0.kind == .projectArtifact })
    }

    func testStalenessClockUsesNewestSourceFileMtime() async throws {
        let sandbox = try makeTempDir("CleanNest-Staleness")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let sixtyDaysAgo = now.addingTimeInterval(-60 * 86_400)
        let twoDaysAgo = now.addingTimeInterval(-2 * 86_400)

        let project = workspace.appendingPathComponent("active-app", isDirectory: true)
        try createProject(
            at: project,
            manifest: "package.json",
            artifacts: ["node_modules"],
            sourceFiles: ["src/index.ts"],
            modifiedAt: sixtyDaysAgo
        )
        // Touch only the source file recently while node_modules stays 60 days old.
        try setMtime(twoDaysAgo, on: project.appendingPathComponent("src/index.ts"))

        let cleanProbe = AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
        let scanner = ProjectArtifactScanner(
            homeDirectory: home,
            workspaceRoots: [workspace],
            configuration: ProjectArtifactScanConfiguration(minimumInactiveDays: 14),
            openFileProbe: { cleanProbe },
            gitStatusProbe: { _ in .notGitRepository }
        )

        let activeResult = await scanner.scanWithEvidence(now: now)
        XCTAssertTrue(activeResult.candidates.isEmpty, "Active source file must prevent stale classification")

        // Backdate source file to 45 days ago -> now passes 14-day and 30-day thresholds.
        let fortyFiveDaysAgo = now.addingTimeInterval(-45 * 86_400)
        try setMtime(fortyFiveDaysAgo, on: project.appendingPathComponent("src/index.ts"))

        let staleResult = await scanner.scanWithEvidence(now: now)
        XCTAssertEqual(staleResult.candidates.count, 1)
        XCTAssertEqual(staleResult.candidates[0].projectArtifactEvidence?.inactiveDays, 45)
    }

    func testRejectsSymlinksProtectedRootsAndActiveLsofOpenFiles() async throws {
        let sandbox = try makeTempDir("CleanNest-WorkspaceSafety")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)
        let outside = sandbox.appendingPathComponent("OutsideTarget", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-40 * 86_400)

        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 4_096).write(to: outside.appendingPathComponent("secret.bin"))

        // Project A has a symlinked node_modules pointing outside
        let symlinkProject = workspace.appendingPathComponent("symlink-proj", isDirectory: true)
        try FileManager.default.createDirectory(at: symlinkProject, withIntermediateDirectories: true)
        let manifestA = symlinkProject.appendingPathComponent("package.json")
        try Data("{}".utf8).write(to: manifestA)
        try setMtime(staleDate, on: manifestA)
        try FileManager.default.createSymbolicLink(
            at: symlinkProject.appendingPathComponent("node_modules"),
            withDestinationURL: outside
        )

        // Project B has a real target dir, but lsof reports an open file inside it
        let activeProject = workspace.appendingPathComponent("open-rust", isDirectory: true)
        try createProject(
            at: activeProject,
            manifest: "Cargo.toml",
            artifacts: ["target"],
            sourceFiles: ["src/lib.rs"],
            modifiedAt: staleDate
        )
        let openFilePath = activeProject
            .appendingPathComponent("target/artifact.bin")
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path

        let activeProbe = AgentWorkspaceOpenFileProbe.Result(
            records: [AgentWorkspaceOpenFile(processID: 4242, commandName: "rust-analyzer", path: openFilePath)],
            succeeded: true,
            diagnostic: "1 open file"
        )

        // Pass BOTH Home (must be rejected as unsafe root) and valid workspace.
        let scanner = ProjectArtifactScanner(
            homeDirectory: home,
            workspaceRoots: [home, workspace],
            configuration: ProjectArtifactScanConfiguration(minimumInactiveDays: 14),
            openFileProbe: { activeProbe },
            gitStatusProbe: { _ in .notGitRepository }
        )
        let result = await scanner.scanWithEvidence(now: now)
        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertGreaterThanOrEqual(result.insights.skippedUnsafeRootCount, 1)
        XCTAssertGreaterThanOrEqual(result.insights.skippedSymbolicLinkCount, 1)
    }

    func testGitDirtyAndWorktreeBadgingWithoutMutatingGitState() async throws {
        let sandbox = try makeTempDir("CleanNest-GitBadge")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-30 * 86_400)

        // Repo with .git directory (dirty)
        let dirtyRepo = workspace.appendingPathComponent("dirty-repo", isDirectory: true)
        try createProject(
            at: dirtyRepo,
            manifest: "package.json",
            artifacts: ["node_modules"],
            sourceFiles: ["index.js"],
            modifiedAt: staleDate
        )
        try FileManager.default.createDirectory(
            at: dirtyRepo.appendingPathComponent(".git", isDirectory: true),
            withIntermediateDirectories: true
        )

        // Agent worktree inside hidden .worktrees/ directory with .git file (clean)
        let worktreeProject = workspace.appendingPathComponent(".worktrees/feature-a", isDirectory: true)
        try createProject(
            at: worktreeProject,
            manifest: "Package.swift",
            artifacts: [".build"],
            sourceFiles: ["Sources/App.swift"],
            modifiedAt: staleDate
        )
        let worktreeGitFile = worktreeProject.appendingPathComponent(".git")
        try Data("gitdir: ../../.git/worktrees/feature-a\n".utf8).write(to: worktreeGitFile)
        try setMtime(staleDate, on: worktreeGitFile)

        let cleanProbe = AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
        let scanner = ProjectArtifactScanner(
            homeDirectory: home,
            workspaceRoots: [workspace],
            configuration: ProjectArtifactScanConfiguration(minimumInactiveDays: 14),
            openFileProbe: { cleanProbe },
            gitStatusProbe: { repoRoot in
                repoRoot.lastPathComponent == "dirty-repo" ? .dirty : .clean
            }
        )
        let result = await scanner.scanWithEvidence(now: now)
        XCTAssertEqual(result.candidates.count, 2)

        let dirtyEvidence = try XCTUnwrap(
            result.candidates.first(where: { $0.projectArtifactEvidence?.projectName == "dirty-repo" })?.projectArtifactEvidence
        )
        XCTAssertEqual(dirtyEvidence.gitStatus, .dirty)
        XCTAssertFalse(dirtyEvidence.isGitWorktree)

        let worktreeEvidence = try XCTUnwrap(
            result.candidates.first(where: { $0.projectArtifactEvidence?.projectName == "feature-a" })?.projectArtifactEvidence
        )
        XCTAssertEqual(worktreeEvidence.gitStatus, .clean)
        XCTAssertTrue(worktreeEvidence.isGitWorktree)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dirtyRepo.appendingPathComponent(".git/index.lock").path))
    }

    func testScannerWorkerTransportsWorkspaceArtifactsAcrossXPCContract() async throws {
        let sandbox = try makeTempDir("CleanNest-XPCWorkspace")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Code", isDirectory: true)
        let staleDate = Date().addingTimeInterval(-35 * 86_400)

        try createProject(
            at: workspace.appendingPathComponent("pkg"),
            manifest: "Cargo.toml",
            artifacts: ["target"],
            sourceFiles: ["src/main.rs"],
            modifiedAt: staleDate
        )

        let request = CleanupScannerRequest(
            requestID: "workspace-xpc-test",
            homeDirectory: home,
            includeApplicationCaches: false,
            includeMediaAndDuplicates: false,
            developerMode: false,
            workspaceRoots: [workspace],
            projectArtifactMinimumInactiveDays: 14
        )
        let encodedRequest = try ScannerServiceCodec.encode(request)
        let decodedRequest = try ScannerServiceCodec.decode(CleanupScannerRequest.self, from: encodedRequest)
        XCTAssertEqual(decodedRequest, request)

        let response = try await ScannerWorker().scanCleanup(decodedRequest)
        let artifactCandidate = response.candidates.first { $0.kind == .projectArtifact }
        XCTAssertNotNil(artifactCandidate)
        XCTAssertEqual(artifactCandidate?.projectArtifactEvidence?.ecosystem, .rust)
        XCTAssertEqual(artifactCandidate?.isRecommended, false)

        let encodedResponse = try ScannerServiceCodec.encode(response)
        let decodedResponse = try ScannerServiceCodec.decode(CleanupScannerResponse.self, from: encodedResponse)
        XCTAssertEqual(decodedResponse, response)
    }

    private func makeTempDir(_ prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempDirs.append(url)
        return url
    }

    private func createProject(
        at root: URL,
        manifest: String,
        artifacts: [String],
        sourceFiles: [String],
        modifiedAt: Date
    ) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let manifestURL = root.appendingPathComponent(manifest)
        try Data("manifest".utf8).write(to: manifestURL)
        try setMtime(modifiedAt, on: manifestURL)

        for relative in sourceFiles {
            let fileURL = root.appendingPathComponent(relative)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("source code".utf8).write(to: fileURL)
            try setMtime(modifiedAt, on: fileURL)
        }

        for artifact in artifacts {
            let dir = root.appendingPathComponent(artifact, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let payload = dir.appendingPathComponent("artifact.bin")
            try Data(repeating: 0x7A, count: 4_096).write(to: payload)
            try setMtime(modifiedAt, on: payload)
            try setMtime(modifiedAt, on: dir)
        }
    }

    private func setMtime(_ date: Date, on url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}

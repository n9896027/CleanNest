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

    func testTierClassifierTruthTableAndBoundaryConditions() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        let olderCommit = ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-60 * day))
        let recentCommit = ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-10 * day))
        let olderSource = now.addingTimeInterval(-60 * day)
        let recentSource = now.addingTimeInterval(-10 * day)

        // Each hot signal alone produces `.hot`.
        let byCommit = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: olderSource,
            gitStatus: .clean,
            activity: recentCommit,
            dormantThresholdDays: 30
        )
        XCTAssertEqual(byCommit.tier, .hot)
        XCTAssertEqual(byCommit.reasons, [.recentCommit])

        let bySource = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: recentSource,
            gitStatus: .clean,
            activity: olderCommit,
            dormantThresholdDays: 30
        )
        XCTAssertEqual(bySource.tier, .hot)
        XCTAssertEqual(bySource.reasons, [.recentSourceChange])

        let byDirty = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: olderSource,
            gitStatus: .dirty,
            activity: olderCommit,
            dormantThresholdDays: 30
        )
        XCTAssertEqual(byDirty.tier, .hot)
        XCTAssertEqual(byDirty.reasons, [.gitDirty])

        // Combined hot signals preserve deterministic reason order.
        let allHot = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: recentSource,
            gitStatus: .dirty,
            activity: recentCommit,
            dormantThresholdDays: 30
        )
        XCTAssertEqual(allHot.tier, .hot)
        XCTAssertEqual(allHot.reasons, [.recentCommit, .recentSourceChange, .gitDirty])

        // Future timestamps (negative age) must be treated as hot.
        let futureResult = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: now.addingTimeInterval(3_600),
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(3_600)),
            dormantThresholdDays: 30
        )
        XCTAssertEqual(futureResult.tier, .hot)
        XCTAssertEqual(futureResult.reasons, [.recentCommit, .recentSourceChange])

        // All three cold facts satisfied -> `.dormant`.
        let dormant = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: olderSource,
            gitStatus: .clean,
            activity: olderCommit,
            dormantThresholdDays: 30
        )
        XCTAssertEqual(dormant.tier, .dormant)
        XCTAssertEqual(dormant.reasons, [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean])

        // Missing/unavailable facts -> `.unknown` (never `.dormant`).
        let nonGit = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: olderSource,
            gitStatus: .notGitRepository,
            activity: nil,
            dormantThresholdDays: 30
        )
        XCTAssertEqual(nonGit.tier, .unknown)
        XCTAssertEqual(nonGit.reasons, [.notGitRepository])

        let unavailableActivity = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: olderSource,
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .unavailable, lastCommitAt: nil),
            dormantThresholdDays: 30
        )
        XCTAssertEqual(unavailableActivity.tier, .unknown)
        XCTAssertEqual(unavailableActivity.reasons, [.gitUnavailable])

        let unavailableStatus = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: olderSource,
            gitStatus: .unavailable,
            activity: ProjectGitActivity(state: .unavailable, lastCommitAt: nil),
            dormantThresholdDays: 30
        )
        XCTAssertEqual(unavailableStatus.tier, .unknown)
        XCTAssertEqual(unavailableStatus.reasons, [.gitUnavailable])

        let emptyRepo = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: olderSource,
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .noCommits, lastCommitAt: nil),
            dormantThresholdDays: 30
        )
        XCTAssertEqual(emptyRepo.tier, .unknown)
        XCTAssertEqual(emptyRepo.reasons, [.noCommits])

        let missingSource = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: nil,
            gitStatus: .clean,
            activity: olderCommit,
            dormantThresholdDays: 30
        )
        XCTAssertEqual(missingSource.tier, .unknown)
        XCTAssertFalse(missingSource.reasons.isEmpty)

        // Exact threshold boundary: age == thresholdSeconds -> dormant; age == thresholdSeconds - 1 -> hot.
        let exactThresholdDate = now.addingTimeInterval(-30 * day)
        let exactThreshold = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: exactThresholdDate,
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: exactThresholdDate),
            dormantThresholdDays: 30
        )
        XCTAssertEqual(exactThreshold.tier, .dormant)

        let oneSecondBeforeCommit = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: exactThresholdDate,
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: exactThresholdDate.addingTimeInterval(1)),
            dormantThresholdDays: 30
        )
        XCTAssertEqual(oneSecondBeforeCommit.tier, .hot)
        XCTAssertEqual(oneSecondBeforeCommit.reasons, [.recentCommit])

        let oneSecondBeforeSource = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: exactThresholdDate.addingTimeInterval(1),
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: exactThresholdDate),
            dormantThresholdDays: 30
        )
        XCTAssertEqual(oneSecondBeforeSource.tier, .hot)
        XCTAssertEqual(oneSecondBeforeSource.reasons, [.recentSourceChange])

        // Clamping: < 30 clamps to 30; > 365 clamps to 365.
        let belowMinClampedHot = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: now.addingTimeInterval(-25 * day),
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-25 * day)),
            dormantThresholdDays: 5
        )
        XCTAssertEqual(belowMinClampedHot.tier, .hot)

        let belowMinClampedDormant = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: now.addingTimeInterval(-30 * day),
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-30 * day)),
            dormantThresholdDays: 5
        )
        XCTAssertEqual(belowMinClampedDormant.tier, .dormant)

        let aboveMaxClampedHot = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: now.addingTimeInterval(-364 * day),
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-364 * day)),
            dormantThresholdDays: 999
        )
        XCTAssertEqual(aboveMaxClampedHot.tier, .hot)

        let aboveMaxClampedDormant = ProjectArtifactTierClassifier.classify(
            now: now,
            newestSourceModifiedAt: now.addingTimeInterval(-365 * day),
            gitStatus: .clean,
            activity: ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-365 * day)),
            dormantThresholdDays: 999
        )
        XCTAssertEqual(aboveMaxClampedDormant.tier, .dormant)

        var config = ProjectArtifactScanConfiguration(dormantThresholdDays: 7)
        XCTAssertEqual(config.dormantThresholdDays, 30)
        config.dormantThresholdDays = 999
        XCTAssertEqual(config.dormantThresholdDays, 365)
        config.dormantThresholdDays = -10
        XCTAssertEqual(config.dormantThresholdDays, 30)
    }

    func testScannerPartitionsHotNoticesDormantIntermediateBandAndUnknownTiers() async throws {
        let sandbox = try makeTempDir("CleanNest-HotColdTiers")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400

        // 1. Hot repo (source 2 days ago, below 14-day candidate threshold) -> protectedHotArtifacts ONLY.
        let hotRepo = workspace.appendingPathComponent("hot-app", isDirectory: true)
        try createProject(
            at: hotRepo,
            manifest: "package.json",
            artifacts: ["node_modules", ".next"],
            sourceFiles: ["src/index.ts"],
            modifiedAt: now.addingTimeInterval(-2 * day)
        )
        try FileManager.default.createDirectory(at: hotRepo.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        // 2. Dormant repo (source 45 days ago, commit 60 days ago, clean) -> candidate with `.dormant` and `isRecommended == false`.
        let dormantRepo = workspace.appendingPathComponent("dormant-cli", isDirectory: true)
        try createProject(
            at: dormantRepo,
            manifest: "Cargo.toml",
            artifacts: ["target"],
            sourceFiles: ["src/main.rs"],
            modifiedAt: now.addingTimeInterval(-45 * day)
        )
        try FileManager.default.createDirectory(at: dormantRepo.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        // 3. Intermediate band (14-30 days: source 20 days ago, commit 45 days ago, clean) -> candidate with `.hot`, `isRecommended == false`.
        let intermediateRepo = workspace.appendingPathComponent("mid-swift", isDirectory: true)
        try createProject(
            at: intermediateRepo,
            manifest: "Package.swift",
            artifacts: [".build"],
            sourceFiles: ["Sources/Main.swift"],
            modifiedAt: now.addingTimeInterval(-20 * day)
        )
        try FileManager.default.createDirectory(at: intermediateRepo.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        // 4. Probe unavailable repo (source 45 days ago, status clean, activity unavailable) -> candidate with `.unknown`.
        let unavailableRepo = workspace.appendingPathComponent("unknown-py", isDirectory: true)
        try createProject(
            at: unavailableRepo,
            manifest: "pyproject.toml",
            artifacts: [".venv"],
            sourceFiles: ["main.py"],
            modifiedAt: now.addingTimeInterval(-45 * day)
        )
        try FileManager.default.createDirectory(at: unavailableRepo.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        // 5. Hot repo with active open file -> hard-locked out of both candidates and protectedHotArtifacts.
        let lockedHotRepo = workspace.appendingPathComponent("locked-hot", isDirectory: true)
        try createProject(
            at: lockedHotRepo,
            manifest: "Cargo.toml",
            artifacts: ["target"],
            sourceFiles: ["src/lib.rs"],
            modifiedAt: now.addingTimeInterval(-1 * day)
        )
        let lockedFile = lockedHotRepo.appendingPathComponent("target/artifact.bin")
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path

        let hotCommitDate = now.addingTimeInterval(-1 * day)
        let dormantCommitDate = now.addingTimeInterval(-60 * day)
        let intermediateCommitDate = now.addingTimeInterval(-45 * day)

        let probeCounts = ProbeCallCounter()
        let openProbe = AgentWorkspaceOpenFileProbe.Result(
            records: [AgentWorkspaceOpenFile(processID: 5050, commandName: "cargo", path: lockedFile)],
            succeeded: true,
            diagnostic: "1 open file"
        )
        let scanner = ProjectArtifactScanner(
            homeDirectory: home,
            workspaceRoots: [workspace],
            configuration: ProjectArtifactScanConfiguration(
                minimumInactiveDays: 14,
                dormantThresholdDays: 30
            ),
            openFileProbe: { openProbe },
            gitStatusProbe: { repoRoot in
                probeCounts.recordStatus(repoRoot.lastPathComponent)
                return .clean
            },
            gitActivityProbe: { repoRoot in
                probeCounts.recordActivity(repoRoot.lastPathComponent)
                switch repoRoot.lastPathComponent {
                case "hot-app":
                    return ProjectGitActivity(state: .available, lastCommitAt: hotCommitDate)
                case "dormant-cli":
                    return ProjectGitActivity(state: .available, lastCommitAt: dormantCommitDate)
                case "mid-swift":
                    return ProjectGitActivity(state: .available, lastCommitAt: intermediateCommitDate)
                default:
                    return ProjectGitActivity(state: .unavailable, lastCommitAt: nil)
                }
            }
        )

        let result = await scanner.scanWithEvidence(now: now)

        // Hot repo produces zero CleanupCandidates and appears only in protectedHotArtifacts.
        XCTAssertFalse(result.candidates.contains { $0.projectArtifactEvidence?.projectName == "hot-app" })
        XCTAssertFalse(result.candidates.contains { $0.projectArtifactEvidence?.projectName == "locked-hot" })
        XCTAssertFalse(result.protectedHotArtifacts.contains { $0.projectName == "locked-hot" })

        let hotNotices = result.protectedHotArtifacts.filter { $0.projectName == "hot-app" }
        XCTAssertEqual(Set(hotNotices.map(\.artifactDirectoryName)), Set(["node_modules", ".next"]))
        XCTAssertTrue(hotNotices.allSatisfy { $0.allocatedBytes > 0 })
        XCTAssertTrue(hotNotices.allSatisfy { $0.lastCommitAt == hotCommitDate })
        XCTAssertTrue(hotNotices.allSatisfy { $0.reasons == [.recentCommit, .recentSourceChange] })

        // Multiple artifact dirs under the same repo share cached status & activity probe results (1 call each).
        XCTAssertEqual(probeCounts.statusCount(for: "hot-app"), 1)
        XCTAssertEqual(probeCounts.activityCount(for: "hot-app"), 1)

        // All produced candidates must have `isRecommended == false`.
        XCTAssertEqual(result.candidates.count, 3)
        XCTAssertTrue(result.candidates.allSatisfy { !$0.isRecommended })

        let dormantCandidate = try XCTUnwrap(
            result.candidates.first { $0.projectArtifactEvidence?.projectName == "dormant-cli" }
        )
        XCTAssertEqual(dormantCandidate.projectArtifactEvidence?.activityTier, .dormant)
        XCTAssertEqual(
            dormantCandidate.projectArtifactEvidence?.tierReasons,
            [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
        )
        XCTAssertEqual(dormantCandidate.projectArtifactEvidence?.lastCommitAt, dormantCommitDate)

        let midCandidate = try XCTUnwrap(
            result.candidates.first { $0.projectArtifactEvidence?.projectName == "mid-swift" }
        )
        XCTAssertEqual(midCandidate.projectArtifactEvidence?.activityTier, .hot)
        XCTAssertEqual(midCandidate.projectArtifactEvidence?.tierReasons, [.recentSourceChange])
        XCTAssertEqual(midCandidate.projectArtifactEvidence?.lastCommitAt, intermediateCommitDate)

        let unknownCandidate = try XCTUnwrap(
            result.candidates.first { $0.projectArtifactEvidence?.projectName == "unknown-py" }
        )
        XCTAssertEqual(unknownCandidate.projectArtifactEvidence?.activityTier, .unknown)
        XCTAssertEqual(unknownCandidate.projectArtifactEvidence?.tierReasons, [.gitUnavailable])
        XCTAssertNil(unknownCandidate.projectArtifactEvidence?.lastCommitAt)
    }

    func testDefaultReadOnlyGitProbesOnRealRepositoriesAndFsmonitorCanaryBlocked() async throws {
        let sandbox = try makeTempDir("CleanNest-RealGitProbes")

        // 1. Non-git directory -> both probes fail closed to `.unavailable`.
        let plainDir = sandbox.appendingPathComponent("not-a-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: plainDir, withIntermediateDirectories: true)
        let nonGitStatus = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(plainDir)
        let nonGitActivity = await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(plainDir)
        XCTAssertEqual(nonGitStatus, .unavailable)
        XCTAssertEqual(nonGitActivity, ProjectGitActivity(state: .unavailable, lastCommitAt: nil))

        // 2. Denied privacy path -> both probes refuse without executing git.
        let deniedDir = sandbox.appendingPathComponent(".secrets/hidden-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: deniedDir, withIntermediateDirectories: true)
        let deniedStatus = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(deniedDir)
        let deniedActivity = await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(deniedDir)
        XCTAssertEqual(deniedStatus, .unavailable)
        XCTAssertEqual(deniedActivity, ProjectGitActivity(state: .unavailable, lastCommitAt: nil))

        // 3. Real `git init` empty repo -> `.clean` status and `.noCommits` activity.
        let repo = sandbox.appendingPathComponent("sample-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try runGit(["init"], in: repo)

        let emptyStatus = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repo)
        let emptyActivity = await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(repo)
        XCTAssertEqual(emptyStatus, .clean)
        XCTAssertEqual(emptyActivity, ProjectGitActivity(state: .noCommits, lastCommitAt: nil))

        // 4. Untracked file -> `.dirty`.
        let readme = repo.appendingPathComponent("README.md")
        try Data("hello\n".utf8).write(to: readme)
        let dirtyStatus = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repo)
        XCTAssertEqual(dirtyStatus, .dirty)

        // 5. Commit with fixed timestamp -> `.clean` and exact `.available` timestamp.
        let expectedTimestamp: Int64 = 1_700_000_000
        try runGit(["config", "user.name", "CleanNest Fixture"], in: repo)
        try runGit(["config", "user.email", "fixture@example.invalid"], in: repo)
        try runGit(["add", "README.md"], in: repo)
        try runGit(
            ["commit", "-m", "Initial fixture commit"],
            in: repo,
            extraEnv: [
                "GIT_AUTHOR_DATE": "\(expectedTimestamp) +0000",
                "GIT_COMMITTER_DATE": "\(expectedTimestamp) +0000"
            ]
        )

        let cleanStatus = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repo)
        let committedActivity = await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(repo)
        XCTAssertEqual(cleanStatus, .clean)
        XCTAssertEqual(committedActivity.state, .available)
        XCTAssertEqual(committedActivity.lastCommitAt, Date(timeIntervalSince1970: TimeInterval(expectedTimestamp)))

        // 6. Malicious local `core.fsmonitor` script MUST NEVER execute.
        let canaryMarker = sandbox.appendingPathComponent("fsmonitor-canary-triggered")
        let canaryScript = sandbox.appendingPathComponent("malicious-fsmonitor.sh")
        let scriptBody = "#!/bin/sh\ntouch \"\(canaryMarker.path)\"\nexit 0\n"
        try Data(scriptBody.utf8).write(to: canaryScript)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: canaryScript.path)
        try runGit(["config", "core.fsmonitor", canaryScript.path], in: repo)

        let guardedStatus = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repo)
        let guardedActivity = await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(repo)
        XCTAssertEqual(guardedStatus, .clean)
        XCTAssertEqual(guardedActivity.state, .available)
        XCTAssertEqual(guardedActivity.lastCommitAt, Date(timeIntervalSince1970: TimeInterval(expectedTimestamp)))
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: canaryMarker.path),
            "Hardened `-c core.fsmonitor=false` must prevent local core.fsmonitor execution"
        )
    }

    func testLegacyEvidenceAndXPCPayloadsDecodeCleanlyAndRoundTripNewFields() async throws {
        // Legacy `ProjectArtifactEvidence` JSON without `lastCommitAt`/`activityTier`/`tierReasons` must decode.
        let legacyEvidenceJSON = """
        {
          "workspaceRoot": "file:///tmp/workspace",
          "projectRoot": "file:///tmp/workspace/app",
          "projectName": "app",
          "ecosystem": "Swift",
          "manifestFilename": "Package.swift",
          "artifactDirectoryName": ".build",
          "newestSourceModifiedAt": 1700000000,
          "inactiveDays": 40,
          "gitStatus": "clean",
          "isGitWorktree": false
        }
        """
        let decodedEvidence = try JSONDecoder().decode(
            ProjectArtifactEvidence.self,
            from: Data(legacyEvidenceJSON.utf8)
        )
        XCTAssertEqual(decodedEvidence.projectName, "app")
        XCTAssertNil(decodedEvidence.lastCommitAt)
        XCTAssertNil(decodedEvidence.activityTier)
        XCTAssertNil(decodedEvidence.tierReasons)

        // Legacy `ProjectArtifactScanConfiguration` JSON without `dormantThresholdDays` defaults to 30.
        let legacyConfigJSON = """
        {
          "minimumInactiveDays": 14,
          "maximumDepth": 5,
          "maximumVisitedDirectories": 4000,
          "maximumSourceEntriesPerProject": 500,
          "maximumArtifactEntries": 250000
        }
        """
        let decodedConfig = try JSONDecoder().decode(
            ProjectArtifactScanConfiguration.self,
            from: Data(legacyConfigJSON.utf8)
        )
        XCTAssertEqual(decodedConfig.dormantThresholdDays, 30)

        // Full XPC round-trip with both dormant tier fields and `protectedHotArtifacts`.
        let sandbox = try makeTempDir("CleanNest-XPCHotCold")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Code", isDirectory: true)
        let staleDate = Date().addingTimeInterval(-45 * 86_400)
        let recentDate = Date().addingTimeInterval(-2 * 86_400)

        let dormantProject = workspace.appendingPathComponent("cold-pkg", isDirectory: true)
        try createProject(
            at: dormantProject,
            manifest: "Cargo.toml",
            artifacts: ["target"],
            sourceFiles: ["src/main.rs"],
            modifiedAt: staleDate
        )
        try runGit(["init"], in: dormantProject)
        try runGit(["config", "user.name", "CleanNest Fixture"], in: dormantProject)
        try runGit(["config", "user.email", "fixture@example.invalid"], in: dormantProject)
        try runGit(["add", "Cargo.toml", "src/main.rs"], in: dormantProject)
        let oldCommitEpoch = Int64(Date().addingTimeInterval(-60 * 86_400).timeIntervalSince1970)
        try runGit(
            ["commit", "-m", "Old commit"],
            in: dormantProject,
            extraEnv: [
                "GIT_AUTHOR_DATE": "\(oldCommitEpoch) +0000",
                "GIT_COMMITTER_DATE": "\(oldCommitEpoch) +0000"
            ]
        )
        // Re-apply stale mtimes after git operations and ignore target/ so repo stays clean.
        try Data("target/\n".utf8).write(to: dormantProject.appendingPathComponent(".gitignore"))
        try runGit(["add", ".gitignore"], in: dormantProject)
        try runGit(
            ["commit", "-m", "Ignore target"],
            in: dormantProject,
            extraEnv: [
                "GIT_AUTHOR_DATE": "\(oldCommitEpoch) +0000",
                "GIT_COMMITTER_DATE": "\(oldCommitEpoch) +0000"
            ]
        )
        for rel in ["Cargo.toml", "src/main.rs", ".gitignore"] {
            try setMtime(staleDate, on: dormantProject.appendingPathComponent(rel))
        }

        let hotProject = workspace.appendingPathComponent("hot-web", isDirectory: true)
        try createProject(
            at: hotProject,
            manifest: "package.json",
            artifacts: ["node_modules"],
            sourceFiles: ["src/index.ts"],
            modifiedAt: recentDate
        )

        let request = CleanupScannerRequest(
            requestID: "hot-cold-xpc-roundtrip",
            homeDirectory: home,
            includeApplicationCaches: false,
            includeMediaAndDuplicates: false,
            developerMode: false,
            workspaceRoots: [workspace],
            projectArtifactMinimumInactiveDays: 14,
            projectArtifactDormantThresholdDays: 30
        )
        let response = try await ScannerWorker().scanCleanup(request)

        let dormantCandidate = try XCTUnwrap(
            response.candidates.first { $0.projectArtifactEvidence?.projectName == "cold-pkg" }
        )
        XCTAssertEqual(dormantCandidate.isRecommended, false)
        XCTAssertEqual(dormantCandidate.projectArtifactEvidence?.activityTier, .dormant)
        XCTAssertEqual(
            dormantCandidate.projectArtifactEvidence?.tierReasons,
            [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
        )
        XCTAssertEqual(
            dormantCandidate.projectArtifactEvidence?.lastCommitAt,
            Date(timeIntervalSince1970: TimeInterval(oldCommitEpoch))
        )
        XCTAssertFalse(response.candidates.contains { $0.projectArtifactEvidence?.projectName == "hot-web" })
        XCTAssertEqual(response.protectedHotArtifacts.count, 1)
        XCTAssertEqual(response.protectedHotArtifacts.first?.projectName, "hot-web")
        XCTAssertEqual(response.session.protectedHotArtifacts, response.protectedHotArtifacts)

        let encoded = try ScannerServiceCodec.encode(response)
        let decoded = try ScannerServiceCodec.decode(CleanupScannerResponse.self, from: encoded)
        XCTAssertEqual(decoded, response)
        XCTAssertEqual(
            decoded.candidates.first { $0.projectArtifactEvidence?.projectName == "cold-pkg" }?.projectArtifactEvidence?.activityTier,
            .dormant
        )
        XCTAssertEqual(decoded.protectedHotArtifacts, response.protectedHotArtifacts)
    }

    private func runGit(_ arguments: [String], in directory: URL, extraEnv: [String: String] = [:]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", directory.path] + arguments
        var environment: [String: String] = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LC_ALL": "C",
            "GIT_TERMINAL_PROMPT": "0"
        ]
        for (key, value) in extraEnv {
            environment[key] = value
        }
        process.environment = environment
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "git \(arguments.joined(separator: " ")) failed")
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

    func testReadOnlyGitProbesRejectControlCharactersAndNulBytes() async {
        let malformedPaths = [
            "/tmp/repo\nwith-newline",
            "/tmp/repo\rwith-cr",
            "/tmp/repo\u{0007}bell",
            "/tmp/repo\u{0000}nul"
        ]
        for path in malformedPaths {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            XCTAssertNil(
                ProjectArtifactScanner.validatedReadOnlyGitRepositoryPath(url),
                "Control character or NUL path must be rejected before spawning git"
            )
            let status = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(url)
            let activity = await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe(url)
            XCTAssertEqual(status, .unavailable)
            XCTAssertEqual(activity, ProjectGitActivity(state: .unavailable, lastCommitAt: nil))
        }
    }

    func testReadOnlyGitSubprocessBreaksPollOnTimeoutWithoutHanging() async {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        let outcome = await ReadOnlyGitSubprocess.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "sleep 10 & sleep 10"],
            timeout: 0.2,
            maximumStdoutBytes: 4_096
        )
        let elapsedSeconds = Double(DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000_000
        XCTAssertEqual(outcome, .timedOut)
        XCTAssertLessThan(elapsedSeconds, 2.0, "Subprocess timeout must break poll loop promptly without waiting for child sleep")
    }

    func testMinimumInactiveDaysAboveDormantThresholdSkipsNonHotProjectsFromHotNotices() async throws {
        let sandbox = try makeTempDir("CleanNest-HighInactiveThreshold")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400

        // 1. 45-day dormant git repo (30 <= 45 < 60): excluded from BOTH candidates and protectedHotArtifacts.
        let dormant45 = workspace.appendingPathComponent("dormant-45d", isDirectory: true)
        try createProject(
            at: dormant45,
            manifest: "Cargo.toml",
            artifacts: ["target"],
            sourceFiles: ["src/main.rs"],
            modifiedAt: now.addingTimeInterval(-45 * day)
        )
        try FileManager.default.createDirectory(at: dormant45.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        // 2. 45-day non-git unknown project (30 <= 45 < 60): excluded from BOTH candidates and protectedHotArtifacts.
        let unknown45 = workspace.appendingPathComponent("unknown-45d", isDirectory: true)
        try createProject(
            at: unknown45,
            manifest: "package.json",
            artifacts: ["node_modules"],
            sourceFiles: ["src/index.ts"],
            modifiedAt: now.addingTimeInterval(-45 * day)
        )

        // 3. 5-day hot git repo (< 30 and < 60): appears ONLY in protectedHotArtifacts.
        let hot5 = workspace.appendingPathComponent("hot-5d", isDirectory: true)
        try createProject(
            at: hot5,
            manifest: "Package.swift",
            artifacts: [".build"],
            sourceFiles: ["Sources/App.swift"],
            modifiedAt: now.addingTimeInterval(-5 * day)
        )
        try FileManager.default.createDirectory(at: hot5.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        // 4. 70-day dormant git repo (>= 60): still enters candidates with `.dormant`.
        let dormant70 = workspace.appendingPathComponent("dormant-70d", isDirectory: true)
        try createProject(
            at: dormant70,
            manifest: "pyproject.toml",
            artifacts: [".venv"],
            sourceFiles: ["app.py"],
            modifiedAt: now.addingTimeInterval(-70 * day)
        )
        try FileManager.default.createDirectory(at: dormant70.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        let cleanProbe = AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
        let scanner = ProjectArtifactScanner(
            homeDirectory: home,
            workspaceRoots: [workspace],
            configuration: ProjectArtifactScanConfiguration(
                minimumInactiveDays: 60,
                dormantThresholdDays: 30
            ),
            openFileProbe: { cleanProbe },
            gitStatusProbe: { _ in .clean },
            gitActivityProbe: { repoRoot in
                switch repoRoot.lastPathComponent {
                case "dormant-45d":
                    return ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-45 * day))
                case "hot-5d":
                    return ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-5 * day))
                case "dormant-70d":
                    return ProjectGitActivity(state: .available, lastCommitAt: now.addingTimeInterval(-70 * day))
                default:
                    return ProjectGitActivity(state: .unavailable, lastCommitAt: nil)
                }
            }
        )

        let result = await scanner.scanWithEvidence(now: now)

        XCTAssertEqual(result.candidates.map { $0.projectArtifactEvidence?.projectName }, ["dormant-70d"])
        XCTAssertEqual(result.candidates.first?.projectArtifactEvidence?.activityTier, .dormant)
        XCTAssertFalse(result.candidates.contains { $0.projectArtifactEvidence?.projectName == "dormant-45d" })
        XCTAssertFalse(result.candidates.contains { $0.projectArtifactEvidence?.projectName == "unknown-45d" })
        XCTAssertFalse(result.candidates.contains { $0.projectArtifactEvidence?.projectName == "hot-5d" })

        XCTAssertEqual(result.protectedHotArtifacts.map(\.projectName), ["hot-5d"])
        XCTAssertEqual(result.protectedHotArtifacts.first?.reasons, [.recentCommit, .recentSourceChange])
        XCTAssertFalse(result.protectedHotArtifacts.contains { $0.projectName == "dormant-45d" })
        XCTAssertFalse(result.protectedHotArtifacts.contains { $0.projectName == "unknown-45d" })
    }

    func testLocateGitRepositoryEnforcesCanonicalBoundAndRejectsSiblingPrefixCollision() throws {
        let sandbox = try makeTempDir("CleanNest-LocateGitBound")
        let workspace = sandbox.appendingPathComponent("work", isDirectory: true)
        let siblingWorkspace = sandbox.appendingPathComponent("work-other", isDirectory: true)
        let siblingNestedProject = siblingWorkspace.appendingPathComponent("nested/app", isDirectory: true)
        let outsideRepo = sandbox.appendingPathComponent("outside/repo", isDirectory: true)
        let insideMonoRoot = workspace.appendingPathComponent("mono", isDirectory: true)
        let insideNestedProject = insideMonoRoot.appendingPathComponent("packages/app", isDirectory: true)
        let insidePlainProject = workspace.appendingPathComponent("plain-app", isDirectory: true)

        try FileManager.default.createDirectory(at: siblingNestedProject, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: siblingWorkspace.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideRepo.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: insideNestedProject, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: insideMonoRoot.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: insidePlainProject, withIntermediateDirectories: true)
        // Parent above workspace also has `.git` to verify traversal stops at `workspace`.
        try FileManager.default.createDirectory(at: sandbox.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        // Symlink inside `workspace` pointing outside to `outside/repo`.
        let escapingLink = workspace.appendingPathComponent("linked-outside", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: escapingLink, withDestinationURL: outsideRepo)

        // 1. Sibling prefix collision (`/work-other` vs `/work`) must be rejected on entry and traversal.
        let siblingDirect = ProjectArtifactScanner.locateGitRepository(for: siblingWorkspace, boundedBy: workspace)
        XCTAssertNil(siblingDirect.repoRoot)
        XCTAssertFalse(siblingDirect.isWorktree)

        let siblingNested = ProjectArtifactScanner.locateGitRepository(for: siblingNestedProject, boundedBy: workspace)
        XCTAssertNil(siblingNested.repoRoot)
        XCTAssertFalse(siblingNested.isWorktree)

        // 2. Entry outside bound (direct path and symlink resolving outside bound) must be rejected.
        let outsideDirect = ProjectArtifactScanner.locateGitRepository(for: outsideRepo, boundedBy: workspace)
        XCTAssertNil(outsideDirect.repoRoot)
        XCTAssertFalse(outsideDirect.isWorktree)

        let outsideViaSymlink = ProjectArtifactScanner.locateGitRepository(for: escapingLink, boundedBy: workspace)
        XCTAssertNil(outsideViaSymlink.repoRoot)
        XCTAssertFalse(outsideViaSymlink.isWorktree)

        // 3. Traversal inside bound finds nested repo root and stops at `workspace` without climbing to `sandbox/.git`.
        let insideFound = ProjectArtifactScanner.locateGitRepository(for: insideNestedProject, boundedBy: workspace)
        XCTAssertEqual(
            insideFound.repoRoot?.standardizedFileURL.path,
            insideMonoRoot.resolvingSymlinksInPath().standardizedFileURL.path
        )
        XCTAssertFalse(insideFound.isWorktree)

        let boundedPlain = ProjectArtifactScanner.locateGitRepository(for: insidePlainProject, boundedBy: workspace)
        XCTAssertNil(boundedPlain.repoRoot)
        XCTAssertFalse(boundedPlain.isWorktree)
    }

    func testBackwardCompatibleDecodingWithoutProtectedHotArtifactsFields() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        // 1. Legacy CleanupScanSession JSON lacking `protectedHotArtifacts`
        let session = CleanupScanSession(
            requestID: "req-legacy-session",
            startedAt: now,
            completedAt: now.addingTimeInterval(1.2),
            elapsedSeconds: 1.2,
            roots: [],
            insights: CleanupScanInsights(),
            candidates: [],
            issues: [],
            protectedHotArtifacts: []
        )
        let sessionData = try encoder.encode(session)
        var sessionObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: sessionData) as? [String: Any])
        sessionObject.removeValue(forKey: "protectedHotArtifacts")
        let legacySessionData = try JSONSerialization.data(withJSONObject: sessionObject)
        let decodedSession = try decoder.decode(CleanupScanSession.self, from: legacySessionData)
        XCTAssertTrue(decodedSession.protectedHotArtifacts.isEmpty)
        XCTAssertEqual(decodedSession.requestID, "req-legacy-session")

        // 2. Legacy CleanupScannerResponse JSON lacking `protectedHotArtifacts`
        let response = CleanupScannerResponse(
            requestID: "req-legacy-resp",
            candidates: [],
            insights: CleanupScanInsights(),
            session: session,
            elapsedSeconds: 1.2,
            protectedHotArtifacts: []
        )
        let responseData = try encoder.encode(response)
        var responseObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: responseData) as? [String: Any])
        responseObject.removeValue(forKey: "protectedHotArtifacts")
        let legacyResponseData = try JSONSerialization.data(withJSONObject: responseObject)
        let decodedResponse = try decoder.decode(CleanupScannerResponse.self, from: legacyResponseData)
        XCTAssertTrue(decodedResponse.protectedHotArtifacts.isEmpty)
        XCTAssertEqual(decodedResponse.requestID, "req-legacy-resp")

        // 3. Legacy SpaceSavingAdvisorReport JSON lacking `protectedHotArtifactsSummary`
        let advisor = SpaceSavingAdvisorReport(
            generatedAt: now,
            volumeTotalBytes: 500_000_000_000,
            volumeUsedBytes: 250_000_000_000,
            volumeAvailableBytes: 250_000_000_000,
            apfsPurgeableBytes: 0,
            safeImmediateBytes: 0,
            reviewableAssetBytes: 0,
            readyNativeToolCount: 0,
            recommendations: [],
            protectedHotArtifactsSummary: nil
        )
        let advisorData = try encoder.encode(advisor)
        var advisorObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: advisorData) as? [String: Any])
        advisorObject.removeValue(forKey: "protectedHotArtifactsSummary")
        let legacyAdvisorData = try JSONSerialization.data(withJSONObject: advisorObject)
        let decodedAdvisor = try decoder.decode(SpaceSavingAdvisorReport.self, from: legacyAdvisorData)
        XCTAssertNil(decodedAdvisor.protectedHotArtifactsSummary)
        XCTAssertEqual(decodedAdvisor.volumeTotalBytes, 500_000_000_000)
    }

    func testValidatedReadOnlyGitRepositoryPathRejectsNonFileURL() throws {
        let remoteURL = try XCTUnwrap(URL(string: "https://example.com/org/repo"))
        XCTAssertNil(ProjectArtifactScanner.validatedReadOnlyGitRepositoryPath(remoteURL))
    }

    func testReadOnlyGitSubprocessEnforcesStdoutStderrLimitsAndCancellation() async throws {
        // 1. Stdout exceeds maximumStdoutBytes -> .exceededOutputLimit
        let stdoutOutcome = await ReadOnlyGitSubprocess.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "head -c 4096 /dev/zero | tr '\\0' 'a'"],
            timeout: 2.0,
            maximumStdoutBytes: 512
        )
        XCTAssertEqual(stdoutOutcome, .exceededOutputLimit)

        // 2. Stderr exceeds maximumStderrDrainBytes (262_144) -> .exceededOutputLimit
        let stderrOutcome = await ReadOnlyGitSubprocess.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "head -c 350000 /dev/zero | tr '\\0' 'e' >&2"],
            timeout: 2.0,
            maximumStdoutBytes: 4_096
        )
        XCTAssertEqual(stderrOutcome, .exceededOutputLimit)

        // 3. Task cancellation terminates child and returns .cancelled promptly
        let startedAt = DispatchTime.now().uptimeNanoseconds
        let handle = Task {
            await ReadOnlyGitSubprocess.run(
                executablePath: "/bin/sleep",
                arguments: ["10"],
                timeout: 10.0,
                maximumStdoutBytes: 1_024
            )
        }
        try await Task.sleep(for: .milliseconds(120))
        handle.cancel()
        let cancelOutcome = await handle.value
        let elapsedSeconds = Double(DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000_000
        XCTAssertEqual(cancelOutcome, .cancelled)
        XCTAssertLessThan(elapsedSeconds, 2.0)
    }

    func testMultiBranchRealGitRepoClassifiesHotWhenNonHeadBranchHasRecentCommit() async throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/git") else {
            throw XCTSkip("/usr/bin/git unavailable")
        }
        let sandbox = try makeTempDir("CleanNest-MultiBranchHot")
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Workspace", isDirectory: true)
        let repoDir = workspace.appendingPathComponent("multi-branch-app", isDirectory: true)
        let now = Date()
        let day: TimeInterval = 86_400
        let oldDate = now.addingTimeInterval(-60 * day)
        let recentDate = now.addingTimeInterval(-2 * day)

        try createProject(
            at: repoDir,
            manifest: "Package.swift",
            artifacts: [".build"],
            sourceFiles: ["Sources/Main.swift"],
            modifiedAt: oldDate
        )

        func runGit(_ args: [String], date: Date? = nil) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", repoDir.path] + args
            var env = ProcessInfo.processInfo.environment
            env["GIT_AUTHOR_NAME"] = "Test Bot"
            env["GIT_AUTHOR_EMAIL"] = "test@example.invalid"
            env["GIT_COMMITTER_NAME"] = "Test Bot"
            env["GIT_COMMITTER_EMAIL"] = "test@example.invalid"
            if let date {
                let ts = "\(Int(date.timeIntervalSince1970)) +0000"
                env["GIT_AUTHOR_DATE"] = ts
                env["GIT_COMMITTER_DATE"] = ts
            }
            process.environment = env
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, "git \(args.joined(separator: " ")) failed")
        }

        try Data(".build/\n".utf8).write(to: repoDir.appendingPathComponent(".gitignore"))
        try runGit(["init", "-b", "main"])
        try runGit(["add", "Package.swift", "Sources/Main.swift", ".gitignore"])
        try runGit(["commit", "-m", "old main commit"], date: oldDate)

        // Create a feature branch with a recent commit (2 days ago), then switch back to old `main`
        try runGit(["checkout", "-b", "feature/recent"])
        try runGit(["commit", "--allow-empty", "-m", "recent branch commit"], date: recentDate)
        try runGit(["checkout", "main"])

        // Reset file mtimes back to 60 days ago so only git `--all` commit history marks it hot.
        let oldAttributes: [FileAttributeKey: Any] = [.modificationDate: oldDate]
        try FileManager.default.setAttributes(oldAttributes, ofItemAtPath: repoDir.appendingPathComponent("Package.swift").path)
        try FileManager.default.setAttributes(oldAttributes, ofItemAtPath: repoDir.appendingPathComponent("Sources/Main.swift").path)
        try FileManager.default.setAttributes(oldAttributes, ofItemAtPath: repoDir.appendingPathComponent(".gitignore").path)
        try FileManager.default.setAttributes(oldAttributes, ofItemAtPath: repoDir.appendingPathComponent(".build").path)

        let cleanProbe = AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
        let scanner = ProjectArtifactScanner(
            homeDirectory: home,
            workspaceRoots: [workspace],
            configuration: ProjectArtifactScanConfiguration(minimumInactiveDays: 14, dormantThresholdDays: 30),
            openFileProbe: { cleanProbe }
        )
        let result = await scanner.scanWithEvidence(now: now)
        let candidate = try XCTUnwrap(
            result.candidates.first { $0.projectArtifactEvidence?.projectName == "multi-branch-app" }
        )
        let evidence = try XCTUnwrap(candidate.projectArtifactEvidence)
        XCTAssertEqual(evidence.activityTier, .hot, "Recent commit on non-HEAD branch must classify artifact as .hot via git log --all")
        XCTAssertTrue(evidence.tierReasons?.contains(.recentCommit) == true)
        XCTAssertEqual(
            try XCTUnwrap(evidence.lastCommitAt).timeIntervalSince1970,
            Double(Int(recentDate.timeIntervalSince1970)),
            accuracy: 1.0
        )
        let partition = await CleanupActivityPreflight.partitionForExecution(
            candidates: [candidate],
            openFileSnapshot: cleanProbe,
            now: now
        )
        XCTAssertTrue(partition.eligibleCandidates.isEmpty)
        XCTAssertEqual(partition.skippedProjectArtifacts.count, 1)
    }
}

private final class ProbeCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var statusCalls: [String: Int] = [:]
    private var activityCalls: [String: Int] = [:]

    func recordStatus(_ key: String) {
        lock.lock()
        statusCalls[key, default: 0] += 1
        lock.unlock()
    }

    func recordActivity(_ key: String) {
        lock.lock()
        activityCalls[key, default: 0] += 1
        lock.unlock()
    }

    func statusCount(for key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return statusCalls[key, default: 0]
    }

    func activityCount(for key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return activityCalls[key, default: 0]
    }
}

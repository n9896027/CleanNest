import Foundation
import XCTest
@testable import CleanNestCore

final class CleanupActivityPreflightTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDownWithError() throws {
        for directory in temporaryDirectories.reversed() {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories.removeAll()
    }

    func testInactiveCandidateCanMoveToTrash() async throws {
        let fixture = try makeCandidateFixture()
        let trash = fixture.home.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let service = makeService(home: fixture.home) { .success([]) }

        let outcomes = await service.trashCleanupCandidates([fixture.candidate])

        let outcome = try XCTUnwrap(outcomes.only)
        XCTAssertTrue(outcome.succeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.target.path))
        let trashedURL = try XCTUnwrap(outcome.trashedURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashedURL.path))
        XCTAssertEqual(trashedURL.deletingLastPathComponent().standardizedFileURL, trash.standardizedFileURL)
    }

    func testOpenTargetFileIsRejectedWithoutMovingIt() async throws {
        let fixture = try makeCandidateFixture()
        let service = makeService(home: fixture.home) {
            .success([self.openFile(fixture.target, processID: 42, command: "CacheWriter")])
        }

        let outcome = try await XCTUnwrapAsync(
            await service.trashCleanupCandidates([fixture.candidate]).only
        )

        XCTAssertEqual(outcome.failureKind, .activeFile)
        XCTAssertEqual(outcome.errorDescription?.contains("CacheWriter"), true)
        XCTAssertEqual(outcome.errorDescription?.contains("42"), true)
        XCTAssertEqual(outcome.errorDescription?.contains("未移动"), true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.target.path))
    }

    func testOpenDescendantProtectsWholeCandidateDirectory() async throws {
        let fixture = try makeCandidateFixture(isDirectory: true)
        let descendant = fixture.target.appendingPathComponent("nested/live.cache")
        try writeFile(descendant)
        let service = makeService(home: fixture.home) {
            .success([self.openFile(descendant, processID: 73, command: "IndexBuilder")])
        }

        let outcome = try await XCTUnwrapAsync(
            await service.trashCleanupCandidates([fixture.candidate]).only
        )

        XCTAssertEqual(outcome.failureKind, .activeFile)
        XCTAssertEqual(outcome.errorDescription?.contains(descendant.path), true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: descendant.path))
    }

    func testSimilarPrefixAndSiblingPathsDoNotMatch() {
        let root = URL(fileURLWithPath: "/tmp/CleanNest-fixture/Cache", isDirectory: true)
        let records = [
            openFile(URL(fileURLWithPath: "/tmp/CleanNest-fixture/Cache-copy/live.cache")),
            openFile(URL(fileURLWithPath: "/tmp/CleanNest-fixture/Sibling/live.cache")),
            openFile(URL(fileURLWithPath: "/tmp/CleanNest-fixture/Cache-other"))
        ]

        XCTAssertNoThrow(
            try CleanupActivityPreflight.validate(target: root, snapshot: .success(records))
        )
        XCTAssertThrowsError(
            try CleanupActivityPreflight.validate(
                target: root,
                snapshot: .success([openFile(root.appendingPathComponent("live.cache"))])
            )
        ) { error in
            XCTAssertEqual(
                error as? CleanupActivityError,
                .activeFile(path: root.appendingPathComponent("live.cache").path, processName: "TestProcess", processID: 99)
            )
        }
    }

    func testUnavailableProbeFailsClosedWithoutMovingAnything() async throws {
        let fixture = try makeCandidateFixture()
        let service = makeService(home: fixture.home) {
            .failure("fixture: lsof exited 1")
        }

        let outcome = try await XCTUnwrapAsync(
            await service.trashCleanupCandidates([fixture.candidate]).only
        )

        XCTAssertEqual(outcome.failureKind, .activityProbeUnavailable)
        XCTAssertEqual(outcome.errorDescription?.contains("无法确认"), true)
        XCTAssertEqual(outcome.errorDescription?.contains("未移动"), true)
        XCTAssertEqual(outcome.technicalDescription?.contains("fixture: lsof exited 1"), true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.target.path))
    }

    func testFreshPerItemProbeRejectsActivityAppearingAfterBatchPreflight() async throws {
        let fixture = try makeCandidateFixture()
        let counter = ProbeCounter()
        let service = makeService(home: fixture.home) {
            let invocation = counter.next()
            if invocation == 1 { return .success([]) }
            return .success([self.openFile(fixture.target, processID: 88, command: "LateWriter")])
        }

        let outcome = try await XCTUnwrapAsync(
            await service.trashCleanupCandidates([fixture.candidate]).only
        )

        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(outcome.failureKind, .activeFile)
        XCTAssertEqual(outcome.errorDescription?.contains("LateWriter"), true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.target.path))
    }

    func testMixedBatchRejectsOnlyActiveItem() async throws {
        let active = try makeCandidateFixture()
        let inactiveURL = active.home.appendingPathComponent("Library/Caches/com.example.inactive/cache.dat")
        try writeFile(inactiveURL)
        let inactive = CleanupCandidate(
            name: inactiveURL.lastPathComponent,
            url: inactiveURL,
            kind: .appCache,
            allocatedBytes: 4,
            modifiedAt: nil,
            isRecommended: true,
            detail: "可丢弃测试文件"
        )
        let service = makeService(home: active.home) {
            .success([self.openFile(active.target, processID: 51, command: "ActiveOnly")])
        }

        let outcomes = await service.trashCleanupCandidates([active.candidate, inactive])

        XCTAssertEqual(outcomes.count, 2)
        let activeOutcome = try XCTUnwrap(outcomes.first { $0.source == active.target })
        let inactiveOutcome = try XCTUnwrap(outcomes.first { $0.source == inactiveURL })
        XCTAssertEqual(activeOutcome.failureKind, .activeFile)
        XCTAssertEqual(activeOutcome.errorDescription?.contains(active.target.path), true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: active.target.path))
        XCTAssertTrue(inactiveOutcome.succeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: inactiveURL.path))
        XCTAssertEqual(inactiveOutcome.trashedURL?.deletingLastPathComponent().lastPathComponent, ".Trash")
    }

    func testChangedPersonalFileIdentityKeepsExistingRejectionPriority() async throws {
        let fixture = try makeCandidateFixture(personalFile: true)
        var identity = try XCTUnwrap(fixture.candidate.fileIdentity)
        identity = CleanupFileIdentity(
            deviceID: identity.deviceID,
            fileID: identity.fileID &+ 1,
            logicalBytes: identity.logicalBytes,
            modifiedAt: identity.modifiedAt
        )
        let changed = CleanupCandidate(
            name: fixture.candidate.name,
            url: fixture.candidate.url,
            kind: fixture.candidate.kind,
            allocatedBytes: fixture.candidate.allocatedBytes,
            modifiedAt: fixture.candidate.modifiedAt,
            isRecommended: false,
            detail: fixture.candidate.detail,
            fileIdentity: identity
        )
        let counter = ProbeCounter()
        let service = makeService(home: fixture.home) {
            counter.next()
            return .success([])
        }

        let outcome = try await XCTUnwrapAsync(
            await service.trashCleanupCandidates([changed]).only
        )

        XCTAssertEqual(outcome.failureKind, .targetChanged)
        XCTAssertEqual(counter.value, 0, "静态身份已经失效时不应再依赖活跃探测来决定结果")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.target.path))
    }

    func testCleanupTargetsAlsoUseActivityGate() async throws {
        let fixture = try makeCandidateFixture()
        let service = makeService(home: fixture.home) {
            .success([self.openFile(fixture.target)])
        }

        let outcome = try await XCTUnwrapAsync(
            await service.trashCleanupTargets([fixture.target]).only
        )

        XCTAssertEqual(outcome.failureKind, .activeFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.target.path))
    }

    func testPermissionFailureIsSpecificAndLeavesSourceInPlace() async throws {
        let fixture = try makeCandidateFixture()
        let service = TrashService(
            policy: SafePathPolicy(homeDirectory: fixture.home),
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: { .success([]) },
            cleanupRecycler: { _ in
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
            }
        )

        let outcome = try await XCTUnwrapAsync(
            await service.trashCleanupCandidates([fixture.candidate]).only
        )

        XCTAssertEqual(outcome.failureKind, .permissionDenied)
        XCTAssertEqual(outcome.errorDescription?.contains("未移动"), true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.target.path))
    }

    func testProjectArtifactPreflightRejectsWhenRepoBecomesDirtyAfterScan() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-45 * 86_400)
        let fixture = try makeProjectArtifactCandidateFixture(
            sourceModifiedAt: staleDate,
            lastCommitAt: now.addingTimeInterval(-60 * 86_400)
        )

        do {
            try await CleanupActivityPreflight.validate(
                candidate: fixture.candidate,
                openFileSnapshot: .success([]),
                gitStatusProbe: { _ in .dirty },
                now: now
            )
            XCTFail("Expected preflight rejection when repository turns dirty after scan")
        } catch let error as ProjectArtifactPreflightError {
            XCTAssertEqual(error, .gitStatusChangedToDirty(projectRoot: fixture.projectRoot))
            XCTAssertEqual(error.errorDescription?.contains("重新扫描"), true)
        }
    }

    func testProjectArtifactPreflightChecksOpenFilesDormantPreconditionsAndPassesWhenUnchanged() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-45 * 86_400)
        let oldCommitDate = now.addingTimeInterval(-60 * 86_400)
        let fixture = try makeProjectArtifactCandidateFixture(
            sourceModifiedAt: staleDate,
            lastCommitAt: oldCommitDate
        )

        // 1. Open file inside artifact rejects with `.activeFile`.
        let openFile = fixture.artifactDir.appendingPathComponent("artifact.bin")
        do {
            try await CleanupActivityPreflight.validate(
                candidate: fixture.candidate,
                openFileSnapshot: .success([self.openFile(openFile, processID: 321, command: "cargo")]),
                gitStatusProbe: { _ in .clean },
                now: now
            )
            XCTFail("Expected activeFile rejection for open project artifact")
        } catch let error as CleanupActivityError {
            XCTAssertEqual(
                error,
                .activeFile(path: openFile.standardizedFileURL.path, processName: "cargo", processID: 321)
            )
        }

        // 2. Dormant candidate whose repo gained a fresh commit after scan is rejected with `.gitActivityChanged`.
        let recentCommitDate = now.addingTimeInterval(-2 * 86_400)
        do {
            try await CleanupActivityPreflight.validate(
                candidate: fixture.candidate,
                openFileSnapshot: .success([]),
                gitStatusProbe: { _ in .clean },
                gitActivityProbe: { _ in
                    ProjectGitActivity(state: .available, lastCommitAt: recentCommitDate)
                },
                now: now
            )
            XCTFail("Expected gitActivityChanged rejection when a recent commit appears")
        } catch let error as ProjectArtifactPreflightError {
            XCTAssertEqual(
                error,
                .gitActivityChanged(
                    projectRoot: fixture.projectRoot,
                    scannedLastCommitAt: oldCommitDate,
                    currentActivity: ProjectGitActivity(state: .available, lastCommitAt: recentCommitDate)
                )
            )
        }

        // 3. Same commit timestamp, but stricter dormant threshold makes candidate hot -> `.dormantPreconditionNoLongerMet`.
        do {
            try await CleanupActivityPreflight.validate(
                candidate: fixture.candidate,
                openFileSnapshot: .success([]),
                gitStatusProbe: { _ in .clean },
                gitActivityProbe: { _ in
                    ProjectGitActivity(state: .available, lastCommitAt: oldCommitDate)
                },
                dormantThresholdDays: 90,
                now: now
            )
            XCTFail("Expected dormantPreconditionNoLongerMet when threshold exceeds elapsed inactivity")
        } catch let error as ProjectArtifactPreflightError {
            XCTAssertEqual(
                error,
                .dormantPreconditionNoLongerMet(
                    currentTier: .hot,
                    reasons: [.recentCommit, .recentSourceChange]
                )
            )
        }

        // 4. Empty repo (`lastCommitAt == nil`) that receives its first commit after scan -> `.gitActivityChanged`.
        let emptyEvidence = ProjectArtifactEvidence(
            workspaceRoot: fixture.workspaceRoot,
            projectRoot: fixture.projectRoot,
            projectName: "cold-rust",
            ecosystem: .rust,
            manifestFilename: "Cargo.toml",
            artifactDirectoryName: "target",
            newestSourceModifiedAt: staleDate,
            inactiveDays: 45,
            gitStatus: .clean,
            isGitWorktree: false,
            lastCommitAt: nil,
            activityTier: .unknown,
            tierReasons: [.noCommits]
        )
        let emptyRepoCandidate = CleanupCandidate(
            name: fixture.candidate.name,
            url: fixture.candidate.url,
            kind: .projectArtifact,
            allocatedBytes: fixture.candidate.allocatedBytes,
            modifiedAt: staleDate,
            isRecommended: false,
            detail: fixture.candidate.detail,
            fileIdentity: fixture.candidate.fileIdentity,
            projectArtifactEvidence: emptyEvidence
        )
        do {
            try await CleanupActivityPreflight.validate(
                candidate: emptyRepoCandidate,
                openFileSnapshot: .success([]),
                gitStatusProbe: { _ in .clean },
                gitActivityProbe: { _ in
                    ProjectGitActivity(state: .available, lastCommitAt: recentCommitDate)
                },
                now: now
            )
            XCTFail("Expected rejection when an empty repo gains its first commit after scan")
        } catch let error as ProjectArtifactPreflightError {
            XCTAssertEqual(
                error,
                .gitActivityChanged(
                    projectRoot: fixture.projectRoot,
                    scannedLastCommitAt: nil,
                    currentActivity: ProjectGitActivity(state: .available, lastCommitAt: recentCommitDate)
                )
            )
        }

        // 5. Still clean, no open files, same commit, still dormant -> preflight passes.
        try await CleanupActivityPreflight.validate(
            candidate: fixture.candidate,
            openFileSnapshot: .success([]),
            gitStatusProbe: { _ in .clean },
            gitActivityProbe: { _ in
                ProjectGitActivity(state: .available, lastCommitAt: oldCommitDate)
            },
            now: now
        )
    }

    func testDefaultGitProbesRejectDormantCandidateAfterNewCleanCommit() async throws {
        let now = Date()
        let oldEpoch = Int64(now.addingTimeInterval(-45 * 86_400).timeIntervalSince1970)
        let staleDate = Date(timeIntervalSince1970: TimeInterval(oldEpoch))
        let fixture = try makeRealGitDormantCandidateFixture(commitEpoch: oldEpoch, sourceModifiedAt: staleDate)

        // Baseline: unchanged real git repository passes with default `/usr/bin/git` probes.
        try await CleanupActivityPreflight.validate(
            candidate: fixture.candidate,
            openFileSnapshot: .success([]),
            now: now
        )
        let baselinePartition = await CleanupActivityPreflight.partitionForExecution(
            candidates: [fixture.candidate],
            openFileSnapshot: .success([]),
            now: now
        )
        XCTAssertEqual(baselinePartition.eligibleCandidates, [fixture.candidate])
        XCTAssertTrue(baselinePartition.skippedProjectArtifacts.isEmpty)

        // Append a brand-new CLEAN commit (`git status` stays `.clean`).
        let freshEpoch = Int64(now.timeIntervalSince1970)
        try runGit(
            ["commit", "--allow-empty", "-m", "New clean activity after scan"],
            in: fixture.projectRoot,
            extraEnv: [
                "GIT_AUTHOR_DATE": "\(freshEpoch) +0000",
                "GIT_COMMITTER_DATE": "\(freshEpoch) +0000"
            ]
        )
        let liveStatus = await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(fixture.projectRoot)
        XCTAssertEqual(liveStatus, .clean, "Repo must remain clean after --allow-empty commit")

        // Default probes (no mock gitStatusProbe / gitActivityProbe) MUST reject via `validate(candidate:)`.
        do {
            try await CleanupActivityPreflight.validate(candidate: fixture.candidate)
            XCTFail("Expected default gitActivityProbe to reject candidate after a new clean commit")
        } catch let error as ProjectArtifactPreflightError {
            if case let .gitActivityChanged(projectRoot, scannedLastCommitAt, currentActivity) = error {
                XCTAssertEqual(projectRoot, fixture.projectRoot.standardizedFileURL)
                XCTAssertEqual(scannedLastCommitAt, staleDate)
                XCTAssertEqual(currentActivity.state, .available)
                XCTAssertEqual(currentActivity.lastCommitAt, Date(timeIntervalSince1970: TimeInterval(freshEpoch)))
            } else {
                XCTFail("Unexpected preflight error: \(error)")
            }
        }

        // Default probes MUST partition the candidate out into `skippedProjectArtifacts`.
        let partition = await CleanupActivityPreflight.partitionForExecution(candidates: [fixture.candidate])
        XCTAssertTrue(partition.eligibleCandidates.isEmpty)
        XCTAssertEqual(partition.skippedProjectArtifacts.count, 1)
        XCTAssertEqual(partition.skippedProjectArtifacts.first?.candidate, fixture.candidate)
        if case .preflight(.gitActivityChanged)? = partition.skippedProjectArtifacts.first?.reason {
            // Expected.
        } else {
            XCTFail("Unexpected skip reason: \(String(describing: partition.skippedProjectArtifacts.first?.reason))")
        }
    }

    func testDefaultGitProbesPartitionRejectsDirtyProjectWhileKeepingOtherCandidates() async throws {
        let now = Date()
        let oldEpoch = Int64(now.addingTimeInterval(-45 * 86_400).timeIntervalSince1970)
        let staleDate = Date(timeIntervalSince1970: TimeInterval(oldEpoch))
        let fixture = try makeRealGitDormantCandidateFixture(commitEpoch: oldEpoch, sourceModifiedAt: staleDate)

        // Create a non-projectArtifact sibling candidate in the same batch.
        let installerURL = fixture.workspaceRoot.appendingPathComponent("Archive.dmg")
        try Data("dmg".utf8).write(to: installerURL)
        let nonArtifactCandidate = CleanupCandidate(
            name: "Archive.dmg",
            url: installerURL,
            kind: .installer,
            allocatedBytes: 4_096,
            modifiedAt: staleDate,
            isRecommended: false,
            detail: "旧安装包"
        )

        // Mutate the real repository with an untracked file so `git status` turns `.dirty`.
        try Data("uncommitted work\n".utf8).write(
            to: fixture.projectRoot.appendingPathComponent("WIP.txt")
        )

        // Default probes (no mock gitStatusProbe / gitActivityProbe) MUST reject `validate(candidate:)`.
        do {
            try await CleanupActivityPreflight.validate(candidate: fixture.candidate)
            XCTFail("Expected default gitStatusProbe to reject dirty repository")
        } catch let error as ProjectArtifactPreflightError {
            XCTAssertEqual(error, .gitStatusChangedToDirty(projectRoot: fixture.projectRoot.standardizedFileURL))
        }

        // `partitionForExecution` skips the dirty project artifact while keeping the non-projectArtifact candidate.
        let partition = await CleanupActivityPreflight.partitionForExecution(
            candidates: [fixture.candidate, nonArtifactCandidate]
        )
        XCTAssertEqual(partition.eligibleCandidates, [nonArtifactCandidate])
        XCTAssertEqual(partition.skippedProjectArtifacts.count, 1)
        XCTAssertEqual(partition.skippedProjectArtifacts.first?.candidate, fixture.candidate)
        XCTAssertEqual(
            partition.skippedProjectArtifacts.first?.reason,
            .preflight(.gitStatusChangedToDirty(projectRoot: fixture.projectRoot.standardizedFileURL))
        )
    }

    func testPartitionForExecutionCachesGitProbesPerRepositoryRoot() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-45 * 86_400)
        let oldCommitDate = now.addingTimeInterval(-60 * 86_400)
        let fixture = try makeProjectArtifactCandidateFixture(
            sourceModifiedAt: staleDate,
            lastCommitAt: oldCommitDate
        )

        // Add a second artifact directory inside the same repository.
        let secondArtifactDir = fixture.projectRoot.appendingPathComponent(".gradle", isDirectory: true)
        try FileManager.default.createDirectory(at: secondArtifactDir, withIntermediateDirectories: true)
        try Data(repeating: 0x33, count: 4_096).write(to: secondArtifactDir.appendingPathComponent("cache.bin"))
        let secondIdentity = try CleanupFileIdentity.captureDirectory(at: secondArtifactDir)
        let secondEvidence = ProjectArtifactEvidence(
            workspaceRoot: fixture.workspaceRoot,
            projectRoot: fixture.projectRoot,
            projectName: "cold-rust",
            ecosystem: .gradle,
            manifestFilename: "build.gradle",
            artifactDirectoryName: ".gradle",
            newestSourceModifiedAt: staleDate,
            inactiveDays: 45,
            gitStatus: .clean,
            isGitWorktree: false,
            lastCommitAt: oldCommitDate,
            activityTier: .dormant,
            tierReasons: [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
        )
        let secondCandidate = CleanupCandidate(
            name: "cold-rust · .gradle",
            url: secondArtifactDir,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: staleDate,
            isRecommended: false,
            detail: "Gradle 构建产物",
            fileIdentity: secondIdentity,
            projectArtifactEvidence: secondEvidence
        )

        let statusCounter = ProbeCounter()
        let activityCounter = ProbeCounter()
        let partition = await CleanupActivityPreflight.partitionForExecution(
            candidates: [fixture.candidate, secondCandidate],
            openFileSnapshot: .success([]),
            gitStatusProbe: { _ in
                statusCounter.next()
                return .clean
            },
            gitActivityProbe: { _ in
                activityCounter.next()
                return ProjectGitActivity(state: .available, lastCommitAt: oldCommitDate)
            },
            now: now
        )

        XCTAssertEqual(partition.eligibleCandidates.count, 2)
        XCTAssertTrue(partition.skippedProjectArtifacts.isEmpty)
        XCTAssertEqual(statusCounter.value, 1, "gitStatusProbe must be cached per repo root within one batch")
        XCTAssertEqual(activityCounter.value, 1, "gitActivityProbe must be cached per repo root within one batch")
    }

    func testPreflightRejectsHotIntermediateBandCleanWorktreeCandidate() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let intermediateSourceDate = now.addingTimeInterval(-20 * 86_400)
        let oldCommitDate = now.addingTimeInterval(-45 * 86_400)

        let sandbox = try makeTemporaryDirectory()
        let workspaceRoot = sandbox.appendingPathComponent("Workspace", isDirectory: true)
        let projectRoot = workspaceRoot.appendingPathComponent("mid-worktree", isDirectory: true)
        let artifactDir = projectRoot.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: artifactDir, withIntermediateDirectories: true)

        let worktreeGitFile = projectRoot.appendingPathComponent(".git")
        try Data("gitdir: ../../.git/worktrees/mid-worktree\n".utf8).write(to: worktreeGitFile)
        try FileManager.default.setAttributes([.modificationDate: intermediateSourceDate], ofItemAtPath: worktreeGitFile.path)

        let manifest = projectRoot.appendingPathComponent("Package.swift")
        try Data("// swift-tools-version: 5.9\n".utf8).write(to: manifest)
        try FileManager.default.setAttributes([.modificationDate: intermediateSourceDate], ofItemAtPath: manifest.path)

        let artifactFile = artifactDir.appendingPathComponent("artifact.bin")
        try Data(repeating: 0x44, count: 4_096).write(to: artifactFile)
        try FileManager.default.setAttributes([.modificationDate: intermediateSourceDate], ofItemAtPath: artifactFile.path)

        let identity = try CleanupFileIdentity.captureDirectory(at: artifactDir)
        let evidence = ProjectArtifactEvidence(
            workspaceRoot: workspaceRoot,
            projectRoot: projectRoot,
            projectName: "mid-worktree",
            ecosystem: .swift,
            manifestFilename: "Package.swift",
            artifactDirectoryName: ".build",
            newestSourceModifiedAt: intermediateSourceDate,
            inactiveDays: 20,
            gitStatus: .clean,
            isGitWorktree: true,
            lastCommitAt: oldCommitDate,
            activityTier: .hot,
            tierReasons: [.recentSourceChange]
        )
        let candidate = CleanupCandidate(
            name: "mid-worktree · .build",
            url: artifactDir,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: intermediateSourceDate,
            isRecommended: false,
            detail: "Swift 构建产物 · 源码 20 天未变动 · Git Worktree",
            fileIdentity: identity,
            projectArtifactEvidence: evidence
        )

        do {
            try await CleanupActivityPreflight.validate(
                candidate: candidate,
                openFileSnapshot: .success([]),
                gitStatusProbe: { _ in .clean },
                gitActivityProbe: { _ in
                    ProjectGitActivity(state: .available, lastCommitAt: oldCommitDate)
                },
                now: now
            )
            XCTFail("Expected hotArtifactProtected rejection for clean .hot intermediate-band worktree candidate")
        } catch let error as ProjectArtifactPreflightError {
            XCTAssertEqual(error, .hotArtifactProtected(reasons: [.recentSourceChange]))
            XCTAssertEqual(error.errorDescription?.contains("热保护"), true)
            XCTAssertEqual(error.errorDescription?.contains(ProjectArtifactTierReason.recentSourceChange.rawValue), true)
        }

        let partition = await CleanupActivityPreflight.partitionForExecution(
            candidates: [candidate],
            openFileSnapshot: .success([]),
            gitStatusProbe: { _ in .clean },
            gitActivityProbe: { _ in
                ProjectGitActivity(state: .available, lastCommitAt: oldCommitDate)
            },
            now: now
        )
        XCTAssertTrue(partition.eligibleCandidates.isEmpty)
        XCTAssertEqual(partition.skippedProjectArtifacts.count, 1)
        XCTAssertEqual(partition.skippedProjectArtifacts.first?.candidate, candidate)
        XCTAssertEqual(
            partition.skippedProjectArtifacts.first?.reason,
            .preflight(.hotArtifactProtected(reasons: [.recentSourceChange]))
        )
    }

    func testPreflightRejectsNonGitUnknownCandidateWhenSourceBecomesHotAfterScan() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-45 * 86_400)

        let sandbox = try makeTemporaryDirectory()
        let workspaceRoot = sandbox.appendingPathComponent("Workspace", isDirectory: true)
        let projectRoot = workspaceRoot.appendingPathComponent("plain-node", isDirectory: true)
        let sourceDir = projectRoot.appendingPathComponent("src", isDirectory: true)
        let artifactDir = projectRoot.appendingPathComponent("node_modules", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: artifactDir, withIntermediateDirectories: true)

        let manifest = projectRoot.appendingPathComponent("package.json")
        try Data("{\"name\":\"plain-node\"}\n".utf8).write(to: manifest)
        let sourceFile = sourceDir.appendingPathComponent("index.ts")
        try Data("export const v = 1;\n".utf8).write(to: sourceFile)
        let artifactFile = artifactDir.appendingPathComponent("dep.js")
        try Data(repeating: 0x22, count: 4_096).write(to: artifactFile)

        for url in [manifest, sourceFile, artifactFile, artifactDir] {
            try FileManager.default.setAttributes([.modificationDate: staleDate], ofItemAtPath: url.path)
        }

        let identity = try CleanupFileIdentity.captureDirectory(at: artifactDir)
        let evidence = ProjectArtifactEvidence(
            workspaceRoot: workspaceRoot,
            projectRoot: projectRoot,
            projectName: "plain-node",
            ecosystem: .node,
            manifestFilename: "package.json",
            artifactDirectoryName: "node_modules",
            newestSourceModifiedAt: staleDate,
            inactiveDays: 45,
            gitStatus: .notGitRepository,
            isGitWorktree: false,
            lastCommitAt: nil,
            activityTier: .unknown,
            tierReasons: [.notGitRepository]
        )
        let candidate = CleanupCandidate(
            name: "plain-node · node_modules",
            url: artifactDir,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: staleDate,
            isRecommended: false,
            detail: "Node 构建产物 · 源码 45 天未变动",
            fileIdentity: identity,
            projectArtifactEvidence: evidence
        )

        // Baseline: unchanged stale non-git `.unknown` candidate passes preflight.
        try await CleanupActivityPreflight.validate(
            candidate: candidate,
            openFileSnapshot: .success([]),
            now: now
        )

        // Touch source file into the hot window after scan completes.
        let recentDate = now.addingTimeInterval(-3_600)
        try Data("export const v = 2;\n".utf8).write(to: sourceFile)
        try FileManager.default.setAttributes([.modificationDate: recentDate], ofItemAtPath: sourceFile.path)

        do {
            try await CleanupActivityPreflight.validate(
                candidate: candidate,
                openFileSnapshot: .success([]),
                now: now
            )
            XCTFail("Expected hotArtifactProtected rejection after non-git source file becomes hot")
        } catch let error as ProjectArtifactPreflightError {
            XCTAssertEqual(error, .hotArtifactProtected(reasons: [.recentSourceChange]))
        }

        let partition = await CleanupActivityPreflight.partitionForExecution(
            candidates: [candidate],
            openFileSnapshot: .success([]),
            now: now
        )
        XCTAssertTrue(partition.eligibleCandidates.isEmpty)
        XCTAssertEqual(partition.skippedProjectArtifacts.count, 1)
        XCTAssertEqual(partition.skippedProjectArtifacts.first?.candidate, candidate)
        XCTAssertEqual(
            partition.skippedProjectArtifacts.first?.reason,
            .preflight(.hotArtifactProtected(reasons: [.recentSourceChange]))
        )
    }

    private func makeRealGitDormantCandidateFixture(
        commitEpoch: Int64,
        sourceModifiedAt: Date
    ) throws -> (workspaceRoot: URL, projectRoot: URL, artifactDir: URL, candidate: CleanupCandidate) {
        let sandbox = try makeTemporaryDirectory()
        let workspaceRoot = sandbox.appendingPathComponent("Workspace", isDirectory: true)
        let projectRoot = workspaceRoot.appendingPathComponent("real-cold-repo", isDirectory: true)
        let artifactDir = projectRoot.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: artifactDir, withIntermediateDirectories: true)

        let manifest = projectRoot.appendingPathComponent("Cargo.toml")
        try Data("[package]\nname = \"real-cold-repo\"\n".utf8).write(to: manifest)
        let gitignore = projectRoot.appendingPathComponent(".gitignore")
        try Data("target/\n".utf8).write(to: gitignore)
        let artifactFile = artifactDir.appendingPathComponent("artifact.bin")
        try Data(repeating: 0x66, count: 4_096).write(to: artifactFile)

        try runGit(["init"], in: projectRoot)
        try runGit(["config", "user.name", "CleanNest Fixture"], in: projectRoot)
        try runGit(["config", "user.email", "fixture@example.invalid"], in: projectRoot)
        try runGit(["add", "Cargo.toml", ".gitignore"], in: projectRoot)
        try runGit(
            ["commit", "-m", "Old dormant commit"],
            in: projectRoot,
            extraEnv: [
                "GIT_AUTHOR_DATE": "\(commitEpoch) +0000",
                "GIT_COMMITTER_DATE": "\(commitEpoch) +0000"
            ]
        )

        for url in [manifest, gitignore, artifactFile, artifactDir] {
            try FileManager.default.setAttributes([.modificationDate: sourceModifiedAt], ofItemAtPath: url.path)
        }

        let identity = try CleanupFileIdentity.captureDirectory(at: artifactDir)
        let commitDate = Date(timeIntervalSince1970: TimeInterval(commitEpoch))
        let evidence = ProjectArtifactEvidence(
            workspaceRoot: workspaceRoot,
            projectRoot: projectRoot,
            projectName: "real-cold-repo",
            ecosystem: .rust,
            manifestFilename: "Cargo.toml",
            artifactDirectoryName: "target",
            newestSourceModifiedAt: sourceModifiedAt,
            inactiveDays: 45,
            gitStatus: .clean,
            isGitWorktree: false,
            lastCommitAt: commitDate,
            activityTier: .dormant,
            tierReasons: [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
        )
        let candidate = CleanupCandidate(
            name: "real-cold-repo · target",
            url: artifactDir,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: sourceModifiedAt,
            isRecommended: false,
            detail: "Rust 构建产物",
            fileIdentity: identity,
            projectArtifactEvidence: evidence
        )
        return (workspaceRoot, projectRoot, artifactDir, candidate)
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

    private func makeProjectArtifactCandidateFixture(
        sourceModifiedAt: Date,
        lastCommitAt: Date
    ) throws -> (workspaceRoot: URL, projectRoot: URL, artifactDir: URL, candidate: CleanupCandidate) {
        let sandbox = try makeTemporaryDirectory()
        let workspaceRoot = sandbox.appendingPathComponent("Workspace", isDirectory: true)
        let projectRoot = workspaceRoot.appendingPathComponent("cold-rust", isDirectory: true)
        let artifactDir = projectRoot.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: artifactDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectRoot.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)

        let manifest = projectRoot.appendingPathComponent("Cargo.toml")
        try Data("[package]\nname = \"cold-rust\"\n".utf8).write(to: manifest)
        try FileManager.default.setAttributes([.modificationDate: sourceModifiedAt], ofItemAtPath: manifest.path)

        let artifactFile = artifactDir.appendingPathComponent("artifact.bin")
        try Data(repeating: 0x55, count: 4_096).write(to: artifactFile)
        try FileManager.default.setAttributes([.modificationDate: sourceModifiedAt], ofItemAtPath: artifactFile.path)

        let identity = try CleanupFileIdentity.captureDirectory(at: artifactDir)
        let evidence = ProjectArtifactEvidence(
            workspaceRoot: workspaceRoot,
            projectRoot: projectRoot,
            projectName: "cold-rust",
            ecosystem: .rust,
            manifestFilename: "Cargo.toml",
            artifactDirectoryName: "target",
            newestSourceModifiedAt: sourceModifiedAt,
            inactiveDays: 45,
            gitStatus: .clean,
            isGitWorktree: false,
            lastCommitAt: lastCommitAt,
            activityTier: .dormant,
            tierReasons: [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean]
        )
        let candidate = CleanupCandidate(
            name: "cold-rust · target",
            url: artifactDir,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: sourceModifiedAt,
            isRecommended: false,
            detail: "Rust 构建产物",
            fileIdentity: identity,
            projectArtifactEvidence: evidence
        )
        return (workspaceRoot, projectRoot, artifactDir, candidate)
    }

    private func makeService(
        home: URL,
        probe: @escaping @Sendable () async -> AgentWorkspaceOpenFileProbe.Result
    ) -> TrashService {
        TrashService(
            policy: SafePathPolicy(homeDirectory: home),
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: probe,
            cleanupRecycler: { source in
                let trash = home.appendingPathComponent(".Trash", isDirectory: true)
                try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
                let destination = trash.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: destination)
                return destination
            }
        )
    }

    private func makeCandidateFixture(
        isDirectory: Bool = false,
        personalFile: Bool = false
    ) throws -> (home: URL, target: URL, candidate: CleanupCandidate) {
        let home = try makeTemporaryDirectory()
        let target = personalFile
            ? home.appendingPathComponent("Downloads/old-download.dat")
            : home.appendingPathComponent("Library/Caches/com.example.tests/cache.dat")
        if isDirectory {
            let directory = personalFile
                ? home.appendingPathComponent("Downloads/OldCache", isDirectory: true)
                : home.appendingPathComponent("Library/Caches/com.example.tests", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try writeFile(directory.appendingPathComponent("cache.dat"))
            let candidate = CleanupCandidate(
                name: directory.lastPathComponent,
                url: directory,
                kind: personalFile ? .archive : .appCache,
                allocatedBytes: 4,
                modifiedAt: nil,
                isRecommended: true,
                detail: "可丢弃测试目录"
            )
            return (home, directory, candidate)
        }

        try writeFile(target)
        let identity = personalFile ? try CleanupFileIdentity.capture(at: target) : nil
        let candidate = CleanupCandidate(
            name: target.lastPathComponent,
            url: target,
            kind: personalFile ? .archive : .appCache,
            allocatedBytes: 4,
            modifiedAt: nil,
            isRecommended: true,
            detail: "可丢弃测试文件",
            fileIdentity: identity
        )
        return (home, target, candidate)
    }

    private func openFile(
        _ url: URL,
        processID: Int32 = 99,
        command: String = "TestProcess"
    ) -> AgentWorkspaceOpenFile {
        AgentWorkspaceOpenFile(processID: processID, commandName: command, path: url.path)
    }

    private func writeFile(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("test".utf8).write(to: url)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestActivityTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }
}

private final class ProbeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var invocation = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return invocation
    }

    @discardableResult
    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        invocation += 1
        return invocation
    }
}

private extension AgentWorkspaceOpenFileProbe.Result {
    static func success(_ records: [AgentWorkspaceOpenFile]) -> Self {
        self.init(records: records, succeeded: true, diagnostic: "fixture: complete open-file table")
    }

    static func failure(_ diagnostic: String) -> Self {
        self.init(records: [], succeeded: false, diagnostic: diagnostic)
    }
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}

private func XCTUnwrapAsync<T>(
    _ value: @autoclosure () async -> T?,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line
) async throws -> T {
    let unwrapped = await value()
    return try XCTUnwrap(unwrapped, message(), file: file, line: line)
}

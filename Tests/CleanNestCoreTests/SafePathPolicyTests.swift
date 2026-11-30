import Foundation
import XCTest
@testable import CleanNestCore

final class SafePathPolicyTests: XCTestCase {
    func testCleanupScannerRuleRootsHaveFullSafePathPolicyParity() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-Parity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let scanner = CleanupScanner(homeDirectory: home)
        let policy = SafePathPolicy(homeDirectory: home)
        let ruleRoots = scanner.ruleRoots(includeApplicationCaches: true)
        XCTAssertFalse(ruleRoots.isEmpty)

        for root in ruleRoots {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let sampleChild = root.appendingPathComponent("sample-cache-entry", isDirectory: false)
            try Data("cache".utf8).write(to: sampleChild)

            XCTAssertNoThrow(
                try policy.validateCleanupTarget(sampleChild),
                "SafePathPolicy.cleanupRoots must permit descendants of CleanupScanner root: \(root.path)"
            )
            let resolved = try policy.resolvedCleanupTarget(sampleChild)
            XCTAssertEqual(resolved.path, sampleChild.resolvingSymlinksInPath().standardizedFileURL.path)
        }
    }

    func testSafePathPolicyPermitsCargoRegistryCacheDescendantsOnly() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-Cargo-\(UUID().uuidString)", isDirectory: true)
        let cargoCacheRoot = home.appendingPathComponent(".cargo/registry/cache", isDirectory: true)
        let cargoCrateDir = cargoCacheRoot.appendingPathComponent("index.crates.io-test", isDirectory: true)
        let cargoCrateFile = cargoCrateDir.appendingPathComponent("serde-1.0.crate", isDirectory: false)
        let cargoBinDir = home.appendingPathComponent(".cargo/bin", isDirectory: true)
        let cargoBinFile = cargoBinDir.appendingPathComponent("rustc", isDirectory: false)
        let cargoSymlink = cargoCacheRoot.appendingPathComponent("escape-link", isDirectory: false)

        try FileManager.default.createDirectory(at: cargoCrateDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cargoBinDir, withIntermediateDirectories: true)
        try Data("crate".utf8).write(to: cargoCrateFile)
        try Data("bin".utf8).write(to: cargoBinFile)
        try FileManager.default.createSymbolicLink(at: cargoSymlink, withDestinationURL: cargoBinFile)
        defer { try? FileManager.default.removeItem(at: home) }

        let policy = SafePathPolicy(homeDirectory: home)

        XCTAssertNoThrow(try policy.validateCleanupTarget(cargoCrateDir))
        XCTAssertNoThrow(try policy.validateCleanupTarget(cargoCrateFile))
        XCTAssertThrowsError(try policy.validateCleanupTarget(cargoCacheRoot)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }
        XCTAssertThrowsError(try policy.validateCleanupTarget(cargoBinFile)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }
        XCTAssertThrowsError(try policy.validateCleanupTarget(cargoSymlink)) { error in
            XCTAssertEqual(error as? SafePathError, .symbolicLink)
        }
    }

    func testAgentAllocationBarWidthsFitStrictlyInsideAvailableWidthWithNinePlusAgents() {
        // Real-machine scenario: 9+ agents mixing multi-GB and tiny 1.7 MB entries
        let bytes: [Int64] = [
            5_100_000_000,
            2_400_000_000,
            980_000_000,
            420_000_000,
            110_000_000,
            45_000_000,
            12_000_000,
            4_500_000,
            1_700_000,
            600_000,
            0
        ]
        let spacing = 3.0
        for availableWidth in [120.0, 320.0, 680.0, 1_160.0] {
            let widths = AgentAllocationBarLayout.segmentWidths(
                allocatedBytes: bytes,
                availableWidth: availableWidth,
                spacing: spacing,
                minimumSegmentWidth: 6
            )
            XCTAssertEqual(widths.count, bytes.count)
            XCTAssertTrue(widths.allSatisfy { $0 > 0 })
            let totalRenderedWidth = widths.reduce(0, +) + spacing * Double(bytes.count - 1)
            XCTAssertLessThanOrEqual(
                totalRenderedWidth,
                availableWidth + 0.0001,
                "Rendered capsule segments must never overflow availableWidth=\(availableWidth)"
            )
            XCTAssertGreaterThan(widths[0], widths[1])
            XCTAssertGreaterThan(widths[1], widths[2])
        }
    }

    func testAgentWorkspaceAggregateDeltaSupportsPartialBaselineCoverage() {
        func makeAgent(
            _ provider: AgentWorkspaceProvider,
            current: Int64,
            previous: Int64?
        ) -> AgentWorkspaceAgentSnapshot {
            let artifact = AgentWorkspaceArtifact(
                id: "\(provider.rawValue):sessions",
                provider: provider,
                kind: .activeSessions,
                sourcePaths: [],
                allocatedBytes: current,
                logicalBytes: current,
                fileCount: 1,
                directoryCount: 1,
                activeFileCount: 0,
                recentlyModifiedFileCount: 0,
                oldFileCount: 0,
                previewBytes: 0,
                largestFileBytes: current,
                largestFilePath: nil,
                latestModificationDate: nil,
                disposition: .protected,
                protectionReasons: [],
                isComplete: true,
                diagnostic: nil,
                actionCandidates: []
            )
            return AgentWorkspaceAgentSnapshot(
                provider: provider,
                detected: true,
                artifacts: [artifact],
                previousAllocatedBytes: previous
            )
        }

        // 2 of 3 detected agents have a prior baseline; 1 newly detected has nil
        let partialSnapshot = AgentWorkspaceSnapshot(
            capturedAt: Date(),
            previousCapturedAt: Date().addingTimeInterval(-3_600),
            agents: [
                makeAgent(.codex, current: 2_000, previous: 1_000),
                makeAgent(.claude, current: 500, previous: 700),
                makeAgent(.kimi, current: 300, previous: nil)
            ],
            alerts: [],
            openFileProbeSucceeded: true,
            diagnostic: "ok"
        )
        let partial = partialSnapshot.aggregateAllocatedBytesDelta
        XCTAssertEqual(partial?.deltaBytes, 800)
        XCTAssertEqual(partial?.comparedAgentCount, 2)
        XCTAssertEqual(partial?.totalDetectedAgentCount, 3)
        XCTAssertEqual(partial?.isPartialCoverage, true)

        // All detected agents have a prior baseline
        let fullSnapshot = AgentWorkspaceSnapshot(
            capturedAt: Date(),
            previousCapturedAt: Date().addingTimeInterval(-3_600),
            agents: [
                makeAgent(.codex, current: 2_000, previous: 1_500),
                makeAgent(.claude, current: 500, previous: 500)
            ],
            alerts: [],
            openFileProbeSucceeded: true,
            diagnostic: "ok"
        )
        let full = fullSnapshot.aggregateAllocatedBytesDelta
        XCTAssertEqual(full?.deltaBytes, 500)
        XCTAssertEqual(full?.isPartialCoverage, false)

        // None have prior baselines
        let noBaselineSnapshot = AgentWorkspaceSnapshot(
            capturedAt: Date(),
            previousCapturedAt: nil,
            agents: [makeAgent(.codex, current: 2_000, previous: nil)],
            alerts: [],
            openFileProbeSucceeded: true,
            diagnostic: "ok"
        )
        XCTAssertNil(noBaselineSnapshot.aggregateAllocatedBytesDelta)
    }

    func testRelativePastTimeAndActivityDetailCleaning() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let elevenHoursAgo = now.addingTimeInterval(-11 * 3_600)

        let zhHans = CleanNestFormatting.relativePastTime(
            from: elevenHoursAgo,
            relativeTo: now,
            locale: Locale(identifier: "zh_Hans")
        )
        XCTAssertTrue(zhHans.contains("前"), "Expected past tense marker in zh_Hans, got: \(zhHans)")

        let en = CleanNestFormatting.relativePastTime(
            from: elevenHoursAgo,
            relativeTo: now,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertTrue(en.lowercased().contains("ago"), "Expected past tense marker in en_US, got: \(en)")

        // Future clock skew still clamps to past tense
        let futureSkew = CleanNestFormatting.relativePastTime(
            from: now.addingTimeInterval(300),
            relativeTo: now,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertTrue(futureSkew.lowercased().contains("ago"))

        let rawDetail = "执行 6FFB47EA-68C5-47A2-A641-2C293F0B6B4D · 已移到废纸篓；最终 APFS 释放量待清空后复核。"
        let cleaned = ActivityEntry.cleanedDisplayDetail(rawDetail)
        XCTAssertFalse(cleaned.contains("6FFB47EA-68C5-47A2-A641-2C293F0B6B4D"))
        let stripped = CleanNestFormatting.strippingTrailingSentencePunctuation(cleaned)
        XCTAssertFalse(stripped.hasSuffix("。"))
        XCTAssertFalse(stripped.hasSuffix("."))
    }

    func testFilePreviewSafetyPolicyRejectsLogDirectoryAndAllowsRegularLogFile() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-PreviewLog-\(UUID().uuidString)", isDirectory: true)
        let logsRoot = home.appendingPathComponent("Library/Logs", isDirectory: true)
        let crashDir = logsRoot.appendingPathComponent("CrashReporter", isDirectory: true)
        let regularLog = logsRoot.appendingPathComponent("helper.log", isDirectory: false)
        try FileManager.default.createDirectory(at: crashDir, withIntermediateDirectories: true)
        try Data("diagnostic line\n".utf8).write(to: regularLog)
        defer { try? FileManager.default.removeItem(at: home) }

        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: crashDir), .skippedDirectory)
        XCTAssertEqual(FilePreviewSafetyPolicy.evaluate(url: regularLog), .allowed(regularLog.standardizedFileURL))
    }

    func testSafePathPolicyWorkspaceArtifactBranchEnforcesOptInAndManifestPairing() throws {
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-WorkspacePolicy-\(UUID().uuidString)", isDirectory: true)
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let workspace = home.appendingPathComponent("Code", isDirectory: true)
        let nodeProject = workspace.appendingPathComponent("web-app", isDirectory: true)
        let nodeModules = nodeProject.appendingPathComponent("node_modules", isDirectory: true)
        let srcDir = nodeProject.appendingPathComponent("src", isDirectory: true)
        let gitDir = nodeProject.appendingPathComponent(".git", isDirectory: true)
        let orphanNodeModules = workspace.appendingPathComponent("unanchored/node_modules", isDirectory: true)
        let symlinkArtifact = nodeProject.appendingPathComponent("dist", isDirectory: false)
        let outsideProject = home.appendingPathComponent("Outside/node_modules", isDirectory: true)

        for dir in [nodeModules, srcDir, gitDir, orphanNodeModules, outsideProject] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(repeating: 0x41, count: 1_024).write(to: dir.appendingPathComponent("payload.bin"))
        }
        try Data("{}".utf8).write(to: nodeProject.appendingPathComponent("package.json"))
        try Data("{}".utf8).write(to: home.appendingPathComponent("Outside/package.json"))
        try FileManager.default.createSymbolicLink(at: symlinkArtifact, withDestinationURL: srcDir)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        // Protected roots must never be accepted as workspace roots.
        XCTAssertFalse(SafePathPolicy.isAllowedWorkspaceRoot(URL(fileURLWithPath: "/"), homeDirectory: home))
        XCTAssertFalse(SafePathPolicy.isAllowedWorkspaceRoot(home, homeDirectory: home))
        XCTAssertTrue(SafePathPolicy.isAllowedWorkspaceRoot(workspace, homeDirectory: home))

        // Without opt-in, workspace artifacts are strictly refused.
        let defaultPolicy = SafePathPolicy(homeDirectory: home)
        XCTAssertThrowsError(try defaultPolicy.validateWorkspaceArtifactTarget(nodeModules)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }

        // With opt-in, only exact manifest-anchored sibling build dirs inside the root pass.
        let optedInPolicy = SafePathPolicy(homeDirectory: home, optedInWorkspaceRoots: [workspace])
        XCTAssertNoThrow(try optedInPolicy.validateWorkspaceArtifactTarget(nodeModules))
        XCTAssertNoThrow(try optedInPolicy.revalidateBeforeMutation(nodeModules, allowWorkspaceArtifact: true))
        XCTAssertThrowsError(try optedInPolicy.revalidateBeforeMutation(nodeModules, allowWorkspaceArtifact: false)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }

        // Source directories, .git, unanchored dirs, symlinks, and outside-root dirs are all refused.
        XCTAssertThrowsError(try optedInPolicy.validateWorkspaceArtifactTarget(srcDir)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }
        XCTAssertThrowsError(try optedInPolicy.validateWorkspaceArtifactTarget(gitDir)) { error in
            XCTAssertEqual(error as? SafePathError, .protectedPath)
        }
        XCTAssertThrowsError(try optedInPolicy.validateWorkspaceArtifactTarget(orphanNodeModules)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }
        XCTAssertThrowsError(try optedInPolicy.validateWorkspaceArtifactTarget(symlinkArtifact)) { error in
            XCTAssertEqual(error as? SafePathError, .symbolicLink)
        }
        XCTAssertThrowsError(try optedInPolicy.validateWorkspaceArtifactTarget(outsideProject)) { error in
            XCTAssertEqual(error as? SafePathError, .outsideAllowedRoots)
        }
    }

    func testWorkspaceArtifactTrashFirstAndRestoreRevalidatesInodeIdentity() async throws {
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-WorkspaceTrash-\(UUID().uuidString)", isDirectory: true)
        let home = sandbox.appendingPathComponent("Home", isDirectory: true)
        let trashDir = home.appendingPathComponent(".Trash", isDirectory: true)
        let workspace = home.appendingPathComponent("Projects", isDirectory: true)
        let project = workspace.appendingPathComponent("swift-pkg", isDirectory: true)
        let buildDir = project.appendingPathComponent(".build", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)
        try Data("// swift-tools-version: 5.9".utf8).write(to: project.appendingPathComponent("Package.swift"))
        try Data(repeating: 0x55, count: 4_096).write(to: buildDir.appendingPathComponent("artifact.o"))
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let identity = try CleanupFileIdentity.captureDirectory(at: buildDir)
        let evidence = ProjectArtifactEvidence(
            workspaceRoot: workspace,
            projectRoot: project,
            projectName: "swift-pkg",
            ecosystem: .swift,
            manifestFilename: "Package.swift",
            artifactDirectoryName: ".build",
            newestSourceModifiedAt: Date().addingTimeInterval(-30 * 86_400),
            inactiveDays: 30,
            gitStatus: .clean,
            isGitWorktree: false
        )
        let candidate = CleanupCandidate(
            name: "swift-pkg · .build",
            url: buildDir,
            kind: .projectArtifact,
            allocatedBytes: 4_096,
            modifiedAt: evidence.newestSourceModifiedAt,
            isRecommended: false,
            detail: "Swift build artifact",
            fileIdentity: identity,
            projectArtifactEvidence: evidence
        )

        let policy = SafePathPolicy(homeDirectory: home, optedInWorkspaceRoots: [workspace])
        let cleanProbe = AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok")
        let trashService = TrashService(
            policy: policy,
            applicationRecycler: { _ in nil },
            dependencyRecycler: { _ in nil },
            cleanupActivityProbe: { cleanProbe },
            cleanupRecycler: { source in
                let dest = trashDir.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: dest)
                return dest
            }
        )

        let record = CleanupExecutionRecord(candidates: [candidate], freeBytesBefore: 1_000_000)
        let outcomes = await trashService.trashCleanupCandidates([candidate])
        XCTAssertEqual(outcomes.count, 1)
        XCTAssertTrue(outcomes[0].succeeded, "Expected manifest-anchored workspace artifact to move to Trash: \(outcomes[0].errorDescription ?? "")")
        XCTAssertFalse(FileManager.default.fileExists(atPath: buildDir.path))

        let completed = record.applying(outcomes: outcomes, trashDirectory: trashDir, freeBytesAfter: 1_000_000)
        XCTAssertEqual(completed.items.first?.status, .movedToTrash)

        // Restore must succeed only when the workspace root is opted-in and manifest remains present.
        let restoreWithoutOptIn = CleanupRestoreService(homeDirectory: home, trashDirectory: trashDir)
        let rejectedRestore = restoreWithoutOptIn.restore(completed.items[0])
        XCTAssertEqual(rejectedRestore.status, .restoreFailed)

        let restoreWithOptIn = CleanupRestoreService(
            homeDirectory: home,
            trashDirectory: trashDir,
            optedInWorkspaceRoots: [workspace]
        )
        let restored = restoreWithOptIn.restore(completed.items[0])
        XCTAssertEqual(restored.status, .restored)
        XCTAssertTrue(FileManager.default.fileExists(atPath: buildDir.path))
    }
}

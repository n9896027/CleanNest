import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class CIWorkflowAuditTests: XCTestCase {
    private var workspaceRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        workspaceRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-CIWorkflowAudit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspaceRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workspaceRoot {
            Self.restorePermissionsRecursively(at: workspaceRoot)
            try? FileManager.default.removeItem(at: workspaceRoot)
        }
        try super.tearDownWithError()
    }

    // MARK: - 1. Empty Authorized Roots

    func testEmptyWorkspaceRootsReturnsNoAuthorizedWorkspace() async {
        let report = await CIWorkflowAuditor(workspaceRoots: []).audit()
        XCTAssertEqual(report.status, .noAuthorizedWorkspace)
        XCTAssertTrue(report.repositories.isEmpty)
        XCTAssertEqual(report.scannedRepositoryCount, 0)
        XCTAssertEqual(report.scannedWorkflowCount, 0)
        XCTAssertEqual(report.findingCount, 0)
    }

    // MARK: - 2. Current CI Shape vs Fast-Lane CI Shape + Internal Path Gates

    func testCurrentCIShapeFlagsOnlyMissingPathFilterAndFastLaneIsZeroFindings() async throws {
        let repoCurrent = try createGitRepo(named: "example-app-current")
        let canary = "CANARY_WORKFLOW_ENV_SECRET_9b4d"

        // Replica of current CleanNest ci.yml: pull_request + push, top-level concurrency cancel,
        // no path filter, macos-15 runner, plus canary in env.
        let currentCI = """
        name: CI

        on:
          pull_request:
          push:
            branches:
              - main
          workflow_dispatch:

        concurrency:
          group: ci-${{ github.workflow }}-${{ github.ref }}
          cancel-in-progress: true

        jobs:
          build:
            name: Build and self-test
            runs-on: macos-15
            steps:
              - name: Build
                env:
                  SECRET_TOKEN: \(canary)
                run: swift build
        """
        try writeWorkflow(in: repoCurrent, fileName: "ci.yml", content: currentCI)

        // Replica of Guide 5.2 fast-lane ci.yml: contains `git diff --no-renames --name-only`,
        // `Sources/*`, and `&&` inside `run: |`, plus expression `runs-on` with `&&`.
        let repoFastLane = try createGitRepo(named: "example-app-fastlane")
        let fastLaneCI = """
        name: CI

        on:
          pull_request:
          push:
            branches:
              - main
          workflow_dispatch:

        concurrency:
          group: ci-${{ github.workflow }}-${{ github.ref }}
          cancel-in-progress: true

        jobs:
          changes:
            name: Detect change scope
            runs-on: ubuntu-latest
            steps:
              - name: Classify changed paths
                id: scope
                env:
                  EVENT_NAME: ${{ github.event_name }}
                run: |
                  set -euo pipefail
                  count=0
                  all_docs=true
                  while IFS= read -r -d '' path; do
                    count=$((count + 1))
                    case "$path" in
                      Sources/*|Resources/*|Tests/*)
                        all_docs=false ;;
                      docs/*|*.md)
                        ;;
                      *)
                        all_docs=false ;;
                    esac
                  done < <(git diff --no-renames --name-only -z "$base" HEAD)
                  if [ "$count" -gt 0 ] && [ "$all_docs" = true ]; then
                    echo "docs_only=true"
                  fi
          build:
            name: Build and self-test
            needs: changes
            runs-on: ${{ needs.changes.outputs.docs_only == 'true' && 'ubuntu-latest' || 'macos-15' }}
            steps:
              - run: echo ok
        """
        try writeWorkflow(in: repoFastLane, fileName: "ci.yml", content: fastLaneCI)

        // Internal path gate via dorny/paths-filter & tj-actions/changed-files
        let repoActionsGate = try createGitRepo(named: "example-app-actions-gate")
        let dornyWorkflow = """
        name: Filtered
        on: [push, pull_request]
        concurrency:
          group: filtered-${{ github.ref }}
          cancel-in-progress: true
        jobs:
          check:
            runs-on: ubuntu-latest
            steps:
              - uses: dorny/paths-filter@v3
        """
        let tjWorkflow = """
        name: Changed
        on: pull_request
        concurrency:
          group: changed-${{ github.ref }}
          cancel-in-progress: true
        jobs:
          check:
            runs-on: ubuntu-latest
            steps:
              - uses: tj-actions/changed-files@v44
        """
        try writeWorkflow(in: repoActionsGate, fileName: "dorny.yml", content: dornyWorkflow)
        try writeWorkflow(in: repoActionsGate, fileName: "tj.yaml", content: tjWorkflow)

        // Dispatch + schedule only -> zero findings
        let repoManualOnly = try createGitRepo(named: "example-app-manual")
        let manualWorkflow = """
        name: Nightly
        on:
          workflow_dispatch:
          schedule:
            - cron: '0 3 * * *'
        jobs:
          nightly:
            runs-on: macos-15
            steps:
              - run: echo nightly
        """
        try writeWorkflow(in: repoManualOnly, fileName: "nightly.yml", content: manualWorkflow)

        let beforeSnapshot = try snapshotDirectoryTree(at: workspaceRoot)
        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        let afterSnapshot = try snapshotDirectoryTree(at: workspaceRoot)
        XCTAssertEqual(beforeSnapshot, afterSnapshot, "CIWorkflowAuditor must be 100% read-only")

        XCTAssertEqual(report.status, .complete)
        XCTAssertEqual(report.scannedRepositoryCount, 4)
        XCTAssertEqual(report.scannedWorkflowCount, 5)
        XCTAssertEqual(report.findingCount, 1)

        // Repo with findings must sort first.
        let firstRepo = try XCTUnwrap(report.repositories.first)
        XCTAssertEqual(firstRepo.repositoryPath, repoCurrent.path)
        XCTAssertEqual(firstRepo.findings.count, 1)

        let finding = try XCTUnwrap(firstRepo.findings.first)
        XCTAssertEqual(finding.workflowFileName, "ci.yml")
        XCTAssertEqual(finding.kind, .missingPathFilter)
        XCTAssertEqual(finding.costClass, .macOSRunner)
        XCTAssertEqual(finding.triggers, ["pull_request", "push"])
        XCTAssertEqual(finding.evidence, .verified)

        // Fast-lane, dorny/tj, and manual-only repos have 0 findings.
        let remainingRepos = report.repositories.dropFirst()
        XCTAssertTrue(remainingRepos.allSatisfy { $0.findings.isEmpty })

        // Canary in env: must NEVER appear in report JSON.
        let encoded = try String(decoding: JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains(canary), "Workflow env canary must never leak into report JSON")
    }

    // MARK: - 3. Uncertain Cases (YAML Anchors, Flow `on:`, Tab Indent, Oversized >262,144 Bytes)

    func testUncertainCasesProduceUncertainEvidence() async throws {
        let repo = try createGitRepo(named: "example-uncertain")

        // 1) Real YAML anchor & alias
        let anchorWorkflow = """
        name: Anchored
        x-defaults: &defaults
          runs-on: ubuntu-latest
        on: [push, pull_request]
        jobs:
          build:
            <<: *defaults
            steps:
              - run: echo hi
        """
        try writeWorkflow(in: repo, fileName: "1-anchor.yml", content: anchorWorkflow)

        // 2) Flow mapping `on: { push: { branches: [main] } }`
        let flowOnWorkflow = """
        name: FlowOn
        on: { push: { branches: [main] } }
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo hi
        """
        try writeWorkflow(in: repo, fileName: "2-flow.yml", content: flowOnWorkflow)

        // 3) Tab indentation
        let tabWorkflow = "name: Tabs\non:\n\tpush:\njobs:\n\tbuild:\n\t\truns-on: ubuntu-latest\n"
        try writeWorkflow(in: repo, fileName: "3-tab.yml", content: tabWorkflow)

        // 4) Oversized file (> 262,144 bytes)
        let padding = String(repeating: "# filler line\n", count: 20_000)
        let oversizedWorkflow = "name: Huge\non: push\njobs:\n  build:\n    runs-on: ubuntu-latest\n" + padding
        XCTAssertGreaterThan(oversizedWorkflow.utf8.count, Int(CIWorkflowAuditor.maximumWorkflowBytes))
        try writeWorkflow(in: repo, fileName: "4-oversized.yml", content: oversizedWorkflow)

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(report.scannedRepositoryCount, 1)
        XCTAssertEqual(report.scannedWorkflowCount, 4)

        let repoAudit = try XCTUnwrap(report.repositories.first)
        let findingsByFile = Dictionary(grouping: repoAudit.findings, by: \.workflowFileName)

        for fileName in ["1-anchor.yml", "2-flow.yml", "3-tab.yml", "4-oversized.yml"] {
            let fileFindings = try XCTUnwrap(findingsByFile[fileName], "Expected findings for \(fileName)")
            XCTAssertFalse(fileFindings.isEmpty)
            XCTAssertTrue(
                fileFindings.allSatisfy { $0.evidence == .uncertain },
                "All findings for \(fileName) must carry .uncertain evidence"
            )
        }
    }

    // MARK: - 4. Symlink Workflow & PrivacyPathDenylist Subdirectory Rejection

    func testSymlinkWorkflowAndDeniedSubdirectoryAreNotRead() async throws {
        let repo = try createGitRepo(named: "example-security")
        let workflowsDir = repo.appendingPathComponent(".github/workflows", isDirectory: true)
        try FileManager.default.createDirectory(at: workflowsDir, withIntermediateDirectories: true)

        // Symlinked workflow file pointing to a real file outside workflows -> must be skipped
        let externalYAML = workspaceRoot.appendingPathComponent("external.yml")
        try Data("on: push\njobs:\n  a:\n    runs-on: macos-15\n".utf8).write(to: externalYAML)
        try FileManager.default.createSymbolicLink(
            at: workflowsDir.appendingPathComponent("linked.yml"),
            withDestinationURL: externalYAML
        )

        // Denied directory (`my-vault`) containing a git repo with workflow -> must never be traversed
        let vaultRepo = workspaceRoot.appendingPathComponent("my-vault/secret-repo", isDirectory: true)
        try FileManager.default.createDirectory(
            at: vaultRepo.appendingPathComponent(".git", isDirectory: true),
            withIntermediateDirectories: true
        )
        try writeWorkflow(
            in: vaultRepo,
            fileName: "ci.yml",
            content: "on: push\njobs:\n  a:\n    runs-on: macos-15\n"
        )

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(report.scannedRepositoryCount, 1)
        XCTAssertEqual(report.repositories.first?.repositoryPath, repo.path)
        XCTAssertEqual(report.scannedWorkflowCount, 0)
        XCTAssertEqual(report.findingCount, 0)
    }

    // MARK: - 5. Ambiguous `on:` (`<<:`, `*alias`, `&anchor`, Tab) vs Legitimate Globs

    func testAmbiguousOnSectionWithWorkflowDispatchReturnsUncertainAndGlobsDoNotFalsePositive() async throws {
        let repo = try createGitRepo(named: "example-on-ambiguity")

        // 1) `workflow_dispatch:` + YAML merge key `<<: *pr_triggers` -> must NOT silently return []
        let mergeOn = """
        name: MergeOn
        x-triggers: &pr_triggers
          pull_request:
        on:
          workflow_dispatch:
          <<: *pr_triggers
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """
        try writeWorkflow(in: repo, fileName: "1-merge-on.yml", content: mergeOn)

        // 2) `workflow_dispatch:` + alias `*extra`
        let aliasOn = """
        name: AliasOn
        on:
          workflow_dispatch:
          push: *extra
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """
        try writeWorkflow(in: repo, fileName: "2-alias-on.yml", content: aliasOn)

        // 3) `workflow_dispatch:` + anchor `&manual_anchor`
        let anchorOn = """
        name: AnchorOn
        on:
          workflow_dispatch: &manual_anchor
            inputs: {}
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """
        try writeWorkflow(in: repo, fileName: "3-anchor-on.yml", content: anchorOn)

        // 4) `workflow_dispatch:` + Tab indent inside `on:`
        let tabOn = "name: TabOn\non:\n  workflow_dispatch:\n\tschedule:\n\t  - cron: '0 3 * * *'\njobs:\n  build:\n    runs-on: ubuntu-latest\n"
        try writeWorkflow(in: repo, fileName: "4-tab-on.yml", content: tabOn)

        // 5) Legitimate globs `'release/*'`, `Sources/**`, `'*/15 * * * *'` -> must stay `.verified` / 0 findings!
        let validGlobs = """
        name: ValidGlobs
        on:
          push:
            branches:
              - 'release/*'
            paths:
              - Sources/**
          schedule:
            - cron: '*/15 * * * *'
        concurrency:
          group: globs-${{ github.ref }}
          cancel-in-progress: true
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """
        try writeWorkflow(in: repo, fileName: "5-valid-globs.yml", content: validGlobs)

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        let repoAudit = try XCTUnwrap(report.repositories.first)
        let byFile = Dictionary(grouping: repoAudit.findings, by: \.workflowFileName)

        for ambiguousFile in ["1-merge-on.yml", "2-alias-on.yml", "3-anchor-on.yml", "4-tab-on.yml"] {
            let findings = try XCTUnwrap(byFile[ambiguousFile], "Expected uncertain findings for \(ambiguousFile)")
            XCTAssertFalse(findings.isEmpty)
            XCTAssertTrue(
                findings.allSatisfy { $0.evidence == .uncertain },
                "Ambiguous `on:` in \(ambiguousFile) must emit .uncertain findings"
            )
        }

        XCTAssertNil(byFile["5-valid-globs.yml"], "Valid globs ('release/*', Sources/**, '*/15 * * * *') must not trigger findings or false uncertainty")
    }

    // MARK: - 6. Multi-Line `runs-on:` Classification

    func testMultiLineRunsOnClassification() async throws {
        let repo = try createGitRepo(named: "example-multiline-runson")

        let macOSSeq = """
        on: pull_request
        jobs:
          build:
            runs-on:
              - macos-14
            steps:
              - run: echo hi
        """
        let selfHostedSeq = """
        on: pull_request
        jobs:
          build:
            runs-on:
              - self-hosted
              - linux
            steps:
              - run: echo hi
        """
        let groupOnly = """
        on: pull_request
        jobs:
          build:
            runs-on:
              group: my-runners
            steps:
              - run: echo hi
        """
        let emptyRunsOn = """
        on: pull_request
        jobs:
          build:
            runs-on:
            steps:
              - run: echo hi
        """
        let ubuntuSeq = """
        on: pull_request
        jobs:
          build:
            runs-on:
              - ubuntu-latest
            steps:
              - run: echo hi
        """

        try writeWorkflow(in: repo, fileName: "1-macos.yml", content: macOSSeq)
        try writeWorkflow(in: repo, fileName: "2-self-hosted.yml", content: selfHostedSeq)
        try writeWorkflow(in: repo, fileName: "3-group.yml", content: groupOnly)
        try writeWorkflow(in: repo, fileName: "4-empty.yml", content: emptyRunsOn)
        try writeWorkflow(in: repo, fileName: "5-ubuntu.yml", content: ubuntuSeq)

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        let repoAudit = try XCTUnwrap(report.repositories.first)
        let byFile = Dictionary(grouping: repoAudit.findings, by: \.workflowFileName)

        XCTAssertEqual(byFile["1-macos.yml"]?.first?.costClass, .macOSRunner)
        XCTAssertEqual(byFile["2-self-hosted.yml"]?.first?.costClass, .unknown)
        XCTAssertEqual(byFile["3-group.yml"]?.first?.costClass, .unknown)
        XCTAssertEqual(byFile["4-empty.yml"]?.first?.costClass, .unknown)
        XCTAssertEqual(byFile["5-ubuntu.yml"]?.first?.costClass, .standardRunner)
    }

    // MARK: - 7. Dynamic `cancel-in-progress: ${{ ... }}` & Multi-Job Concurrency Completeness

    func testDynamicCancelInProgressAndMultiJobConcurrencyRules() async throws {
        let repo = try createGitRepo(named: "example-concurrency")

        // 1) Top-level dynamic expression -> `.uncertain` (never `.verified`)
        let dynamicTop = """
        on:
          pull_request:
            paths: ['Sources/**']
        concurrency:
          group: ci-${{ github.ref }}
          cancel-in-progress: ${{ github.ref != 'refs/heads/main' }}
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """
        try writeWorkflow(in: repo, fileName: "1-dynamic-top.yml", content: dynamicTop)

        // 2) Job-level dynamic expression -> `.uncertain`
        let dynamicJob = """
        on:
          pull_request:
            paths: ['Sources/**']
        jobs:
          build:
            runs-on: ubuntu-latest
            concurrency:
              group: build-${{ github.ref }}
              cancel-in-progress: ${{ !github.event.pull_request.draft }}
            steps:
              - run: echo ok
        """
        try writeWorkflow(in: repo, fileName: "2-dynamic-job.yml", content: dynamicJob)

        // 3) Multi-job workflow where only job_a sets concurrency -> NOT exempt, `.verified` missingConcurrencyCancel
        let partialMultiJob = """
        on:
          pull_request:
            paths: ['Sources/**']
        jobs:
          job_a:
            runs-on: ubuntu-latest
            concurrency:
              group: a-${{ github.ref }}
              cancel-in-progress: true
            steps:
              - run: echo a
          job_b:
            runs-on: ubuntu-latest
            steps:
              - run: echo b
        """
        try writeWorkflow(in: repo, fileName: "3-partial-multijob.yml", content: partialMultiJob)

        // 4) Multi-job workflow where ALL jobs set `cancel-in-progress: true` -> exempt (0 findings)
        let fullMultiJob = """
        on:
          pull_request:
            paths: ['Sources/**']
        jobs:
          job_a:
            runs-on: ubuntu-latest
            concurrency:
              group: a-${{ github.ref }}
              cancel-in-progress: true
            steps:
              - run: echo a
          job_b:
            runs-on: ubuntu-latest
            concurrency:
              group: b-${{ github.ref }}
              cancel-in-progress: true
            steps:
              - run: echo b
        """
        try writeWorkflow(in: repo, fileName: "4-full-multijob.yml", content: fullMultiJob)

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        let repoAudit = try XCTUnwrap(report.repositories.first)
        let byFile = Dictionary(grouping: repoAudit.findings, by: \.workflowFileName)

        let f1 = try XCTUnwrap(byFile["1-dynamic-top.yml"]?.first)
        XCTAssertEqual(f1.kind, .missingConcurrencyCancel)
        XCTAssertEqual(f1.evidence, .uncertain)

        let f2 = try XCTUnwrap(byFile["2-dynamic-job.yml"]?.first)
        XCTAssertEqual(f2.kind, .missingConcurrencyCancel)
        XCTAssertEqual(f2.evidence, .uncertain)

        let f3 = try XCTUnwrap(byFile["3-partial-multijob.yml"]?.first)
        XCTAssertEqual(f3.kind, .missingConcurrencyCancel)
        XCTAssertEqual(f3.evidence, .verified)

        XCTAssertNil(byFile["4-full-multijob.yml"], "Workflow where all jobs set cancel-in-progress: true must be exempt")
    }

    // MARK: - 8. Linked Worktree `.git` Regular File, FIFO Safety, EACCES Partial, Depth & Workflow Quotas, Env/Run Byte Skip & Cancellation

    func testLinkedWorktreeRegularGitFileAndSymlinkGitRejection() async throws {
        // Linked worktree with `.git` regular file -> recognized and audited.
        let wtRepo = workspaceRoot.appendingPathComponent("linked-worktree-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: wtRepo, withIntermediateDirectories: true)
        try Data("gitdir: /tmp/fake-main/.git/worktrees/wt1\n".utf8)
            .write(to: wtRepo.appendingPathComponent(".git"))
        try writeWorkflow(
            in: wtRepo,
            fileName: "ci.yml",
            content: "on: pull_request\njobs:\n  build:\n    runs-on: macos-15\n    steps:\n      - run: echo hi\n"
        )

        // Symlink `.git` -> must NOT be recognized as a git repository.
        let symGitRepo = workspaceRoot.appendingPathComponent("symlink-git-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: symGitRepo, withIntermediateDirectories: true)
        let realGitTarget = workspaceRoot.appendingPathComponent("outside-git-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: realGitTarget, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: symGitRepo.appendingPathComponent(".git"),
            withDestinationURL: realGitTarget
        )
        try writeWorkflow(
            in: symGitRepo,
            fileName: "ci.yml",
            content: "on: push\njobs:\n  build:\n    runs-on: macos-15\n"
        )

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(report.status, .complete)
        XCTAssertEqual(report.scannedRepositoryCount, 1)
        XCTAssertEqual(report.repositories.first?.repositoryPath, wtRepo.path)
        XCTAssertEqual(report.repositories.first?.findings.count, 2)
    }

    func testFIFONamedPipeDoesNotBlockAndEACCESMarksPartial() async throws {
        let repo = try createGitRepo(named: "example-fifo-eacces")
        let workflowsDir = repo.appendingPathComponent(".github/workflows", isDirectory: true)
        try FileManager.default.createDirectory(at: workflowsDir, withIntermediateDirectories: true)

        // FIFO named pipe with `.yml` suffix -> must NOT block and must be safely skipped.
        let fifoPath = workflowsDir.appendingPathComponent("pipe.yml").path
        XCTAssertEqual(fifoPath.withCString { Darwin.mkfifo($0, 0o600) }, 0)

        let reportFIFO = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(reportFIFO.scannedWorkflowCount, 0)
        XCTAssertEqual(reportFIFO.status, .complete)

        // chmod 000 workflow file -> EACCES must mark status `.partial`!
        let unreadableFile = workflowsDir.appendingPathComponent("locked.yml")
        try Data("on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n".utf8).write(to: unreadableFile)
        XCTAssertEqual(Darwin.chmod(unreadableFile.path, 0o000), 0)

        let reportLockedFile = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(reportLockedFile.status, .partial)
        XCTAssertEqual(Darwin.chmod(unreadableFile.path, 0o644), 0)

        // chmod 000 `.github/workflows` directory -> EACCES must mark status `.partial`!
        XCTAssertEqual(Darwin.chmod(workflowsDir.path, 0o000), 0)
        let reportLockedDir = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(reportLockedDir.status, .partial)
        XCTAssertEqual(Darwin.chmod(workflowsDir.path, 0o755), 0)
    }

    func testDepthAndWorkflowQuotasMarkPartial() async throws {
        // 1) Depth > 4 truncation -> partial
        let deepParent = workspaceRoot
            .appendingPathComponent("d1/d2/d3/d4/d5/deep-repo", isDirectory: true)
        try FileManager.default.createDirectory(
            at: deepParent.appendingPathComponent(".git", isDirectory: true),
            withIntermediateDirectories: true
        )
        let depthReport = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(depthReport.status, .partial)
        XCTAssertEqual(depthReport.scannedRepositoryCount, 0)

        // 2) Workflows > 50 truncation -> partial and capped at 50
        let quotaRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-CIQuota-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: quotaRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: quotaRoot) }

        let repo = quotaRoot.appendingPathComponent("many-workflows", isDirectory: true)
        try FileManager.default.createDirectory(
            at: repo.appendingPathComponent(".git", isDirectory: true),
            withIntermediateDirectories: true
        )
        for i in 1...52 {
            try writeWorkflow(
                in: repo,
                fileName: String(format: "wf-%02d.yml", i),
                content: "on: workflow_dispatch\njobs:\n  a:\n    runs-on: ubuntu-latest\n"
            )
        }
        let quotaReport = await CIWorkflowAuditor(workspaceRoots: [quotaRoot]).audit()
        XCTAssertEqual(quotaReport.status, .partial)
        XCTAssertEqual(quotaReport.scannedWorkflowCount, CIWorkflowAuditor.maximumWorkflowsPerRepository)
    }

    func testEnvAndRunByteLevelSkippingPreventsLeakAndFalseAnchorsAndHonorsCancellation() async throws {
        let repo = try createGitRepo(named: "example-byte-skip")
        let envCanary = "CANARY_ENV_SECRET_BYTES_11cc"
        let runCanary = "CANARY_RUN_SECRET_BYTES_22dd"

        // Put `*alias` and `&anchor` inside `env:` and `run:` blocks alongside sensitive canaries.
        // Byte-level skipping must prevent both canary leakage AND false anchor `.uncertain` flags,
        // while still detecting `git diff --name-only` on raw bytes inside `run:`.
        let workflow = """
        name: ByteSkip
        on:
          pull_request:
        concurrency:
          group: ci-${{ github.ref }}
          cancel-in-progress: true
        env:
          API_SECRET: \(envCanary)
          FAKE_ALIAS: *not_a_yaml_trigger
          FAKE_ANCHOR: &not_an_anchor
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - name: Check diff
                env:
                  STEP_SECRET: \(envCanary)
                run: |
                  echo "\(runCanary)"
                  git diff --name-only HEAD~1 HEAD
        """
        try writeWorkflow(in: repo, fileName: "byte-skip.yml", content: workflow)

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(report.status, .complete)
        XCTAssertEqual(report.findingCount, 0, "Byte-level run: path gate should be detected without false anchor uncertainty from env:/run:")

        let encoded = try String(decoding: JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains(envCanary))
        XCTAssertFalse(encoded.contains(runCanary))

        // Task cancellation aborts promptly with `.partial`.
        let rootURL = try XCTUnwrap(workspaceRoot)
        let cancelledTask = Task { () -> CIWorkflowAuditReport in
            withUnsafeCurrentTask { $0?.cancel() }
            return await CIWorkflowAuditor(workspaceRoots: [rootURL]).audit()
        }
        let cancelledReport = await cancelledTask.value
        XCTAssertEqual(cancelledReport.status, .partial)
        XCTAssertEqual(cancelledReport.scannedRepositoryCount, 0)
    }

    // MARK: - 9. Round-2 Regressions (UTF-8 Variable-Length Case Index Slice & `- env:` Column Offset)

    func testFlowMappingConcurrencyWithVariableLengthUTF8CaseCharactersDoesNotTrap() async throws {
        let repo = try createGitRepo(named: "example-utf8-flow-concurrency")

        // `İ` (U+0130, 2 UTF-8 bytes) lowercases to `i\u{0307}` (3 UTF-8 bytes);
        // `Ⱥ` (U+023A, 2 UTF-8 bytes) lowercases to `ⱥ` (3 UTF-8 bytes).
        // Slicing `text` with an index from `text.lowercased()` previously caused SIGTRAP.
        let flowTrue = """
        on:
          pull_request:
            paths: ['Sources/**']
        concurrency: { group: "ci-İ-Ⱥ-${{ github.ref }}", cancel-in-progress: true }
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """
        let flowFalse = """
        on:
          pull_request:
            paths: ['Sources/**']
        concurrency: { group: "ci-İ-Ⱥ-${{ github.ref }}", cancel-in-progress: false }
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """
        let flowExpr = """
        on:
          pull_request:
            paths: ['Sources/**']
        concurrency: { group: "ci-İ-Ⱥ-${{ github.ref }}", cancel-in-progress: ${{ github.ref != 'refs/heads/main' }} }
        jobs:
          build:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
        """

        try writeWorkflow(in: repo, fileName: "1-flow-true.yml", content: flowTrue)
        try writeWorkflow(in: repo, fileName: "2-flow-false.yml", content: flowFalse)
        try writeWorkflow(in: repo, fileName: "3-flow-expr.yml", content: flowExpr)

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(report.status, .complete)
        let repoAudit = try XCTUnwrap(report.repositories.first)
        let byFile = Dictionary(grouping: repoAudit.findings, by: \.workflowFileName)

        XCTAssertNil(byFile["1-flow-true.yml"], "Flow concurrency cancel-in-progress: true with İ/Ⱥ must exempt without trapping")

        let falseFinding = try XCTUnwrap(byFile["2-flow-false.yml"]?.first)
        XCTAssertEqual(falseFinding.kind, .missingConcurrencyCancel)
        XCTAssertEqual(falseFinding.evidence, .verified)

        let exprFinding = try XCTUnwrap(byFile["3-flow-expr.yml"]?.first)
        XCTAssertEqual(exprFinding.kind, .missingConcurrencyCancel)
        XCTAssertEqual(exprFinding.evidence, .uncertain)
    }

    func testSequenceLeadingEnvDoesNotSwallowSiblingRunOrUsesInSameStep() async throws {
        let repo = try createGitRepo(named: "example-seq-env-offset")
        let secretCanary = "CANARY_SEQ_ENV_SECRET_44ff"

        // Case 1: `- env:` followed by sibling `run: git diff --name-only ...` aligned with `env` column.
        let seqEnvThenRun = """
        on:
          pull_request:
        concurrency:
          group: ci-${{ github.ref }}
          cancel-in-progress: true
        jobs:
          check:
            runs-on: ubuntu-latest
            steps:
              - env:
                  API_TOKEN: \(secretCanary)
                run: git diff --name-only HEAD~1 HEAD
        """

        // Case 2: `- env:` followed by sibling `uses: dorny/paths-filter@v3` aligned with `env` column.
        let seqEnvThenUses = """
        on:
          pull_request:
        concurrency:
          group: ci-${{ github.ref }}
          cancel-in-progress: true
        jobs:
          check:
            runs-on: ubuntu-latest
            steps:
              - env:
                  API_TOKEN: \(secretCanary)
                uses: dorny/paths-filter@v3
        """

        // Case 3: inline `- env: { ... }` followed by sibling `uses: dorny/paths-filter@v3`.
        let inlineEnvThenUses = """
        on:
          pull_request:
        concurrency:
          group: ci-${{ github.ref }}
          cancel-in-progress: true
        jobs:
          check:
            runs-on: ubuntu-latest
            steps:
              - env: { API_TOKEN: \(secretCanary) }
                uses: dorny/paths-filter@v3
        """

        try writeWorkflow(in: repo, fileName: "1-seq-env-run.yml", content: seqEnvThenRun)
        try writeWorkflow(in: repo, fileName: "2-seq-env-uses.yml", content: seqEnvThenUses)
        try writeWorkflow(in: repo, fileName: "3-inline-env-uses.yml", content: inlineEnvThenUses)

        let report = await CIWorkflowAuditor(workspaceRoots: [workspaceRoot]).audit()
        XCTAssertEqual(report.status, .complete)
        XCTAssertEqual(report.scannedWorkflowCount, 3)
        XCTAssertEqual(
            report.findingCount,
            0,
            "Sibling `run:` and `uses:` aligned with `- env:` key column must not be swallowed"
        )

        let encoded = try String(decoding: JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains(secretCanary), "Secret in `- env:` must never leak into report JSON")
    }

    // MARK: - Helpers

    private static func restorePermissionsRecursively(at root: URL) {
        var st = stat()
        if root.path.withCString({ Darwin.lstat($0, &st) }) == 0,
           (st.st_mode & S_IFMT) == S_IFDIR {
            _ = Darwin.chmod(root.path, 0o755)
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for child in children {
            var childStat = stat()
            if child.path.withCString({ Darwin.lstat($0, &childStat) }) == 0 {
                let type = childStat.st_mode & S_IFMT
                if type == S_IFDIR {
                    restorePermissionsRecursively(at: child)
                } else if type != S_IFLNK {
                    _ = Darwin.chmod(child.path, 0o644)
                }
            }
        }
    }

    private func createGitRepo(named name: String) throws -> URL {
        let repoURL = workspaceRoot.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(
            at: repoURL.appendingPathComponent(".git", isDirectory: true),
            withIntermediateDirectories: true
        )
        return repoURL
    }

    private func writeWorkflow(in repoURL: URL, fileName: String, content: String) throws {
        let workflowsDir = repoURL.appendingPathComponent(".github/workflows", isDirectory: true)
        try FileManager.default.createDirectory(at: workflowsDir, withIntermediateDirectories: true)
        try Data(content.utf8).write(to: workflowsDir.appendingPathComponent(fileName))
    }

    private struct TreeEntrySnapshot: Equatable {
        let relativePath: String
        let fileType: mode_t
        let size: Int64
        let sha256: String?
    }

    private func snapshotDirectoryTree(at root: URL) throws -> [TreeEntrySnapshot] {
        var snapshots: [TreeEntrySnapshot] = []
        let basePath = root.standardizedFileURL.path

        func walk(_ dirPath: String) throws {
            guard let dir = dirPath.withCString({ Darwin.opendir($0) }) else { return }
            defer { Darwin.closedir(dir) }

            var names: [String] = []
            while let ptr = Darwin.readdir(dir) {
                let len = Int(ptr.pointee.d_namlen)
                let name = withUnsafeBytes(of: ptr.pointee.d_name) { buf in
                    String(decoding: buf.prefix(min(max(0, len), buf.count)), as: UTF8.self)
                }
                if name == "." || name == ".." { continue }
                names.append(name)
            }
            names.sort()

            for name in names {
                let fullPath = "\(dirPath)/\(name)"
                let relPath = String(fullPath.dropFirst(basePath.count))
                var st = stat()
                guard fullPath.withCString({ Darwin.lstat($0, &st) }) == 0 else { continue }
                let type = st.st_mode & S_IFMT
                var hash: String?
                if type == S_IFREG, let data = try? Data(contentsOf: URL(fileURLWithPath: fullPath)) {
                    hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                }
                snapshots.append(
                    TreeEntrySnapshot(
                        relativePath: relPath,
                        fileType: type,
                        size: Int64(st.st_size),
                        sha256: hash
                    )
                )
                if type == S_IFDIR {
                    try walk(fullPath)
                }
            }
        }

        try walk(basePath)
        return snapshots
    }
}

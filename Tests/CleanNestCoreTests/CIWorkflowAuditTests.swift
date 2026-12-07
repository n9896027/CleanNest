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

    // MARK: - Helpers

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

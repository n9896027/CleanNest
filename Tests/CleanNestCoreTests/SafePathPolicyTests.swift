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
}

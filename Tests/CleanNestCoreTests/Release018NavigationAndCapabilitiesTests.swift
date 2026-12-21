import Foundation
import XCTest
@testable import CleanNestCore

final class Release018NavigationAndCapabilitiesTests: XCTestCase {
    // MARK: - 6 Workspaces / 13 Destinations / 6 Settings Sections & Cmd+K Routing

    func testTargetArchitectureCountsAndOrdering() {
        XCTAssertEqual(
            CleanNestTargetWorkspace.primaryOrdered,
            [.home, .proWorkbench, .storage, .runtime, .system]
        )
        XCTAssertEqual(CleanNestTargetWorkspace.allCases.count, 6)
        XCTAssertEqual(CleanNestRouteDestination.allCases.count, 13)
        XCTAssertEqual(CleanNestTargetSettingsSection.allCases.count, 6)

        let totalFromWorkspaces = CleanNestTargetWorkspace.allCases.flatMap(\.destinations)
        XCTAssertEqual(totalFromWorkspaces.count, 13)
        XCTAssertEqual(Set(totalFromWorkspaces).count, 13)
    }

    func testAllLegacySurfacesSettingsAndShortcutsRemainReachable() {
        for surface in CleanNestSurface.allCases {
            let route = NavigationRouteResolver.resolve(legacySurface: surface)
            XCTAssertTrue(CleanNestRouteDestination.allCases.contains(route.destination))
        }

        for legacySection in CleanNestSettingsSection.allCases {
            let route = NavigationRouteResolver.resolve(legacySettingsSection: legacySection)
            if legacySection == .thermal {
                XCTAssertEqual(route.destination, .proWorkbench)
                XCTAssertEqual(route.segment, .pro(.performanceAndCooling))
            } else {
                XCTAssertEqual(route.destination, .settings)
                XCTAssertNotNil(route.segment)
            }
        }

        // Keyboard shortcuts stay decoupled from sidebar display ordering.
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command1).destination, .overview)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command2).destination, .processesAndPorts)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command3).destination, .cleanupSpace)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command4).destination, .systemStatus)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command5).destination, .historyAndRecovery)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .command6).destination, .proWorkbench)
        XCTAssertEqual(NavigationRouteResolver.resolve(shortcut: .commandComma).destination, .settings)
    }

    func testCommandPaletteExactRoutesAndReadOnlyInvariant() {
        let duplicateResults = CommandPaletteSearch.search("重复权重")
        XCTAssertFalse(duplicateResults.isEmpty)
        XCTAssertEqual(duplicateResults.first?.target.resolvedRoute.destination, .proWorkbench)
        XCTAssertEqual(duplicateResults.first?.target.resolvedRoute.segment, .pro(.modelStorage))
        XCTAssertEqual(duplicateResults.first?.target.resolvedRoute.focus, .scrollAnchor("pro-model-vault-duplicates"))

        let teamPolicyResults = CommandPaletteSearch.search("团队策略")
        XCTAssertFalse(teamPolicyResults.isEmpty)
        XCTAssertEqual(teamPolicyResults.first?.target.resolvedRoute.destination, .proWorkbench)
        XCTAssertEqual(teamPolicyResults.first?.target.resolvedRoute.segment, .pro(.reportsAndTeam))
        XCTAssertEqual(teamPolicyResults.first?.target.resolvedRoute.focus, .scrollAnchor("pro-weekly-report-and-policy"))

        // Legacy and English aliases resolve to the same destination.
        let orphanCN = CommandPaletteSearch.search("AI后台残留").first?.target.resolvedRoute.destination
        let bgProcessesCN = CommandPaletteSearch.search("后台进程").first?.target.resolvedRoute.destination
        let orphanEN = CommandPaletteSearch.search("orphan").first?.target.resolvedRoute.destination
        XCTAssertEqual(orphanCN, .processesAndPorts)
        XCTAssertEqual(bgProcessesCN, .processesAndPorts)
        XCTAssertEqual(orphanEN, .processesAndPorts)

        // All command palette items remain strictly read-only navigation.
        for item in CommandPaletteSearch.search("模型") {
            XCTAssertTrue(item.isReadOnlyNavigation)
        }
    }

    // MARK: - Cleanup Mode Switch Draft Preservation & Deduplication

    func testCleanupManualDraftPreservedAcrossRecommendedBatchChanges() throws {
        var coordinator = SpaceSelectionCoordinator()
        let now = Date()
        let sharedIdentity = SpaceCandidateIdentity(standardizedPath: "/tmp/DerivedData", deviceID: 1, fileID: 100)
        let secondIdentity = SpaceCandidateIdentity(standardizedPath: "/tmp/OldApp.dmg", deviceID: 1, fileID: 200)

        let itemA = SpaceCandidateRecord(
            id: "a",
            identity: sharedIdentity,
            displayName: "Xcode DerivedData",
            source: .manualCleanup,
            consequence: .moveToTrash,
            allocatedBytes: 2_000_000_000,
            capturedAt: now
        )
        let itemADuplicateFromAdvisor = SpaceCandidateRecord(
            id: "a-advisor",
            identity: sharedIdentity,
            displayName: "Xcode DerivedData",
            source: .spaceAdvisorRecommendation,
            consequence: .moveToTrash,
            allocatedBytes: 2_000_000_000,
            capturedAt: now
        )
        let itemB = SpaceCandidateRecord(
            id: "b",
            identity: secondIdentity,
            displayName: "Old DMG",
            source: .spaceAdvisorRecommendation,
            consequence: .moveToTrash,
            allocatedBytes: 1_500_000_000,
            capturedAt: now
        )
        let batch = SpaceScanBatch(
            volumeIdentifier: "VOL-1",
            capturedAt: now,
            records: [itemA, itemADuplicateFromAdvisor, itemB]
        )

        coordinator.setManualSelection(["a"])
        coordinator.stageRecommendationDraft(["a-advisor", "b"])

        let merged = try coordinator.mergePlan(in: batch, now: now)
        XCTAssertEqual(merged.deduplicatedRecords.count, 2)
        XCTAssertEqual(merged.deduplicatedOverlapCount, 1)
        XCTAssertEqual(merged.totalPlannedBytes, 3_500_000_000)

        // Canceling advisor recommendation must leave manual selection intact.
        coordinator.cancelRecommendationDraft()
        XCTAssertEqual(coordinator.manualSelectedIDs, ["a"])
    }

    // MARK: - Model Load Budget Planner

    func testModelLoadBudgetComparesFourOptionsAndHonorsMissingParameters() {
        let gib: Int64 = 1_024 * 1_024 * 1_024
        let input = ModelLoadBudgetInput(
            modelLabel: "32B Q4",
            baseWeightBytes: 20 * gib,
            contextLengthTokens: 32_768,
            concurrentInstances: 2,
            availableHeadroomBytes: 26 * gib,
            selectedAppsReclaimableBytes: 10 * gib,
            measuredBeforeAvailableBytes: 24 * gib,
            measuredAfterAvailableBytes: 33 * gib
        )
        let report = ModelLoadBudgetPlanner.evaluate(input)
        XCTAssertEqual(report.options.count, 4)
        XCTAssertEqual(report.measuredFreeDeltaBytes, 9 * gib)

        let keep = report.options.first { $0.kind == .keepCurrent }!
        let shorter = report.options.first { $0.kind == .shortenContext }!
        let lessConc = report.options.first { $0.kind == .reduceConcurrency }!
        let quitApps = report.options.first { $0.kind == .quitSelectedApps }!

        XCTAssertGreaterThan(keep.estimatedRequiredMaxBytes!, shorter.estimatedRequiredMaxBytes!)
        XCTAssertGreaterThan(keep.estimatedRequiredMaxBytes!, lessConc.estimatedRequiredMaxBytes!)
        XCTAssertGreaterThan(quitApps.projectedAvailableBytes!, keep.projectedAvailableBytes!)

        // Missing weight parameters must honestly fall back to unknownParameters.
        let unknownInput = ModelLoadBudgetInput(
            modelLabel: "Unknown Custom",
            baseWeightBytes: nil,
            contextLengthTokens: 16_384,
            concurrentInstances: 1,
            availableHeadroomBytes: 24 * gib
        )
        let unknownReport = ModelLoadBudgetPlanner.evaluate(unknownInput)
        XCTAssertTrue(unknownReport.options.allSatisfy { $0.feasibility == .unknownParameters })
        XCTAssertTrue(unknownReport.options.allSatisfy { $0.estimatedRequiredMinBytes == nil })
    }

    // MARK: - Multi-Assistant Concurrency Auditor

    func testMultiAssistantAuditorCountsSharedServicesOnceAndMarksUnknownAttribution() {
        let gib: Int64 = 1_024 * 1_024 * 1_024
        let nodeCodex = AgentProcessNode(
            pid: 101,
            parentPID: 10,
            ownerUserID: 501,
            startSeconds: 1_000,
            name: "node",
            executablePath: "/usr/local/bin/node",
            role: .mcpServer,
            disposition: .activeAttached,
            matchedSignature: "mcp",
            redactedCommandSummary: "mcp-server",
            physicalFootprintBytes: 2 * gib,
            ageSeconds: 120,
            anchorHostPID: 10,
            anchorHostName: "Codex",
            reason: "attached",
            terminationImpact: "interrupts tool"
        )
        let nodeUnknown = AgentProcessNode(
            pid: 202,
            parentPID: 1,
            ownerUserID: 501,
            startSeconds: 1_000,
            name: "python",
            executablePath: "/usr/bin/python3",
            role: .mcpServer,
            disposition: .orphanedCandidate,
            matchedSignature: "mcp",
            redactedCommandSummary: "worker",
            physicalFootprintBytes: 1 * gib,
            ageSeconds: 600,
            anchorHostPID: nil,
            anchorHostName: nil,
            reason: "orphaned",
            terminationImpact: "stops worker"
        )
        let topology = AgentProcessTopologySnapshot(
            nodes: [nodeCodex, nodeUnknown],
            hostGroups: [],
            totalScannedProcessCount: 2,
            launchAgentQuerySucceeded: true,
            diagnostic: "ok"
        )
        let duplicateSharedServices = [
            SharedModelServiceFootprint(id: "svc-1", serviceName: "oMLX", endpoint: "127.0.0.1:8080", physicalMemoryBytes: 8 * gib),
            SharedModelServiceFootprint(id: "svc-2", serviceName: "oMLX", endpoint: "127.0.0.1:8080", physicalMemoryBytes: 8 * gib)
        ]

        let report = MultiAssistantConcurrencyAuditor.audit(
            topology: topology,
            portRadar: .empty,
            sharedModelServices: duplicateSharedServices
        )

        XCTAssertEqual(report.sharedServices.count, 1)
        XCTAssertEqual(report.sharedServicesTotalBytes, 8 * gib)
        XCTAssertEqual(report.attributedSessions.count, 1)
        XCTAssertEqual(report.unknownAttributionSessions.count, 1)
        XCTAssertEqual(report.totalDeduplicatedMemoryBytes, (2 + 1 + 8) * gib)
    }

    // MARK: - Sustained Load Comparator

    func testSustainedLoadComparatorEnforcesComparabilityGuards() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let baseSamples = [
            SustainedLoadSamplePoint(timestamp: t0, frequencyGHz: 3.2, temperatureCelsius: 68, watts: 24),
            SustainedLoadSamplePoint(timestamp: t0.addingTimeInterval(15), frequencyGHz: 3.1, temperatureCelsius: 72, watts: 26),
            SustainedLoadSamplePoint(timestamp: t0.addingTimeInterval(30), frequencyGHz: 3.0, temperatureCelsius: 74, watts: 25)
        ]
        let candSamples = [
            SustainedLoadSamplePoint(timestamp: t0.addingTimeInterval(100), frequencyGHz: 3.4, temperatureCelsius: 65, watts: 25),
            SustainedLoadSamplePoint(timestamp: t0.addingTimeInterval(115), frequencyGHz: 3.4, temperatureCelsius: 66, watts: 25),
            SustainedLoadSamplePoint(timestamp: t0.addingTimeInterval(130), frequencyGHz: 3.3, temperatureCelsius: 67, watts: 24)
        ]

        // Valid equal-duration comparison never fabricates tokens/sec from clock speed.
        let valid = SustainedLoadComparator.compare(
            baseline: SustainedLoadWindow(label: "A", workloadKey: "qwen-32b", samples: baseSamples),
            candidate: SustainedLoadWindow(label: "B", workloadKey: "qwen-32b", samples: candSamples)
        )
        if case .comparable(_, let freq, let temp, let watts, let tps, _) = valid {
            XCTAssertNotNil(freq)
            XCTAssertNotNil(temp)
            XCTAssertNotNil(watts)
            XCTAssertNil(tps)
        } else {
            XCTFail("Expected comparable result")
        }

        // Mismatched workload -> incomparable
        let mismatched = SustainedLoadComparator.compare(
            baseline: SustainedLoadWindow(label: "A", workloadKey: "qwen-32b", samples: baseSamples),
            candidate: SustainedLoadWindow(label: "B", workloadKey: "llama-70b", samples: candSamples)
        )
        if case .incomparable(let reason, _) = mismatched {
            XCTAssertEqual(reason, .mismatchedWorkload)
        } else {
            XCTFail("Expected mismatchedWorkload")
        }

        // Sampling gap -> incomparable
        let gappedSamples = [
            SustainedLoadSamplePoint(timestamp: t0, frequencyGHz: 3.2, temperatureCelsius: 68, watts: 24),
            SustainedLoadSamplePoint(timestamp: t0.addingTimeInterval(45), frequencyGHz: 3.0, temperatureCelsius: 74, watts: 25)
        ]
        let gapped = SustainedLoadComparator.compare(
            baseline: SustainedLoadWindow(label: "A", workloadKey: "qwen-32b", samples: gappedSamples),
            candidate: SustainedLoadWindow(label: "B", workloadKey: "qwen-32b", samples: gappedSamples),
            maxAllowedGapSeconds: 30
        )
        if case .incomparable(let reason, _) = gapped {
            XCTAssertEqual(reason, .samplingGapDetected)
        } else {
            XCTFail("Expected samplingGapDetected")
        }

        // Missing sensors -> incomparable
        let noSensorSamples = [
            SustainedLoadSamplePoint(timestamp: t0, frequencyGHz: nil, temperatureCelsius: nil, watts: nil),
            SustainedLoadSamplePoint(timestamp: t0.addingTimeInterval(15), frequencyGHz: nil, temperatureCelsius: nil, watts: nil)
        ]
        let missing = SustainedLoadComparator.compare(
            baseline: SustainedLoadWindow(label: "A", workloadKey: "qwen-32b", samples: noSensorSamples),
            candidate: SustainedLoadWindow(label: "B", workloadKey: "qwen-32b", samples: noSensorSamples)
        )
        if case .incomparable(let reason, _) = missing {
            XCTAssertEqual(reason, .missingRequiredSensors)
        } else {
            XCTFail("Expected missingRequiredSensors")
        }
    }

    // MARK: - Same-Volume Model Space Planner (Fail-Closed)

    func testSameVolumeSpacePlannerEnforcesFailClosedGuardsAndPermanentReceipt() {
        let eligible = SameVolumeSpaceGroupInput(
            id: "g-ok",
            displayName: "Qwen-32B.gguf",
            sourceVolumeUUID: "VOL-A",
            duplicateVolumeUUIDs: ["VOL-A"],
            isAPFSVolume: true,
            anyFileInUse: false,
            anyFileChangedSinceScan: false,
            logicalBytes: 40_000_000_000,
            estimatedShareableUpperBoundBytes: 20_000_000_000,
            replicaCount: 2
        )
        let crossVol = SameVolumeSpaceGroupInput(
            id: "g-cross",
            displayName: "CrossVol.gguf",
            sourceVolumeUUID: "VOL-A",
            duplicateVolumeUUIDs: ["VOL-B"],
            isAPFSVolume: true,
            anyFileInUse: false,
            anyFileChangedSinceScan: false,
            logicalBytes: 20_000_000_000,
            estimatedShareableUpperBoundBytes: 10_000_000_000,
            replicaCount: 2
        )
        let inUse = SameVolumeSpaceGroupInput(
            id: "g-inuse",
            displayName: "Active.gguf",
            sourceVolumeUUID: "VOL-A",
            duplicateVolumeUUIDs: ["VOL-A"],
            isAPFSVolume: true,
            anyFileInUse: true,
            anyFileChangedSinceScan: false,
            logicalBytes: 16_000_000_000,
            estimatedShareableUpperBoundBytes: 8_000_000_000,
            replicaCount: 2
        )
        let nonAPFS = SameVolumeSpaceGroupInput(
            id: "g-exfat",
            displayName: "ExFAT.gguf",
            sourceVolumeUUID: "VOL-C",
            duplicateVolumeUUIDs: ["VOL-C"],
            isAPFSVolume: false,
            anyFileInUse: false,
            anyFileChangedSinceScan: false,
            logicalBytes: 12_000_000_000,
            estimatedShareableUpperBoundBytes: 6_000_000_000,
            replicaCount: 2
        )

        let plan = SameVolumeModelSpacePlanner.buildPlan(
            groups: [eligible, crossVol, inUse, nonAPFS],
            ledgerWritable: true,
            measuredVolumeFreeDeltaBytes: 18_500_000_000
        )

        XCTAssertEqual(plan.eligibleGroups.map(\.id), ["g-ok"])
        XCTAssertEqual(plan.totalEstimatedShareableUpperBoundBytes, 20_000_000_000)
        XCTAssertEqual(plan.checkpointReceipt.blockedGroupReasons["g-cross"], .crossVolumeMismatch)
        XCTAssertEqual(plan.checkpointReceipt.blockedGroupReasons["g-inuse"], .fileCurrentlyInUse)
        XCTAssertEqual(plan.checkpointReceipt.blockedGroupReasons["g-exfat"], .nonAPFSVolume)
        XCTAssertEqual(plan.checkpointReceipt.measuredVolumeFreeDeltaBytes, 18_500_000_000)
        XCTAssertTrue(plan.checkpointReceipt.readableWithoutRenewal)

        // Unwritable ledger stops the entire plan immediately (Fail-Closed).
        let blockedLedgerPlan = SameVolumeModelSpacePlanner.buildPlan(
            groups: [eligible],
            ledgerWritable: false
        )
        XCTAssertEqual(blockedLedgerPlan.globalBlockReason, .ledgerNotWritable)
        XCTAssertTrue(blockedLedgerPlan.eligibleGroups.isEmpty)
        XCTAssertEqual(blockedLedgerPlan.totalEstimatedShareableUpperBoundBytes, 0)
    }
}

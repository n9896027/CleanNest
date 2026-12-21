import Darwin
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

    // MARK: - Live Probes, Trilingual Catalog, Legacy Thermal/NativeTools & History Sync

    func testSameVolumeSpacePlannerLiveProbesDetectNonAPFSInUseDriftAndReadOnlyLedger() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("cn-space-probe-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempRoot.path)
            try? fm.removeItem(at: tempRoot)
        }

        let fileA = tempRoot.appendingPathComponent("qwen-32b.gguf")
        let fileB = tempRoot.appendingPathComponent("qwen-32b-copy.gguf")
        let payload = Data(repeating: 0x5A, count: 8_192)
        try payload.write(to: fileA)
        try payload.write(to: fileB)

        func makeCandidateFile(_ url: URL) throws -> ModelDuplicateCandidateFile {
            var st = stat()
            XCTAssertEqual(url.path.withCString { Darwin.lstat($0, &st) }, 0)
            let mtime = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec) + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000.0)
            return ModelDuplicateCandidateFile(
                path: url.path,
                fileName: url.lastPathComponent,
                logicalBytes: Int64(st.st_size),
                allocatedBytes: Int64(st.st_blocks) * 512,
                mayShareBlocks: false,
                deviceID: UInt64(st.st_dev),
                inode: UInt64(st.st_ino),
                modificationDate: mtime
            )
        }

        let candA = try makeCandidateFile(fileA)
        let candB = try makeCandidateFile(fileB)
        let group = ModelDuplicateCandidateGroup(
            id: "probe-group-1",
            deviceID: candA.deviceID,
            fileSizeBytes: Int64(payload.count),
            quickFingerprint: "fp-1",
            files: [candA, candB],
            estimatedReclaimablePhysicalBytes: Int64(payload.count)
        )

        // 1. Clean same-volume APFS probe succeeds.
        let cleanInput = SameVolumeModelSpacePlanner.probeGroupInput(
            from: group,
            activeModelDescriptors: [],
            homeDirectory: tempRoot,
            apfsChecker: { _ in true }
        )
        XCTAssertTrue(cleanInput.isAPFSVolume)
        XCTAssertFalse(cleanInput.anyFileInUse)
        XCTAssertFalse(cleanInput.anyFileChangedSinceScan)

        let okPlan = SameVolumeModelSpacePlanner.buildPlan(
            groups: [cleanInput],
            ledgerWritable: SameVolumeModelSpacePlanner.isLedgerWritable(at: tempRoot.appendingPathComponent("ledger.json")),
            completedGroupIDs: ["prev-group"],
            measuredVolumeFreeDeltaBytes: 4_096
        )
        XCTAssertEqual(okPlan.eligibleGroups.count, 1)
        XCTAssertEqual(okPlan.checkpointReceipt.completedGroupIDs, ["prev-group"])
        XCTAssertEqual(okPlan.checkpointReceipt.measuredVolumeFreeDeltaBytes, 4_096)
        XCTAssertTrue(okPlan.checkpointReceipt.readableWithoutRenewal)

        // 2. Non-APFS volume probe blocks the group.
        let nonAPFSInput = SameVolumeModelSpacePlanner.probeGroupInput(
            from: group,
            activeModelDescriptors: [],
            homeDirectory: tempRoot,
            apfsChecker: { _ in false }
        )
        let nonAPFSPlan = SameVolumeModelSpacePlanner.buildPlan(groups: [nonAPFSInput], ledgerWritable: true)
        XCTAssertEqual(nonAPFSPlan.checkpointReceipt.blockedGroupReasons["probe-group-1"], .nonAPFSVolume)

        // 3. Active inference descriptor matching file path blocks the group.
        let activeDescriptor = ActiveLocalModelDescriptor(
            platform: .mlxLM,
            modelID: "qwen-32b",
            modelPath: fileA.path
        )
        let inUseInput = SameVolumeModelSpacePlanner.probeGroupInput(
            from: group,
            activeModelDescriptors: [activeDescriptor],
            homeDirectory: tempRoot,
            apfsChecker: { _ in true }
        )
        XCTAssertTrue(inUseInput.anyFileInUse)
        let inUsePlan = SameVolumeModelSpacePlanner.buildPlan(groups: [inUseInput], ledgerWritable: true)
        XCTAssertEqual(inUsePlan.checkpointReceipt.blockedGroupReasons["probe-group-1"], .fileCurrentlyInUse)

        // 4. Modifying file size after scan triggers real lstat drift block.
        try Data(repeating: 0x33, count: 16_384).write(to: fileB)
        let driftedInput = SameVolumeModelSpacePlanner.probeGroupInput(
            from: group,
            activeModelDescriptors: [],
            homeDirectory: tempRoot,
            apfsChecker: { _ in true }
        )
        XCTAssertTrue(driftedInput.anyFileChangedSinceScan)
        let driftedPlan = SameVolumeModelSpacePlanner.buildPlan(groups: [driftedInput], ledgerWritable: true)
        XCTAssertEqual(driftedPlan.checkpointReceipt.blockedGroupReasons["probe-group-1"], .fileChangedSinceScan)

        // 5. Read-only directory makes isLedgerWritable return false without creating any file.
        let roDir = tempRoot.appendingPathComponent("readonly-ledger-dir", isDirectory: true)
        try fm.createDirectory(at: roDir, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: roDir.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: roDir.path) }
        let roLedger = roDir.appendingPathComponent("model-cow-dedup-ledger.json")
        XCTAssertFalse(SameVolumeModelSpacePlanner.isLedgerWritable(at: roLedger))
        XCTAssertFalse(fm.fileExists(atPath: roLedger.path))
    }

    func testProCapabilityEngineMessagesExistInTrilingualCatalogWithZeroChineseLeakInEnglish() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = projectRoot.appendingPathComponent("Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])

        // Collect every localized message emitted across all four Pro engines.
        var messages: [ProLocalizedMessage] = []

        // 1. Model load budget (likelyFits with resident reuse, tightMargin, insufficient with & without resident, unknown)
        let budgetScenarios: [ModelLoadBudgetInput] = [
            ModelLoadBudgetInput(
                modelLabel: "Qwen-14B",
                baseWeightBytes: 10_000_000_000,
                contextLengthTokens: 16_384,
                concurrentInstances: 2,
                availableHeadroomBytes: 24_000_000_000,
                selectedAppsReclaimableBytes: 4_000_000_000,
                activeResidentModelBytes: 6_000_000_000
            ),
            ModelLoadBudgetInput(
                modelLabel: "Qwen-32B",
                baseWeightBytes: 22_000_000_000,
                contextLengthTokens: 16_384,
                concurrentInstances: 2,
                availableHeadroomBytes: 26_000_000_000,
                activeResidentModelBytes: 0
            ),
            ModelLoadBudgetInput(
                modelLabel: "Qwen-70B",
                baseWeightBytes: 45_000_000_000,
                contextLengthTokens: 16_384,
                concurrentInstances: 2,
                availableHeadroomBytes: 10_000_000_000,
                activeResidentModelBytes: 8_000_000_000
            ),
            ModelLoadBudgetInput(
                modelLabel: "Qwen-70B-NoResident",
                baseWeightBytes: 45_000_000_000,
                contextLengthTokens: 16_384,
                concurrentInstances: 1,
                availableHeadroomBytes: 10_000_000_000,
                activeResidentModelBytes: 0
            ),
            ModelLoadBudgetInput(
                modelLabel: "Unknown",
                baseWeightBytes: nil,
                contextLengthTokens: 8_192,
                concurrentInstances: 1,
                availableHeadroomBytes: 16_000_000_000
            )
        ]
        for input in budgetScenarios {
            let report = ModelLoadBudgetPlanner.evaluate(input)
            messages.append(report.disclaimerMessage)
            for opt in report.options {
                messages.append(ProLocalizedMessage(key: opt.titleKey))
                messages.append(opt.explanationMessage)
            }
        }

        // 2. Multi-assistant concurrency auditor (active + shared + unknown + empty)
        messages.append(ProLocalizedMessage(key: MultiAssistantConcurrencyAuditor.unknownAttributionKey))
        let emptyAudit = MultiAssistantConcurrencyAuditor.audit(
            topology: AgentProcessTopologySnapshot(
                nodes: [],
                hostGroups: [],
                totalScannedProcessCount: 0,
                launchAgentQuerySucceeded: true,
                diagnostic: "ok"
            ),
            portRadar: .empty,
            sharedModelServices: []
        )
        messages.append(contentsOf: emptyAudit.staggeringSuggestionMessages)

        let richNodes = [
            AgentProcessNode(
                pid: 10, parentPID: 1, ownerUserID: 501, startSeconds: 1_000,
                name: "node", executablePath: "/usr/local/bin/node",
                role: .mcpServer, disposition: .activeAttached,
                matchedSignature: "mcp", redactedCommandSummary: "mcp",
                physicalFootprintBytes: 2_000_000_000, ageSeconds: 60,
                anchorHostPID: 10, anchorHostName: "Cursor",
                reason: "attached", terminationImpact: "stops tool"
            ),
            AgentProcessNode(
                pid: 20, parentPID: 1, ownerUserID: 501, startSeconds: 1_000,
                name: "node", executablePath: "/usr/local/bin/node",
                role: .mcpServer, disposition: .activeAttached,
                matchedSignature: "mcp", redactedCommandSummary: "mcp",
                physicalFootprintBytes: 1_500_000_000, ageSeconds: 60,
                anchorHostPID: 20, anchorHostName: "Claude",
                reason: "attached", terminationImpact: "stops tool"
            ),
            AgentProcessNode(
                pid: 30, parentPID: 1, ownerUserID: 501, startSeconds: 1_000,
                name: "python3", executablePath: "/usr/bin/python3",
                role: .mcpServer, disposition: .orphanedCandidate,
                matchedSignature: "mcp", redactedCommandSummary: "worker",
                physicalFootprintBytes: 500_000_000, ageSeconds: 300,
                anchorHostPID: nil, anchorHostName: nil,
                reason: "orphaned", terminationImpact: "stops worker"
            )
        ]
        let richAudit = MultiAssistantConcurrencyAuditor.audit(
            topology: AgentProcessTopologySnapshot(
                nodes: richNodes,
                hostGroups: [],
                totalScannedProcessCount: 3,
                launchAgentQuerySucceeded: true,
                diagnostic: "ok"
            ),
            portRadar: .empty,
            sharedModelServices: [
                SharedModelServiceFootprint(id: "omlx", serviceName: "oMLX", endpoint: "127.0.0.1:8000", physicalMemoryBytes: 8_000_000_000)
            ]
        )
        messages.append(contentsOf: richAudit.staggeringSuggestionMessages)

        // 3. Sustained load comparator (all 5 incomparable reasons + fanless/fanned advisories)
        for reason in SustainedLoadIncomparableReason.allCases {
            messages.append(SustainedLoadComparator.localizedExplanation(for: reason))
        }
        messages.append(SustainedLoadComparator.localizedAdvisory(isFanless: true))
        messages.append(SustainedLoadComparator.localizedAdvisory(isFanless: false))

        // 4. Same-volume space plan block reasons
        for reason in SameVolumePlanBlockReason.allCases {
            messages.append(ProLocalizedMessage(key: reason.displayKey))
        }

        let cjkRegex = try NSRegularExpression(pattern: "[\\u4e00-\\u9fff]")
        for msg in messages {
            let entry = try XCTUnwrap(strings[msg.key], "Missing catalog key: \(msg.key)")
            let locs = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]], "Missing localizations for \(msg.key)")
            for lang in ["zh-Hans", "en", "zh-Hant"] {
                let unit = try XCTUnwrap(locs[lang]?["stringUnit"] as? [String: Any], "Missing \(lang) for \(msg.key)")
                let val = try XCTUnwrap(unit["value"] as? String, "Missing value for \(lang) \(msg.key)")
                XCTAssertFalse(val.isEmpty, "Empty \(lang) translation for \(msg.key)")
                if lang == "en" {
                    let rendered = ProLocalizedMessage.interpolate(template: val, arguments: msg.arguments)
                    let range = NSRange(rendered.startIndex..<rendered.endIndex, in: rendered)
                    XCTAssertEqual(
                        cjkRegex.numberOfMatches(in: rendered, range: range),
                        0,
                        "English rendering leaked CJK characters: \(rendered)"
                    )
                }
            }
        }
    }

    func testSnapshotParametersRouteLegacyThermalAndNativeToolsToTargetDestinations() {
        let thermalSnapshot = NavigationRouteResolver.resolveSnapshotParameters(
            page: "settings",
            settingsSection: "thermal"
        )
        XCTAssertEqual(thermalSnapshot.legacySurface, .proCockpit)
        XCTAssertNil(thermalSnapshot.legacySettingsSection)
        XCTAssertEqual(thermalSnapshot.proSegment, .performanceAndCooling)
        XCTAssertEqual(thermalSnapshot.scrollTarget, "thermal-control")
        XCTAssertEqual(thermalSnapshot.route.destination, .proWorkbench)
        XCTAssertEqual(thermalSnapshot.route.segment, .pro(.performanceAndCooling))

        let nativeToolsSnapshot = NavigationRouteResolver.resolveSnapshotParameters(
            page: "agents",
            subtab: "nativetools"
        )
        XCTAssertEqual(nativeToolsSnapshot.legacySurface, .containersAndSimulators)
        XCTAssertEqual(nativeToolsSnapshot.route.destination, .developerTools)
        XCTAssertEqual(nativeToolsSnapshot.route.segment, .developerTools(.toolCaches))
    }

    func testRouteHistoryUpdateCurrentPreservesLatestInPageFiltersAndSubsegments() {
        var history = RouteNavigationHistory(
            initial: NavigationRoute(destination: .diskBrowser, segment: .disk(.folders), origin: .sidebar)
        )
        // User switches to System Data inside Disk Browser -> update current frame in place.
        history.updateCurrent(
            NavigationRoute(
                destination: .diskBrowser,
                segment: .disk(.systemData),
                focus: .systemData(locationID: nil, query: "Docker"),
                filterContext: ["query": "Docker"],
                origin: .sidebar
            )
        )
        // User navigates to Developer Tools, then switches to Tool Caches in place.
        history.visit(
            NavigationRoute(destination: .developerTools, segment: .developerTools(.containers), origin: .sidebar)
        )
        history.updateCurrent(
            NavigationRoute(destination: .developerTools, segment: .developerTools(.toolCaches), origin: .sidebar)
        )
        // User navigates to Processes & Ports, searches port 5173 in place.
        history.visit(
            NavigationRoute(
                destination: .processesAndPorts,
                segment: .processesAndPorts(.backgroundProcesses),
                origin: .sidebar
            )
        )
        history.updateCurrent(
            NavigationRoute(
                destination: .processesAndPorts,
                segment: .processesAndPorts(.ports),
                focus: .portQuery("5173"),
                filterContext: ["filter": "dev", "query": "5173", "selectedPortID": "port-5173"],
                origin: .sidebar
            )
        )
        // User visits Overview, then traverses back across all three modified pages.
        history.visit(NavigationRoute(destination: .overview, origin: .sidebar))

        let backToPorts = history.back()
        XCTAssertEqual(backToPorts?.destination, .processesAndPorts)
        XCTAssertEqual(backToPorts?.segment, .processesAndPorts(.ports))
        XCTAssertEqual(backToPorts?.filterContext["query"], "5173")
        XCTAssertEqual(backToPorts?.filterContext["selectedPortID"], "port-5173")

        let backToDevTools = history.back()
        XCTAssertEqual(backToDevTools?.destination, .developerTools)
        XCTAssertEqual(backToDevTools?.segment, .developerTools(.toolCaches))

        let backToDisk = history.back()
        XCTAssertEqual(backToDisk?.destination, .diskBrowser)
        XCTAssertEqual(backToDisk?.segment, .disk(.systemData))
        XCTAssertEqual(backToDisk?.filterContext["query"], "Docker")

        // Traversing forward preserves modified frames as well.
        let forwardToDevTools = history.forward()
        XCTAssertEqual(forwardToDevTools?.segment, .developerTools(.toolCaches))
    }

    func testModelLoadBudgetAccountsForActiveResidentModelsAndSeparatesMeasuredDelta() {
        let input = ModelLoadBudgetInput(
            modelLabel: "Qwen-32B-Q4",
            baseWeightBytes: 20_000_000_000,
            contextLengthTokens: 16_384,
            concurrentInstances: 2,
            availableHeadroomBytes: 22_000_000_000,
            selectedAppsReclaimableBytes: 4_000_000_000,
            activeResidentModelBytes: 12_000_000_000,
            measuredBeforeAvailableBytes: 18_000_000_000,
            measuredAfterAvailableBytes: 22_500_000_000
        )
        let report = ModelLoadBudgetPlanner.evaluate(input)
        XCTAssertEqual(report.activeResidentModelBytes, 12_000_000_000)
        XCTAssertEqual(report.measuredFreeDeltaBytes, 4_500_000_000)

        let keepCurrent = report.options.first { $0.kind == .keepCurrent }!
        let reduceConcurrency = report.options.first { $0.kind == .reduceConcurrency }!

        XCTAssertEqual(keepCurrent.reusableResidentModelBytes, 0)
        XCTAssertEqual(reduceConcurrency.reusableResidentModelBytes, 6_000_000_000)
        XCTAssertGreaterThan(
            reduceConcurrency.projectedAvailableBytes ?? 0,
            keepCurrent.projectedAvailableBytes ?? 0
        )
        XCTAssertEqual(
            (keepCurrent.totalIncludingResidentMinBytes ?? 0) - (keepCurrent.estimatedRequiredMinBytes ?? 0),
            12_000_000_000
        )
    }
}

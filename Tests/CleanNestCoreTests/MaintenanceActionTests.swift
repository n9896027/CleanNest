import XCTest
@testable import CleanNestCore

final class MaintenanceActionTests: XCTestCase {
    func testMaintenanceActionsUseOnlyExplicitUnprivilegedCommandsAndStableIDs() {
        XCTAssertEqual(
            MaintenanceAction.allCases,
            [.quickLook, .finder, .dock, .menuBar]
        )
        XCTAssertEqual(MaintenanceAction.quickLook.rawValue, "quicklook_cache")
        XCTAssertEqual(MaintenanceAction.finder.rawValue, "finder_restart")
        XCTAssertEqual(MaintenanceAction.dock.rawValue, "dock_restart")
        XCTAssertEqual(MaintenanceAction.menuBar.rawValue, "menubar_restart")

        XCTAssertEqual(MaintenanceAction.quickLook.executable.path, "/usr/bin/qlmanage")
        XCTAssertEqual(MaintenanceAction.quickLook.arguments, ["-r", "cache"])
        XCTAssertNil(MaintenanceAction.quickLook.verificationProcessName)

        XCTAssertEqual(MaintenanceAction.finder.targetProcessNames(osMajorVersion: 14), ["Finder"])
        XCTAssertEqual(MaintenanceAction.dock.targetProcessNames(osMajorVersion: 14), ["Dock"])
        XCTAssertEqual(
            MaintenanceAction.menuBar.targetProcessNames(osMajorVersion: 14),
            ["SystemUIServer", "ControlCenter"]
        )
        XCTAssertEqual(
            MaintenanceAction.menuBar.targetProcessNames(osMajorVersion: 10),
            ["SystemUIServer"]
        )
    }

    func testEveryMaintenanceActionExplainsSymptomImpactSafetyAndRecovery() {
        for action in MaintenanceAction.allCases {
            XCTAssertFalse(action.displayName.isEmpty)
            XCTAssertFalse(action.symptom.isEmpty)
            XCTAssertFalse(action.effect.isEmpty)
            XCTAssertFalse(action.safetyNote.isEmpty)
            XCTAssertFalse(action.recovery.isEmpty)
            XCTAssertFalse(action.explanation.isEmpty)
            XCTAssertFalse(action.interruptionSummary.isEmpty)
        }
    }

    func testMissingProcessExecutionNeverRunsKillallAndUsesSafeUserDomainRelaunch() {
        let missingFinder = MaintenanceDiagnosticPolicy.assess(
            action: .finder,
            processIDs: [],
            readOnlyProbeSucceeded: true
        )
        let finderSteps = MaintenanceExecutionPlanner.plan(action: .finder, before: missingFinder, uid: 501)
        XCTAssertEqual(finderSteps.count, 1)
        XCTAssertEqual(finderSteps[0].executable.path, "/usr/bin/open")
        XCTAssertEqual(finderSteps[0].arguments, ["-a", "Finder"])

        let missingDock = MaintenanceDiagnosticPolicy.assess(
            action: .dock,
            processIDs: [],
            readOnlyProbeSucceeded: true
        )
        let dockSteps = MaintenanceExecutionPlanner.plan(action: .dock, before: missingDock, uid: 501)
        XCTAssertEqual(dockSteps.count, 1)
        XCTAssertEqual(dockSteps[0].executable.path, "/bin/launchctl")
        XCTAssertEqual(dockSteps[0].arguments, ["kickstart", "gui/501/com.apple.Dock.agent"])

        let missingMenuBar = MaintenanceDiagnosticPolicy.assess(
            action: .menuBar,
            processIDs: [],
            readOnlyProbeSucceeded: true,
            osMajorVersion: 14
        )
        let menuBarSteps = MaintenanceExecutionPlanner.plan(
            action: .menuBar,
            before: missingMenuBar,
            uid: 501,
            osMajorVersion: 14
        )
        XCTAssertEqual(menuBarSteps.count, 2)
        XCTAssertTrue(menuBarSteps.allSatisfy { $0.executable.path == "/bin/launchctl" })
        XCTAssertEqual(menuBarSteps[0].arguments, ["kickstart", "gui/501/com.apple.SystemUIServer.agent"])
        XCTAssertEqual(menuBarSteps[1].arguments, ["kickstart", "gui/501/com.apple.controlcenter"])

        // Partial missing: SystemUIServer running, ControlCenter missing -> killall SystemUIServer + kickstart ControlCenter.
        let partialMenuBar = MaintenanceDiagnosticPolicy.assess(
            action: .menuBar,
            processIDs: [300],
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(processName: "SystemUIServer", pid: 300, physicalFootprintBytes: 20_000_000)
            ],
            osMajorVersion: 14
        )
        XCTAssertEqual(partialMenuBar.state, .anomalyDetected)
        XCTAssertEqual(partialMenuBar.reasonCode, .processPartialMissing)
        let partialSteps = MaintenanceExecutionPlanner.plan(
            action: .menuBar,
            before: partialMenuBar,
            uid: 501,
            osMajorVersion: 14
        )
        XCTAssertEqual(partialSteps.count, 2)
        XCTAssertEqual(partialSteps[0].executable.path, "/usr/bin/killall")
        XCTAssertEqual(partialSteps[0].arguments, ["SystemUIServer"])
        XCTAssertEqual(partialSteps[1].executable.path, "/bin/launchctl")
        XCTAssertEqual(partialSteps[1].arguments, ["kickstart", "gui/501/com.apple.controlcenter"])
    }

    func testEveryMaintenanceActionHasNoAnomalyAndAnomalyPreflightPaths() {
        for action in MaintenanceAction.allCases {
            let normal = MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: action == .quickLook ? [] : [101],
                readOnlyProbeSucceeded: true
            )
            XCTAssertEqual(normal.state, .noAnomalyDetected, action.rawValue)
            XCTAssertFalse(normal.headline.isEmpty)
            XCTAssertFalse(normal.detail.isEmpty)

            let abnormal = MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: [],
                readOnlyProbeSucceeded: false
            )
            XCTAssertEqual(abnormal.state, .anomalyDetected, action.rawValue)
            XCTAssertFalse(abnormal.headline.isEmpty)
        }
    }

    func testResourceAnomalyAndMdsStoresContextAreSurfacedInPreflight() {
        let hotQuickLook = MaintenanceDiagnosticPolicy.assess(
            action: .quickLook,
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(
                    processName: "QuickLookUIService",
                    pid: 888,
                    physicalFootprintBytes: 700 * 1_024 * 1_024,
                    cpuPercent: 75.0
                )
            ],
            mdsStoresTelemetry: [
                MaintenanceProcessTelemetry(
                    processName: "mds_stores",
                    pid: 99,
                    physicalFootprintBytes: 300 * 1_024 * 1_024,
                    cpuPercent: 120.0
                )
            ]
        )
        XCTAssertEqual(hotQuickLook.state, .anomalyDetected)
        XCTAssertEqual(hotQuickLook.reasonCode, .quickLookProcessHighResource)
        XCTAssertNotNil(hotQuickLook.supplementaryNote)
        XCTAssertTrue(hotQuickLook.supplementaryNote?.contains("mds_stores") == true)

        let hotFinder = MaintenanceDiagnosticPolicy.assess(
            action: .finder,
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(
                    processName: "Finder",
                    pid: 512,
                    physicalFootprintBytes: 2_000_000_000,
                    cpuPercent: 12.0
                )
            ]
        )
        XCTAssertEqual(hotFinder.state, .anomalyDetected)
        XCTAssertEqual(hotFinder.reasonCode, .processHighResourceAnomaly)
    }

    func testEveryMaintenanceActionHasVerifiedExecutionPath() {
        for action in MaintenanceAction.allCases {
            let before = MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: action == .quickLook ? [] : [101],
                readOnlyProbeSucceeded: true
            )
            let after = MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: action == .quickLook ? [] : [202],
                readOnlyProbeSucceeded: true
            )
            let record = MaintenanceDiagnosticPolicy.verify(
                action: action,
                startedAt: Date(timeIntervalSince1970: 100),
                before: before,
                after: after,
                commandSucceeded: true,
                finishedAt: Date(timeIntervalSince1970: 101)
            )

            let expected: MaintenanceRunOutcome = action == .quickLook
                ? .basicVerificationPassed
                : .verifiedRecovered
            XCTAssertEqual(record.outcome, expected, action.rawValue)
            XCTAssertTrue(record.outcome.isSuccessful)
            XCTAssertFalse(record.summary.isEmpty)
        }

        // Relaunch from missing process verifies as recovered with relaunch reason code.
        let beforeMissing = MaintenanceDiagnosticPolicy.assess(
            action: .finder,
            processIDs: [],
            readOnlyProbeSucceeded: true
        )
        let afterRelaunched = MaintenanceDiagnosticPolicy.assess(
            action: .finder,
            processIDs: [404],
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(processName: "Finder", pid: 404, physicalFootprintBytes: 80_000_000)
            ]
        )
        let relaunchRecord = MaintenanceDiagnosticPolicy.verify(
            action: .finder,
            startedAt: Date(timeIntervalSince1970: 100),
            before: beforeMissing,
            after: afterRelaunched,
            commandSucceeded: true,
            finishedAt: Date(timeIntervalSince1970: 102)
        )
        XCTAssertEqual(relaunchRecord.outcome, .verifiedRecovered)
        XCTAssertEqual(relaunchRecord.reasonCode, .processRelaunchedFromMissing)
    }

    func testEveryMaintenanceActionRefusesToCallMissingRecoverySuccess() {
        for action in MaintenanceAction.allCases {
            let before = MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: action == .quickLook ? [] : [101],
                readOnlyProbeSucceeded: true
            )
            let after = MaintenanceDiagnosticPolicy.assess(
                action: action,
                processIDs: [],
                readOnlyProbeSucceeded: false
            )
            let record = MaintenanceDiagnosticPolicy.verify(
                action: action,
                startedAt: Date(timeIntervalSince1970: 100),
                before: before,
                after: after,
                commandSucceeded: true,
                finishedAt: Date(timeIntervalSince1970: 101)
            )

            XCTAssertEqual(record.outcome, .notRecovered, action.rawValue)
            XCTAssertFalse(record.outcome.isSuccessful)
        }
    }

    func testUnknownPreflightAndCommandFailureStayHonest() {
        for action in MaintenanceAction.allCases {
            let unknown = MaintenanceDiagnosticPolicy.assess(
                action: action,
                readOnlyProbeSucceeded: nil
            )
            XCTAssertEqual(unknown.state, .uncertain)

            let record = MaintenanceDiagnosticPolicy.verify(
                action: action,
                startedAt: Date(timeIntervalSince1970: 100),
                before: unknown,
                after: unknown,
                commandSucceeded: false,
                finishedAt: Date(timeIntervalSince1970: 101)
            )
            XCTAssertEqual(record.outcome, .commandFailed)
            XCTAssertEqual(record.reasonCode, .commandFailed)
        }
    }

    func testMaintenanceHistoryRoundTripsCapsRecordsAndMigratesLegacyChineseKeys() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestMaintenanceTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("maintenance.json")

        // 1. Verify legacy v0.14.x Chinese rawValue payload decodes transparently.
        let legacyJSON = #"""
        [
          {
            "action": "重新启动 Finder",
            "after": {
              "action": "重新启动 Finder",
              "checkedAt": "2026-12-01T10:00:02Z",
              "detail": "进程存在不等于界面一定响应。",
              "headline": "Finder 正在运行（PID 202）。",
              "id": "11111111-1111-1111-1111-111111111111",
              "processIDs": [202],
              "state": "noAnomalyDetected"
            },
            "before": {
              "action": "重新启动 Finder",
              "checkedAt": "2026-12-01T10:00:00Z",
              "detail": "进程存在不等于界面一定响应。",
              "headline": "Finder 正在运行（PID 101）。",
              "id": "22222222-2222-2222-2222-222222222222",
              "processIDs": [101],
              "state": "noAnomalyDetected"
            },
            "commandSucceeded": true,
            "finishedAt": "2026-12-01T10:00:03Z",
            "id": "33333333-3333-3333-3333-333333333333",
            "outcome": "verifiedRecovered",
            "startedAt": "2026-12-01T10:00:00Z",
            "summary": "旧进程已退出，Finder 已以新 PID 恢复。"
          },
          {
            "action": "重新启动菜单栏服务",
            "after": {
              "action": "重新启动菜单栏服务",
              "checkedAt": "2026-12-01T10:01:02Z",
              "detail": "ok",
              "headline": "SystemUIServer 正在运行（PID 404）。",
              "id": "44444444-4444-4444-4444-444444444444",
              "processIDs": [404],
              "state": "noAnomalyDetected"
            },
            "before": {
              "action": "重新启动菜单栏服务",
              "checkedAt": "2026-12-01T10:01:00Z",
              "detail": "ok",
              "headline": "SystemUIServer 正在运行（PID 303）。",
              "id": "55555555-5555-5555-5555-555555555555",
              "processIDs": [303],
              "state": "noAnomalyDetected"
            },
            "commandSucceeded": true,
            "finishedAt": "2026-12-01T10:01:03Z",
            "id": "66666666-6666-6666-6666-666666666666",
            "outcome": "verifiedRecovered",
            "startedAt": "2026-12-01T10:01:00Z",
            "summary": "ok"
          }
        ]
        """#
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(legacyJSON.utf8).write(to: url)

        let migrated = try MaintenanceHistoryPersistence.load(from: url)
        XCTAssertEqual(migrated.count, 2)
        XCTAssertEqual(migrated[0].action, .finder)
        XCTAssertEqual(migrated[0].before.action, .finder)
        XCTAssertEqual(migrated[0].reasonCode, .legacyMigrated)
        XCTAssertEqual(migrated[1].action, .menuBar)

        // Re-save and ensure persisted action IDs are stable English keys.
        try MaintenanceHistoryPersistence.save(migrated, to: url)
        let savedText = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(savedText.contains("\"finder_restart\""))
        XCTAssertTrue(savedText.contains("\"menubar_restart\""))
        XCTAssertFalse(savedText.contains("\"重新启动 Finder\""))
        XCTAssertFalse(savedText.contains("\"重新启动菜单栏服务\""))

        // 2. Verify record cap at 40 entries.
        let evidence = MaintenanceDiagnosticPolicy.assess(
            action: .finder,
            processIDs: [101],
            readOnlyProbeSucceeded: true,
            checkedAt: Date(timeIntervalSince1970: 100)
        )
        var records: [MaintenanceRunRecord] = []
        for index in 0..<45 {
            let after = MaintenanceDiagnosticPolicy.assess(
                action: .finder,
                processIDs: [Int32(200 + index)],
                readOnlyProbeSucceeded: true,
                checkedAt: Date(timeIntervalSince1970: TimeInterval(200 + index))
            )
            let record = MaintenanceDiagnosticPolicy.verify(
                action: .finder,
                startedAt: Date(timeIntervalSince1970: TimeInterval(index)),
                before: evidence,
                after: after,
                commandSucceeded: true,
                finishedAt: Date(timeIntervalSince1970: TimeInterval(300 + index))
            )
            records.append(record)
        }

        try MaintenanceHistoryPersistence.save(records, to: url)
        let loaded = try MaintenanceHistoryPersistence.load(from: url)
        XCTAssertEqual(loaded.count, MaintenanceHistoryPersistence.maximumRecords)
        XCTAssertEqual(loaded.first?.action, .finder)
        XCTAssertEqual(loaded.first?.outcome, .verifiedRecovered)
    }

    func testNativeProbeCapturesWithoutSpawningSubprocesses() {
        let snapshot = MaintenanceNativeProbe.capture(sampleCPUWindowMilliseconds: 0)
        XCTAssertTrue(snapshot.probeSucceeded)
    }

    func testMaintenanceOperationTokenLockPreventsCancelledTaskFromClobberingNewOperation() {
        var lock = MaintenanceOperationTokenLock()
        let firstToken = lock.begin()
        XCTAssertTrue(lock.isCurrent(firstToken))

        // Cancel first operation and immediately start a second one before first unwinds.
        XCTAssertTrue(lock.cancelActive())
        XCTAssertFalse(lock.isCurrent(firstToken))
        let secondToken = lock.begin()
        XCTAssertTrue(lock.isCurrent(secondToken))

        // Late completion/defer from first operation must not clear second operation's lock.
        XCTAssertFalse(lock.finish(token: firstToken))
        XCTAssertEqual(lock.activeToken, secondToken)

        // Matching second token releases the lock cleanly.
        XCTAssertTrue(lock.finish(token: secondToken))
        XCTAssertNil(lock.activeToken)
    }

    func testMenuBarPartialRestartWhenControlCenterKeepsOldPIDIsNotMarkedRecovered() {
        let before = MaintenanceDiagnosticPolicy.assess(
            action: .menuBar,
            processIDs: [300, 301],
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(processName: "SystemUIServer", pid: 300, physicalFootprintBytes: 25_000_000),
                MaintenanceProcessTelemetry(processName: "ControlCenter", pid: 301, physicalFootprintBytes: 40_000_000)
            ],
            osMajorVersion: 14
        )
        let partialAfter = MaintenanceDiagnosticPolicy.assess(
            action: .menuBar,
            processIDs: [400, 301],
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(processName: "SystemUIServer", pid: 400, physicalFootprintBytes: 25_000_000),
                MaintenanceProcessTelemetry(processName: "ControlCenter", pid: 301, physicalFootprintBytes: 40_000_000)
            ],
            osMajorVersion: 14
        )

        let partialAssessments = MaintenanceDiagnosticPolicy.perTargetRecoveryAssessments(
            action: .menuBar,
            before: before,
            after: partialAfter,
            osMajorVersion: 14
        )
        XCTAssertEqual(partialAssessments.first(where: { $0.targetName == "SystemUIServer" })?.isRecovered, true)
        XCTAssertEqual(partialAssessments.first(where: { $0.targetName == "ControlCenter" })?.isRecovered, false)

        let partialRecord = MaintenanceDiagnosticPolicy.verify(
            action: .menuBar,
            startedAt: Date(timeIntervalSince1970: 100),
            before: before,
            after: partialAfter,
            commandSucceeded: true,
            finishedAt: Date(timeIntervalSince1970: 103),
            osMajorVersion: 14
        )
        XCTAssertEqual(partialRecord.outcome, .inconclusive)
        XCTAssertFalse(partialRecord.outcome.isSuccessful)
        XCTAssertEqual(partialRecord.reasonCode, .processPartiallyRecovered)
        XCTAssertTrue(partialRecord.summary.contains("SystemUIServer"))
        XCTAssertTrue(partialRecord.summary.contains("ControlCenter"))

        // Once both SystemUIServer and ControlCenter exit their old PIDs and return with new PIDs:
        let fullAfter = MaintenanceDiagnosticPolicy.assess(
            action: .menuBar,
            processIDs: [400, 401],
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(processName: "SystemUIServer", pid: 400, physicalFootprintBytes: 25_000_000),
                MaintenanceProcessTelemetry(processName: "ControlCenter", pid: 401, physicalFootprintBytes: 40_000_000)
            ],
            osMajorVersion: 14
        )
        let fullRecord = MaintenanceDiagnosticPolicy.verify(
            action: .menuBar,
            startedAt: Date(timeIntervalSince1970: 100),
            before: before,
            after: fullAfter,
            commandSucceeded: true,
            finishedAt: Date(timeIntervalSince1970: 104),
            osMajorVersion: 14
        )
        XCTAssertEqual(fullRecord.outcome, .verifiedRecovered)
        XCTAssertTrue(fullRecord.outcome.isSuccessful)
        XCTAssertEqual(fullRecord.reasonCode, .processReplacedWithNewPID)
    }

    func testQuickLookZeroHelpersDoesNotClaimInterfaceResponsiveness() {
        let idleSnapshot = MaintenanceNativeSnapshot(
            capturedAt: Date(timeIntervalSince1970: 1_000),
            probeSucceeded: true,
            telemetryByProcessName: [:],
            mdsStoresTelemetry: []
        )
        let before = MaintenanceDiagnosticPolicy.assess(
            action: .quickLook,
            nativeSnapshot: idleSnapshot
        )
        XCTAssertEqual(before.state, .noAnomalyDetected)
        XCTAssertEqual(before.reasonCode, .quickLookIdleNoActiveHelpers)
        XCTAssertFalse(before.headline.contains("基础接口可以响应"))
        XCTAssertTrue(before.headline.contains("未见活跃 Quick Look 辅助进程"))

        let record = MaintenanceDiagnosticPolicy.verify(
            action: .quickLook,
            startedAt: Date(timeIntervalSince1970: 1_000),
            before: before,
            after: before,
            commandSucceeded: true,
            finishedAt: Date(timeIntervalSince1970: 1_001)
        )
        XCTAssertEqual(record.outcome, .basicVerificationPassed)
        XCTAssertEqual(record.reasonCode, .quickLookCacheResetSnapshotClean)
        XCTAssertFalse(record.summary.contains("基础接口也能响应"))
        XCTAssertTrue(record.summary.contains("未直接测试预览接口响应"))

        // Explicit interface verification retains `.quickLookResponsive`.
        let explicitInterface = MaintenanceDiagnosticPolicy.assess(
            action: .quickLook,
            readOnlyProbeSucceeded: true,
            quickLookInterfaceVerified: true
        )
        XCTAssertEqual(explicitInterface.reasonCode, .quickLookResponsive)
    }

    func testBatchDiagnosticSummarySurfacesUncertainWithoutFalseAllClear() {
        let cleanEvidence = MaintenanceDiagnosticPolicy.assess(
            action: .finder,
            processIDs: [101],
            readOnlyProbeSucceeded: true,
            processTelemetry: [
                MaintenanceProcessTelemetry(
                    processName: "Finder",
                    pid: 101,
                    physicalFootprintBytes: 80 * 1_024 * 1_024,
                    cpuPercent: 1.0
                )
            ]
        )
        let uncertainEvidence = MaintenanceDiagnosticPolicy.assess(
            action: .dock,
            nativeSnapshot: MaintenanceNativeSnapshot(
                probeSucceeded: false,
                telemetryByProcessName: [:]
            )
        )
        let anomalyEvidence = MaintenanceDiagnosticPolicy.assess(
            action: .menuBar,
            processIDs: [],
            readOnlyProbeSucceeded: true,
            processTelemetry: [],
            osMajorVersion: 15
        )
        XCTAssertEqual(cleanEvidence.state, .noAnomalyDetected)
        XCTAssertEqual(uncertainEvidence.state, .uncertain)
        XCTAssertEqual(anomalyEvidence.state, .anomalyDetected)

        // All clean -> noAnomalyDetected.
        let allClean = MaintenanceBatchDiagnosticSummary.summarize([cleanEvidence])
        XCTAssertEqual(allClean.outcome, .noAnomalyDetected)
        XCTAssertEqual(allClean.anomalyCount, 0)
        XCTAssertEqual(allClean.uncertainCount, 0)

        // Zero anomalies + uncertain items must NEVER report all-clear.
        let uncertainOnly = MaintenanceBatchDiagnosticSummary.summarize([cleanEvidence, uncertainEvidence])
        XCTAssertEqual(uncertainOnly.outcome, .uncertainOnly(uncertainCount: 1))
        XCTAssertEqual(uncertainOnly.anomalyCount, 0)
        XCTAssertEqual(uncertainOnly.uncertainCount, 1)

        // Anomaly only -> anomalyDetected with uncertainCount == 0.
        let anomalyOnly = MaintenanceBatchDiagnosticSummary.summarize([cleanEvidence, anomalyEvidence])
        XCTAssertEqual(anomalyOnly.outcome, .anomalyDetected(anomalyCount: 1, uncertainCount: 0))

        // Anomaly + uncertain -> report both counts.
        let mixed = MaintenanceBatchDiagnosticSummary.summarize([cleanEvidence, anomalyEvidence, uncertainEvidence])
        XCTAssertEqual(mixed.outcome, .anomalyDetected(anomalyCount: 1, uncertainCount: 1))
        XCTAssertEqual(mixed.totalCount, 3)
    }
}

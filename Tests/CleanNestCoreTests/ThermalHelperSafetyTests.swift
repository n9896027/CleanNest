import XCTest
@testable import CleanNestThermalContract

final class ThermalHelperSafetyTests: XCTestCase {
    func testLeaseGateAcceptsOnlyTheThreeFiniteDurations() {
        XCTAssertEqual(ThermalLeaseGate.accepted(15 * 60), .fifteenMinutes)
        XCTAssertEqual(ThermalLeaseGate.accepted(30 * 60), .thirtyMinutes)
        XCTAssertEqual(ThermalLeaseGate.accepted(60 * 60), .oneHour)
        XCTAssertNil(ThermalLeaseGate.accepted(0))
        XCTAssertNil(ThermalLeaseGate.accepted(901))
        XCTAssertNil(ThermalLeaseGate.accepted(2 * 60 * 60))
        XCTAssertNil(ThermalLeaseGate.accepted(.infinity))
        XCTAssertLessThanOrEqual(ThermalControlLease.oneHour.seconds, ThermalLeaseGate.maximumSeconds)
    }

    func testFanlessMachineRejectsWrites() {
        let actuator = MockFanActuator(count: 0)
        let session = ThermalHelperSession(actuator: actuator)
        let response = session.apply(ThermalHelperApplyRequest(percent: 80, lease: .fifteenMinutes))
        XCTAssertEqual(response.phase, .fanlessUnsupported)
        XCTAssertEqual(response.failure, .fanlessUnsupported)
        XCTAssertTrue(actuator.forced.isEmpty)
    }

    func testUnreadableSensorsAndInvalidLimitsDoNotWrite() {
        let missing = MockFanActuator(count: -1)
        XCTAssertEqual(
            ThermalHelperSession(actuator: missing).apply(
                ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes)
            ).failure,
            .unavailable
        )
        XCTAssertTrue(missing.forced.isEmpty)

        let broken = MockFanActuator(count: 1, limits: [
            0: PrivilegedFanLimit(index: 0, minRPM: 0, maxRPM: 4_000)
        ])
        let response = ThermalHelperSession(actuator: broken).apply(
            ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes)
        )
        XCTAssertEqual(response.failure, .invalidLimits)
        XCTAssertTrue(broken.forced.isEmpty)
    }

    func testRequestedSpeedIsClampedToEachFanAndNeverStops() {
        let actuator = twoFanActuator()
        let session = ThermalHelperSession(actuator: actuator)
        let response = session.apply(ThermalHelperApplyRequest(
            rpmByFan: [
                ThermalFanRPM(index: 0, rpm: 0),
                ThermalFanRPM(index: 1, rpm: 99_999)
            ],
            lease: .thirtyMinutes
        ))
        XCTAssertEqual(response.failure, nil)
        XCTAssertEqual(response.phase, .manualLease)
        XCTAssertEqual(actuator.forced.map(\.index), [0, 1])
        XCTAssertEqual(actuator.forced.map(\.rpm), [1_200, 6_000])
        XCTAssertTrue(actuator.forced.allSatisfy { $0.rpm > 0 })

        let percent = ThermalHelperSession(actuator: twoFanActuator()).apply(
            ThermalHelperApplyRequest(percent: 50, lease: .oneHour)
        )
        XCTAssertEqual(percent.appliedRPM.map(\.rpm), [3_200, 3_750])
    }

    func testWriteFailureRestoresSystemControl() {
        let actuator = twoFanActuator()
        actuator.failAfter = 1
        let response = ThermalHelperSession(actuator: actuator).apply(
            ThermalHelperApplyRequest(percent: 70, lease: .fifteenMinutes)
        )
        XCTAssertEqual(response.failure, .writeFailed)
        XCTAssertEqual(response.phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])
    }

    func testLeaseExpiryConnectionDropSleepAndExplicitHandBackRestoreControl() {
        let clock = ManualClock(date: Date(timeIntervalSince1970: 1_700_000_000))
        let actuator = twoFanActuator()
        let session = ThermalHelperSession(actuator: actuator, now: clock.now)
        XCTAssertNil(session.apply(ThermalHelperApplyRequest(percent: 60, lease: .fifteenMinutes)).failure)

        clock.date = clock.date.addingTimeInterval(10 * 60)
        XCTAssertNil(session.renew(.fifteenMinutes).failure)
        clock.date = clock.date.addingTimeInterval(14 * 60)
        XCTAssertEqual(session.evaluateClock().phase, .manualLease)
        XCTAssertTrue(actuator.restored.isEmpty)

        clock.date = clock.date.addingTimeInterval(60)
        let expired = session.evaluateClock()
        XCTAssertEqual(expired.failure, .leaseExpired)
        XCTAssertEqual(expired.phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])

        actuator.restored = []
        _ = session.apply(ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes))
        let dropped = session.noteConnection(alive: false)
        XCTAssertEqual(dropped.failure, .connectionDropped)
        XCTAssertEqual(actuator.restored, [0, 1])
        XCTAssertEqual(
            session.apply(ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes)).failure,
            .rejected
        )

        _ = session.noteConnection(alive: true)
        actuator.restored = []
        _ = session.apply(ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes))
        XCTAssertEqual(session.noteSleep().failure, .systemWillSleep)
        XCTAssertEqual(actuator.restored, [0, 1])
        session.noteWake()
        actuator.restored = []
        _ = session.apply(ThermalHelperApplyRequest(percent: 30, lease: .fifteenMinutes))
        XCTAssertEqual(session.handBack().failure, .handedBack)
        XCTAssertEqual(session.handBack().phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])
    }

    func testReleaseTrustRejectsAWeakerRuleWhenATeamIsPresent() {
        let pinned = ThermalHelperTrust.developerIDRequirement(
            bundleID: ThermalHelperTrust.clientBundleID,
            team: ThermalHelperTrust.productionTeamID
        )
        XCTAssertNotNil(ThermalHelperTrust.validatedRequirement(pinned))
        XCTAssertTrue(ThermalHelperTrust.accepts(
            pinned,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: ThermalHelperTrust.productionTeamID,
            releaseBuild: true
        ))
        let fallback = ThermalHelperTrust.identifierRequirement(bundleID: ThermalHelperTrust.clientBundleID)
        XCTAssertFalse(ThermalHelperTrust.accepts(
            fallback,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: ThermalHelperTrust.productionTeamID,
            releaseBuild: true
        ))
        XCTAssertTrue(ThermalHelperTrust.accepts(
            fallback,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: ThermalHelperTrust.productionTeamID,
            releaseBuild: false
        ))
        XCTAssertTrue(ThermalHelperTrust.accepts(
            fallback,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: nil,
            releaseBuild: true
        ))
        XCTAssertNil(ThermalHelperTrust.validatedRequirement("identifier \"unterminated"))
        XCTAssertFalse(pinned.contains("teamidentifier"))
    }

    func testReadOnlyToolsDoNotDependOnMutationOrTheThermalContract() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manifest = try String(contentsOf: projectRoot.appendingPathComponent("Package.swift"), encoding: .utf8)
        for product in ["CleanNestCLI", "CleanNestMCP"] {
            let marker = ".executableTarget(\n            name: \"\(product)\""
            let start = try XCTUnwrap(manifest.range(of: marker))
            let tail = manifest[start.upperBound...]
            let end = try XCTUnwrap(tail.range(of: "\n        )"))
            let block = String(tail[..<end.lowerBound])
            XCTAssertFalse(block.contains("CleanNestMutation"), product)
            XCTAssertFalse(block.contains("CleanNestThermal"), product)
            XCTAssertTrue(block.contains("CleanNestCore"), product)
        }
    }

    private func twoFanActuator() -> MockFanActuator {
        MockFanActuator(count: 2, limits: [
            0: PrivilegedFanLimit(index: 0, minRPM: 1_200, maxRPM: 5_200),
            1: PrivilegedFanLimit(index: 1, minRPM: 1_500, maxRPM: 6_000)
        ])
    }
}

private final class ManualClock {
    var date: Date
    init(date: Date) { self.date = date }
    func now() -> Date { date }
}

private final class MockFanActuator: ThermalFanActuator {
    var count: Int
    var limitsByIndex: [Int: PrivilegedFanLimit]
    var forced: [(index: Int, rpm: Double)] = []
    var restored: [Int] = []
    var failAfter: Int?

    init(count: Int, limits: [Int: PrivilegedFanLimit] = [:]) {
        self.count = count
        limitsByIndex = limits
    }

    func fanCount() -> Int { count }

    func limits(for fanIndex: Int) -> PrivilegedFanLimit? {
        limitsByIndex[fanIndex]
    }

    func forceRPM(_ rpm: Double, fanIndex: Int) -> Bool {
        if let failAfter, forced.count >= failAfter { return false }
        forced.append((fanIndex, rpm))
        return true
    }

    func restoreAutomatic(fanIndex: Int) -> Bool {
        restored.append(fanIndex)
        return true
    }
}

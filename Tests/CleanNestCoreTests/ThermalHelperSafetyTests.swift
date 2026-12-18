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
        let clock = ManualClock(seconds: 1_700_000_000)
        let actuator = twoFanActuator()
        let session = ThermalHelperSession(actuator: actuator, now: clock.now)
        let owner = UUID()
        XCTAssertNil(session.apply(
            ThermalHelperApplyRequest(percent: 60, lease: .fifteenMinutes),
            owner: owner
        ).failure)

        clock.seconds += 10 * 60
        XCTAssertNil(session.renew(.fifteenMinutes, owner: owner).failure)
        clock.seconds += 14 * 60
        XCTAssertEqual(session.evaluateClock().phase, .manualLease)
        XCTAssertTrue(actuator.restored.isEmpty)

        clock.seconds += 60
        let expired = session.evaluateClock()
        XCTAssertEqual(expired.failure, .leaseExpired)
        XCTAssertEqual(expired.phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])

        actuator.restored = []
        _ = session.apply(ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes), owner: owner)
        let ignored = session.ownerDisconnected(UUID())
        XCTAssertNil(ignored.failure)
        XCTAssertEqual(ignored.phase, .manualLease)
        XCTAssertTrue(actuator.restored.isEmpty)
        let dropped = session.ownerDisconnected(owner)
        XCTAssertEqual(dropped.failure, .connectionDropped)
        XCTAssertEqual(actuator.restored, [0, 1])
        actuator.restored = []
        XCTAssertNil(session.ownerDisconnected(owner).failure)
        XCTAssertTrue(actuator.restored.isEmpty)
        XCTAssertNil(session.apply(ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes)).failure)

        actuator.restored = []
        _ = session.apply(ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes), owner: owner)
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
        XCTAssertFalse(ThermalHelperTrust.accepts(
            fallback,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: nil,
            releaseBuild: true
        ))
        XCTAssertFalse(ThermalHelperTrust.accepts(
            pinned,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: nil,
            releaseBuild: true
        ))
        let foreign = ThermalHelperTrust.developerIDRequirement(
            bundleID: ThermalHelperTrust.clientBundleID,
            team: "OTHERTEAM1"
        )
        XCTAssertFalse(ThermalHelperTrust.accepts(
            foreign,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: "OTHERTEAM1",
            releaseBuild: true
        ))
        XCTAssertNil(ThermalHelperTrust.validatedRequirement("identifier \"unterminated"))
        XCTAssertFalse(pinned.contains("teamidentifier"))
    }

    func testIdleClockDoesNotReadFanCount() {
        let actuator = twoFanActuator()
        let session = ThermalHelperSession(actuator: actuator)
        XCTAssertEqual(actuator.fanCountCalls, 0)
        XCTAssertEqual(session.evaluateClock().phase, .systemAutomatic)
        XCTAssertEqual(actuator.fanCountCalls, 0)
        _ = session.apply(ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes))
        _ = session.handBack()
        let afterHandBack = actuator.fanCountCalls
        _ = session.evaluateClock()
        XCTAssertEqual(actuator.fanCountCalls, afterHandBack)
    }

    func testDuplicateFanIndexesAreRejectedBeforeAWrite() {
        let actuator = twoFanActuator()
        let response = ThermalHelperSession(actuator: actuator).apply(
            ThermalHelperApplyRequest(
                rpmByFan: [
                    ThermalFanRPM(index: 0, rpm: 2_000),
                    ThermalFanRPM(index: 0, rpm: 2_200)
                ],
                lease: .fifteenMinutes
            )
        )
        XCTAssertEqual(response.failure, .invalidRequest)
        XCTAssertTrue(actuator.forced.isEmpty)
        XCTAssertTrue(actuator.restored.isEmpty)
    }

    func testFloatAndFixedPointFanKeysRejectUnexpectedTypesAndRollBack() {
        let encoded = SMCFanCodec.encodeFloatLE(1_800)
        XCTAssertEqual(encoded?.count, 4)
        XCTAssertEqual(
            SMCFanCodec.decode(encoded ?? [], type: SMCFanDataType.flt, size: 4) ?? -1,
            1_800,
            accuracy: 0.01
        )
        let fixed = SMCFanCodec.encodeFPE2(1_200)
        XCTAssertEqual(
            SMCFanCodec.decode(fixed ?? [], type: SMCFanDataType.fpe2, size: 2) ?? -1,
            1_200,
            accuracy: 0.01
        )

        let store = MockSMCStore.oneFan(targetType: SMCFanDataType.flt, targetSize: 4)
        let controller = SMCFanController(access: store)
        XCTAssertTrue(controller.forceRPM(1_800, fanIndex: 0))
        XCTAssertEqual(store.bytes["F0Md"], [1])
        XCTAssertEqual(
            SMCFanCodec.decode(store.bytes["F0Tg"] ?? [], type: SMCFanDataType.flt, size: 4) ?? -1,
            1_800,
            accuracy: 0.01
        )

        store.bytes[SMCFanDataType.manualMaskKey] = SMCFanCodec.encodeUI16(0x0003)
        XCTAssertTrue(controller.restoreAutomatic(fanIndex: 0))
        XCTAssertEqual(store.bytes["F0Md"], [0])
        XCTAssertEqual(store.bytes[SMCFanDataType.manualMaskKey], SMCFanCodec.encodeUI16(0x0002))

        let unexpected = MockSMCStore.oneFan(targetType: 0x7569_3332, targetSize: 4)
        XCTAssertFalse(SMCFanController(access: unexpected).forceRPM(1_800, fanIndex: 0))
        XCTAssertEqual(unexpected.bytes["F0Md"], [0])
        XCTAssertFalse(unexpected.writes.contains { $0.key == "F0Tg" })

        let failing = MockSMCStore.oneFan(targetType: SMCFanDataType.fpe2, targetSize: 2)
        failing.failWrites.insert("F0Tg")
        XCTAssertFalse(SMCFanController(access: failing).forceRPM(2_000, fanIndex: 0))
        XCTAssertEqual(failing.bytes["F0Md"], [0])
        XCTAssertEqual(failing.bytes[SMCFanDataType.manualMaskKey], SMCFanCodec.encodeUI16(0))
    }

    func testReleaseHelpersPinTheProductionTeamAndQuitHandsControlBack() throws {
        let root = projectRoot()
        for relative in [
            "Sources/CleanNestThermalHelper/ThermalHelperPeerTrust.swift",
            "Sources/CleanNestMutation/ThermalHelperClient.swift"
        ] {
            let source = try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
            let marker = "#else"
            var search = source.startIndex..<source.endIndex
            var foundReleasePin = false
            while let start = source.range(of: marker, range: search) {
                guard let end = source.range(of: "#endif", range: start.upperBound..<source.endIndex) else { break }
                let branch = source[start.upperBound..<end.lowerBound]
                if branch.contains("productionTeamID") {
                    foundReleasePin = true
                    XCTAssertFalse(branch.contains("identifierRequirement"), relative)
                }
                search = end.upperBound..<source.endIndex
            }
            XCTAssertTrue(foundReleasePin, relative)
        }

        let helper = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNestThermalHelper/main.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(helper.contains("SIGTERM"))
        XCTAssertTrue(helper.contains("SIGINT"))
        XCTAssertTrue(helper.contains("requestData.count <= 4096"))
        XCTAssertTrue(helper.contains("0x290"))
        XCTAssertTrue(helper.contains("ownerDisconnected"))
        XCTAssertFalse(helper.contains("noteConnection"))

        let license = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNest/AppStore+ThermalLicense.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(functionBody(license, "func installThermalHelper()").contains("offlineLicenseIsActive"))
        XCTAssertTrue(functionBody(license, "func setThermalAutopilotEnabled").contains("offlineLicenseIsActive"))
        XCTAssertTrue(functionBody(license, "func fanWriteIsAllowed()").contains("offlineLicenseIsActive"))
        XCTAssertTrue(functionBody(license, "func removeOfflineLicense()").contains("handBackThermalControlForSleep()"))
        XCTAssertFalse(functionBody(license, "func removeThermalHelper()").contains("offlineLicenseIsActive"))
        XCTAssertTrue(functionBody(license, "func removeThermalHelper()").contains("handBackIfHelperConnected()"))
        XCTAssertFalse(functionBody(license, "func handBackThermalControl()").contains("offlineLicenseIsActive"))

        let lifecycle = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNest/AppStore+Lifecycle.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(functionBody(lifecycle, "func shutdownForTermination()").contains("handBackThermalControlForSleep()"))

        let settings = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNest/SettingsView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(settings.contains("菜单栏监测本身不控制风扇，也不要求管理员密码"))
    }

    func testReadOnlyToolsDoNotDependOnMutationOrTheThermalContract() throws {
        let manifest = try String(contentsOf: projectRoot().appendingPathComponent("Package.swift"), encoding: .utf8)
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

    private func projectRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func functionBody(_ source: String, _ marker: String) -> String {
        guard let start = source.range(of: marker) else { return "" }
        let tail = source[start.upperBound...]
        let next = tail.range(of: "\n    func ") ?? tail.range(of: "\n    private func ")
        return String(next.map { tail[..<$0.lowerBound] } ?? tail)
    }

    private func twoFanActuator() -> MockFanActuator {
        MockFanActuator(count: 2, limits: [
            0: PrivilegedFanLimit(index: 0, minRPM: 1_200, maxRPM: 5_200),
            1: PrivilegedFanLimit(index: 1, minRPM: 1_500, maxRPM: 6_000)
        ])
    }
}

private final class ManualClock {
    var seconds: TimeInterval
    init(seconds: TimeInterval) { self.seconds = seconds }
    func now() -> TimeInterval { seconds }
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

    var fanCountCalls = 0

    func fanCount() -> Int {
        fanCountCalls += 1
        return count
    }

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

private final class MockSMCStore: SMCKeyAccess {
    var infos: [String: SMCKeyInfo] = [:]
    var bytes: [String: [UInt8]] = [:]
    var writes: [(key: String, bytes: [UInt8])] = []
    var failWrites: Set<String> = []

    static func oneFan(targetType: UInt32, targetSize: Int) -> MockSMCStore {
        let store = MockSMCStore()
        store.infos["FNum"] = SMCKeyInfo(dataSize: 1, dataType: SMCFanDataType.ui8)
        store.bytes["FNum"] = [1]
        store.infos["F0Mn"] = SMCKeyInfo(dataSize: 2, dataType: SMCFanDataType.fpe2)
        store.bytes["F0Mn"] = SMCFanCodec.encodeFPE2(1_200) ?? []
        store.infos["F0Mx"] = SMCKeyInfo(dataSize: 2, dataType: SMCFanDataType.fpe2)
        store.bytes["F0Mx"] = SMCFanCodec.encodeFPE2(5_000) ?? []
        store.infos["F0Md"] = SMCKeyInfo(dataSize: 1, dataType: SMCFanDataType.ui8)
        store.bytes["F0Md"] = [0]
        store.infos["F0Tg"] = SMCKeyInfo(dataSize: targetSize, dataType: targetType)
        store.bytes["F0Tg"] = Array(repeating: 0, count: targetSize)
        store.infos[SMCFanDataType.manualMaskKey] = SMCKeyInfo(dataSize: 2, dataType: SMCFanDataType.ui16)
        store.bytes[SMCFanDataType.manualMaskKey] = SMCFanCodec.encodeUI16(0)
        return store
    }

    func keyInfo(_ key: String) -> SMCKeyInfo? { infos[key] }

    func readBytes(_ key: String, size: Int) -> [UInt8]? {
        guard let stored = bytes[key], stored.count >= size else { return nil }
        return Array(stored.prefix(size))
    }

    func writeBytes(_ key: String, bytes: [UInt8]) -> Bool {
        writes.append((key: key, bytes: bytes))
        guard !failWrites.contains(key) else { return false }
        self.bytes[key] = bytes
        return true
    }
}

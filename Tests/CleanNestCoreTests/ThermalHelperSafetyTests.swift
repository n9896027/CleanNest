import CryptoKit
import Foundation
import ServiceManagement
import XCTest
@testable import CleanNestMutation
@testable import CleanNestThermalContract

final class ThermalHelperSafetyTests: XCTestCase {
    private let testPrivateKey = Curve25519.Signing.PrivateKey()

    private func makeTestVerifier() -> CN1LicenseVerifier {
        try! CN1LicenseVerifier(publicKeyRawBytes: testPrivateKey.publicKey.rawRepresentation)
    }

    private func makeValidCN1(
        tier: String = "founding_pro",
        seats: Int = 1,
        licenseID: String = "lic_safety_1001"
    ) -> String {
        let payload = """
        {"v":1,"product":"cleannest","tier":"\(tier)","seats":\(seats),"lic_id":"\(licenseID)","issued_at":"2026-01-15T00:00:00Z"}
        """
        let segment = CN1LicenseVerifier.encodeBase64URL(Data(payload.utf8))
        let signature = try! testPrivateKey.signature(for: Data(segment.utf8))
        return "CN1.\(segment).\(CN1LicenseVerifier.encodeBase64URL(signature))"
    }

    private func makeSession(
        actuator: ThermalFanActuator,
        now: @escaping () -> ContinuousClock.Instant = { .now },
        recoveryJournal: ThermalRecoveryJournalProtocol? = nil
    ) -> ThermalHelperSession {
        ThermalHelperSession(
            actuator: actuator,
            now: now,
            recoveryJournal: recoveryJournal,
            licenseVerifier: makeTestVerifier()
        )
    }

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
        let session = makeSession(actuator: actuator)
        let response = session.apply(
            ThermalHelperApplyRequest(percent: 80, lease: .fifteenMinutes, cn1Credential: makeValidCN1())
        )
        XCTAssertEqual(response.phase, .fanlessUnsupported)
        XCTAssertEqual(response.failure, .fanlessUnsupported)
        XCTAssertTrue(actuator.forced.isEmpty)
    }

    func testUnreadableSensorsAndInvalidLimitsDoNotWrite() {
        let missing = MockFanActuator(count: -1)
        XCTAssertEqual(
            makeSession(actuator: missing).apply(
                ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes, cn1Credential: makeValidCN1())
            ).failure,
            .unavailable
        )
        XCTAssertTrue(missing.forced.isEmpty)

        let broken = MockFanActuator(count: 1, limits: [
            0: PrivilegedFanLimit(index: 0, minRPM: 0, maxRPM: 4_000)
        ])
        let response = makeSession(actuator: broken).apply(
            ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes, cn1Credential: makeValidCN1())
        )
        XCTAssertEqual(response.failure, .invalidLimits)
        XCTAssertTrue(broken.forced.isEmpty)
    }

    func testRequestedSpeedIsClampedToEachFanAndNeverStops() {
        let actuator = twoFanActuator()
        let session = makeSession(actuator: actuator)
        let credential = makeValidCN1()
        let response = session.apply(ThermalHelperApplyRequest(
            rpmByFan: [
                ThermalFanRPM(index: 0, rpm: 0),
                ThermalFanRPM(index: 1, rpm: 99_999)
            ],
            lease: .thirtyMinutes,
            cn1Credential: credential
        ))
        XCTAssertEqual(response.failure, nil)
        XCTAssertEqual(response.phase, .manualLease)
        XCTAssertEqual(actuator.forced.map(\.index), [0, 1])
        XCTAssertEqual(actuator.forced.map(\.rpm), [1_200, 6_000])
        XCTAssertTrue(actuator.forced.allSatisfy { $0.rpm > 0 })

        let percent = makeSession(actuator: twoFanActuator()).apply(
            ThermalHelperApplyRequest(percent: 50, lease: .oneHour, cn1Credential: credential)
        )
        XCTAssertEqual(percent.appliedRPM.map(\.rpm), [3_200, 3_750])
    }

    func testWriteFailureRestoresSystemControl() {
        let actuator = twoFanActuator()
        actuator.failAfter = 1
        let response = makeSession(actuator: actuator).apply(
            ThermalHelperApplyRequest(percent: 70, lease: .fifteenMinutes, cn1Credential: makeValidCN1())
        )
        XCTAssertEqual(response.failure, .writeFailed)
        XCTAssertEqual(response.phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])
    }

    func testLeaseExpiryConnectionDropSleepAndExplicitHandBackRestoreControl() {
        let clock = ManualClock()
        let actuator = twoFanActuator()
        let session = makeSession(actuator: actuator, now: clock.now)
        let owner = UUID()
        let credential = makeValidCN1()
        XCTAssertNil(session.apply(
            ThermalHelperApplyRequest(percent: 60, lease: .fifteenMinutes, cn1Credential: credential),
            owner: owner
        ).failure)

        clock.elapsed += .seconds(10 * 60)
        XCTAssertNil(session.renew(.fifteenMinutes, cn1Credential: credential, owner: owner).failure)
        clock.elapsed += .seconds(14 * 60)
        XCTAssertEqual(session.evaluateClock().phase, .manualLease)
        XCTAssertTrue(actuator.restored.isEmpty)

        clock.elapsed += .seconds(60)
        let expired = session.evaluateClock()
        XCTAssertEqual(expired.failure, .leaseExpired)
        XCTAssertEqual(expired.phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])

        actuator.restored = []
        _ = session.apply(
            ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes, cn1Credential: credential),
            owner: owner
        )
        let ignored = session.disconnect(owner: UUID())
        XCTAssertNil(ignored.failure)
        XCTAssertEqual(ignored.phase, .manualLease)
        XCTAssertTrue(actuator.restored.isEmpty)
        let dropped = session.disconnect(owner: owner)
        XCTAssertEqual(dropped.failure, .connectionDropped)
        XCTAssertEqual(actuator.restored, [0, 1])
        actuator.restored = []
        XCTAssertNil(session.disconnect(owner: owner).failure)
        XCTAssertTrue(actuator.restored.isEmpty)

        actuator.restored = []
        _ = session.apply(
            ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes, cn1Credential: credential),
            owner: owner
        )
        XCTAssertEqual(session.noteSleep().failure, .systemWillSleep)
        XCTAssertEqual(actuator.restored, [0, 1])
        session.noteWake()
        actuator.restored = []
        _ = session.apply(
            ThermalHelperApplyRequest(percent: 30, lease: .fifteenMinutes, cn1Credential: credential),
            owner: owner
        )
        let handedBack = session.handBack()
        XCTAssertEqual(handedBack.failure, .handedBack)
        XCTAssertEqual(handedBack.phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])
    }

    func testRestoreFailurePersistsEvenIfFanCountCannotBeRead() {
        let actuator = twoFanActuator()
        let session = makeSession(actuator: actuator)
        let request = ThermalHelperApplyRequest(
            percent: 60,
            lease: .fifteenMinutes,
            cn1Credential: makeValidCN1()
        )
        XCTAssertNil(session.apply(request).failure)

        actuator.count = -1
        actuator.restoreFailures = [1]
        let first = session.handBack()
        XCTAssertEqual(first.phase, .restorePending)
        XCTAssertEqual(first.failure, .restoreFailed)
        XCTAssertEqual(first.appliedRPM.map(\.index), [1])
        XCTAssertEqual(actuator.restored, [0, 1])

        XCTAssertEqual(session.apply(request).failure, .restoreFailed)
        XCTAssertEqual(actuator.forced.count, 2)
        actuator.restoreFailures = []
        XCTAssertEqual(session.evaluateClock().phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1, 1, 1])
    }

    func testFailedFirstWriteAndFailedRollbackAreRetried() {
        let actuator = twoFanActuator()
        actuator.failAfter = 0
        actuator.restoreFailures = [0]
        let session = makeSession(actuator: actuator)
        let request = ThermalHelperApplyRequest(
            percent: 50,
            lease: .fifteenMinutes,
            cn1Credential: makeValidCN1()
        )
        XCTAssertEqual(session.apply(request).phase, .restorePending)
        XCTAssertEqual(actuator.restored, [0])
        actuator.restoreFailures = []
        XCTAssertEqual(session.evaluateClock().phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 0])
    }

    func testExpiredLeaseCannotBeRenewedBeforeTimerTick() {
        let clock = ManualClock()
        let actuator = twoFanActuator()
        let session = makeSession(actuator: actuator, now: clock.now)
        let owner = UUID()
        let other = UUID()
        let credential = makeValidCN1()
        let request = ThermalHelperApplyRequest(
            percent: 60,
            lease: .fifteenMinutes,
            cn1Credential: credential
        )
        XCTAssertEqual(session.apply(request, owner: owner).phase, .manualLease)
        XCTAssertEqual(session.renew(.oneHour, cn1Credential: credential, owner: other).failure, .rejected)
        XCTAssertEqual(session.disconnect(owner: other).phase, .manualLease)
        clock.elapsed = .seconds(900)
        XCTAssertEqual(session.renew(.oneHour, cn1Credential: credential, owner: owner).failure, .leaseExpired)
        XCTAssertEqual(actuator.restored, [0, 1])
    }

    func testOwnerDisconnectRestoresWithAnotherConnectionStillOpen() {
        let actuator = twoFanActuator()
        let session = makeSession(actuator: actuator)
        let owner = UUID()
        let other = UUID()
        let request = ThermalHelperApplyRequest(
            percent: 60,
            lease: .fifteenMinutes,
            cn1Credential: makeValidCN1()
        )
        XCTAssertEqual(session.apply(request, owner: owner).phase, .manualLease)
        XCTAssertEqual(session.apply(request, owner: other).failure, .rejected)
        XCTAssertEqual(session.disconnect(owner: owner).phase, .systemAutomatic)
        XCTAssertEqual(session.disconnect(owner: owner).phase, .systemAutomatic)
        XCTAssertEqual(actuator.restored, [0, 1])
    }

    func testAbsoluteRequestRejectsDuplicatePartialAndMixedForms() {
        let actuator = twoFanActuator()
        let session = makeSession(actuator: actuator)
        let credential = makeValidCN1()
        let left = ThermalFanRPM(index: 0, rpm: 2_000)
        let right = ThermalFanRPM(index: 1, rpm: 2_000)
        let requests = [
            ThermalHelperApplyRequest(rpmByFan: [left, left], lease: .fifteenMinutes, cn1Credential: credential),
            ThermalHelperApplyRequest(rpmByFan: [left], lease: .fifteenMinutes, cn1Credential: credential),
            ThermalHelperApplyRequest(percent: 50, rpmByFan: [left, right], lease: .fifteenMinutes, cn1Credential: credential)
        ]
        for request in requests {
            XCTAssertEqual(session.apply(request).failure, .invalidRequest)
        }
        XCTAssertTrue(actuator.forced.isEmpty)
    }

    func testProductionTrustUsesFixedDeveloperIDRequirements() {
        for bundleID in [ThermalHelperTrust.clientBundleID, ThermalHelperTrust.helperBundleID] {
            let expected = ThermalHelperTrust.developerIDRequirement(bundleID: bundleID, team: "NC33STD88A")
            XCTAssertEqual(ThermalHelperTrust.productionRequirement(bundleID: bundleID), expected)
            XCTAssertNotEqual(ThermalHelperTrust.productionRequirement(bundleID: bundleID), "identifier \"\(bundleID)\"")
            XCTAssertFalse(expected.contains("teamidentifier"))
        }
        XCTAssertNil(ThermalHelperTrust.validatedRequirement("identifier \"unterminated"))
    }

    func testIdleClockDoesNotReadFanCount() {
        let actuator = twoFanActuator()
        let session = makeSession(actuator: actuator)
        XCTAssertEqual(actuator.fanCountCalls, 0)
        XCTAssertEqual(session.evaluateClock().phase, .systemAutomatic)
        XCTAssertEqual(actuator.fanCountCalls, 0)
        _ = session.apply(
            ThermalHelperApplyRequest(percent: 40, lease: .fifteenMinutes, cn1Credential: makeValidCN1())
        )
        _ = session.handBack()
        let afterHandBack = actuator.fanCountCalls
        _ = session.evaluateClock()
        XCTAssertEqual(actuator.fanCountCalls, afterHandBack)
    }

    func testXPCRequestDecodingBoundsAcceptMaximumCN1AndRejectOversizedPayloads() throws {
        // An 8192-byte CN1 credential envelope must decode cleanly within the 16 KiB bound.
        let valid = makeValidCN1()
        let padded = String(repeating: " ", count: CN1LicenseVerifier.maximumCredentialBytes - valid.utf8.count) + valid
        XCTAssertEqual(padded.utf8.count, CN1LicenseVerifier.maximumCredentialBytes)
        let applyPayload = try ThermalHelperCodec.encode(
            ThermalHelperApplyRequest(percent: 50, lease: .fifteenMinutes, cn1Credential: padded)
        )
        XCTAssertLessThanOrEqual(applyPayload.count, ThermalHelperCodec.maximumCredentialedRequestBytes)
        let decodedApply = try ThermalHelperCodec.decodeApplyRequest(from: applyPayload)
        XCTAssertEqual(decodedApply.percent, 50)

        let renewPayload = try ThermalHelperCodec.encode(
            ThermalHelperRenewRequest(lease: .thirtyMinutes, cn1Credential: padded)
        )
        let decodedRenew = try ThermalHelperCodec.decodeRenewRequest(from: renewPayload)
        XCTAssertEqual(decodedRenew.lease, .thirtyMinutes)

        // Credentials exceeding 8192 bytes or payloads exceeding 16384 bytes must fail closed.
        let oversizedCredential = padded + " "
        let oversizedApply = try ThermalHelperCodec.encode(
            ThermalHelperApplyRequest(percent: 50, lease: .fifteenMinutes, cn1Credential: oversizedCredential)
        )
        XCTAssertThrowsError(try ThermalHelperCodec.decodeApplyRequest(from: oversizedApply)) {
            XCTAssertEqual($0 as? ThermalHelperCodecError, .payloadTooLarge)
        }
        let giantRaw = Data(repeating: 0x20, count: ThermalHelperCodec.maximumCredentialedRequestBytes + 1)
        XCTAssertThrowsError(try ThermalHelperCodec.decodeApplyRequest(from: giantRaw)) {
            XCTAssertEqual($0 as? ThermalHelperCodecError, .payloadTooLarge)
        }
        XCTAssertThrowsError(try ThermalHelperCodec.decodeRenewRequest(from: giantRaw)) {
            XCTAssertEqual($0 as? ThermalHelperCodecError, .payloadTooLarge)
        }
    }

    func testFloatAndFixedPointFanKeysRejectUnexpectedTypesAndRollBack() {
        let encoded = SMCFanCodec.encodeFloatLE(1_800)
        XCTAssertEqual(encoded?.count, 4)
        XCTAssertEqual(
            SMCFanCodec.decode(encoded ?? [], type: SMCFanDataType.flt, size: 4) ?? -1,
            1_800,
            accuracy: 0.01
        )
        // fpe2 preserves 0.25 RPM fractional resolution and rejects values above 16383.75 RPM.
        let fixed = SMCFanCodec.encodeFPE2(1_200.75)
        XCTAssertEqual(
            SMCFanCodec.decode(fixed ?? [], type: SMCFanDataType.fpe2, size: 2) ?? -1,
            1_200.75,
            accuracy: 0.001
        )
        XCTAssertNil(SMCFanCodec.encodeFPE2(16_384.0))
        // Exact size checks reject truncated/overlong buffers.
        XCTAssertNil(SMCFanCodec.decode([1, 2], type: SMCFanDataType.ui8, size: 2))
        XCTAssertNil(SMCFanCodec.decode([1, 2, 3], type: SMCFanDataType.fpe2, size: 3))

        let store = MockSMCStore.oneFan(targetType: SMCFanDataType.flt, targetSize: 4)
        let controller = SMCFanController(access: store)
        XCTAssertEqual(controller.isManualMode(fanIndex: 0), false)
        XCTAssertTrue(controller.forceRPM(1_800, fanIndex: 0))
        XCTAssertEqual(controller.isManualMode(fanIndex: 0), true)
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
        XCTAssertEqual(controller.isManualMode(fanIndex: 0), false)

        // Stuck read-back on restore must return false (never falsely claim automatic).
        store.bytes["F0Md"] = [1]
        store.ignoreWrites.insert("F0Md")
        XCTAssertFalse(controller.restoreAutomatic(fanIndex: 0))
        store.ignoreWrites.remove("F0Md")
        XCTAssertTrue(controller.restoreAutomatic(fanIndex: 0))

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

    // MARK: - 1/5 Report Named Test: Cleanup Ignores License State & Waits for Ack

    func testCleanupIgnoresLicenseStateAndWaitsForAcknowledgment() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let license = FakeLicenseStore()
        let rpc = FakeThermalHelperClient()
        let service = FakeThermalHelperService(currentStatus: .enabled)
        let coordinator = ThermalControlCoordinator(
            demoMode: false,
            licenseStore: license,
            helperClient: rpc,
            helperService: service,
            selfMatchesProduction: { true },
            now: { now }
        )
        let sample = ThermalSampleContext(
            monitorActive: true,
            refreshIntervalSeconds: 2,
            fanCount: 2,
            temperatureCelsius: 84,
            sampledAt: now,
            systemLoadWatts: 35,
            activeInference: true
        )

        // Unactivated and corrupted/invalid license states must block all apply/renew writes.
        for state in [FakeLicenseStore.State.unactivated, .corrupted, .invalid] {
            license.state = state
            XCTAssertFalse(coordinator.setThermalAutopilotEnabled(true, context: sample))
            XCTAssertNil(coordinator.prepareManualApply(percent: 65, context: sample))
            coordinator.thermalAutopilotEnabled = true
            XCTAssertNil(coordinator.considerAutopilot(sample: sample))
        }
        XCTAssertEqual(rpc.applyCalls, 0)
        XCTAssertEqual(rpc.renewCalls, 0)
        XCTAssertGreaterThan(rpc.handBackCalls, 0)

        // handBack is always callable without a license, and unregister refuses when unconfirmed.
        license.state = .unactivated
        rpc.handBackResponse = ThermalHelperResponse(
            phase: .restorePending,
            failure: .restoreFailed,
            fanCount: 2,
            appliedRPM: [ThermalFanRPM(index: 1, rpm: 3_000)]
        )
        let failedRemove = coordinator.removeThermalHelper(fanCount: 2)
        XCTAssertFalse(failedRemove)
        XCTAssertEqual(service.unregisterCalls, 0)
        XCTAssertEqual(coordinator.thermalControlMessage, "未确认系统已接管风扇，请重试。")

        // Nil RPC response (connection drop/timeout) also blocks unregister while enabled.
        rpc.handBackResponse = nil
        XCTAssertFalse(coordinator.removeThermalHelper(fanCount: 2))
        XCTAssertEqual(service.unregisterCalls, 0)
        XCTAssertEqual(coordinator.thermalControlMessage, "未确认系统已接管风扇，请重试。")

        // Once automatic mode is confirmed, unregister succeeds even without a license.
        rpc.handBackResponse = ThermalHelperResponse(
            phase: .systemAutomatic,
            failure: .handedBack,
            fanCount: 2
        )
        let removed = coordinator.removeThermalHelper(fanCount: 2)
        XCTAssertTrue(removed)
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertEqual(coordinator.thermalControlMessage, "")
    }

    // MARK: - 2/5 Report Named Test: Queued Apply Cannot Overtake HandBack & Stale Invalidation

    func testQueuedApplyCannotOvertakeHandBack() {
        let server = FakeXPCServer()
        let recorder = ConnectionRecorder()

        let client = ThermalHelperClient(
            serviceStatusProvider: { .enabled },
            connectionFactory: {
                let conn = FakeXPCConnection(proxy: server)
                recorder.append(conn)
                return conn
            }
        )

        let applyReady = expectation(description: "apply thread captured write generation")
        let releaseApply = expectation(description: "release apply after handBack")
        let applyFinished = expectation(description: "apply returned nil")

        let capturedGeneration = client.writeGeneration()
        let resultBox = ResponseBox()
        let request = ThermalHelperApplyRequest(
            percent: 70,
            lease: .fifteenMinutes,
            cn1Credential: makeValidCN1()
        )

        DispatchQueue.global(qos: .userInitiated).async {
            applyReady.fulfill()
            self.wait(for: [releaseApply], timeout: 5)
            resultBox.value = client.apply(request, generation: capturedGeneration, timeout: 1)
            applyFinished.fulfill()
        }

        wait(for: [applyReady], timeout: 5)
        let handBackResponse = client.handBack(timeout: 1)
        XCTAssertEqual(handBackResponse?.phase, .systemAutomatic)
        XCTAssertEqual(handBackResponse?.failure, .handedBack)

        releaseApply.fulfill()
        wait(for: [applyFinished], timeout: 5)
        XCTAssertNil(resultBox.value)
        XCTAssertEqual(server.applyCount, 0)
        XCTAssertEqual(server.handBackCount, 1)

        // Verify a delayed invalidation callback from an older connection never wipes a newer one.
        // Force connection 1 to fail a call so connection 2 is created on the next RPC.
        server.dropNextApply = true
        let nextGen = client.writeGeneration()
        XCTAssertNil(client.apply(request, generation: nextGen, timeout: 0.05))
        server.dropNextApply = false

        let conn1 = recorder.first
        XCTAssertNotNil(conn1)

        // Next call establishes connection 2.
        let gen2 = client.writeGeneration()
        let okResponse = client.apply(request, generation: gen2, timeout: 1)
        XCTAssertEqual(okResponse?.phase, .manualLease)
        XCTAssertEqual(recorder.count, 2)

        // Fire connection 1's invalidationHandler late; connection 2 must remain intact and reused.
        conn1?.fireInvalidation()
        let gen3 = client.writeGeneration()
        let stillAlive = client.apply(request, generation: gen3, timeout: 1)
        XCTAssertEqual(stillAlive?.phase, .manualLease)
        XCTAssertEqual(recorder.count, 2)
    }

    // MARK: - 3/5 Report Named Test: Interrupted Sleep, Wake Recovery & Crash Journal Recovery

    func testInterruptedSleepAndWakeRecovery() throws {
        let clock = ManualClock()
        let actuator = twoFanActuator()
        let journalDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("thermal-journal-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: journalDir) }

        let journal = ThermalRecoveryJournal(directoryURL: journalDir)
        let session = makeSession(actuator: actuator, now: clock.now, recoveryJournal: journal)
        var allowPowerCount = 0
        let power = ThermalPowerEventCoordinator(session: session) {
            allowPowerCount += 1
        }
        let owner = UUID()
        let credential = makeValidCN1()
        let request = ThermalHelperApplyRequest(
            percent: 65,
            lease: .fifteenMinutes,
            cn1Credential: credential
        )

        // Sequence 1: CanSleep -> WillNotSleep (idle sleep vetoed) must not leave a stuck latch.
        XCTAssertEqual(session.apply(request, owner: owner).phase, .manualLease)
        power.handle(.canSleep)
        XCTAssertEqual(allowPowerCount, 1)
        power.handle(.willNotSleep)
        XCTAssertEqual(session.renew(.fifteenMinutes, cn1Credential: credential, owner: owner).phase, .manualLease)
        XCTAssertEqual(session.apply(request, owner: owner).phase, .manualLease)

        // Sequence 2: Real WillSleep with restore read-back failure enters .restorePending,
        // blocks new writes across HasPoweredOn, and retries until confirmed automatic.
        actuator.restoreFailures = [1]
        power.handle(.willSleep)
        XCTAssertEqual(allowPowerCount, 2)
        XCTAssertEqual(session.status().phase, .restorePending)

        power.handle(.hasPoweredOn)
        XCTAssertEqual(session.status().phase, .restorePending)
        let forcedBeforeBlockedWrite = actuator.forced.count
        XCTAssertEqual(session.apply(request, owner: owner).failure, .restoreFailed)
        XCTAssertEqual(session.renew(.fifteenMinutes, cn1Credential: credential, owner: owner).failure, .restoreFailed)
        XCTAssertEqual(actuator.forced.count, forcedBeforeBlockedWrite)

        actuator.restoreFailures = []
        power.handle(.hasPoweredOn)
        XCTAssertEqual(session.status().phase, .systemAutomatic)
        XCTAssertEqual(journal.loadState(), .clean)

        // Sequence 3: Simulated daemon crash (SIGKILL) leaves persistent journal + manual SMC mode.
        // A brand-new session reconciles at startup without any GUI client or CN1 credential.
        let crashedActuator = twoFanActuator()
        let crashedSession = makeSession(actuator: crashedActuator, recoveryJournal: journal)
        XCTAssertEqual(crashedSession.apply(request, owner: owner).phase, .manualLease)
        XCTAssertEqual(journal.loadState(), .pending([0, 1]))
        XCTAssertEqual(crashedActuator.isManualMode(fanIndex: 0), true)
        XCTAssertEqual(crashedActuator.isManualMode(fanIndex: 1), true)

        // Verify journal directory/file permissions (0700 / 0600).
        let dirPerms = try FileManager.default.attributesOfItem(atPath: journalDir.path)[.posixPermissions] as? NSNumber
        let fileURL = journalDir.appendingPathComponent("pending-fans.json")
        let filePerms = try FileManager.default.attributesOfItem(atPath: fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual((dirPerms?.intValue ?? 0) & 0o777, 0o700)
        XCTAssertEqual((filePerms?.intValue ?? 0) & 0o777, 0o600)

        // Simulate crash -> launchd restarts fresh daemon instance sharing hardware & journal.
        crashedActuator.restored = []
        crashedActuator.restoreFailures = [1]
        let restartedSession = makeSession(actuator: crashedActuator, recoveryJournal: journal)
        let startup = restartedSession.reconcileStartup()
        XCTAssertEqual(startup.phase, .restorePending)
        XCTAssertEqual(startup.failure, .restoreFailed)
        XCTAssertEqual(crashedActuator.restored, [0, 1])
        XCTAssertEqual(journal.loadState(), .pending([1]))
        // Still blocks writes until fan 1 is confirmed automatic.
        XCTAssertEqual(restartedSession.apply(request, owner: UUID()).failure, .restoreFailed)

        crashedActuator.restoreFailures = []
        let recovered = restartedSession.evaluateClock()
        XCTAssertEqual(recovered.phase, .systemAutomatic)
        XCTAssertEqual(journal.loadState(), .clean)
        XCTAssertEqual(crashedActuator.isManualMode(fanIndex: 0), false)
        XCTAssertEqual(crashedActuator.isManualMode(fanIndex: 1), false)

        // Sequence 4: Even if the journal is absent, startup probes hardware manual mode and restores it.
        let orphanActuator = twoFanActuator()
        orphanActuator.manualFans = [1]
        let orphanSession = makeSession(actuator: orphanActuator, recoveryJournal: journal)
        let orphanRecovered = orphanSession.reconcileStartup()
        XCTAssertEqual(orphanRecovered.phase, .systemAutomatic)
        XCTAssertEqual(orphanActuator.restored, [1])
        XCTAssertEqual(orphanActuator.isManualMode(fanIndex: 1), false)
    }

    // MARK: - 4/5 Report Named Test: Release Peer & Installed Bundle Policy

    func testReleasePeerAndInstalledBundlePolicy() throws {
        let root = projectRoot()

        // Peer trust requirements pin exact bundle IDs, Apple generic anchor, Developer ID OIDs, and team NC33STD88A.
        let clientReq = try XCTUnwrap(ThermalHelperTrust.productionRequirement(bundleID: ThermalHelperTrust.clientBundleID))
        let helperReq = try XCTUnwrap(ThermalHelperTrust.productionRequirement(bundleID: ThermalHelperTrust.helperBundleID))
        XCTAssertTrue(clientReq.contains("identifier \"com.zone.cleannest\""))
        XCTAssertTrue(helperReq.contains("identifier \"com.zone.cleannest.thermal-helper\""))
        for req in [clientReq, helperReq] {
            XCTAssertTrue(req.contains("anchor apple generic"))
            XCTAssertTrue(req.contains("1.2.840.113635.100.6.2.6"))
            XCTAssertTrue(req.contains("1.2.840.113635.100.6.1.13"))
            XCTAssertTrue(req.contains("certificate leaf[subject.OU] = \"NC33STD88A\""))
            XCTAssertFalse(req.contains("teamidentifier"))
        }
        let wrongTeam = ThermalHelperTrust.developerIDRequirement(
            bundleID: ThermalHelperTrust.clientBundleID,
            team: "WRONGTEAM9"
        )
        XCTAssertNotEqual(wrongTeam, clientReq)

        // Repo LaunchDaemon plist must declare exact Label, BundleProgram, MachServices, and KeepAlive.SuccessfulExit=false.
        let daemonPlistURL = root.appendingPathComponent("Resources/CleanNestThermalHelper-LaunchDaemon.plist")
        let plistData = try Data(contentsOf: daemonPlistURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(plist["Label"] as? String, "com.zone.cleannest.thermal-helper")
        XCTAssertEqual(plist["BundleProgram"] as? String, "Contents/Helpers/CleanNestThermalHelper")
        XCTAssertEqual((plist["MachServices"] as? [String: Bool])?["com.zone.cleannest.thermal-helper"], true)
        XCTAssertEqual((plist["KeepAlive"] as? [String: Bool])?["SuccessfulExit"], false)

        // Build an isolated sandbox .app fixture (no SMC RPC, no system installation) to exercise check-thermal-helper-bundle.sh.
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("thermal-bundle-policy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let appDir = sandbox.appendingPathComponent("CleanNest.app", isDirectory: true)
        let contentsDir = appDir.appendingPathComponent("Contents", isDirectory: true)
        let macOSDir = contentsDir.appendingPathComponent("MacOS", isDirectory: true)
        let helpersDir = contentsDir.appendingPathComponent("Helpers", isDirectory: true)
        let launchDaemonsDir = contentsDir.appendingPathComponent("Library/LaunchDaemons", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: helpersDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: launchDaemonsDir, withIntermediateDirectories: true)

        let appInfoPlist = root.appendingPathComponent("Resources/Info.plist")
        let installedAppInfoPlist = contentsDir.appendingPathComponent("Info.plist")
        try FileManager.default.copyItem(at: appInfoPlist, to: installedAppInfoPlist)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: installedAppInfoPlist.path)

        let dummyC = sandbox.appendingPathComponent("dummy.c")
        try "int main(void) { return 0; }\n".write(to: dummyC, atomically: true, encoding: .utf8)

        let appBin = macOSDir.appendingPathComponent("CleanNest")
        let helperBin = helpersDir.appendingPathComponent("CleanNestThermalHelper")
        let helperInfoPlist = root.appendingPathComponent("Resources/CleanNestThermalHelper-Info.plist")

        let compileApp = try runProcess("/usr/bin/clang", [dummyC.path, "-o", appBin.path])
        XCTAssertEqual(compileApp.status, 0, compileApp.output)
        let compileHelper = try runProcess("/usr/bin/clang", [
            dummyC.path,
            "-Wl,-sectcreate,__TEXT,__info_plist,\(helperInfoPlist.path)",
            "-o", helperBin.path
        ])
        XCTAssertEqual(compileHelper.status, 0, compileHelper.output)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: appBin.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperBin.path)

        let installedDaemon = launchDaemonsDir.appendingPathComponent("com.zone.cleannest.thermal-helper.plist")
        try FileManager.default.copyItem(at: daemonPlistURL, to: installedDaemon)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: installedDaemon.path)

        let gateScript = root.appendingPathComponent("scripts/check-thermal-helper-bundle.sh").path
        let arch = try processStdout("/usr/bin/lipo", ["-archs", helperBin.path]).trimmingCharacters(in: .whitespacesAndNewlines)

        // 1) Valid layout passes verify_thermal_helper_layout, while ad-hoc signature is rejected by verify_thermal_helper_bundle.
        // Sign nested helper first, then the outer .app bundle (matching build.sh order).
        let signHelper = try runProcess("/usr/bin/codesign", ["--force", "--sign", "-", "-i", "com.zone.cleannest.thermal-helper", helperBin.path])
        XCTAssertEqual(signHelper.status, 0, signHelper.output)
        let signApp = try runProcess("/usr/bin/codesign", ["--force", "--sign", "-", "-i", "com.zone.cleannest", appDir.path])
        XCTAssertEqual(signApp.status, 0, signApp.output)
        XCTAssertFalse(ThermalHelperTrust.binaryMatchesProduction(at: appBin, bundleID: ThermalHelperTrust.clientBundleID))
        XCTAssertFalse(ThermalHelperTrust.binaryMatchesProduction(at: helperBin, bundleID: ThermalHelperTrust.helperBundleID))

        let layoutPass = try runGateScript(gateScript, call: "verify_thermal_helper_layout \"\(appDir.path)\"")
        XCTAssertEqual(layoutPass.status, 0, layoutPass.output)
        let bundleReject = try runGateScript(gateScript, call: "verify_thermal_helper_bundle \"\(appDir.path)\"")
        XCTAssertNotEqual(bundleReject.status, 0, bundleReject.output)

        // 2) Entitlement checks: clean helper & clean app pass; non-empty helper entitlement fails; high-risk app entitlement fails.
        let cleanHelperEnt = try runGateScript(gateScript, call: "verify_thermal_helper_entitlements \"\(helperBin.path)\" \"\(arch)\" 1")
        XCTAssertEqual(cleanHelperEnt.status, 0, cleanHelperEnt.output)
        let cleanAppEnt = try runGateScript(gateScript, call: "verify_thermal_helper_entitlements \"\(appBin.path)\" \"\(arch)\" 0")
        XCTAssertEqual(cleanAppEnt.status, 0, cleanAppEnt.output)

        let riskyEntitlements = sandbox.appendingPathComponent("risky.entitlements")
        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>
        """.write(to: riskyEntitlements, atomically: true, encoding: .utf8)

        let signRiskyHelper = try runProcess("/usr/bin/codesign", ["--force", "--sign", "-", "-i", "com.zone.cleannest.thermal-helper", "--entitlements", riskyEntitlements.path, helperBin.path])
        XCTAssertEqual(signRiskyHelper.status, 0, signRiskyHelper.output)
        let rejectRiskyHelper = try runGateScript(gateScript, call: "verify_thermal_helper_entitlements \"\(helperBin.path)\" \"\(arch)\" 1")
        XCTAssertNotEqual(rejectRiskyHelper.status, 0, rejectRiskyHelper.output)

        let signRiskyApp = try runProcess("/usr/bin/codesign", ["--force", "--sign", "-", "-i", "com.zone.cleannest", "--entitlements", riskyEntitlements.path, appDir.path])
        XCTAssertEqual(signRiskyApp.status, 0, signRiskyApp.output)
        let rejectRiskyApp = try runGateScript(gateScript, call: "verify_thermal_helper_entitlements \"\(appBin.path)\" \"\(arch)\" 0")
        XCTAssertNotEqual(rejectRiskyApp.status, 0, rejectRiskyApp.output)

        // 3) Permission & plist tampering (world-writable plist, missing KeepAlive, symlinked plist) must be rejected.
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: installedDaemon.path)
        XCTAssertNotEqual(try runGateScript(gateScript, call: "verify_thermal_helper_layout \"\(appDir.path)\"").status, 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: installedDaemon.path)

        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>Label</key><string>com.zone.cleannest.thermal-helper</string>
        <key>BundleProgram</key><string>Contents/Helpers/CleanNestThermalHelper</string>
        <key>MachServices</key><dict><key>com.zone.cleannest.thermal-helper</key><true/></dict>
        </dict></plist>
        """.write(to: installedDaemon, atomically: true, encoding: .utf8)
        XCTAssertNotEqual(try runGateScript(gateScript, call: "verify_thermal_helper_layout \"\(appDir.path)\"").status, 0)

        // Symlinked daemon plist must be rejected.
        try FileManager.default.removeItem(at: installedDaemon)
        try FileManager.default.createSymbolicLink(at: installedDaemon, withDestinationURL: daemonPlistURL)
        XCTAssertNotEqual(try runGateScript(gateScript, call: "verify_thermal_helper_layout \"\(appDir.path)\"").status, 0)
    }

    func testHelperSourceHardeningInvariants() throws {
        let root = projectRoot()
        let helperMain = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNestThermalHelper/main.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(helperMain.contains("geteuid() == 0"))
        XCTAssertTrue(helperMain.contains("selfMatchesProduction"))
        XCTAssertTrue(helperMain.contains("reconcileStartup()"))
        XCTAssertTrue(helperMain.contains("SIGTERM"))
        XCTAssertTrue(helperMain.contains("SIGINT"))
        XCTAssertTrue(helperMain.contains("0x290"))
        XCTAssertTrue(helperMain.contains("decodeApplyRequest"))
        XCTAssertTrue(helperMain.contains("decodeRenewRequest"))
        XCTAssertFalse(helperMain.contains("auditToken"))

        let peerTrust = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNestThermalHelper/ThermalHelperPeerTrust.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(peerTrust.contains("productionRequirement"))
        XCTAssertFalse(peerTrust.contains("identifierRequirement"))
        XCTAssertFalse(peerTrust.contains("auditToken"))

        let clientSource = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNestMutation/ThermalHelperClient.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(clientSource.contains("productionRequirement"))
        XCTAssertFalse(clientSource.contains("identifierRequirement"))

        let settingsView = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNest/ThermalSettingsSection.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(settingsView.contains("SecureField"))
        XCTAssertFalse(settingsView.contains("TextField(CNL10n.string(\"粘贴 CN1 凭证\")"))

        let lifecycle = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNest/AppStore+Lifecycle.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(functionBody(lifecycle, "func shutdownForTermination()").contains("handBackThermalControlForSleep()"))
    }

    func testDisablingMenuBarMonitoringHandsBackThermalControlImmediately() throws {
        let root = projectRoot()
        let monitoring = try String(
            contentsOf: root.appendingPathComponent("Sources/CleanNest/AppStore+Monitoring.swift"),
            encoding: .utf8
        )
        let toggleBody = functionBody(monitoring, "func setMenuBarMonitoringEnabled(_ enabled: Bool)")
        let elseRange = try XCTUnwrap(toggleBody.range(of: "} else {"))
        let disableBranch = String(toggleBody[elseRange.upperBound...])
        XCTAssertTrue(disableBranch.contains("thermalCoordinator.hasActiveControl"))
        XCTAssertTrue(disableBranch.contains("handBackThermalControl()"))

        let startBody = functionBody(monitoring, "func startNativeMonitoring()")
        XCTAssertTrue(startBody.contains("thermalCoordinator.hasActiveControl"))
        XCTAssertTrue(startBody.contains("handBackThermalControl()"))

        let license = FakeLicenseStore()
        let rpc = FakeThermalHelperClient()
        rpc.handBackResponse = ThermalHelperResponse(
            phase: .systemAutomatic,
            failure: .handedBack,
            fanCount: 2
        )
        let service = FakeThermalHelperService(currentStatus: .enabled)
        let now = Date()
        let coordinator = ThermalControlCoordinator(
            demoMode: false,
            licenseStore: license,
            helperClient: rpc,
            helperService: service,
            selfMatchesProduction: { true },
            now: { now }
        )
        let credential = makeValidCN1(seats: 3, licenseID: "CN1-TEST-MONITOR")
        let claims = try makeTestVerifier().verify(credential)
        license.state = .active(
            credential: credential,
            status: CN1ActivationStatus(claims: claims)
        )

        let activeSample = ThermalSampleContext(
            monitorActive: true,
            refreshIntervalSeconds: 2,
            fanCount: 2,
            temperatureCelsius: 84,
            sampledAt: now,
            systemLoadWatts: 38,
            activeInference: true
        )
        XCTAssertTrue(coordinator.setThermalAutopilotEnabled(true, context: activeSample))
        XCTAssertNotNil(coordinator.prepareManualApply(percent: 62, context: activeSample))
        XCTAssertTrue(coordinator.hasActiveControl)

        // Symmetric synchronous hand-back path executed when menu-bar monitoring is disabled.
        let response = coordinator.handBackThermalControl()
        XCTAssertEqual(rpc.handBackCalls, 1)
        XCTAssertTrue(coordinator.confirmedHandBack(response))
        XCTAssertFalse(coordinator.hasActiveControl)
        XCTAssertFalse(coordinator.thermalAutopilotEnabled)
        XCTAssertNil(coordinator.thermalManualPercent)
    }

    func testInstallThermalHelperRejectsNilOrZeroFanCount() throws {
        let license = FakeLicenseStore()
        let rpc = FakeThermalHelperClient()
        let service = FakeThermalHelperService(currentStatus: .notRegistered)
        let now = Date()
        let coordinator = ThermalControlCoordinator(
            demoMode: false,
            licenseStore: license,
            helperClient: rpc,
            helperService: service,
            selfMatchesProduction: { true },
            now: { now }
        )
        let credential = makeValidCN1(seats: 3, licenseID: "CN1-TEST-FANCOUNT")
        let claims = try makeTestVerifier().verify(credential)
        license.state = .active(
            credential: credential,
            status: CN1ActivationStatus(claims: claims)
        )

        // Unknown fan count (nil before first probe) must fail closed and refuse helper registration.
        coordinator.installThermalHelper(fanCount: nil)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertFalse(coordinator.thermalFanless)
        XCTAssertEqual(coordinator.thermalControlMessage, "尚未读取到风扇数量，暂不安装温控助手。")

        // Zero fans (fanless Mac) must fail closed, mark fanless, and refuse helper registration.
        coordinator.installThermalHelper(fanCount: 0)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertTrue(coordinator.thermalFanless)
        XCTAssertEqual(coordinator.thermalControlMessage, "这台 Mac 没有风扇，不能手动控速。")

        // Confirmed fanned hardware (> 0) with valid CN1 license is allowed to register on demand.
        coordinator.thermalFanless = false
        coordinator.installThermalHelper(fanCount: 2)
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertEqual(coordinator.thermalControlMessage, "")
    }

    func testReadOnlyToolsDoNotDependOnMutationOrTheThermalContract() throws {
        let manifest = try String(contentsOf: projectRoot().appendingPathComponent("Package.swift"), encoding: .utf8)
        for product in ["CleanNestCLI", "CleanNestMCP"] {
            let marker = ".executableTarget(\n            name: \"\(product)\""
            let start = try XCTUnwrap(manifest.range(of: marker))
            let tail = manifest[start.lowerBound...]
            let end = try XCTUnwrap(tail.range(of: ")"))
            let targetBlock = String(tail[..<end.upperBound])
            XCTAssertFalse(targetBlock.contains("CleanNestMutation"), product)
            XCTAssertFalse(targetBlock.contains("CleanNestThermalContract"), product)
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

    private struct ProcessResult {
        let status: Int32
        let output: String
    }

    private func runProcess(_ executable: String, _ arguments: [String]) throws -> ProcessResult {
        let process = Process()
        let out = Pipe()
        let err = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let combined = [
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
        return ProcessResult(status: process.terminationStatus, output: combined)
    }

    private func processStdout(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        let out = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = Pipe()
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func runGateScript(_ scriptPath: String, call: String) throws -> ProcessResult {
        try runProcess("/bin/bash", ["-c", "source \"\(scriptPath)\" && \(call)"])
    }

    private func twoFanActuator() -> MockFanActuator {
        MockFanActuator(count: 2, limits: [
            0: PrivilegedFanLimit(index: 0, minRPM: 1_200, maxRPM: 5_200),
            1: PrivilegedFanLimit(index: 1, minRPM: 1_500, maxRPM: 6_000)
        ])
    }
}

private final class ManualClock {
    let origin = ContinuousClock.now
    var elapsed: Duration = .zero
    func now() -> ContinuousClock.Instant { origin.advanced(by: elapsed) }
}

private final class MockFanActuator: ThermalFanActuator {
    var count: Int
    var limitsByIndex: [Int: PrivilegedFanLimit]
    var forced: [(index: Int, rpm: Double)] = []
    var restored: [Int] = []
    var failAfter: Int?
    var restoreFailures: Set<Int> = []
    var manualFans: Set<Int> = []
    var fanCountCalls = 0

    init(count: Int, limits: [Int: PrivilegedFanLimit] = [:]) {
        self.count = count
        limitsByIndex = limits
    }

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
        manualFans.insert(fanIndex)
        return true
    }

    func restoreAutomatic(fanIndex: Int) -> Bool {
        restored.append(fanIndex)
        guard !restoreFailures.contains(fanIndex) else { return false }
        manualFans.remove(fanIndex)
        return true
    }

    func isManualMode(fanIndex: Int) -> Bool? {
        manualFans.contains(fanIndex)
    }
}

private final class MockSMCStore: SMCKeyAccess {
    var infos: [String: SMCKeyInfo] = [:]
    var bytes: [String: [UInt8]] = [:]
    var writes: [(key: String, bytes: [UInt8], expectedType: UInt32)] = []
    var failWrites: Set<String> = []
    var ignoreWrites: Set<String> = []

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
        guard let stored = bytes[key], stored.count == size else { return nil }
        return stored
    }

    func writeBytes(_ key: String, bytes: [UInt8], expectedType: UInt32) -> Bool {
        writes.append((key: key, bytes: bytes, expectedType: expectedType))
        guard let info = infos[key], info.dataType == expectedType, info.dataSize == bytes.count else {
            return false
        }
        guard !failWrites.contains(key) else { return false }
        if !ignoreWrites.contains(key) {
            self.bytes[key] = bytes
        }
        return true
    }
}

private final class FakeLicenseStore: ThermalLicenseStoreControlling, @unchecked Sendable {
    enum State {
        case unactivated
        case corrupted
        case invalid
        case active(credential: String, status: CN1ActivationStatus)
    }

    var state: State = .unactivated

    func status() -> CN1ActivationStatus? {
        if case .active(_, let status) = state { return status }
        return nil
    }

    func verifiedCredential() -> (credential: String, status: CN1ActivationStatus)? {
        if case .active(let credential, let status) = state {
            return (credential, status)
        }
        return nil
    }

    func activate(_ credential: String) throws -> CN1ActivationStatus {
        throw CN1LicenseStoreError.invalidCredential
    }

    func remove() throws {
        state = .unactivated
    }
}

private final class FakeThermalHelperClient: ThermalHelperControlling, @unchecked Sendable {
    var generation: UInt64 = 0
    var applyCalls = 0
    var renewCalls = 0
    var handBackCalls = 0
    var handBackResponse: ThermalHelperResponse?

    func writeGeneration() -> UInt64 { generation }

    func apply(
        _ request: ThermalHelperApplyRequest,
        generation expected: UInt64,
        timeout: TimeInterval
    ) -> ThermalHelperResponse? {
        applyCalls += 1
        return ThermalHelperResponse(phase: .manualLease, fanCount: 2)
    }

    func renew(
        _ request: ThermalHelperRenewRequest,
        generation expected: UInt64,
        timeout: TimeInterval
    ) -> ThermalHelperResponse? {
        renewCalls += 1
        return ThermalHelperResponse(phase: .manualLease, fanCount: 2)
    }

    func handBack(timeout: TimeInterval) -> ThermalHelperResponse? {
        generation &+= 1
        handBackCalls += 1
        return handBackResponse
    }
}

private final class FakeThermalHelperService: ThermalHelperServiceControlling, @unchecked Sendable {
    var currentStatus: SMAppService.Status
    var registerCalls = 0
    var unregisterCalls = 0

    init(currentStatus: SMAppService.Status) {
        self.currentStatus = currentStatus
    }

    func status() -> SMAppService.Status { currentStatus }

    func register() throws {
        registerCalls += 1
        currentStatus = .enabled
    }

    func unregister() throws {
        unregisterCalls += 1
        currentStatus = .notRegistered
    }
}

private final class FakeXPCServer: NSObject, CleanNestThermalHelperXPC {
    private let lock = NSLock()
    var applyCount = 0
    var renewCount = 0
    var handBackCount = 0
    var dropNextApply = false

    func apply(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        lock.lock()
        let shouldDrop = dropNextApply
        if !shouldDrop { applyCount += 1 }
        lock.unlock()
        if shouldDrop { return }
        let response = ThermalHelperResponse(phase: .manualLease, fanCount: 2)
        reply(try? ThermalHelperCodec.encode(response), nil)
    }

    func renew(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        lock.lock()
        renewCount += 1
        lock.unlock()
        let response = ThermalHelperResponse(phase: .manualLease, fanCount: 2)
        reply(try? ThermalHelperCodec.encode(response), nil)
    }

    func renewLease(_ rawLease: String, withReply reply: @escaping (Data?, NSError?) -> Void) {
        let response = ThermalHelperResponse(phase: .systemAutomatic, failure: .rejected, fanCount: 2)
        reply(try? ThermalHelperCodec.encode(response), nil)
    }

    func handBack(withReply reply: @escaping (Data?, NSError?) -> Void) {
        lock.lock()
        handBackCount += 1
        lock.unlock()
        let response = ThermalHelperResponse(phase: .systemAutomatic, failure: .handedBack, fanCount: 2)
        reply(try? ThermalHelperCodec.encode(response), nil)
    }

    func status(withReply reply: @escaping (Data?, NSError?) -> Void) {
        let response = ThermalHelperResponse(phase: .systemAutomatic, fanCount: 2)
        reply(try? ThermalHelperCodec.encode(response), nil)
    }
}

private final class FakeXPCConnection: ThermalHelperXPCConnectionProtocol {
    var invalidationHandler: (() -> Void)?
    private let proxy: CleanNestThermalHelperXPC
    var invalidated = false

    init(proxy: CleanNestThermalHelperXPC) {
        self.proxy = proxy
    }

    func remoteProxy() -> CleanNestThermalHelperXPC? { proxy }
    func resume() {}
    func invalidate() { invalidated = true }

    func fireInvalidation() {
        invalidationHandler?()
    }
}

private final class ConnectionRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [FakeXPCConnection] = []

    func append(_ connection: FakeXPCConnection) {
        lock.lock()
        connections.append(connection)
        lock.unlock()
    }

    var first: FakeXPCConnection? {
        lock.lock()
        defer { lock.unlock() }
        return connections.first
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return connections.count
    }
}

private final class ResponseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: ThermalHelperResponse?

    var value: ThermalHelperResponse? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}

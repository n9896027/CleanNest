import CryptoKit
import XCTest
@testable import CleanNestMutation

final class CN1LicenseTests: XCTestCase {
    private let privateKey = Curve25519.Signing.PrivateKey()

    func testProductionPublicKeyIsADistinct32BytePoint() throws {
        let key = try Curve25519.Signing.PublicKey(
            rawRepresentation: CN1LicenseVerifier.productionPublicKey
        )
        let hex = SHA256.hash(data: key.rawRepresentation)
            .map { String(format: "%02x", $0) }
            .joined()
        XCTAssertEqual(key.rawRepresentation.count, 32)
        XCTAssertEqual(hex, "e7fa614c94ba38d65d12c1787ad4f106978cd50f0f6ed275020d0798b2457da9")
        let verifier = try CN1LicenseVerifier()
        XCTAssertThrowsError(try verifier.verify(token(tier: "founding_pro", seats: 1))) {
            XCTAssertEqual($0 as? CN1LicenseError, .invalidSignature)
        }
    }

    func testAcceptsASignedCredentialIgnoringSurroundingWhitespace() throws {
        let verifier = try makeVerifier()
        let credential = token(tier: "founding_pro", seats: 1, licenseID: "lic_alpha_7781")
        let wrapped = " \t\r\n" + credential.replacingOccurrences(of: ".", with: ".\r\n") + "\t"
        let claims = try verifier.verify(wrapped)
        XCTAssertEqual(claims.tier, .foundingPro)
        XCTAssertEqual(claims.seats, 1)
        XCTAssertEqual(claims.licenseID, "lic_alpha_7781")
        XCTAssertEqual(claims.maskedLicenseID, "••••7781")
    }

    func testTeamPackAndKeyOrderAreBoundToTheSignedSegment() throws {
        let verifier = try makeVerifier()
        let reordered = #"{"issued_at":"2026-02-02T03:04:05Z","lic_id":"team_seat_5501","seats":5,"product":"cleannest","tier":"team_pack","v":1}"#
        let claims = try verifier.verify(token(payloadJSON: reordered))
        XCTAssertEqual(claims.tier, .teamPack)
        XCTAssertEqual(claims.seats, 5)
        XCTAssertEqual(claims.maskedLicenseID, "••••5501")

        let otherOrder = #"{"v":1,"product":"cleannest","tier":"team_pack","seats":5,"lic_id":"team_seat_5501","issued_at":"2026-02-02T03:04:05Z"}"#
        XCTAssertThrowsError(try verifier.verify(token(payloadSegment: CN1LicenseVerifier.encodeBase64URL(Data(otherOrder.utf8)), signing: Data(reordered.utf8)))) {
            XCTAssertEqual($0 as? CN1LicenseError, .invalidSignature)
        }
    }

    func testRejectsTamperingWrongKeyTruncationAndIncompatibleClaims() throws {
        let verifier = try makeVerifier()
        let valid = token(tier: "founding_pro", seats: 1)
        var characters = Array(valid)
        characters[8] = characters[8] == "A" ? "B" : "A"
        XCTAssertThrowsError(try verifier.verify(String(characters))) {
            XCTAssertEqual($0 as? CN1LicenseError, .invalidSignature)
        }

        let other = Curve25519.Signing.PrivateKey()
        let foreign = try CN1LicenseVerifier(publicKeyRawBytes: other.publicKey.rawRepresentation)
        XCTAssertThrowsError(try foreign.verify(valid)) {
            XCTAssertEqual($0 as? CN1LicenseError, .invalidSignature)
        }

        XCTAssertThrowsError(try verifier.verify(String(valid.dropLast(8)))) {
            XCTAssertEqual($0 as? CN1LicenseError, .malformed)
        }
        XCTAssertThrowsError(try verifier.verify("CN1.onlyone")) {
            XCTAssertEqual($0 as? CN1LicenseError, .malformed)
        }
        let payload = CN1LicenseVerifier.encodeBase64URL(Data(#"{"v":1}"#.utf8))
        let eightySix = String(repeating: "A", count: 86)
        XCTAssertThrowsError(try verifier.verify("CN1.\(payload).\(eightySix.dropLast())")) {
            XCTAssertEqual($0 as? CN1LicenseError, .malformed)
        }
        XCTAssertThrowsError(try verifier.verify("CN1.\(payload).\(eightySix)A")) {
            XCTAssertEqual($0 as? CN1LicenseError, .malformed)
        }
        XCTAssertThrowsError(try verifier.verify("CN1.A.\(eightySix)")) {
            XCTAssertEqual($0 as? CN1LicenseError, .malformed)
        }
        XCTAssertThrowsError(try verifier.verify("CN1.\(String(repeating: "A", count: 4100)).\(eightySix)")) {
            XCTAssertEqual($0 as? CN1LicenseError, .malformed)
        }

        for payload in incompatiblePayloads() {
            XCTAssertThrowsError(try verifier.verify(token(payloadJSON: payload))) {
                XCTAssertEqual($0 as? CN1LicenseError, .incompatible)
            }
        }
    }

    func testStoresTheIssuedSeatCountAndAcceptsFractionalTimeWithoutExpiry() throws {
        let verifier = try makeVerifier()
        for seats in [1, 2, 5, 25, 10000] {
            let claims = try verifier.verify(token(tier: "team_pack", seats: seats, licenseID: "seat_count_case"))
            XCTAssertEqual(claims.seats, seats)
        }
        let identifier = String(repeating: "b", count: 128)
        let fractional = """
        {"v":1,"product":"cleannest","tier":"founding_pro","seats":25,"lic_id":"\(identifier)","issued_at":"2026-06-01T12:00:00.123Z","kid":"cn1-2026"}
        """
        let claims = try verifier.verify(token(payloadJSON: fractional))
        XCTAssertEqual(claims.seats, 25)
        XCTAssertEqual(claims.licenseID, identifier)
        let expected = ISO8601DateFormatter()
        expected.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        XCTAssertEqual(claims.issuedAt, expected.date(from: "2026-06-01T12:00:00.123Z"))

        let future = #"{"v":1,"product":"cleannest","tier":"founding_pro","seats":10,"lic_id":"lic_future","issued_at":"2099-01-01T00:00:00Z"}"#
        XCTAssertEqual(try verifier.verify(token(payloadJSON: future)).seats, 10)

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cn1-seats-\(UUID().uuidString)", isDirectory: true)
        let store = CN1LicenseStore(directory: directory, verifier: verifier)
        let activated = try store.activate(token(tier: "team_pack", seats: 25, licenseID: "qty_times_five"))
        XCTAssertEqual(activated.seats, 25)
        XCTAssertEqual(store.status()?.seats, 25)
        try? FileManager.default.removeItem(at: directory)
    }

    func testShortLicenseIdentifierIsFullyMasked() {
        XCTAssertEqual(CN1LicenseClaims.mask("ab"), "••••")
        XCTAssertEqual(CN1LicenseClaims.mask("abcd"), "••••")
    }

    func testStoreActivatesShowsMaskedStatusAndRemovesWithoutEchoingTheCredential() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cn1-\(UUID().uuidString)", isDirectory: true)
        let verifier = try makeVerifier()
        let store = CN1LicenseStore(directory: directory, verifier: verifier)
        let credential = token(tier: "team_pack", seats: 5, licenseID: "pack_secret_9912")
        XCTAssertNil(store.status())

        let activated = try store.activate("  \(credential)\n")
        XCTAssertEqual(activated.tier, .teamPack)
        XCTAssertEqual(activated.seats, 5)
        XCTAssertEqual(activated.maskedLicenseID, "••••9912")
        XCTAssertFalse(String(describing: activated).contains(credential))
        XCTAssertFalse(String(describing: activated).contains("pack_secret"))

        let loaded = try XCTUnwrap(store.status())
        XCTAssertEqual(loaded, activated)
        let file = directory.appendingPathComponent("offline-license.cn1")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
        XCTAssertEqual(mode & 0o777, 0o600)

        XCTAssertThrowsError(try store.activate(token(tier: "nope", seats: 1))) {
            XCTAssertEqual($0 as? CN1LicenseStoreError, .invalidCredential)
            XCTAssertFalse(String(describing: $0).contains("nope"))
        }
        XCTAssertEqual(store.status(), activated)

        try store.remove()
        XCTAssertNil(store.status())
        try store.remove()
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeVerifier() throws -> CN1LicenseVerifier {
        try CN1LicenseVerifier(publicKeyRawBytes: privateKey.publicKey.rawRepresentation)
    }

    private func token(
        tier: String,
        seats: Int,
        licenseID: String = "lic_test_4242"
    ) -> String {
        let payload = """
        {"v":1,"product":"cleannest","tier":"\(tier)","seats":\(seats),"lic_id":"\(licenseID)","issued_at":"2026-01-15T00:00:00Z"}
        """
        return token(payloadJSON: payload)
    }

    private func token(payloadJSON: String) -> String {
        let segment = CN1LicenseVerifier.encodeBase64URL(Data(payloadJSON.utf8))
        return token(payloadSegment: segment, signing: Data(segment.utf8))
    }

    private func token(payloadSegment: String, signing signed: Data) -> String {
        let signature = try! privateKey.signature(for: signed)
        return "CN1.\(payloadSegment).\(CN1LicenseVerifier.encodeBase64URL(signature))"
    }

    private func incompatiblePayloads() -> [String] {
        [
            #"{"v":2,"product":"cleannest","tier":"founding_pro","seats":1,"lic_id":"lic_ok","issued_at":"2026-01-15T00:00:00Z"}"#,
            #"{"v":1,"product":"other","tier":"founding_pro","seats":1,"lic_id":"lic_ok","issued_at":"2026-01-15T00:00:00Z"}"#,
            #"{"v":1,"product":"cleannest","tier":"personal","seats":1,"lic_id":"lic_ok","issued_at":"2026-01-15T00:00:00Z"}"#,
            #"{"v":1,"product":"cleannest","tier":"founding_pro","seats":0,"lic_id":"lic_ok","issued_at":"2026-01-15T00:00:00Z"}"#,
            #"{"v":1,"product":"cleannest","tier":"founding_pro","seats":10001,"lic_id":"lic_ok","issued_at":"2026-01-15T00:00:00Z"}"#,
            #"{"v":1,"product":"cleannest","tier":"founding_pro","seats":1,"lic_id":"","issued_at":"2026-01-15T00:00:00Z"}"#,
            #"{"v":1,"product":"cleannest","tier":"founding_pro","seats":1,"lic_id":"\#(String(repeating: "c", count: 129))","issued_at":"2026-01-15T00:00:00Z"}"#,
            #"{"v":1,"product":"cleannest","tier":"founding_pro","seats":1,"lic_id":"lic_ok","issued_at":"yesterday"}"#,
            #"{"v":true,"product":"cleannest","tier":"founding_pro","seats":1,"lic_id":"lic_ok","issued_at":"2026-01-15T00:00:00Z"}"#
        ]
    }
}

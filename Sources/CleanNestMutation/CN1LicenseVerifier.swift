import CryptoKit
import Foundation

public enum CN1LicenseTier: String, Codable, Equatable, Sendable {
    case foundingPro = "founding_pro"
    case teamPack = "team_pack"
}

public struct CN1LicenseClaims: Equatable, Sendable {
    public let tier: CN1LicenseTier
    public let seats: Int
    public let licenseID: String
    public let issuedAt: Date

    public var maskedLicenseID: String {
        Self.mask(licenseID)
    }

    public static func mask(_ licenseID: String) -> String {
        guard licenseID.count > 4 else { return "••••" }
        return "••••" + licenseID.suffix(4)
    }
}

public enum CN1LicenseError: Error, Equatable {
    case malformed
    case invalidSignature
    case incompatible
    case invalidPublicKey
}

/// Offline CN1 credential parser.
///
/// The signature covers the exact ASCII bytes of the base64url payload
/// segment, so JSON key order cannot change what was signed. Nothing in this
/// type opens a network connection.
public struct CN1LicenseVerifier: Sendable {
    /// Production Ed25519 verify key. The signing key is not stored here,
    /// and tests that need a positive signature inject a different key.
    public static let productionPublicKey = Data([
        0x7D, 0x5B, 0x8A, 0xA8, 0xAD, 0x43, 0x91, 0xA1,
        0x02, 0x29, 0x09, 0x16, 0xC4, 0x88, 0x74, 0xA9,
        0x6D, 0xB1, 0x34, 0x08, 0x6C, 0xCB, 0xD7, 0x97,
        0x02, 0xD1, 0xD3, 0xDF, 0x75, 0x05, 0xCE, 0x1A
    ])

    private let publicKey: Curve25519.Signing.PublicKey

    public init(publicKeyRawBytes: Data = Self.productionPublicKey) throws {
        guard publicKeyRawBytes.count == 32 else { throw CN1LicenseError.invalidPublicKey }
        do {
            publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyRawBytes)
        } catch {
            throw CN1LicenseError.invalidPublicKey
        }
    }

    public func verify(_ credential: String) throws -> CN1LicenseClaims {
        let cleaned = credential.unicodeScalars.filter { !Self.isASCIIWhitespace($0) }
        let token = String(String.UnicodeScalarView(cleaned))
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == "CN1" else { throw CN1LicenseError.malformed }
        let payloadSegment = parts[1]
        let signatureSegment = parts[2]
        let payloadCount = payloadSegment.utf8.count
        guard payloadCount > 0,
              payloadCount <= 4096,
              payloadCount % 4 != 1,
              payloadSegment.utf8.allSatisfy(Self.isBase64URL),
              signatureSegment.utf8.count == 86,
              signatureSegment.utf8.count % 4 != 1,
              signatureSegment.utf8.allSatisfy(Self.isBase64URL),
              let signature = Self.decodeBase64URL(signatureSegment),
              signature.count == 64 else {
            throw CN1LicenseError.malformed
        }
        let signedBytes = Data(payloadSegment.utf8)
        guard publicKey.isValidSignature(signature, for: signedBytes) else {
            throw CN1LicenseError.invalidSignature
        }
        guard let payload = Self.decodeBase64URL(payloadSegment),
              let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any] else {
            throw CN1LicenseError.malformed
        }
        return try Self.claims(from: object)
    }

    private static func claims(from object: [String: Any]) throws -> CN1LicenseClaims {
        guard strictInt(object["v"]) == 1,
              object["product"] as? String == "cleannest",
              let tierRaw = object["tier"] as? String,
              let tier = CN1LicenseTier(rawValue: tierRaw),
              let seats = strictInt(object["seats"]),
              (1...10000).contains(seats),
              let licenseID = object["lic_id"] as? String else {
            throw CN1LicenseError.incompatible
        }
        let trimmedID = licenseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...128).contains(trimmedID.count),
              trimmedID.unicodeScalars.allSatisfy({
                  !CharacterSet.newlines.contains($0) && $0.value >= 0x20
              }) else {
            throw CN1LicenseError.incompatible
        }
        guard let issuedRaw = object["issued_at"] as? String,
              let issuedAt = parseIssuedAt(issuedRaw) else {
            throw CN1LicenseError.incompatible
        }
        return CN1LicenseClaims(
            tier: tier,
            seats: seats,
            licenseID: trimmedID,
            issuedAt: issuedAt
        )
    }

    private static func strictInt(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let converted = number.intValue
        guard number.doubleValue == Double(converted) else { return nil }
        return converted
    }

    static func decodeBase64URL(_ text: String) -> Data? {
        var normalized = text.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder != 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: normalized)
    }

    static func encodeBase64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func isBase64URL(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "-"),
             UInt8(ascii: "_"):
            return true
        default:
            return false
        }
    }

    private static func isASCIIWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09, 0x0A, 0x0D, 0x20:
            return true
        default:
            return false
        }
    }

    /// Display metadata only. Whole seconds and fractional `.SSS` are both
    /// accepted, and the instant is never compared with the local clock.
    private static func parseIssuedAt(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if text.contains(".") {
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        } else {
            formatter.formatOptions = [.withInternetDateTime]
        }
        return formatter.date(from: text)
    }
}

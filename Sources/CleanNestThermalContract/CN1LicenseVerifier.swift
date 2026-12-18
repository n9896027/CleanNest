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

    public init(tier: CN1LicenseTier, seats: Int, licenseID: String, issuedAt: Date) {
        self.tier = tier
        self.seats = seats
        self.licenseID = licenseID
        self.issuedAt = issuedAt
    }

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

/// Offline CN1 v1 credential verifier.
///
/// Contract semantics (CN1 v1):
/// - CN1 v1 is a perpetual offline credential without local wall-clock expiry
///   or local revocation semantics; `issued_at` is display metadata only and is
///   never compared with the local clock.
/// - Any unknown temporal/lifecycle claim (such as `expires_at`, `exp`, `nbf`,
///   `not_before`, `valid_until`, `revoked_at`, `ttl`, or other `*_at`/`*_until`
///   / `*_before` / `*_after` fields) is rejected fail-closed as `.incompatible`
///   so an expiring future token version is never silently treated as perpetual.
/// - The Ed25519 signature covers the exact ASCII bytes of the canonical
///   base64url payload segment. Strict RFC 8259 parsing rejects duplicate keys
///   (including `\uXXXX` escape-equivalent duplicates) and non-canonical
///   integer lexemes (`1.0`, `1e0`, booleans) for integer claims.
/// - Nothing in this type opens a network connection.
public struct CN1LicenseVerifier: Sendable {
    /// Production Ed25519 verify key (`fVuKqK1DkaECKQkWxIh0qW2xNAhsy9eXAtHT33UFzho=`).
    /// The signing key is never stored here; tests inject a dedicated test key.
    public static let productionPublicKey = Data([
        0x7D, 0x5B, 0x8A, 0xA8, 0xAD, 0x43, 0x91, 0xA1,
        0x02, 0x29, 0x09, 0x16, 0xC4, 0x88, 0x74, 0xA9,
        0x6D, 0xB1, 0x34, 0x08, 0x6C, 0xCB, 0xD7, 0x97,
        0x02, 0xD1, 0xD3, 0xDF, 0x75, 0x05, 0xCE, 0x1A
    ])

    /// Hard upper bound on the raw credential envelope before whitespace stripping.
    public static let maximumCredentialBytes = 8192

    private let publicKey: Curve25519.Signing.PublicKey

    public init(publicKeyRawBytes: Data = Self.productionPublicKey) throws {
        guard publicKeyRawBytes.count == 32 else { throw CN1LicenseError.invalidPublicKey }
        do {
            publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyRawBytes)
        } catch {
            throw CN1LicenseError.invalidPublicKey
        }
    }

    /// Strips only ASCII whitespace (`0x09`, `0x0A`, `0x0D`, `0x20`) after
    /// enforcing `maximumCredentialBytes`, providing a single shared
    /// canonicalization rule for both verification and local storage.
    public static func normalizedCredential(_ credential: String) -> String? {
        guard credential.utf8.count <= maximumCredentialBytes else { return nil }
        let cleaned = credential.unicodeScalars.filter { !isASCIIWhitespace($0) }
        return String(String.UnicodeScalarView(cleaned))
    }

    public func verify(_ credential: String) throws -> CN1LicenseClaims {
        guard let token = Self.normalizedCredential(credential) else {
            throw CN1LicenseError.malformed
        }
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
              signature.count == 64,
              Self.encodeBase64URL(signature) == signatureSegment else {
            throw CN1LicenseError.malformed
        }
        let signedBytes = Data(payloadSegment.utf8)
        guard publicKey.isValidSignature(signature, for: signedBytes) else {
            throw CN1LicenseError.invalidSignature
        }
        guard let payload = Self.decodeBase64URL(payloadSegment),
              Self.encodeBase64URL(payload) == payloadSegment,
              String(data: payload, encoding: .utf8) != nil else {
            throw CN1LicenseError.malformed
        }
        let object = try StrictJSONParser.parseTopLevelObject(payload)
        return try Self.claims(from: object)
    }

    private static func claims(from object: [String: StrictJSONValue]) throws -> CN1LicenseClaims {
        for key in object.keys where isUnknownTemporalClaim(key) {
            throw CN1LicenseError.incompatible
        }
        guard let versionValue = object["v"],
              case .number(let versionLexeme) = versionValue,
              let version = strictDecimalInt(versionLexeme),
              version == 1 else {
            throw CN1LicenseError.incompatible
        }
        guard case .string(let product) = object["product"],
              product == "cleannest",
              case .string(let tierRaw) = object["tier"],
              let tier = CN1LicenseTier(rawValue: tierRaw),
              let seatsValue = object["seats"],
              case .number(let seatsLexeme) = seatsValue,
              let seats = strictDecimalInt(seatsLexeme),
              (1...10000).contains(seats),
              case .string(let licenseID) = object["lic_id"] else {
            throw CN1LicenseError.incompatible
        }
        let trimmedID = licenseID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...128).contains(trimmedID.count),
              trimmedID.unicodeScalars.allSatisfy({
                  !CharacterSet.newlines.contains($0) && $0.value >= 0x20
              }) else {
            throw CN1LicenseError.incompatible
        }
        guard case .string(let issuedRaw) = object["issued_at"],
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

    /// Rejects temporal or expiration control claims that CN1 v1 does not
    /// define so future expiring credentials cannot be misread as perpetual.
    private static func isUnknownTemporalClaim(_ key: String) -> Bool {
        if key == "issued_at" { return false }
        let lowered = key.lowercased()
        switch lowered {
        case "exp", "nbf", "iat", "ttl", "max_age", "expires", "expiry", "expiration",
             "not_before", "not_after", "valid_until", "valid_from", "valid_to", "valid_through":
            return true
        default:
            return lowered.hasSuffix("_at")
                || lowered.hasSuffix("_until")
                || lowered.hasSuffix("_before")
                || lowered.hasSuffix("_after")
                || lowered.hasPrefix("expir")
        }
    }

    /// Accepts only canonical base-10 integer lexemes (`0` or `[1-9][0-9]*`,
    /// optional leading `-` except `-0`), rejecting `1.0`, `1e0`, `1E2`, etc.
    private static func strictDecimalInt(_ lexeme: String) -> Int? {
        guard !lexeme.isEmpty else { return nil }
        let bytes = Array(lexeme.utf8)
        var index = 0
        if bytes[index] == UInt8(ascii: "-") {
            index += 1
            guard index < bytes.count, bytes[index] != UInt8(ascii: "0") else { return nil }
        }
        guard index < bytes.count else { return nil }
        if bytes[index] == UInt8(ascii: "0") {
            guard bytes.count == index + 1 else { return nil }
            return 0
        }
        while index < bytes.count {
            let b = bytes[index]
            guard b >= UInt8(ascii: "0"), b <= UInt8(ascii: "9") else { return nil }
            index += 1
        }
        return Int(lexeme)
    }

    public static func decodeBase64URL(_ text: String) -> Data? {
        var normalized = text.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder != 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: normalized)
    }

    public static func encodeBase64URL(_ data: Data) -> String {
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

private enum StrictJSONValue {
    case object([String: StrictJSONValue])
    case array([StrictJSONValue])
    case string(String)
    case number(String)
    case bool(Bool)
    case null
}

/// Minimal RFC 8259 JSON parser that rejects duplicate object keys (including
/// `\uXXXX` escape-equivalent keys), invalid surrogate pairs, trailing tokens,
/// and preserves exact number lexemes for strict integer validation.
private struct StrictJSONParser {
    private let bytes: [UInt8]
    private var cursor = 0
    private var depth = 0
    private static let maximumDepth = 16

    private init(data: Data) {
        self.bytes = Array(data)
    }

    static func parseTopLevelObject(_ data: Data) throws -> [String: StrictJSONValue] {
        var parser = StrictJSONParser(data: data)
        parser.skipWhitespace()
        guard case .object(let object) = try parser.parseValue() else {
            throw CN1LicenseError.malformed
        }
        parser.skipWhitespace()
        guard parser.cursor == parser.bytes.count else {
            throw CN1LicenseError.malformed
        }
        return object
    }

    private mutating func parseValue() throws -> StrictJSONValue {
        skipWhitespace()
        guard cursor < bytes.count else { throw CN1LicenseError.malformed }
        switch bytes[cursor] {
        case UInt8(ascii: "{"):
            return .object(try parseObject())
        case UInt8(ascii: "["):
            return .array(try parseArray())
        case UInt8(ascii: "\""):
            return .string(try parseString())
        case UInt8(ascii: "t"):
            try expectLiteral("true")
            return .bool(true)
        case UInt8(ascii: "f"):
            try expectLiteral("false")
            return .bool(false)
        case UInt8(ascii: "n"):
            try expectLiteral("null")
            return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"):
            return .number(try parseNumber())
        default:
            throw CN1LicenseError.malformed
        }
    }

    private mutating func parseObject() throws -> [String: StrictJSONValue] {
        depth += 1
        guard depth <= Self.maximumDepth else { throw CN1LicenseError.malformed }
        defer { depth -= 1 }

        cursor += 1 // '{'
        skipWhitespace()
        var result: [String: StrictJSONValue] = [:]
        if cursor < bytes.count, bytes[cursor] == UInt8(ascii: "}") {
            cursor += 1
            return result
        }
        while true {
            skipWhitespace()
            guard cursor < bytes.count, bytes[cursor] == UInt8(ascii: "\"") else {
                throw CN1LicenseError.malformed
            }
            let key = try parseString()
            guard result[key] == nil else {
                throw CN1LicenseError.malformed
            }
            skipWhitespace()
            guard cursor < bytes.count, bytes[cursor] == UInt8(ascii: ":") else {
                throw CN1LicenseError.malformed
            }
            cursor += 1
            let value = try parseValue()
            result[key] = value
            skipWhitespace()
            guard cursor < bytes.count else { throw CN1LicenseError.malformed }
            if bytes[cursor] == UInt8(ascii: ",") {
                cursor += 1
                continue
            }
            if bytes[cursor] == UInt8(ascii: "}") {
                cursor += 1
                return result
            }
            throw CN1LicenseError.malformed
        }
    }

    private mutating func parseArray() throws -> [StrictJSONValue] {
        depth += 1
        guard depth <= Self.maximumDepth else { throw CN1LicenseError.malformed }
        defer { depth -= 1 }

        cursor += 1 // '['
        skipWhitespace()
        var result: [StrictJSONValue] = []
        if cursor < bytes.count, bytes[cursor] == UInt8(ascii: "]") {
            cursor += 1
            return result
        }
        while true {
            result.append(try parseValue())
            skipWhitespace()
            guard cursor < bytes.count else { throw CN1LicenseError.malformed }
            if bytes[cursor] == UInt8(ascii: ",") {
                cursor += 1
                continue
            }
            if bytes[cursor] == UInt8(ascii: "]") {
                cursor += 1
                return result
            }
            throw CN1LicenseError.malformed
        }
    }

    private mutating func parseString() throws -> String {
        guard cursor < bytes.count, bytes[cursor] == UInt8(ascii: "\"") else {
            throw CN1LicenseError.malformed
        }
        cursor += 1
        var output: [UInt8] = []
        while cursor < bytes.count {
            let byte = bytes[cursor]
            if byte == UInt8(ascii: "\"") {
                cursor += 1
                guard let string = String(bytes: output, encoding: .utf8) else {
                    throw CN1LicenseError.malformed
                }
                return string
            }
            if byte < 0x20 {
                throw CN1LicenseError.malformed
            }
            if byte == UInt8(ascii: "\\") {
                cursor += 1
                guard cursor < bytes.count else { throw CN1LicenseError.malformed }
                let escaped = bytes[cursor]
                cursor += 1
                switch escaped {
                case UInt8(ascii: "\""): output.append(UInt8(ascii: "\""))
                case UInt8(ascii: "\\"): output.append(UInt8(ascii: "\\"))
                case UInt8(ascii: "/"): output.append(UInt8(ascii: "/"))
                case UInt8(ascii: "b"): output.append(0x08)
                case UInt8(ascii: "f"): output.append(0x0C)
                case UInt8(ascii: "n"): output.append(0x0A)
                case UInt8(ascii: "r"): output.append(0x0D)
                case UInt8(ascii: "t"): output.append(0x09)
                case UInt8(ascii: "u"):
                    let codeUnit = try parseHex4()
                    let scalar: Unicode.Scalar
                    if (0xD800...0xDBFF).contains(codeUnit) {
                        guard cursor + 2 <= bytes.count,
                              bytes[cursor] == UInt8(ascii: "\\"),
                              bytes[cursor + 1] == UInt8(ascii: "u") else {
                            throw CN1LicenseError.malformed
                        }
                        cursor += 2
                        let low = try parseHex4()
                        guard (0xDC00...0xDFFF).contains(low) else {
                            throw CN1LicenseError.malformed
                        }
                        let combined = 0x10000 + ((UInt32(codeUnit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
                        guard let decoded = Unicode.Scalar(combined) else {
                            throw CN1LicenseError.malformed
                        }
                        scalar = decoded
                    } else if (0xDC00...0xDFFF).contains(codeUnit) {
                        throw CN1LicenseError.malformed
                    } else {
                        guard let decoded = Unicode.Scalar(codeUnit) else {
                            throw CN1LicenseError.malformed
                        }
                        scalar = decoded
                    }
                    output.append(contentsOf: String(scalar).utf8)
                default:
                    throw CN1LicenseError.malformed
                }
            } else {
                output.append(byte)
                cursor += 1
            }
        }
        throw CN1LicenseError.malformed
    }

    private mutating func parseHex4() throws -> UInt16 {
        guard cursor + 4 <= bytes.count else { throw CN1LicenseError.malformed }
        var value: UInt16 = 0
        for _ in 0..<4 {
            let byte = bytes[cursor]
            cursor += 1
            let nibble: UInt16
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                nibble = UInt16(byte - UInt8(ascii: "0"))
            case UInt8(ascii: "a")...UInt8(ascii: "f"):
                nibble = UInt16(byte - UInt8(ascii: "a") + 10)
            case UInt8(ascii: "A")...UInt8(ascii: "F"):
                nibble = UInt16(byte - UInt8(ascii: "A") + 10)
            default:
                throw CN1LicenseError.malformed
            }
            value = (value << 4) | nibble
        }
        return value
    }

    private mutating func parseNumber() throws -> String {
        let start = cursor
        if bytes[cursor] == UInt8(ascii: "-") {
            cursor += 1
            guard cursor < bytes.count else { throw CN1LicenseError.malformed }
        }
        if bytes[cursor] == UInt8(ascii: "0") {
            cursor += 1
        } else if (UInt8(ascii: "1")...UInt8(ascii: "9")).contains(bytes[cursor]) {
            cursor += 1
            while cursor < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[cursor]) {
                cursor += 1
            }
        } else {
            throw CN1LicenseError.malformed
        }
        if cursor < bytes.count, bytes[cursor] == UInt8(ascii: ".") {
            cursor += 1
            guard cursor < bytes.count,
                  (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[cursor]) else {
                throw CN1LicenseError.malformed
            }
            while cursor < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[cursor]) {
                cursor += 1
            }
        }
        if cursor < bytes.count,
           bytes[cursor] == UInt8(ascii: "e") || bytes[cursor] == UInt8(ascii: "E") {
            cursor += 1
            if cursor < bytes.count,
               bytes[cursor] == UInt8(ascii: "+") || bytes[cursor] == UInt8(ascii: "-") {
                cursor += 1
            }
            guard cursor < bytes.count,
                  (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[cursor]) else {
                throw CN1LicenseError.malformed
            }
            while cursor < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[cursor]) {
                cursor += 1
            }
        }
        guard let lexeme = String(bytes: bytes[start..<cursor], encoding: .utf8) else {
            throw CN1LicenseError.malformed
        }
        return lexeme
    }

    private mutating func expectLiteral(_ literal: String) throws {
        let expected = Array(literal.utf8)
        guard cursor + expected.count <= bytes.count else { throw CN1LicenseError.malformed }
        for offset in 0..<expected.count where bytes[cursor + offset] != expected[offset] {
            throw CN1LicenseError.malformed
        }
        cursor += expected.count
    }

    private mutating func skipWhitespace() {
        while cursor < bytes.count {
            switch bytes[cursor] {
            case 0x20, 0x09, 0x0A, 0x0D:
                cursor += 1
            default:
                return
            }
        }
    }
}

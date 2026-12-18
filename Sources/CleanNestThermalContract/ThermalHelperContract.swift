import Foundation
import Security

public enum ThermalControlLease: String, Codable, Equatable, Sendable {
    case fifteenMinutes
    case thirtyMinutes
    case oneHour

    public var seconds: TimeInterval {
        switch self {
        case .fifteenMinutes: return 15 * 60
        case .thirtyMinutes: return 30 * 60
        case .oneHour: return 60 * 60
        }
    }

    public static func exact(_ seconds: TimeInterval) -> ThermalControlLease? {
        guard seconds.isFinite else { return nil }
        switch seconds {
        case 15 * 60: return .fifteenMinutes
        case 30 * 60: return .thirtyMinutes
        case 60 * 60: return .oneHour
        default: return nil
        }
    }
}

public enum ThermalLeaseGate {
    public static let maximumSeconds: TimeInterval = 60 * 60

    public static func accepted(_ seconds: TimeInterval) -> ThermalControlLease? {
        guard seconds.isFinite, seconds > 0, seconds <= maximumSeconds else { return nil }
        return ThermalControlLease.exact(seconds)
    }
}

public struct PrivilegedFanLimit: Equatable, Sendable, Codable {
    public var index: Int
    public var minRPM: Double
    public var maxRPM: Double

    public init(index: Int, minRPM: Double, maxRPM: Double) {
        self.index = index
        self.minRPM = minRPM
        self.maxRPM = maxRPM
    }

    public var isUsable: Bool {
        index >= 0
            && minRPM.isFinite
            && maxRPM.isFinite
            && minRPM > 0
            && maxRPM >= minRPM
            && maxRPM < 20_000
    }
}

public enum ThermalRPMClamp {
    public static func clamped(_ requested: Double, minimum: Double, maximum: Double) -> Double? {
        guard requested.isFinite,
              minimum.isFinite,
              maximum.isFinite,
              minimum > 0,
              maximum >= minimum,
              maximum < 20_000 else { return nil }
        return min(maximum, max(minimum, requested))
    }

    public static func synced(percent: Double, minimum: Double, maximum: Double) -> Double? {
        guard percent.isFinite else { return nil }
        let clampedPercent = min(100, max(0, percent))
        let requested = minimum + (clampedPercent / 100) * (maximum - minimum)
        return clamped(requested, minimum: minimum, maximum: maximum)
    }
}

public struct ThermalFanRPM: Codable, Equatable, Sendable {
    public var index: Int
    public var rpm: Double

    public init(index: Int, rpm: Double) {
        self.index = index
        self.rpm = rpm
    }
}

public struct ThermalHelperApplyRequest: Codable, Equatable, Sendable {
    public var percent: Double?
    public var rpmByFan: [ThermalFanRPM]
    public var lease: ThermalControlLease
    public var cn1Credential: String?

    public init(
        percent: Double? = nil,
        rpmByFan: [ThermalFanRPM] = [],
        lease: ThermalControlLease,
        cn1Credential: String? = nil
    ) {
        self.percent = percent
        self.rpmByFan = rpmByFan
        self.lease = lease
        self.cn1Credential = cn1Credential
    }

    public func withoutCredential() -> ThermalHelperApplyRequest {
        ThermalHelperApplyRequest(
            percent: percent,
            rpmByFan: rpmByFan,
            lease: lease,
            cn1Credential: nil
        )
    }
}

public struct ThermalHelperRenewRequest: Codable, Equatable, Sendable {
    public var lease: ThermalControlLease
    public var cn1Credential: String?

    public init(lease: ThermalControlLease, cn1Credential: String? = nil) {
        self.lease = lease
        self.cn1Credential = cn1Credential
    }

    public func withoutCredential() -> ThermalHelperRenewRequest {
        ThermalHelperRenewRequest(lease: lease, cn1Credential: nil)
    }
}

public enum ThermalHelperPhase: String, Codable, Equatable, Sendable {
    case systemAutomatic
    case manualLease
    case fanlessUnsupported
    case restorePending
}

public enum ThermalHelperFailure: String, Codable, Equatable, Sendable {
    case fanlessUnsupported
    case invalidLimits
    case invalidRequest
    case writeFailed
    case restoreFailed
    case unavailable
    case rejected
    case leaseExpired
    case connectionDropped
    case systemWillSleep
    case handedBack
}

public struct ThermalHelperResponse: Codable, Equatable, Sendable {
    public var phase: ThermalHelperPhase
    public var failure: ThermalHelperFailure?
    public var fanCount: Int
    public var appliedRPM: [ThermalFanRPM]

    public init(
        phase: ThermalHelperPhase,
        failure: ThermalHelperFailure? = nil,
        fanCount: Int,
        appliedRPM: [ThermalFanRPM] = []
    ) {
        self.phase = phase
        self.failure = failure
        self.fanCount = fanCount
        self.appliedRPM = appliedRPM
    }
}

public enum ThermalPowerEvent: Equatable, Sendable {
    case canSleep
    case willSleep
    case willNotSleep
    case hasPoweredOn
}

public protocol ThermalFanActuator: AnyObject {
    /// Negative when the fan count cannot be read. Zero is a fanless machine.
    func fanCount() -> Int
    func limits(for fanIndex: Int) -> PrivilegedFanLimit?
    func forceRPM(_ rpm: Double, fanIndex: Int) -> Bool
    func restoreAutomatic(fanIndex: Int) -> Bool
    /// Reports whether the hardware currently has manual fan control engaged
    /// for `fanIndex`. Returns `nil` if the mode state cannot be read.
    func isManualMode(fanIndex: Int) -> Bool?
}

@objc public protocol CleanNestThermalHelperXPC {
    func apply(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func renew(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    /// Legacy uncredentialed renew selector retained only so older same-team
    /// clients receive an explicit `.rejected` reply instead of silent bypass.
    func renewLease(_ rawLease: String, withReply reply: @escaping (Data?, NSError?) -> Void)
    func handBack(withReply reply: @escaping (Data?, NSError?) -> Void)
    func status(withReply reply: @escaping (Data?, NSError?) -> Void)
}

public enum ThermalHelperCodecError: Error, Equatable {
    case payloadTooLarge
}

public enum ThermalHelperCodec {
    /// Hard upper bound for uncredentialed control fields and control-only payloads.
    public static let maximumControlRequestBytes = 4096
    /// Hard upper bound for XPC payloads that carry an offline CN1 credential
    /// (up to 8192 raw UTF-8 bytes) alongside control fields.
    public static let maximumCredentialedRequestBytes = 16384

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }

    public static func decode<T: Decodable>(
        _ type: T.Type,
        from data: Data,
        maximumBytes: Int = maximumControlRequestBytes
    ) throws -> T {
        guard data.count <= maximumBytes else {
            throw ThermalHelperCodecError.payloadTooLarge
        }
        return try JSONDecoder().decode(type, from: data)
    }

    public static func decodeApplyRequest(from data: Data) throws -> ThermalHelperApplyRequest {
        guard data.count <= maximumCredentialedRequestBytes else {
            throw ThermalHelperCodecError.payloadTooLarge
        }
        let request = try JSONDecoder().decode(ThermalHelperApplyRequest.self, from: data)
        if let credential = request.cn1Credential,
           credential.utf8.count > CN1LicenseVerifier.maximumCredentialBytes {
            throw ThermalHelperCodecError.payloadTooLarge
        }
        let controlBytes = try encode(request.withoutCredential())
        guard controlBytes.count <= maximumControlRequestBytes else {
            throw ThermalHelperCodecError.payloadTooLarge
        }
        return request
    }

    public static func decodeRenewRequest(from data: Data) throws -> ThermalHelperRenewRequest {
        guard data.count <= maximumCredentialedRequestBytes else {
            throw ThermalHelperCodecError.payloadTooLarge
        }
        let request = try JSONDecoder().decode(ThermalHelperRenewRequest.self, from: data)
        if let credential = request.cn1Credential,
           credential.utf8.count > CN1LicenseVerifier.maximumCredentialBytes {
            throw ThermalHelperCodecError.payloadTooLarge
        }
        let controlBytes = try encode(request.withoutCredential())
        guard controlBytes.count <= maximumControlRequestBytes else {
            throw ThermalHelperCodecError.payloadTooLarge
        }
        return request
    }
}

public enum ThermalHelperTrust {
    public static let clientBundleID = "com.zone.cleannest"
    public static let helperBundleID = "com.zone.cleannest.thermal-helper"
    public static let productionTeamID = "NC33STD88A"

    public static func developerIDRequirement(bundleID: String, team: String) -> String {
        "identifier \"\(bundleID)\" and anchor apple generic " +
            "and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ " +
            "and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ " +
            "and certificate leaf[subject.OU] = \"\(team)\""
    }

    public static func validatedRequirement(_ text: String) -> String? {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(
            text as CFString,
            SecCSFlags(),
            &requirement
        ) == errSecSuccess, requirement != nil else { return nil }
        return text
    }

    public static func productionRequirement(bundleID: String) -> String? {
        validatedRequirement(developerIDRequirement(bundleID: bundleID, team: productionTeamID))
    }

    public static func selfMatchesProduction(bundleID: String) -> Bool {
        guard let text = productionRequirement(bundleID: bundleID) else { return false }
        let flags = SecCSFlags()
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, flags, &requirement) == errSecSuccess,
              let requirement,
              SecCodeCopySelf(flags, &code) == errSecSuccess, let code else { return false }
        return SecCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    public static func binaryMatchesProduction(at url: URL, bundleID: String) -> Bool {
        guard let text = productionRequirement(bundleID: bundleID) else { return false }
        let flags = SecCSFlags()
        var staticCode: SecStaticCode?
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, flags, &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCreateWithPath(url as CFURL, flags, &staticCode) == errSecSuccess,
              let staticCode else { return false }
        return SecStaticCodeCheckValidity(staticCode, flags, requirement) == errSecSuccess
    }
}

import Foundation
import Security
import CleanNestThermalContract

enum ThermalHelperPeerTrust {
    static var releaseBuild: Bool {
        #if DEBUG
        false
        #else
        true
        #endif
    }

    static func clientRequirement() -> String? {
        #if DEBUG
        let team = ownTeamIdentifier()
        let text = team.map {
            ThermalHelperTrust.developerIDRequirement(
                bundleID: ThermalHelperTrust.clientBundleID,
                team: $0
            )
        } ?? ThermalHelperTrust.identifierRequirement(bundleID: ThermalHelperTrust.clientBundleID)
        #else
        let team: String? = ThermalHelperTrust.productionTeamID
        let text = ThermalHelperTrust.developerIDRequirement(
            bundleID: ThermalHelperTrust.clientBundleID,
            team: ThermalHelperTrust.productionTeamID
        )
        #endif
        guard ThermalHelperTrust.accepts(
            text,
            expectedBundleID: ThermalHelperTrust.clientBundleID,
            signedTeam: team,
            releaseBuild: releaseBuild
        ) else { return nil }
        return ThermalHelperTrust.validatedRequirement(text)
    }

    static func auditTokenMatches(_ connection: NSXPCConnection, requirement: String) -> Bool {
        var parsed: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, SecCSFlags(), &parsed) == errSecSuccess,
              let parsed,
              let tokenData = auditTokenData(connection) else { return false }
        let attributes = [kSecGuestAttributeAudit as String: tokenData] as CFDictionary
        var guest: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, SecCSFlags(), &guest) == errSecSuccess,
              let guest else { return false }
        return SecCodeCheckValidity(guest, SecCSFlags(), parsed) == errSecSuccess
    }

    /// Eight unsigned words, the same layout as audit_token_t. This SDK's
    /// NSXPCConnection header does not surface the property, so the helper
    /// reads it by name and fails closed when the value is absent or the
    /// wrong size.
    private struct AuditTokenValue {
        var w0: UInt32 = 0
        var w1: UInt32 = 0
        var w2: UInt32 = 0
        var w3: UInt32 = 0
        var w4: UInt32 = 0
        var w5: UInt32 = 0
        var w6: UInt32 = 0
        var w7: UInt32 = 0
    }

    private static func auditTokenData(_ connection: NSXPCConnection) -> Data? {
        let selector = NSSelectorFromString("auditToken")
        guard connection.responds(to: selector),
              let value = connection.value(forKey: "auditToken") as? NSValue,
              String(cString: value.objCType).contains("[8I]") else { return nil }
        var token = AuditTokenValue()
        guard MemoryLayout<AuditTokenValue>.size == 32 else { return nil }
        withUnsafeMutableBytes(of: &token) { raw in
            guard let base = raw.baseAddress else { return }
            value.getValue(base)
        }
        return withUnsafeBytes(of: token) { Data($0) }
    }

    private static func ownTeamIdentifier() -> String? {
        let flags = SecCSFlags()
        var code: SecCode?
        guard SecCodeCopySelf(flags, &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, flags, &staticCode) == errSecSuccess,
              let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &info
        ) == errSecSuccess, let dict = info as? [String: Any] else { return nil }
        guard let team = dict[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty else {
            return nil
        }
        return team
    }
}

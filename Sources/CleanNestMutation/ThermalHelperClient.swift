import Foundation
import Security
import ServiceManagement
import CleanNestCore
import CleanNestThermalContract

public enum ThermalHelperService {
    public static let plistName = "com.zone.cleannest.thermal-helper.plist"
    public static let machServiceName = ThermalHelperTrust.helperBundleID

    public static func status() -> SMAppService.Status {
        SMAppService.daemon(plistName: plistName).status
    }

    /// Registers the helper. Call this only from an explicit user action.
    public static func register() throws {
        try SMAppService.daemon(plistName: plistName).register()
    }

    public static func unregister() throws {
        try SMAppService.daemon(plistName: plistName).unregister()
    }
}

public final class ThermalHelperClient: @unchecked Sendable {
    public static let shared = ThermalHelperClient()

    private let queue = DispatchQueue(label: "com.zone.cleannest.thermal-client")
    private var connection: NSXPCConnection?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public func apply(_ request: ThermalHelperApplyRequest, timeout: TimeInterval = 2) -> ThermalHelperResponse? {
        queue.sync {
            guard ThermalHelperService.status() == .enabled else { return nil }
            guard let proxy = proxy() else { return nil }
            return call(timeout: timeout) { reply in
                do {
                    let data = try self.encoder.encode(request)
                    proxy.apply(data, withReply: reply)
                } catch {
                    reply(nil, NSError(domain: "com.zone.cleannest.thermal-helper", code: 2))
                }
            }
        }
    }

    public func renew(_ lease: ThermalControlLease, timeout: TimeInterval = 2) -> ThermalHelperResponse? {
        queue.sync {
            guard ThermalHelperService.status() == .enabled, let proxy = proxy() else { return nil }
            return call(timeout: timeout) { reply in
                proxy.renewLease(lease.rawValue, withReply: reply)
            }
        }
    }

    @discardableResult
    public func handBack(timeout: TimeInterval = 0.4) -> Bool {
        queue.sync {
            if connection == nil, ThermalHelperService.status() != .enabled {
                return false
            }
            if performHandBack(timeout: timeout) { return true }
            guard ThermalHelperService.status() == .enabled else { return false }
            connection?.invalidate()
            connection = nil
            return performHandBack(timeout: timeout)
        }
    }

    private func performHandBack(timeout: TimeInterval) -> Bool {
        guard let proxy = proxy() else { return false }
        let response = call(timeout: timeout) { reply in
            proxy.handBack(withReply: reply)
        }
        return response != nil
    }

    private func proxy() -> CleanNestThermalHelperXPC? {
        if connection == nil {
            let created = NSXPCConnection(machServiceName: ThermalHelperService.machServiceName, options: .privileged)
            created.remoteObjectInterface = NSXPCInterface(with: CleanNestThermalHelperXPC.self)
            if let requirement = Self.helperRequirement() {
                created.setCodeSigningRequirement(requirement)
            }
            created.invalidationHandler = { [weak self] in
                self?.queue.async { self?.connection = nil }
            }
            created.resume()
            connection = created
        }
        return connection?.remoteObjectProxy as? CleanNestThermalHelperXPC
    }

    private func call(
        timeout: TimeInterval,
        body: @escaping (@escaping (Data?, NSError?) -> Void) -> Void
    ) -> ThermalHelperResponse? {
        let semaphore = DispatchSemaphore(value: 0)
        var payload: Data?
        let reply: (Data?, NSError?) -> Void = { data, error in
            if error == nil { payload = data }
            semaphore.signal()
        }
        body(reply)
        guard semaphore.wait(timeout: .now() + timeout) == .success,
              let payload,
              let response = try? decoder.decode(ThermalHelperResponse.self, from: payload) else {
            connection?.invalidate()
            connection = nil
            return nil
        }
        return response
    }

    private static func helperRequirement() -> String? {
        #if DEBUG
        let team = ownTeamIdentifier()
        let text = team.map {
            ThermalHelperTrust.developerIDRequirement(
                bundleID: ThermalHelperTrust.helperBundleID,
                team: $0
            )
        } ?? ThermalHelperTrust.identifierRequirement(bundleID: ThermalHelperTrust.helperBundleID)
        #else
        let team: String? = ThermalHelperTrust.productionTeamID
        let text = ThermalHelperTrust.developerIDRequirement(
            bundleID: ThermalHelperTrust.helperBundleID,
            team: ThermalHelperTrust.productionTeamID
        )
        #endif
        guard ThermalHelperTrust.accepts(
            text,
            expectedBundleID: ThermalHelperTrust.helperBundleID,
            signedTeam: team,
            releaseBuild: {
                #if DEBUG
                return false
                #else
                return true
                #endif
            }()
        ) else { return nil }
        return text
    }

    private static func ownTeamIdentifier() -> String? {
        let flags = SecCSFlags()
        var code: SecCode?
        guard SecCodeCopySelf(flags, &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, flags, &staticCode) == errSecSuccess, let staticCode else { return nil }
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

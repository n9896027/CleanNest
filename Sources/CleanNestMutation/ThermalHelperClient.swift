import Foundation
import ServiceManagement
import CleanNestThermalContract

public protocol ThermalHelperServiceControlling: Sendable {
    func status() -> SMAppService.Status
    func register() throws
    func unregister() throws
}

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

public struct LiveThermalHelperService: ThermalHelperServiceControlling {
    public init() {}

    public func status() -> SMAppService.Status { ThermalHelperService.status() }
    public func register() throws { try ThermalHelperService.register() }
    public func unregister() throws { try ThermalHelperService.unregister() }
}

public protocol ThermalLicenseStoreControlling: Sendable {
    func status() -> CN1ActivationStatus?
    func verifiedCredential() -> (credential: String, status: CN1ActivationStatus)?
    func activate(_ credential: String) throws -> CN1ActivationStatus
    func remove() throws
}

public struct LiveThermalLicenseStore: ThermalLicenseStoreControlling {
    public init() {}

    public func status() -> CN1ActivationStatus? {
        try? CN1LicenseStore.live().status()
    }

    public func verifiedCredential() -> (credential: String, status: CN1ActivationStatus)? {
        try? CN1LicenseStore.live().verifiedCredential()
    }

    public func activate(_ credential: String) throws -> CN1ActivationStatus {
        try CN1LicenseStore.live().activate(credential)
    }

    public func remove() throws {
        try CN1LicenseStore.live().remove()
    }
}

public protocol ThermalHelperXPCConnectionProtocol: AnyObject {
    var invalidationHandler: (() -> Void)? { get set }
    func remoteProxy() -> CleanNestThermalHelperXPC?
    func resume()
    func invalidate()
}

private final class LiveThermalHelperXPCConnection: ThermalHelperXPCConnectionProtocol {
    private let connection: NSXPCConnection

    init(connection: NSXPCConnection) {
        self.connection = connection
    }

    var invalidationHandler: (() -> Void)? {
        get { connection.invalidationHandler }
        set { connection.invalidationHandler = newValue }
    }

    func remoteProxy() -> CleanNestThermalHelperXPC? {
        connection.remoteObjectProxy as? CleanNestThermalHelperXPC
    }

    func resume() {
        connection.resume()
    }

    func invalidate() {
        connection.invalidate()
    }
}

public protocol ThermalHelperControlling: Sendable {
    func writeGeneration() -> UInt64
    func apply(
        _ request: ThermalHelperApplyRequest,
        generation expected: UInt64,
        timeout: TimeInterval
    ) -> ThermalHelperResponse?
    func renew(
        _ request: ThermalHelperRenewRequest,
        generation expected: UInt64,
        timeout: TimeInterval
    ) -> ThermalHelperResponse?
    @discardableResult
    func handBack(timeout: TimeInterval) -> ThermalHelperResponse?
}

public extension ThermalHelperControlling {
    func apply(
        _ request: ThermalHelperApplyRequest,
        generation expected: UInt64
    ) -> ThermalHelperResponse? {
        apply(request, generation: expected, timeout: 2)
    }

    func renew(
        _ request: ThermalHelperRenewRequest,
        generation expected: UInt64
    ) -> ThermalHelperResponse? {
        renew(request, generation: expected, timeout: 2)
    }

    @discardableResult
    func handBack() -> ThermalHelperResponse? {
        handBack(timeout: 0.4)
    }
}

public final class ThermalHelperClient: ThermalHelperControlling, @unchecked Sendable {
    public static let shared = ThermalHelperClient()

    private let queue = DispatchQueue(label: "com.zone.cleannest.thermal-client")
    private let serviceStatusProvider: @Sendable () -> SMAppService.Status
    private let connectionFactory: @Sendable () -> ThermalHelperXPCConnectionProtocol?
    private var connection: ThermalHelperXPCConnectionProtocol?
    private var connectionID: UUID?
    private var generation: UInt64 = 0
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        serviceStatusProvider: @escaping @Sendable () -> SMAppService.Status = { ThermalHelperService.status() },
        connectionFactory: @escaping @Sendable () -> ThermalHelperXPCConnectionProtocol? = { ThermalHelperClient.makeLiveConnection() }
    ) {
        self.serviceStatusProvider = serviceStatusProvider
        self.connectionFactory = connectionFactory
    }

    public func writeGeneration() -> UInt64 {
        queue.sync { generation }
    }

    public func apply(
        _ request: ThermalHelperApplyRequest,
        generation expected: UInt64,
        timeout: TimeInterval = 2
    ) -> ThermalHelperResponse? {
        queue.sync {
            guard generation == expected,
                  serviceStatusProvider() == .enabled,
                  let proxy = proxy() else { return nil }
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

    public func renew(
        _ request: ThermalHelperRenewRequest,
        generation expected: UInt64,
        timeout: TimeInterval = 2
    ) -> ThermalHelperResponse? {
        queue.sync {
            guard generation == expected,
                  serviceStatusProvider() == .enabled,
                  let proxy = proxy() else { return nil }
            return call(timeout: timeout) { reply in
                do {
                    let data = try self.encoder.encode(request)
                    proxy.renew(data, withReply: reply)
                } catch {
                    reply(nil, NSError(domain: "com.zone.cleannest.thermal-helper", code: 2))
                }
            }
        }
    }

    @discardableResult
    public func handBack(timeout: TimeInterval = 0.4) -> ThermalHelperResponse? {
        queue.sync {
            generation &+= 1
            guard connection != nil || serviceStatusProvider() == .enabled else { return nil }
            if let response = performHandBack(timeout: timeout) {
                return response
            }
            guard serviceStatusProvider() == .enabled else { return nil }
            connection?.invalidate()
            connection = nil
            connectionID = nil
            return performHandBack(timeout: timeout)
        }
    }

    private func performHandBack(timeout: TimeInterval) -> ThermalHelperResponse? {
        guard let proxy = proxy() else { return nil }
        return call(timeout: timeout) { reply in
            proxy.handBack(withReply: reply)
        }
    }

    private func proxy() -> CleanNestThermalHelperXPC? {
        if connection == nil {
            guard let created = connectionFactory() else { return nil }
            let id = UUID()
            created.invalidationHandler = { [weak self] in
                self?.queue.async { [weak self] in
                    guard let self, self.connectionID == id else { return }
                    self.connection = nil
                    self.connectionID = nil
                }
            }
            created.resume()
            connectionID = id
            connection = created
        }
        return connection?.remoteProxy()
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
            connectionID = nil
            return nil
        }
        return response
    }

    public static func makeLiveConnection() -> ThermalHelperXPCConnectionProtocol? {
        guard let requirement = ThermalHelperTrust.productionRequirement(
            bundleID: ThermalHelperTrust.helperBundleID
        ) else { return nil }
        let created = NSXPCConnection(
            machServiceName: ThermalHelperService.machServiceName,
            options: .privileged
        )
        created.remoteObjectInterface = NSXPCInterface(with: CleanNestThermalHelperXPC.self)
        created.setCodeSigningRequirement(requirement)
        return LiveThermalHelperXPCConnection(connection: created)
    }
}

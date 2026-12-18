import Darwin
import Foundation
import IOKit.pwr_mgt
import CleanNestThermalContract

private let session = ThermalHelperSession(
    actuator: AppleSMCFanActuator(),
    recoveryJournal: ThermalRecoveryJournal.live()
)

private final class ThermalHelperXPC: NSObject, CleanNestThermalHelperXPC {
    private let owner = UUID()
    private let lock = NSLock()
    private var closed = false

    func close() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        session.disconnect(owner: owner)
    }

    private func whileOpen(_ action: () -> ThermalHelperResponse) -> ThermalHelperResponse? {
        lock.lock()
        defer { lock.unlock() }
        return closed ? nil : action()
    }

    func apply(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        do {
            let request = try ThermalHelperCodec.decodeApplyRequest(from: requestData)
            guard let response = whileOpen({ session.apply(request, owner: owner) }) else {
                reply(nil, Self.invalidRequest())
                return
            }
            reply(try ThermalHelperCodec.encode(response), nil)
        } catch {
            reply(nil, Self.invalidRequest())
        }
    }

    func renew(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        do {
            let request = try ThermalHelperCodec.decodeRenewRequest(from: requestData)
            guard let response = whileOpen({ session.renew(request, owner: owner) }) else {
                reply(nil, Self.invalidRequest())
                return
            }
            reply(try ThermalHelperCodec.encode(response), nil)
        } catch {
            reply(nil, Self.invalidRequest())
        }
    }

    func renewLease(_ rawLease: String, withReply reply: @escaping (Data?, NSError?) -> Void) {
        guard let lease = ThermalControlLease(rawValue: rawLease) else {
            reply(nil, Self.invalidRequest())
            return
        }
        do {
            guard let response = whileOpen({
                session.renew(lease, cn1Credential: nil, owner: owner)
            }) else {
                reply(nil, Self.invalidRequest())
                return
            }
            reply(try ThermalHelperCodec.encode(response), nil)
        } catch {
            reply(nil, Self.invalidRequest())
        }
    }

    func handBack(withReply reply: @escaping (Data?, NSError?) -> Void) {
        do {
            reply(try ThermalHelperCodec.encode(session.handBack()), nil)
        } catch {
            reply(nil, Self.invalidRequest())
        }
    }

    func status(withReply reply: @escaping (Data?, NSError?) -> Void) {
        do {
            reply(try ThermalHelperCodec.encode(session.status()), nil)
        } catch {
            reply(nil, Self.invalidRequest())
        }
    }

    private static func invalidRequest() -> NSError {
        NSError(domain: "com.zone.cleannest.thermal-helper", code: 1)
    }
}

private final class ThermalHelperDelegate: NSObject, NSXPCListenerDelegate {
    func listener(
        _ listener: NSXPCListener,
        shouldAcceptNewConnection connection: NSXPCConnection
    ) -> Bool {
        guard let requirement = ThermalHelperPeerTrust.clientRequirement() else { return false }
        connection.setCodeSigningRequirement(requirement)
        let exported = ThermalHelperXPC()
        connection.exportedInterface = NSXPCInterface(with: CleanNestThermalHelperXPC.self)
        connection.exportedObject = exported
        connection.invalidationHandler = { exported.close() }
        connection.interruptionHandler = { [weak connection] in
            exported.close()
            connection?.invalidate()
        }
        connection.resume()
        return true
    }
}

/// `iokit_common_msg` is a macro Swift cannot import. The base is
/// `err_system(0x38)`; the suffixes are the documented power messages.
private enum SleepMessage {
    static let commonBase: UInt32 = 0x38 << 26
    static let canSleep: UInt32 = commonBase | 0x270
    static let willSleep: UInt32 = commonBase | 0x280
    static let willNotSleep: UInt32 = commonBase | 0x290
    static let hasPoweredOn: UInt32 = commonBase | 0x300
}

private func sleepPowerCallback(
    _ refcon: UnsafeMutableRawPointer?,
    _ service: io_service_t,
    _ messageType: UInt32,
    _ argument: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let watch = Unmanaged<SleepWatch>.fromOpaque(refcon).takeUnretainedValue()
    _ = service
    watch.handle(messageType, argument: argument)
}

private final class SleepWatch {
    private var kernelPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var pendingArgument: UnsafeMutableRawPointer?
    private lazy var coordinator = ThermalPowerEventCoordinator(session: session) { [weak self] in
        guard let self else { return }
        self.allow(self.pendingArgument)
    }

    func start() -> Bool {
        var port: IONotificationPortRef?
        kernelPort = IORegisterForSystemPower(
            Unmanaged.passUnretained(self).toOpaque(),
            &port,
            sleepPowerCallback,
            &notifier
        )
        notifyPort = port
        guard kernelPort != 0, let notifyPort,
              let source = IONotificationPortGetRunLoopSource(notifyPort) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), source.takeUnretainedValue(), .commonModes)
        return true
    }

    fileprivate func handle(_ messageType: UInt32, argument: UnsafeMutableRawPointer?) {
        pendingArgument = argument
        defer { pendingArgument = nil }
        switch messageType {
        case SleepMessage.canSleep:
            coordinator.handle(.canSleep)
        case SleepMessage.willSleep:
            coordinator.handle(.willSleep)
        case SleepMessage.willNotSleep:
            coordinator.handle(.willNotSleep)
        case SleepMessage.hasPoweredOn:
            coordinator.handle(.hasPoweredOn)
        default:
            break
        }
    }

    private func allow(_ argument: UnsafeMutableRawPointer?) {
        guard kernelPort != 0, let argument else { return }
        IOAllowPowerChange(kernelPort, Int(bitPattern: argument))
    }
}

private enum TerminationWatch {
    static let sources: [DispatchSourceSignal] = {
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        let stop = {
            let response = session.handBack()
            if response.phase == .restorePending || response.failure == .restoreFailed {
                Darwin.exit(EXIT_FAILURE)
            }
            Darwin.exit(EXIT_SUCCESS)
        }
        return [SIGTERM, SIGINT].map { signum in
            let source = DispatchSource.makeSignalSource(signal: signum, queue: .main)
            source.setEventHandler(handler: stop)
            source.resume()
            return source
        }
    }()

    static func start() {
        _ = sources
    }
}

guard geteuid() == 0,
      ThermalHelperTrust.selfMatchesProduction(bundleID: ThermalHelperPeerTrust.helperBundleID) else {
    Darwin.exit(EXIT_FAILURE)
}

// Reconcile any persisted lease journal or fans left in manual mode before
// accepting any client RPCs.
_ = session.reconcileStartup()

private let sleepWatch = SleepWatch()
if !sleepWatch.start() {
    _ = session.noteSleep()
}

let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
timer.schedule(deadline: .now() + 1, repeating: 1)
timer.setEventHandler { _ = session.evaluateClock() }
timer.resume()

TerminationWatch.start()
private let delegate = ThermalHelperDelegate()
private let listener = NSXPCListener(machServiceName: ThermalHelperPeerTrust.helperBundleID)
listener.delegate = delegate
listener.resume()
RunLoop.main.run()

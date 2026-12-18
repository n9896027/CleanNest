import Darwin
import Foundation
import IOKit.pwr_mgt
import CleanNestThermalContract

private let session = ThermalHelperSession(actuator: AppleSMCFanActuator())

private final class ConnectionCloseOnce {
    private let lock = NSLock()
    private var fired = false
    private let body: () -> Void

    init(_ body: @escaping () -> Void) {
        self.body = body
    }

    func close() {
        lock.lock()
        let first = !fired
        fired = true
        lock.unlock()
        if first { body() }
    }
}

private final class ThermalHelperXPC: NSObject, CleanNestThermalHelperXPC {
    let connectionID: UUID

    init(connectionID: UUID) {
        self.connectionID = connectionID
    }

    func apply(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        guard requestData.count <= 4096 else {
            reply(nil, ThermalHelperXPC.invalidRequest())
            return
        }
        do {
            let request = try ThermalHelperCodec.decode(ThermalHelperApplyRequest.self, from: requestData)
            let response = session.apply(request, owner: connectionID)
            reply(try ThermalHelperCodec.encode(response), nil)
        } catch {
            reply(nil, ThermalHelperXPC.invalidRequest())
        }
    }

    func renewLease(_ rawLease: String, withReply reply: @escaping (Data?, NSError?) -> Void) {
        guard let lease = ThermalControlLease(rawValue: rawLease) else {
            reply(nil, ThermalHelperXPC.invalidRequest())
            return
        }
        do {
            reply(try ThermalHelperCodec.encode(session.renew(lease, owner: connectionID)), nil)
        } catch {
            reply(nil, ThermalHelperXPC.invalidRequest())
        }
    }

    func handBack(withReply reply: @escaping (Data?, NSError?) -> Void) {
        do {
            reply(try ThermalHelperCodec.encode(session.handBack()), nil)
        } catch {
            reply(nil, ThermalHelperXPC.invalidRequest())
        }
    }

    func status(withReply reply: @escaping (Data?, NSError?) -> Void) {
        do {
            reply(try ThermalHelperCodec.encode(session.status()), nil)
        } catch {
            reply(nil, ThermalHelperXPC.invalidRequest())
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
        guard let requirement = ThermalHelperPeerTrust.clientRequirement(),
              ThermalHelperPeerTrust.auditTokenMatches(connection, requirement: requirement) else {
            return false
        }
        connection.setCodeSigningRequirement(requirement)
        let connectionID = UUID()
        let exported = ThermalHelperXPC(connectionID: connectionID)
        connection.exportedInterface = NSXPCInterface(with: CleanNestThermalHelperXPC.self)
        connection.exportedObject = exported
        let close = ConnectionCloseOnce {
            _ = session.ownerDisconnected(connectionID)
        }
        connection.invalidationHandler = { close.close() }
        connection.interruptionHandler = { close.close() }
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

    func start() {
        var port: IONotificationPortRef?
        kernelPort = IORegisterForSystemPower(
            Unmanaged.passUnretained(self).toOpaque(),
            &port,
            sleepPowerCallback,
            &notifier
        )
        notifyPort = port
        guard kernelPort != 0, let notifyPort else { return }
        let source = IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    fileprivate func handle(_ messageType: UInt32, argument: UnsafeMutableRawPointer?) {
        switch messageType {
        case SleepMessage.canSleep:
            allow(argument)
        case SleepMessage.willSleep:
            _ = session.noteSleep()
            allow(argument)
        case SleepMessage.willNotSleep:
            session.noteWake()
        case SleepMessage.hasPoweredOn:
            session.noteWake()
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
            _ = session.handBack()
            Darwin.exit(0)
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

let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
timer.schedule(deadline: .now() + 1, repeating: 1)
timer.setEventHandler { _ = session.evaluateClock() }
timer.resume()

TerminationWatch.start()
private let sleepWatch = SleepWatch()
sleepWatch.start()
private let delegate = ThermalHelperDelegate()
private let listener = NSXPCListener(machServiceName: ThermalHelperTrust.helperBundleID)
listener.delegate = delegate
listener.resume()
RunLoop.main.run()

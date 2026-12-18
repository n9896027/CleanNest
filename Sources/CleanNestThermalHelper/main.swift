import Foundation
import IOKit.pwr_mgt
import CleanNestThermalContract

private let session = ThermalHelperSession(actuator: AppleSMCFanActuator())
private let connectionLock = NSLock()
private var liveConnections = 0

private final class ThermalHelperXPC: NSObject, CleanNestThermalHelperXPC {
    func apply(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        do {
            let request = try ThermalHelperCodec.decode(ThermalHelperApplyRequest.self, from: requestData)
            let response = session.apply(request)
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
            reply(try ThermalHelperCodec.encode(session.renew(lease)), nil)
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
        let exported = ThermalHelperXPC()
        connection.exportedInterface = NSXPCInterface(with: CleanNestThermalHelperXPC.self)
        connection.exportedObject = exported
        connection.invalidationHandler = {
            ThermalHelperRuntime.connectionClosed()
        }
        connection.interruptionHandler = {
            ThermalHelperRuntime.connectionClosed()
        }
        ThermalHelperRuntime.connectionOpened()
        connection.resume()
        return true
    }
}

private enum ThermalHelperRuntime {
    static func connectionOpened() {
        connectionLock.lock()
        liveConnections += 1
        connectionLock.unlock()
        _ = session.noteConnection(alive: true)
    }

    static func connectionClosed() {
        connectionLock.lock()
        liveConnections = max(0, liveConnections - 1)
        let alive = liveConnections > 0
        connectionLock.unlock()
        _ = session.noteConnection(alive: alive)
    }
}

/// `iokit_common_msg` is a macro Swift cannot import. The base is
/// `err_system(0x38)`; the suffixes are the documented power messages.
private enum SleepMessage {
    static let commonBase: UInt32 = 0x38 << 26
    static let canSleep: UInt32 = commonBase | 0x270
    static let willSleep: UInt32 = commonBase | 0x280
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
        case SleepMessage.canSleep, SleepMessage.willSleep:
            _ = session.noteSleep()
            allow(argument)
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

_ = session.noteConnection(alive: false)
let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
timer.schedule(deadline: .now() + 1, repeating: 1)
timer.setEventHandler { _ = session.evaluateClock() }
timer.resume()

private let sleepWatch = SleepWatch()
sleepWatch.start()
private let delegate = ThermalHelperDelegate()
private let listener = NSXPCListener(machServiceName: ThermalHelperTrust.helperBundleID)
listener.delegate = delegate
listener.resume()
RunLoop.main.run()

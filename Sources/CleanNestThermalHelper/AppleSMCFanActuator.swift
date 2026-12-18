import Foundation
import IOKit
import CleanNestThermalContract

/// AppleSMC user-client argument. The field order is the kernel call layout.
private struct SMCCallArgument {
    struct Version {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    struct LimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    struct KeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    typealias Bytes = (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    )

    var key: UInt32 = 0
    var version = Version()
    var limitData = LimitData()
    var keyInfo = KeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: Bytes = (
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0
    )
}

/// Reads each fan's hardware range and writes only speeds inside that range.
final class AppleSMCFanActuator: ThermalFanActuator {
    private let controller: SMCFanController

    init() {
        controller = SMCFanController(access: AppleSMCTransport())
    }

    func fanCount() -> Int { controller.fanCount() }

    func limits(for fanIndex: Int) -> PrivilegedFanLimit? {
        controller.limits(for: fanIndex)
    }

    func forceRPM(_ rpm: Double, fanIndex: Int) -> Bool {
        controller.forceRPM(rpm, fanIndex: fanIndex)
    }

    func restoreAutomatic(fanIndex: Int) -> Bool {
        controller.restoreAutomatic(fanIndex: fanIndex)
    }

    func isManualMode(fanIndex: Int) -> Bool? {
        controller.isManualMode(fanIndex: fanIndex)
    }
}

private final class AppleSMCTransport: SMCKeyAccess {
    private enum Command: UInt8 {
        case readBytes = 5
        case writeBytes = 6
        case readKeyInfo = 9
    }

    private var connection: io_connect_t = 0

    deinit {
        closeConnection()
    }

    private func connectIfNeeded() -> Bool {
        if connection != 0 { return true }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var opened: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &opened) == KERN_SUCCESS else {
            return false
        }
        connection = opened
        return true
    }

    private func closeConnection() {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
    }

    func keyInfo(_ key: String) -> SMCKeyInfo? {
        guard let info = readKeyInfo(key), info.dataSize > 0 else { return nil }
        return SMCKeyInfo(dataSize: Int(info.dataSize), dataType: info.dataType)
    }

    func readBytes(_ key: String, size: Int) -> [UInt8]? {
        guard size > 0, size <= 32 else { return nil }
        var input = SMCCallArgument()
        var output = SMCCallArgument()
        input.key = Self.fourCC(key)
        input.keyInfo.dataSize = UInt32(size)
        input.data8 = Command.readBytes.rawValue
        guard call(&input, &output) == KERN_SUCCESS, output.result == 0 else { return nil }
        return withUnsafeBytes(of: output.bytes) { raw in
            Array(raw.prefix(size))
        }
    }

    func writeBytes(_ key: String, bytes: [UInt8], expectedType: UInt32) -> Bool {
        guard let info = readKeyInfo(key),
              info.dataType == expectedType,
              Int(info.dataSize) == bytes.count else {
            return false
        }
        var input = SMCCallArgument()
        var output = SMCCallArgument()
        input.key = Self.fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Command.writeBytes.rawValue
        input.setBytes(bytes)
        guard call(&input, &output) == KERN_SUCCESS, output.result == 0 else { return false }
        return true
    }

    private func readKeyInfo(_ key: String) -> SMCCallArgument.KeyInfo? {
        guard key.utf8.count == 4 else { return nil }
        var input = SMCCallArgument()
        var output = SMCCallArgument()
        input.key = Self.fourCC(key)
        input.data8 = Command.readKeyInfo.rawValue
        guard call(&input, &output) == KERN_SUCCESS, output.result == 0, output.keyInfo.dataSize > 0 else {
            return nil
        }
        return output.keyInfo
    }

    private func call(_ input: inout SMCCallArgument, _ output: inout SMCCallArgument) -> kern_return_t {
        guard connectIfNeeded() else { return KERN_FAILURE }
        let inputSize = MemoryLayout<SMCCallArgument>.stride
        var outputSize = MemoryLayout<SMCCallArgument>.stride
        let result = IOConnectCallStructMethod(connection, 2, &input, inputSize, &output, &outputSize)
        guard result == KERN_SUCCESS else {
            closeConnection()
            return result
        }
        guard outputSize == inputSize else {
            closeConnection()
            return KERN_FAILURE
        }
        return KERN_SUCCESS
    }

    private static func fourCC(_ value: String) -> UInt32 {
        value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

private extension SMCCallArgument {
    mutating func setBytes(_ values: [UInt8]) {
        withUnsafeMutableBytes(of: &bytes) { raw in
            for index in 0..<raw.count { raw[index] = 0 }
            for (index, value) in values.enumerated() where index < raw.count {
                raw[index] = value
            }
        }
    }
}

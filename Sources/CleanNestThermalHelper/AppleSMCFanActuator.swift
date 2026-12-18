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
    private enum Command: UInt8 {
        case readBytes = 5
        case writeBytes = 6
        case readKeyInfo = 9
    }

    private enum DataType {
        static let ui8: UInt32 = 0x7569_3820
        static let ui16: UInt32 = 0x7569_3136
        static let fpe2: UInt32 = 0x6670_6532
    }

    private var connection: io_connect_t = 0

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        if IOServiceOpen(service, mach_task_self_, 0, &connection) != KERN_SUCCESS {
            connection = 0
        }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func fanCount() -> Int {
        guard connection != 0, let value = readNumber("FNum", allowZero: true) else { return -1 }
        let count = Int(value.rounded())
        guard (0...10).contains(count) else { return -1 }
        return count
    }

    func limits(for fanIndex: Int) -> PrivilegedFanLimit? {
        guard let minimumKey = Self.fanKey(fanIndex, "Mn"),
              let maximumKey = Self.fanKey(fanIndex, "Mx"),
              let minimum = readNumber(minimumKey, allowZero: false),
              let maximum = readNumber(maximumKey, allowZero: false) else { return nil }
        let limit = PrivilegedFanLimit(index: fanIndex, minRPM: minimum, maxRPM: maximum)
        return limit.isUsable ? limit : nil
    }

    func forceRPM(_ rpm: Double, fanIndex: Int) -> Bool {
        guard let limit = limits(for: fanIndex),
              let clamped = ThermalRPMClamp.clamped(rpm, minimum: limit.minRPM, maximum: limit.maxRPM),
              clamped > 0,
              let modeKey = Self.fanKey(fanIndex, "Md"),
              let targetKey = Self.fanKey(fanIndex, "Tg") else { return false }
        guard write(bytes: [1], key: modeKey, type: DataType.ui8),
              write(bytes: Self.fpe2(clamped), key: targetKey, type: DataType.fpe2) else { return false }
        return true
    }

    func restoreAutomatic(fanIndex: Int) -> Bool {
        guard let modeKey = Self.fanKey(fanIndex, "Md") else { return false }
        return write(bytes: [0], key: modeKey, type: DataType.ui8)
    }

    private func readNumber(_ key: String, allowZero: Bool) -> Double? {
        guard let info = keyInfo(key) else { return nil }
        let size = Int(info.dataSize)
        guard size > 0, size <= 32, let raw = readBytes(key, size: size) else { return nil }
        if !allowZero && raw.allSatisfy({ $0 == 0 }) { return nil }
        switch info.dataType {
        case DataType.ui8:
            return Double(raw[0])
        case DataType.ui16 where size >= 2:
            return Double(UInt16(raw[0]) << 8 | UInt16(raw[1]))
        case DataType.fpe2 where size >= 2:
            return Double((Int(raw[0]) << 6) + (Int(raw[1]) >> 2))
        default:
            return nil
        }
    }

    private func write(bytes: [UInt8], key: String, type: UInt32) -> Bool {
        guard let info = keyInfo(key), info.dataType == type, Int(info.dataSize) == bytes.count else {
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

    private func keyInfo(_ key: String) -> SMCCallArgument.KeyInfo? {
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

    private func readBytes(_ key: String, size: Int) -> [UInt8]? {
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

    private func call(_ input: inout SMCCallArgument, _ output: inout SMCCallArgument) -> kern_return_t {
        guard connection != 0 else { return KERN_FAILURE }
        let inputSize = MemoryLayout<SMCCallArgument>.stride
        var outputSize = MemoryLayout<SMCCallArgument>.stride
        return IOConnectCallStructMethod(connection, 2, &input, inputSize, &output, &outputSize)
    }

    private static func fanKey(_ index: Int, _ suffix: String) -> String? {
        guard (0..<10).contains(index), suffix.count == 2 else { return nil }
        return "F\(index)\(suffix)"
    }

    private static func fourCC(_ value: String) -> UInt32 {
        value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func fpe2(_ rpm: Double) -> [UInt8] {
        let scaled = Int((rpm * 4).rounded())
        let bounded = min(Int(UInt16.max), max(0, scaled))
        let value = UInt16(bounded)
        return [UInt8(value >> 8), UInt8(value & 0xFF)]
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

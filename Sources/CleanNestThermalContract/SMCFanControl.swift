import Foundation

public struct SMCKeyInfo: Equatable, Sendable {
    public var dataSize: Int
    public var dataType: UInt32

    public init(dataSize: Int, dataType: UInt32) {
        self.dataSize = dataSize
        self.dataType = dataType
    }
}

public protocol SMCKeyAccess: AnyObject {
    func keyInfo(_ key: String) -> SMCKeyInfo?
    func readBytes(_ key: String, size: Int) -> [UInt8]?
    func writeBytes(_ key: String, bytes: [UInt8]) -> Bool
}

public enum SMCFanDataType {
    public static let ui8: UInt32 = 0x7569_3820
    public static let ui16: UInt32 = 0x7569_3136
    public static let fpe2: UInt32 = 0x6670_6532
    public static let flt: UInt32 = 0x666c_7420
    public static let manualMaskKey = "FS! "
}

public enum SMCFanCodec {
    public static func decode(_ bytes: [UInt8], type: UInt32, size: Int) -> Double? {
        switch type {
        case SMCFanDataType.ui8 where size >= 1 && bytes.count >= 1:
            return Double(bytes[0])
        case SMCFanDataType.ui16 where size >= 2 && bytes.count >= 2:
            return Double(decodeUI16(bytes) ?? 0)
        case SMCFanDataType.fpe2 where size >= 2 && bytes.count >= 2:
            return Double((Int(bytes[0]) << 6) + (Int(bytes[1]) >> 2))
        case SMCFanDataType.flt where size >= 4 && bytes.count >= 4:
            let bits = UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
            let value = Float(bitPattern: bits)
            return value.isFinite ? Double(value) : nil
        default:
            return nil
        }
    }

    public static func encodeTarget(rpm: Double, info: SMCKeyInfo) -> [UInt8]? {
        switch (info.dataType, info.dataSize) {
        case (SMCFanDataType.flt, 4):
            return encodeFloatLE(rpm)
        case (SMCFanDataType.fpe2, 2):
            return encodeFPE2(rpm)
        default:
            return nil
        }
    }

    public static func encodeFloatLE(_ rpm: Double) -> [UInt8]? {
        guard rpm.isFinite, rpm >= 0 else { return nil }
        let bits = Float(rpm).bitPattern.littleEndian
        return [
            UInt8(truncatingIfNeeded: bits),
            UInt8(truncatingIfNeeded: bits >> 8),
            UInt8(truncatingIfNeeded: bits >> 16),
            UInt8(truncatingIfNeeded: bits >> 24)
        ]
    }

    public static func encodeFPE2(_ rpm: Double) -> [UInt8]? {
        guard rpm.isFinite, rpm >= 0 else { return nil }
        let scaled = Int((rpm * 4).rounded())
        let bounded = min(Int(UInt16.max), max(0, scaled))
        let value = UInt16(bounded)
        return [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    public static func encodeUI16(_ value: UInt16) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    public static func decodeUI16(_ bytes: [UInt8]) -> UInt16? {
        guard bytes.count >= 2 else { return nil }
        return UInt16(bytes[0]) << 8 | UInt16(bytes[1])
    }
}

/// Fan writes go through this controller so tests can supply keys without
/// opening the SMC device. A failed check, mode change, or speed write rolls
/// the fan back to automatic before the error is returned.
public final class SMCFanController: ThermalFanActuator {
    private let access: SMCKeyAccess

    public init(access: SMCKeyAccess) {
        self.access = access
    }

    public func fanCount() -> Int {
        guard let value = readNumber("FNum") else { return -1 }
        let count = Int(value.rounded())
        guard (0...10).contains(count) else { return -1 }
        return count
    }

    public func limits(for fanIndex: Int) -> PrivilegedFanLimit? {
        guard let minimumKey = Self.fanKey(fanIndex, "Mn"),
              let maximumKey = Self.fanKey(fanIndex, "Mx"),
              let minimum = readNumber(minimumKey),
              let maximum = readNumber(maximumKey) else { return nil }
        let limit = PrivilegedFanLimit(index: fanIndex, minRPM: minimum, maxRPM: maximum)
        return limit.isUsable ? limit : nil
    }

    public func forceRPM(_ rpm: Double, fanIndex: Int) -> Bool {
        guard let limit = limits(for: fanIndex),
              let clamped = ThermalRPMClamp.clamped(rpm, minimum: limit.minRPM, maximum: limit.maxRPM),
              clamped > 0,
              let targetKey = Self.fanKey(fanIndex, "Tg"),
              let info = access.keyInfo(targetKey),
              let payload = SMCFanCodec.encodeTarget(rpm: clamped, info: info) else {
            _ = restoreAutomatic(fanIndex: fanIndex)
            return false
        }
        guard engageManual(fanIndex) else {
            _ = restoreAutomatic(fanIndex: fanIndex)
            return false
        }
        guard access.writeBytes(targetKey, bytes: payload) else {
            _ = restoreAutomatic(fanIndex: fanIndex)
            return false
        }
        return true
    }

    public func restoreAutomatic(fanIndex: Int) -> Bool {
        guard (0..<16).contains(fanIndex) else { return false }
        var succeeded = true
        if let modeKey = Self.fanKey(fanIndex, "Md"), let info = access.keyInfo(modeKey) {
            if info.dataType == SMCFanDataType.ui8, info.dataSize == 1 {
                succeeded = access.writeBytes(modeKey, bytes: [0]) && succeeded
            } else {
                succeeded = false
            }
        }
        if let info = access.keyInfo(SMCFanDataType.manualMaskKey) {
            if info.dataType == SMCFanDataType.ui16,
               info.dataSize == 2,
               let raw = access.readBytes(SMCFanDataType.manualMaskKey, size: 2),
               let current = SMCFanCodec.decodeUI16(raw) {
                let cleared = current & ~UInt16(1 << fanIndex)
                succeeded = access.writeBytes(
                    SMCFanDataType.manualMaskKey,
                    bytes: SMCFanCodec.encodeUI16(cleared)
                ) && succeeded
            } else {
                succeeded = false
            }
        }
        return succeeded
    }

    private func engageManual(_ fanIndex: Int) -> Bool {
        guard let modeKey = Self.fanKey(fanIndex, "Md") else { return false }
        var engaged = false
        if let info = access.keyInfo(modeKey) {
            guard info.dataType == SMCFanDataType.ui8, info.dataSize == 1 else { return false }
            guard access.writeBytes(modeKey, bytes: [1]) else { return false }
            engaged = true
        }
        if let info = access.keyInfo(SMCFanDataType.manualMaskKey) {
            guard info.dataType == SMCFanDataType.ui16, info.dataSize == 2 else { return false }
            guard let raw = access.readBytes(SMCFanDataType.manualMaskKey, size: 2),
                  let current = SMCFanCodec.decodeUI16(raw) else { return false }
            let updated = current | UInt16(1 << fanIndex)
            guard access.writeBytes(
                SMCFanDataType.manualMaskKey,
                bytes: SMCFanCodec.encodeUI16(updated)
            ) else { return false }
            engaged = true
        }
        return engaged
    }

    private func readNumber(_ key: String) -> Double? {
        guard let info = access.keyInfo(key),
              info.dataSize > 0,
              info.dataSize <= 32,
              let raw = access.readBytes(key, size: info.dataSize) else { return nil }
        return SMCFanCodec.decode(raw, type: info.dataType, size: info.dataSize)
    }

    private static func fanKey(_ index: Int, _ suffix: String) -> String? {
        guard (0..<10).contains(index), suffix.count == 2 else { return nil }
        return "F\(index)\(suffix)"
    }
}

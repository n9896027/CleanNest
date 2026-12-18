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
    func writeBytes(_ key: String, bytes: [UInt8], expectedType: UInt32) -> Bool
}

public enum SMCFanDataType {
    public static let ui8: UInt32 = 0x7569_3820
    public static let ui16: UInt32 = 0x7569_3136
    public static let fpe2: UInt32 = 0x6670_6532
    public static let flt: UInt32 = 0x666c_7420
    public static let manualMaskKey = "FS! "
}

public enum SMCFanCodec {
    public static let maximumFPE2RPM = Double(UInt16.max) / 4

    public static func decode(_ bytes: [UInt8], type: UInt32, size: Int) -> Double? {
        switch type {
        case SMCFanDataType.ui8 where size == 1 && bytes.count == 1:
            return Double(bytes[0])
        case SMCFanDataType.ui16 where size == 2 && bytes.count == 2:
            return Double(decodeUI16(bytes) ?? 0)
        case SMCFanDataType.fpe2 where size == 2 && bytes.count == 2:
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        case SMCFanDataType.flt where size == 4 && bytes.count == 4:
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

    public static func expectedReadBack(for rpm: Double, info: SMCKeyInfo) -> Double? {
        switch (info.dataType, info.dataSize) {
        case (SMCFanDataType.flt, 4):
            guard rpm.isFinite, rpm > 0 else { return nil }
            let encoded = Float(rpm)
            return encoded.isFinite ? Double(encoded) : nil
        case (SMCFanDataType.fpe2, 2):
            guard rpm.isFinite, rpm > 0, rpm <= maximumFPE2RPM else { return nil }
            let scaled = UInt16((rpm * 4).rounded())
            return Double(scaled) / 4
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
        guard rpm.isFinite, rpm >= 0, rpm <= maximumFPE2RPM else { return nil }
        let scaled = (rpm * 4).rounded()
        guard scaled >= 0, scaled <= Double(UInt16.max) else { return nil }
        let value = UInt16(scaled)
        return [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    public static func encodeUI16(_ value: UInt16) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    public static func decodeUI16(_ bytes: [UInt8]) -> UInt16? {
        guard bytes.count == 2 else { return nil }
        return UInt16(bytes[0]) << 8 | UInt16(bytes[1])
    }
}

/// Fan writes go through this controller so tests can supply keys without
/// opening the SMC device. Every mode change, target write, and automatic
/// hand-back is verified by reading the hardware keys back after writing.
public final class SMCFanController: ThermalFanActuator {
    private let access: SMCKeyAccess

    public init(access: SMCKeyAccess) {
        self.access = access
    }

    public func fanCount() -> Int {
        guard let value = readNumber("FNum", allowZero: true) else { return -1 }
        let count = Int(value.rounded())
        guard (0...10).contains(count) else { return -1 }
        return count
    }

    public func limits(for fanIndex: Int) -> PrivilegedFanLimit? {
        guard let minimumKey = Self.fanKey(fanIndex, "Mn"),
              let maximumKey = Self.fanKey(fanIndex, "Mx"),
              let minimum = readNumber(minimumKey, allowZero: false),
              let maximum = readNumber(maximumKey, allowZero: false) else { return nil }
        let limit = PrivilegedFanLimit(index: fanIndex, minRPM: minimum, maxRPM: maximum)
        guard limit.isUsable else { return nil }
        if let targetKey = Self.fanKey(fanIndex, "Tg"),
           let targetInfo = access.keyInfo(targetKey) {
            switch (targetInfo.dataType, targetInfo.dataSize) {
            case (SMCFanDataType.fpe2, 2):
                return maximum <= SMCFanCodec.maximumFPE2RPM ? limit : nil
            case (SMCFanDataType.flt, 4):
                return limit
            default:
                return nil
            }
        }
        return maximum <= SMCFanCodec.maximumFPE2RPM ? limit : nil
    }

    public func forceRPM(_ rpm: Double, fanIndex: Int) -> Bool {
        guard let limit = limits(for: fanIndex),
              let clamped = ThermalRPMClamp.clamped(rpm, minimum: limit.minRPM, maximum: limit.maxRPM),
              clamped > 0,
              let targetKey = Self.fanKey(fanIndex, "Tg"),
              let targetInfo = access.keyInfo(targetKey),
              let payload = SMCFanCodec.encodeTarget(rpm: clamped, info: targetInfo),
              let expectedTarget = SMCFanCodec.expectedReadBack(for: clamped, info: targetInfo) else {
            return false
        }
        guard engageManual(fanIndex) else {
            _ = restoreAutomatic(fanIndex: fanIndex)
            return false
        }
        guard access.writeBytes(targetKey, bytes: payload, expectedType: targetInfo.dataType) else {
            _ = restoreAutomatic(fanIndex: fanIndex)
            return false
        }
        guard let actualTarget = readNumber(targetKey, allowZero: false),
              abs(actualTarget - expectedTarget) < 0.01,
              isManualMode(fanIndex: fanIndex) == true else {
            _ = restoreAutomatic(fanIndex: fanIndex)
            return false
        }
        return true
    }

    public func restoreAutomatic(fanIndex: Int) -> Bool {
        guard (0..<10).contains(fanIndex),
              let modeKey = Self.fanKey(fanIndex, "Md") else { return false }
        var verifiedAny = false
        var succeeded = true

        if let info = access.keyInfo(modeKey) {
            verifiedAny = true
            if info.dataType == SMCFanDataType.ui8, info.dataSize == 1 {
                if readNumber(modeKey, allowZero: true) != 0 {
                    let wrote = access.writeBytes(modeKey, bytes: [0], expectedType: SMCFanDataType.ui8)
                    succeeded = wrote && succeeded
                }
                let confirmed = readNumber(modeKey, allowZero: true) == 0
                succeeded = confirmed && succeeded
            } else {
                succeeded = false
            }
        }

        if let info = access.keyInfo(SMCFanDataType.manualMaskKey) {
            verifiedAny = true
            if info.dataType == SMCFanDataType.ui16,
               info.dataSize == 2,
               let raw = access.readBytes(SMCFanDataType.manualMaskKey, size: 2),
               let current = SMCFanCodec.decodeUI16(raw) {
                let bit = UInt16(1 << fanIndex)
                if (current & bit) != 0 {
                    let cleared = current & ~bit
                    let wrote = access.writeBytes(
                        SMCFanDataType.manualMaskKey,
                        bytes: SMCFanCodec.encodeUI16(cleared),
                        expectedType: SMCFanDataType.ui16
                    )
                    succeeded = wrote && succeeded
                }
                if let verifyRaw = access.readBytes(SMCFanDataType.manualMaskKey, size: 2),
                   let verifiedMask = SMCFanCodec.decodeUI16(verifyRaw) {
                    succeeded = ((verifiedMask & bit) == 0) && succeeded
                } else {
                    succeeded = false
                }
            } else {
                succeeded = false
            }
        }

        return verifiedAny && succeeded
    }

    public func isManualMode(fanIndex: Int) -> Bool? {
        guard (0..<10).contains(fanIndex),
              let modeKey = Self.fanKey(fanIndex, "Md") else { return nil }
        var inspectedAny = false
        var anyManual = false
        var anyUnreadable = false

        if let info = access.keyInfo(modeKey) {
            inspectedAny = true
            if info.dataType == SMCFanDataType.ui8,
               info.dataSize == 1,
               let mode = readNumber(modeKey, allowZero: true) {
                if mode != 0 { anyManual = true }
            } else {
                anyUnreadable = true
            }
        }

        if let info = access.keyInfo(SMCFanDataType.manualMaskKey) {
            inspectedAny = true
            if info.dataType == SMCFanDataType.ui16,
               info.dataSize == 2,
               let raw = access.readBytes(SMCFanDataType.manualMaskKey, size: 2),
               let mask = SMCFanCodec.decodeUI16(raw) {
                let bit = UInt16(1 << fanIndex)
                if (mask & bit) != 0 { anyManual = true }
            } else {
                anyUnreadable = true
            }
        }

        if anyManual { return true }
        guard inspectedAny, !anyUnreadable else { return nil }
        return false
    }

    private func engageManual(_ fanIndex: Int) -> Bool {
        guard (0..<10).contains(fanIndex),
              let modeKey = Self.fanKey(fanIndex, "Md") else { return false }
        var engaged = false
        if let info = access.keyInfo(modeKey) {
            guard info.dataType == SMCFanDataType.ui8, info.dataSize == 1 else { return false }
            guard access.writeBytes(modeKey, bytes: [1], expectedType: SMCFanDataType.ui8),
                  readNumber(modeKey, allowZero: true) == 1 else { return false }
            engaged = true
        }
        if let info = access.keyInfo(SMCFanDataType.manualMaskKey) {
            guard info.dataType == SMCFanDataType.ui16, info.dataSize == 2 else { return false }
            guard let raw = access.readBytes(SMCFanDataType.manualMaskKey, size: 2),
                  let current = SMCFanCodec.decodeUI16(raw) else { return false }
            let bit = UInt16(1 << fanIndex)
            let updated = current | bit
            guard access.writeBytes(
                SMCFanDataType.manualMaskKey,
                bytes: SMCFanCodec.encodeUI16(updated),
                expectedType: SMCFanDataType.ui16
            ),
            let verifyRaw = access.readBytes(SMCFanDataType.manualMaskKey, size: 2),
            let verifiedMask = SMCFanCodec.decodeUI16(verifyRaw),
            (verifiedMask & bit) != 0 else { return false }
            engaged = true
        }
        return engaged
    }

    private func readNumber(_ key: String, allowZero: Bool) -> Double? {
        guard let info = access.keyInfo(key),
              info.dataSize > 0,
              info.dataSize <= 32,
              let raw = access.readBytes(key, size: info.dataSize),
              raw.count == info.dataSize else { return nil }
        if !allowZero && raw.allSatisfy({ $0 == 0 }) { return nil }
        return SMCFanCodec.decode(raw, type: info.dataType, size: info.dataSize)
    }

    private static func fanKey(_ index: Int, _ suffix: String) -> String? {
        guard (0..<10).contains(index), suffix.count == 2 else { return nil }
        return "F\(index)\(suffix)"
    }
}

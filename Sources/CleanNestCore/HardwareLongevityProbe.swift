import Foundation
import IOKit

public struct BatteryLongevitySnapshot: Codable, Equatable, Sendable {
    public let availability: BatteryAvailability
    public let cycleCount: Int?
    public let designCapacityMAh: Int?
    public let maxCapacityMAh: Int?
    public let healthPercent: Double?
    public let voltageMillivolts: Int?
    public let amperageMilliamps: Int?
    public let powerWatts: Double?
    public let isExternalConnected: Bool?
    public let isCharging: Bool?
    public let temperatureCelsius: Double?
    public let sourceDetail: String

    public init(
        availability: BatteryAvailability,
        cycleCount: Int?,
        designCapacityMAh: Int?,
        maxCapacityMAh: Int?,
        healthPercent: Double?,
        voltageMillivolts: Int?,
        amperageMilliamps: Int?,
        powerWatts: Double?,
        isExternalConnected: Bool?,
        isCharging: Bool?,
        temperatureCelsius: Double?,
        sourceDetail: String
    ) {
        self.availability = availability
        self.cycleCount = cycleCount
        self.designCapacityMAh = designCapacityMAh
        self.maxCapacityMAh = maxCapacityMAh
        self.healthPercent = healthPercent
        self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamps = amperageMilliamps
        self.powerWatts = powerWatts
        self.isExternalConnected = isExternalConnected
        self.isCharging = isCharging
        self.temperatureCelsius = temperatureCelsius
        self.sourceDetail = sourceDetail
    }
}

public enum NVMeSmartStatus: String, Codable, Equatable, Hashable, Sendable {
    case verified
    case failing
    case unsupported
    case unknown

    public var displayName: String {
        switch self {
        case .verified: return "正常（已验证）"
        case .failing: return "寿命告警"
        case .unsupported: return "设备不支持"
        case .unknown: return "未知"
        }
    }
}

public struct StorageLongevitySnapshot: Codable, Equatable, Sendable {
    public let status: NVMeSmartStatus
    public let mediaName: String?
    public let percentageUsed: Int?
    public let dataReadBytes: Int64?
    public let dataWrittenBytes: Int64?
    public let sourceDetail: String

    public init(
        status: NVMeSmartStatus,
        mediaName: String?,
        percentageUsed: Int?,
        dataReadBytes: Int64?,
        dataWrittenBytes: Int64?,
        sourceDetail: String
    ) {
        self.status = status
        self.mediaName = mediaName
        self.percentageUsed = percentageUsed
        self.dataReadBytes = dataReadBytes
        self.dataWrittenBytes = dataWrittenBytes
        self.sourceDetail = sourceDetail
    }
}

public struct HardwareLongevitySnapshot: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let battery: BatteryLongevitySnapshot
    public let storage: StorageLongevitySnapshot

    public init(
        capturedAt: Date = Date(),
        battery: BatteryLongevitySnapshot,
        storage: StorageLongevitySnapshot
    ) {
        self.capturedAt = capturedAt
        self.battery = battery
        self.storage = storage
    }
}

public enum HardwareLongevityProbe {
    public typealias DiskutilExecutor = @Sendable (
        _ executable: URL,
        _ arguments: [String],
        _ timeout: TimeInterval
    ) async throws -> CommandResult

    public static let defaultStorageTimeout: TimeInterval = 3.0
    public static let maximumDiskutilOutputBytes = 1_048_576
    private static let nvmeDataUnitBytes: UInt64 = 512_000
    private static let maximumPlausibleAmperageMilliamps = 100_000

    public static func sample(
        storageTimeout: TimeInterval = defaultStorageTimeout,
        diskutilExecutor: DiskutilExecutor? = nil
    ) async -> HardwareLongevitySnapshot {
        async let battery = sampleBatteryAsync()
        async let storage = sampleStorage(
            timeout: storageTimeout,
            diskutilExecutor: diskutilExecutor
        )
        return await HardwareLongevitySnapshot(
            capturedAt: Date(),
            battery: battery,
            storage: storage
        )
    }

    public static func sampleBatteryAsync() async -> BatteryLongevitySnapshot {
        await Task.detached(priority: .utility) {
            sampleBattery()
        }.value
    }

    /// Reads internal battery longevity metrics directly from IOKit
    /// (`AppleSmartBattery`) without spawning subprocesses.
    public static func sampleBattery() -> BatteryLongevitySnapshot {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSmartBattery")
        )
        guard service != 0 else {
            return noInternalBatterySnapshot(
                sourceDetail: "IOKit 未检测到 AppleSmartBattery 服务；台式 Mac 无内置电池属正常状态。"
            )
        }
        defer { IOObjectRelease(service) }

        var unmanagedProperties: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(
            service,
            &unmanagedProperties,
            kCFAllocatorDefault,
            0
        )
        guard status == KERN_SUCCESS,
              let properties = unmanagedProperties?.takeRetainedValue() as? [String: Any] else {
            return unreadableBatterySnapshot(
                sourceDetail: CoreText.format("IOKit AppleSmartBattery 属性字典读取失败（kern_return=%@）。", "\(status)")
            )
        }
        return parseBatteryProperties(properties)
    }

    /// Pure parser for IOKit `AppleSmartBattery` registry property dictionaries.
    /// Never fabricates capacities, cycle counts, or health percentages.
    public static func parseBatteryProperties(
        _ properties: [String: Any]
    ) -> BatteryLongevitySnapshot {
        if let installed = boolValue(in: properties, keys: ["BatteryInstalled"]), !installed {
            return noInternalBatterySnapshot(
                sourceDetail: "IOKit AppleSmartBattery 报告未安装内置电池（BatteryInstalled=false）。"
            )
        }

        let batteryData = properties["BatteryData"] as? [String: Any]
        let chargerData = properties["ChargerData"] as? [String: Any]

        let cycleCount = nonNegativeInt(
            in: properties,
            nested: batteryData,
            keys: ["CycleCount"]
        )
        let designCapacityMAh = positiveInt(
            in: properties,
            nested: batteryData,
            keys: ["DesignCapacity"]
        )
        let rawMaxCapacityMAh = positiveInt(
            in: properties,
            nested: batteryData,
            keys: ["AppleRawMaxCapacity", "NominalChargeCapacity", "FullChargeCapacity"]
        )
        // On Apple Silicon, top-level "MaxCapacity" is a percentage (typically 100),
        // not mAh. Only treat "MaxCapacity" as mAh when it exceeds 100.
        let fallbackMaxCapacityMAh: Int? = {
            guard rawMaxCapacityMAh == nil,
                  let candidate = positiveInt(
                      in: properties,
                      nested: batteryData,
                      keys: ["MaxCapacity"]
                  ),
                  candidate > 100 else {
                return nil
            }
            return candidate
        }()
        let maxCapacityMAh = rawMaxCapacityMAh ?? fallbackMaxCapacityMAh

        let healthPercent: Double? = {
            guard let design = designCapacityMAh, design > 0,
                  let maxCap = maxCapacityMAh, maxCap > 0 else {
                return nil
            }
            let raw = (Double(maxCap) / Double(design)) * 100.0
            guard raw.isFinite else { return nil }
            return min(100.0, max(0.0, raw))
        }()

        let voltageMillivolts = positiveInt(
            in: properties,
            nested: batteryData,
            keys: ["Voltage", "AppleRawBatteryVoltage"]
        )
        let amperageMilliamps: Int? = {
            guard let raw = signedInt(
                in: properties,
                nested: batteryData,
                keys: ["InstantAmperage", "Amperage"]
            ),
                  abs(raw) <= maximumPlausibleAmperageMilliamps else {
                return nil
            }
            return raw
        }()

        let powerWatts: Double? = {
            guard let voltage = voltageMillivolts, voltage > 0,
                  let amperage = amperageMilliamps else {
                return nil
            }
            let watts = (Double(voltage) * Double(abs(Int64(amperage)))) / 1_000_000.0
            return watts.isFinite ? watts : nil
        }()

        let isExternalConnected = boolValue(
            in: properties,
            keys: ["ExternalConnected", "AppleRawExternalConnected"]
        )
        let isCharging = boolValue(in: properties, keys: ["IsCharging"])
            ?? chargerData.flatMap { boolValue(in: $0, keys: ["IsCharging"]) }

        let temperatureCelsius: Double? = {
            guard let raw = doubleValue(
                in: properties,
                nested: batteryData,
                keys: ["Temperature"]
            ) else {
                return nil
            }
            return normalizedBatteryTemperature(raw)
        }()

        let explicitlyInstalled = boolValue(in: properties, keys: ["BatteryInstalled"]) == true
        let hasAnyReading = cycleCount != nil
            || designCapacityMAh != nil
            || maxCapacityMAh != nil
            || voltageMillivolts != nil
            || amperageMilliamps != nil
            || isExternalConnected != nil
            || isCharging != nil
            || temperatureCelsius != nil

        guard explicitlyInstalled || hasAnyReading else {
            return unreadableBatterySnapshot(
                sourceDetail: "IOKit AppleSmartBattery 属性字典未包含可读电池字段。"
            )
        }

        let detail: String
        if let health = healthPercent, let cycles = cycleCount {
            detail = String(
                format: "IOKit AppleSmartBattery（最大容量 %.1f%%，循环 %d 次）",
                health,
                cycles
            )
        } else if let cycles = cycleCount {
            detail = CoreText.format("IOKit AppleSmartBattery（循环 %@ 次，未读取到完整容量标定字段）", "\(cycles)")
        } else {
            detail = "IOKit AppleSmartBattery（已读取实时电源注册表）"
        }

        return BatteryLongevitySnapshot(
            availability: .present,
            cycleCount: cycleCount,
            designCapacityMAh: designCapacityMAh,
            maxCapacityMAh: maxCapacityMAh,
            healthPercent: healthPercent,
            voltageMillivolts: voltageMillivolts,
            amperageMilliamps: amperageMilliamps,
            powerWatts: powerWatts,
            isExternalConnected: isExternalConnected,
            isCharging: isCharging,
            temperatureCelsius: temperatureCelsius,
            sourceDetail: detail
        )
    }

    public static func sampleStorage(
        timeout: TimeInterval = defaultStorageTimeout,
        diskutilExecutor: DiskutilExecutor? = nil
    ) async -> StorageLongevitySnapshot {
        let iokitSnapshot = await Task.detached(priority: .utility) {
            sampleIOKitStorage()
        }.value

        let needsDiskutilFallback = iokitSnapshot.status == .unknown
            || iokitSnapshot.mediaName == nil
            || iokitSnapshot.percentageUsed == nil
            || iokitSnapshot.dataReadBytes == nil
            || iokitSnapshot.dataWrittenBytes == nil

        guard needsDiskutilFallback else {
            return iokitSnapshot
        }

        let effectiveTimeout = (timeout.isFinite && timeout > 0) ? timeout : defaultStorageTimeout
        let executor: DiskutilExecutor = diskutilExecutor ?? { executable, arguments, limit in
            try await CommandRunner().run(
                executable: executable,
                arguments: arguments,
                timeout: limit
            )
        }

        let diskutilSnapshot = await sampleDiskutilRootPlist(
            timeout: effectiveTimeout,
            executor: executor
        )
        return mergeStorageSnapshots(iokit: iokitSnapshot, diskutil: diskutilSnapshot)
    }

    /// Reads NVMe controller metadata and block storage transfer statistics
    /// directly from IOKit (`IONVMeController` / `IOBlockStorageDriver`).
    public static func sampleIOKitStorage() -> StorageLongevitySnapshot {
        let nvme = probeNVMeControllers()
        let blockStats = nvme.driverBytes ?? probeBlockStorageDriverBytes()

        let hasAnyData = nvme.status != .unknown
            || nvme.mediaName != nil
            || nvme.percentageUsed != nil
            || blockStats != nil

        let detail: String
        if hasAnyData {
            var parts: [String] = []
            if nvme.foundController {
                parts.append("IONVMeController")
            }
            if blockStats != nil {
                parts.append("IOBlockStorageDriver")
            }
            detail = CoreText.format("IOKit 只读探针（%@）", "\(parts.joined(separator: " + "))")
        } else {
            detail = "IOKit 未检测到可读 NVMe 控制器或块设备统计。"
        }

        return StorageLongevitySnapshot(
            status: nvme.status,
            mediaName: nvme.mediaName,
            percentageUsed: nvme.percentageUsed,
            dataReadBytes: blockStats?.readBytes,
            dataWrittenBytes: blockStats?.writeBytes,
            sourceDetail: detail
        )
    }

    /// Pure parser for `/usr/sbin/diskutil info -plist /` XML/binary plist output.
    /// Returns `nil` for invalid plist payloads; never fabricates `percentageUsed`.
    public static func parseDiskutilPlist(_ data: Data) -> StorageLongevitySnapshot? {
        guard !data.isEmpty, data.count <= maximumDiskutilOutputBytes else { return nil }
        guard let object = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ),
              let dict = object as? [String: Any] else {
            return nil
        }

        let status = parseSmartStatus(dict["SMARTStatus"] as? String)
        let mediaName = nonEmptyTrimmedString(dict["MediaName"])
            ?? nonEmptyTrimmedString(dict["DeviceModel"])

        var percentageUsed: Int?
        var readBytes: Int64?
        var writeBytes: Int64?

        if let smartKeys = dict["SMARTDeviceSpecificKeysMayVaryNotGuaranteed"] as? [String: Any] {
            if let used = nonNegativeInt(in: smartKeys, nested: nil, keys: ["PERCENTAGE_USED"]),
               used <= 255 {
                percentageUsed = used
            }
            readBytes = nvmeDataUnitsToBytes(
                low: smartKeys["DATA_UNITS_READ_0"],
                high: smartKeys["DATA_UNITS_READ_1"]
            )
            writeBytes = nvmeDataUnitsToBytes(
                low: smartKeys["DATA_UNITS_WRITTEN_0"],
                high: smartKeys["DATA_UNITS_WRITTEN_1"]
            )
        }

        let detail: String
        if let used = percentageUsed {
            detail = CoreText.format("diskutil S.M.A.R.T.（状态：%@，控制器报告已用寿命 %@%%）", "\(status.displayName)", "\(used)")
        } else {
            detail = CoreText.format("diskutil S.M.A.R.T.（状态：%@，控制器未公开磨损百分比）", "\(status.displayName)")
        }

        return StorageLongevitySnapshot(
            status: status,
            mediaName: mediaName,
            percentageUsed: percentageUsed,
            dataReadBytes: readBytes,
            dataWrittenBytes: writeBytes,
            sourceDetail: detail
        )
    }

    public static func parseSmartStatus(_ rawValue: String?) -> NVMeSmartStatus {
        guard let raw = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return .unknown
        }
        let lowered = raw.lowercased()
        if lowered.contains("fail") || lowered.contains("失败") || lowered.contains("故障") {
            return .failing
        }
        if lowered.contains("not supported") || lowered.contains("unsupported") || lowered.contains("不支持") {
            return .unsupported
        }
        if lowered == "verified" || lowered == "ok" || lowered == "passed" || lowered == "已验证" {
            return .verified
        }
        return .unknown
    }

    public static func mergeStorageSnapshots(
        iokit: StorageLongevitySnapshot?,
        diskutil: StorageLongevitySnapshot?
    ) -> StorageLongevitySnapshot {
        let status: NVMeSmartStatus
        if iokit?.status == .failing || diskutil?.status == .failing {
            status = .failing
        } else if let iokitStatus = iokit?.status, iokitStatus != .unknown {
            status = iokitStatus
        } else if let diskutilStatus = diskutil?.status, diskutilStatus != .unknown {
            status = diskutilStatus
        } else {
            status = .unknown
        }

        let mediaName = nonEmptyTrimmedString(diskutil?.mediaName)
            ?? nonEmptyTrimmedString(iokit?.mediaName)
        let percentageUsed = diskutil?.percentageUsed ?? iokit?.percentageUsed
        let dataReadBytes = diskutil?.dataReadBytes ?? iokit?.dataReadBytes
        let dataWrittenBytes = diskutil?.dataWrittenBytes ?? iokit?.dataWrittenBytes

        var sources: [String] = []
        if let iokit, !iokit.sourceDetail.isEmpty {
            sources.append(iokit.sourceDetail)
        }
        if let diskutil, !diskutil.sourceDetail.isEmpty {
            sources.append(diskutil.sourceDetail)
        }
        let sourceDetail = sources.isEmpty
            ? "未能从 IOKit 或 diskutil 读取存储寿命信息。"
            : sources.joined(separator: "；")

        return StorageLongevitySnapshot(
            status: status,
            mediaName: mediaName,
            percentageUsed: percentageUsed,
            dataReadBytes: dataReadBytes,
            dataWrittenBytes: dataWrittenBytes,
            sourceDetail: sourceDetail
        )
    }

    // MARK: - Private IOKit & Diskutil Helpers

    private struct NVMeControllerProbeResult {
        let foundController: Bool
        let status: NVMeSmartStatus
        let mediaName: String?
        let percentageUsed: Int?
        let driverBytes: (readBytes: Int64, writeBytes: Int64)?
    }

    private static func probeNVMeControllers() -> NVMeControllerProbeResult {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IONVMeController"),
            &iterator
        ) == KERN_SUCCESS else {
            return NVMeControllerProbeResult(
                foundController: false,
                status: .unknown,
                mediaName: nil,
                percentageUsed: nil,
                driverBytes: nil
            )
        }
        defer { IOObjectRelease(iterator) }

        var foundController = false
        var bestMediaName: String?
        var bestStatus: NVMeSmartStatus = .unknown
        var bestPercentageUsed: Int?
        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var foundDriverStats = false

        var service = IOIteratorNext(iterator)
        while service != 0 {
            let current = service
            service = IOIteratorNext(iterator)
            defer { IOObjectRelease(current) }

            foundController = true
            if let properties = copyProperties(of: current) {
                if bestMediaName == nil {
                    bestMediaName = extractMediaName(from: properties)
                }
                let parsedStatus = parseSmartStatus(properties["SMARTStatus"] as? String)
                bestStatus = combineSmartStatus(bestStatus, parsedStatus)
                if bestPercentageUsed == nil,
                   let used = nonNegativeInt(
                       in: properties,
                       nested: properties["SMARTDeviceSpecificKeysMayVaryNotGuaranteed"] as? [String: Any],
                       keys: ["PERCENTAGE_USED", "PercentageUsed"]
                   ),
                   used <= 255 {
                    bestPercentageUsed = used
                }
            }

            var childIterator: io_iterator_t = 0
            let childResult = IORegistryEntryCreateIterator(
                current,
                kIOServicePlane,
                IOOptionBits(kIORegistryIterateRecursively),
                &childIterator
            )
            if childResult == KERN_SUCCESS {
                defer { IOObjectRelease(childIterator) }
                var child = IOIteratorNext(childIterator)
                while child != 0 {
                    let entry = child
                    child = IOIteratorNext(childIterator)
                    defer { IOObjectRelease(entry) }

                    if IOObjectConformsTo(entry, "IOBlockStorageDriver") != 0,
                       let stats = IORegistryEntryCreateCFProperty(
                           entry,
                           "Statistics" as CFString,
                           kCFAllocatorDefault,
                           0
                       )?.takeRetainedValue() as? [String: Any] {
                        if let read = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value {
                            totalRead = saturatingAdd(totalRead, read)
                            foundDriverStats = true
                        }
                        if let write = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value {
                            totalWrite = saturatingAdd(totalWrite, write)
                            foundDriverStats = true
                        }
                    } else if IOObjectConformsTo(entry, "IOBlockStorageDevice") != 0,
                              let properties = copyProperties(of: entry) {
                        if bestMediaName == nil {
                            bestMediaName = extractMediaName(from: properties)
                        }
                        let parsedStatus = parseSmartStatus(properties["SMARTStatus"] as? String)
                        bestStatus = combineSmartStatus(bestStatus, parsedStatus)
                    }
                }
            }
        }

        let driverBytes: (readBytes: Int64, writeBytes: Int64)? = foundDriverStats
            ? (clampedInt64(totalRead), clampedInt64(totalWrite))
            : nil

        return NVMeControllerProbeResult(
            foundController: foundController,
            status: bestStatus,
            mediaName: bestMediaName,
            percentageUsed: bestPercentageUsed,
            driverBytes: driverBytes
        )
    }

    private static func probeBlockStorageDriverBytes() -> (readBytes: Int64, writeBytes: Int64)? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOBlockStorageDriver"),
            &iterator
        ) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var found = false

        var service = IOIteratorNext(iterator)
        while service != 0 {
            let current = service
            service = IOIteratorNext(iterator)
            defer { IOObjectRelease(current) }

            if let stats = IORegistryEntryCreateCFProperty(
                current,
                "Statistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] {
                if let read = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value {
                    totalRead = saturatingAdd(totalRead, read)
                    found = true
                }
                if let write = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value {
                    totalWrite = saturatingAdd(totalWrite, write)
                    found = true
                }
            }
        }
        return found ? (clampedInt64(totalRead), clampedInt64(totalWrite)) : nil
    }

    private static func sampleDiskutilRootPlist(
        timeout: TimeInterval,
        executor: DiskutilExecutor
    ) async -> StorageLongevitySnapshot? {
        let executable = URL(fileURLWithPath: "/usr/sbin/diskutil")
        do {
            let result = try await executor(executable, ["info", "-plist", "/"], timeout)
            guard result.exitCode == 0,
                  !result.standardOutput.isEmpty,
                  result.standardOutput.utf8.count <= maximumDiskutilOutputBytes else {
                return nil
            }
            return parseDiskutilPlist(Data(result.standardOutput.utf8))
        } catch {
            return nil
        }
    }

    private static func copyProperties(of service: io_registry_entry_t) -> [String: Any]? {
        var unmanagedProperties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(
            service,
            &unmanagedProperties,
            kCFAllocatorDefault,
            0
        ) == KERN_SUCCESS else {
            return nil
        }
        return unmanagedProperties?.takeRetainedValue() as? [String: Any]
    }

    private static func extractMediaName(from properties: [String: Any]) -> String? {
        if let model = nonEmptyTrimmedString(properties["Model Number"]) {
            return model
        }
        if let product = nonEmptyTrimmedString(properties["Product Name"]) {
            return product
        }
        if let characteristics = properties["Device Characteristics"] as? [String: Any],
           let product = nonEmptyTrimmedString(characteristics["Product Name"]) {
            return product
        }
        return nil
    }

    private static func combineSmartStatus(
        _ lhs: NVMeSmartStatus,
        _ rhs: NVMeSmartStatus
    ) -> NVMeSmartStatus {
        if lhs == .failing || rhs == .failing { return .failing }
        if lhs != .unknown { return lhs }
        return rhs
    }

    private static func nvmeDataUnitsToBytes(low: Any?, high: Any?) -> Int64? {
        if let highValue = unsignedInt64(from: high), highValue != 0 {
            return nil
        }
        guard let lowValue = unsignedInt64(from: low) else { return nil }
        let (bytes, overflowed) = lowValue.multipliedReportingOverflow(by: nvmeDataUnitBytes)
        guard !overflowed, bytes <= UInt64(Int64.max) else { return nil }
        return Int64(bytes)
    }

    private static func noInternalBatterySnapshot(sourceDetail: String) -> BatteryLongevitySnapshot {
        BatteryLongevitySnapshot(
            availability: .noInternalBattery,
            cycleCount: nil,
            designCapacityMAh: nil,
            maxCapacityMAh: nil,
            healthPercent: nil,
            voltageMillivolts: nil,
            amperageMilliamps: nil,
            powerWatts: nil,
            isExternalConnected: nil,
            isCharging: nil,
            temperatureCelsius: nil,
            sourceDetail: sourceDetail
        )
    }

    private static func unreadableBatterySnapshot(sourceDetail: String) -> BatteryLongevitySnapshot {
        BatteryLongevitySnapshot(
            availability: .unreadable,
            cycleCount: nil,
            designCapacityMAh: nil,
            maxCapacityMAh: nil,
            healthPercent: nil,
            voltageMillivolts: nil,
            amperageMilliamps: nil,
            powerWatts: nil,
            isExternalConnected: nil,
            isCharging: nil,
            temperatureCelsius: nil,
            sourceDetail: sourceDetail
        )
    }

    private static func normalizedBatteryTemperature(_ rawValue: Double) -> Double? {
        guard rawValue.isFinite, abs(rawValue) > 0.001 else { return nil }
        let value = rawValue > 120 ? rawValue / 100.0 : rawValue
        guard (-20.0...100.0).contains(value) else { return nil }
        return value
    }

    private static func nonEmptyTrimmedString(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func boolValue(in dict: [String: Any], keys: [String]) -> Bool? {
        for key in keys {
            guard let raw = dict[key] else { continue }
            if let bool = raw as? Bool {
                return bool
            }
            if let number = raw as? NSNumber {
                return number.boolValue
            }
        }
        return nil
    }

    private static func signedInt(
        in dict: [String: Any],
        nested: [String: Any]?,
        keys: [String]
    ) -> Int? {
        for key in keys {
            if let value = signedIntValue(from: dict[key]) {
                return value
            }
            if let nested, let value = signedIntValue(from: nested[key]) {
                return value
            }
        }
        return nil
    }

    private static func nonNegativeInt(
        in dict: [String: Any],
        nested: [String: Any]?,
        keys: [String]
    ) -> Int? {
        guard let value = signedInt(in: dict, nested: nested, keys: keys), value >= 0 else {
            return nil
        }
        return value
    }

    private static func positiveInt(
        in dict: [String: Any],
        nested: [String: Any]?,
        keys: [String]
    ) -> Int? {
        guard let value = signedInt(in: dict, nested: nested, keys: keys), value > 0 else {
            return nil
        }
        return value
    }

    private static func doubleValue(
        in dict: [String: Any],
        nested: [String: Any]?,
        keys: [String]
    ) -> Double? {
        for key in keys {
            if let value = finiteDouble(from: dict[key]) {
                return value
            }
            if let nested, let value = finiteDouble(from: nested[key]) {
                return value
            }
        }
        return nil
    }

    private static func isBooleanObject(_ raw: Any) -> Bool {
        if let number = raw as? NSNumber {
            return CFGetTypeID(number) == CFBooleanGetTypeID()
        }
        return type(of: raw) == Bool.self
    }

    private static func signedIntValue(from raw: Any?) -> Int? {
        guard let raw, !isBooleanObject(raw) else { return nil }
        if let intValue = raw as? Int {
            return intValue
        }
        if let int64Value = raw as? Int64 {
            return Int(exactly: int64Value)
        }
        if let uint64Value = raw as? UInt64 {
            return Int(exactly: Int64(bitPattern: uint64Value))
        }
        if let number = raw as? NSNumber {
            return Int(exactly: number.int64Value)
        }
        return nil
    }

    private static func unsignedInt64(from raw: Any?) -> UInt64? {
        guard let raw, !isBooleanObject(raw) else { return nil }
        if let uint64 = raw as? UInt64 {
            return uint64
        }
        if let int64 = raw as? Int64 {
            return int64 >= 0 ? UInt64(int64) : nil
        }
        if let intValue = raw as? Int {
            return intValue >= 0 ? UInt64(intValue) : nil
        }
        if let number = raw as? NSNumber {
            let signed = number.int64Value
            return signed >= 0 ? UInt64(signed) : nil
        }
        return nil
    }

    private static func finiteDouble(from raw: Any?) -> Double? {
        guard let raw, !isBooleanObject(raw) else { return nil }
        if let double = raw as? Double {
            return double.isFinite ? double : nil
        }
        if let number = raw as? NSNumber {
            let value = number.doubleValue
            return value.isFinite ? value : nil
        }
        return nil
    }

    private static func saturatingAdd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let (sum, overflowed) = lhs.addingReportingOverflow(rhs)
        return overflowed ? UInt64.max : sum
    }

    private static func clampedInt64(_ value: UInt64) -> Int64 {
        value > UInt64(Int64.max) ? Int64.max : Int64(value)
    }
}

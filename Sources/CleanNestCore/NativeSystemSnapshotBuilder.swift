import Darwin
import Foundation

public struct HostHardwareSummary: Equatable, Sendable {
    public let chipModel: String
    public let hardwareModel: String
    public let osVersion: String
    public let physicalMemoryBytes: Int64
    public let logicalCPUCount: Int

    public init(
        chipModel: String,
        hardwareModel: String,
        osVersion: String,
        physicalMemoryBytes: Int64,
        logicalCPUCount: Int
    ) {
        self.chipModel = chipModel
        self.hardwareModel = hardwareModel
        self.osVersion = osVersion
        self.physicalMemoryBytes = physicalMemoryBytes
        self.logicalCPUCount = logicalCPUCount
    }

    public static let current: HostHardwareSummary = {
        let chip = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon / Mac"
        let model = sysctlString("hw.model") ?? "Mac"
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let osText = "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        return HostHardwareSummary(
            chipModel: chip,
            hardwareModel: model,
            osVersion: osText,
            physicalMemoryBytes: Int64(clamping: ProcessInfo.processInfo.physicalMemory),
            logicalCPUCount: ProcessInfo.processInfo.processorCount
        )
    }()

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let value = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

/// Maps native macOS probes to the system-status model without inventing values
/// that the platform did not provide.
public enum NativeSystemSnapshotBuilder {
    public static func makeSnapshot(
        monitor: NativeMonitorSample,
        memoryProbe: SystemMemoryProbeSnapshot?,
        batteryProbe: BatteryProbeResult?,
        processCount: Int?,
        host: String,
        logicalCPUCount: Int,
        uptimeSeconds: TimeInterval?
    ) -> SystemSnapshot {
        let memoryAvailableBytes: Int64?
        if let total = monitor.memoryTotalBytes, let used = monitor.memoryUsedBytes {
            memoryAvailableBytes = max(0, total - used)
        } else {
            memoryAvailableBytes = nil
        }

        let batteryLevel = monitor.batteryLevel
            ?? (batteryProbe?.availability == .present ? batteryProbe?.level : nil)
        let batteryStatus = monitor.batteryStatus
            ?? (batteryProbe?.availability == .present ? batteryProbe?.status : nil)
        let temperatureCelsius = monitor.temperatureCelsius ?? monitor.batteryTemperatureCelsius
        let temperatureSource = monitor.temperatureCelsius != nil
            ? monitor.temperatureSource
            : monitor.batteryTemperatureSource
        let pressureLevel = memoryProbe?.pressureLevel == .unknown || memoryProbe == nil
            ? monitor.memoryPressureLevel
            : memoryProbe?.pressureLevel ?? .unknown

        return SystemSnapshot(
            host: host,
            healthScore: nil,
            cpuUsage: monitor.cpuUsage,
            logicalCPUCount: logicalCPUCount > 0 ? logicalCPUCount : nil,
            memoryUsedBytes: monitor.memoryUsedBytes,
            memoryTotalBytes: monitor.memoryTotalBytes,
            memoryUsedPercent: monitor.memoryUsedPercent,
            memoryAvailableBytes: memoryAvailableBytes,
            memoryCachedBytes: memoryProbe?.cachedBytes,
            memoryCompressedBytes: memoryProbe?.compressedBytes,
            memorySwapUsedBytes: memoryProbe?.swapUsedBytes,
            memorySwapTotalBytes: memoryProbe?.swapTotalBytes,
            memoryPressureLevel: pressureLevel,
            processCount: processCount.flatMap { $0 >= 0 ? $0 : nil },
            diskUsedPercent: monitor.diskUsedPercent,
            diskFreeBytes: monitor.diskFreeBytes,
            batteryLevel: batteryLevel,
            batteryStatus: batteryStatus,
            temperatureCelsius: temperatureCelsius,
            temperatureSource: temperatureSource,
            uptime: uptimeSeconds.flatMap(formatUptime),
            sampledAt: monitor.sampledAt
        )
    }

    public static func formatUptime(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let totalMinutes = Int(seconds / 60)
        let days = totalMinutes / 1_440
        let hours = (totalMinutes % 1_440) / 60
        let minutes = totalMinutes % 60
        if days > 0 {
            return hours > 0 ? CoreText.format("%@ 天 %@ 小时", "\(days)", "\(hours)") : CoreText.format("%@ 天", "\(days)")
        }
        if hours > 0 {
            return minutes > 0 ? CoreText.format("%@ 小时 %@ 分钟", "\(hours)", "\(minutes)") : CoreText.format("%@ 小时", "\(hours)")
        }
        return CoreText.format("%@ 分钟", "\(minutes)")
    }
}

import Foundation

public enum CleanNestFormatting {
    private static let byteFormatterThreadKey = "com.zone.cleannest.byteCountFormatter"
    private static let memoryByteFormatterThreadKey = "com.zone.cleannest.memoryByteCountFormatter"

    public static func bytes(_ value: Int64) -> String {
        let dictionary = Thread.current.threadDictionary
        let formatter: ByteCountFormatter
        if let cached = dictionary[byteFormatterThreadKey] as? ByteCountFormatter {
            formatter = cached
        } else {
            let created = ByteCountFormatter()
            created.countStyle = .file
            created.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
            created.includesUnit = true
            created.isAdaptive = true
            dictionary[byteFormatterThreadKey] = created
            formatter = created
        }
        return formatter.string(fromByteCount: max(0, value))
    }

    /// Formats RAM and process memory using binary units (1 GiB = 1024^3 bytes),
    /// matching macOS Activity Monitor and About This Mac (e.g. 128 GB instead of 137.44 GB).
    public static func memoryBytes(_ value: Int64) -> String {
        let dictionary = Thread.current.threadDictionary
        let formatter: ByteCountFormatter
        if let cached = dictionary[memoryByteFormatterThreadKey] as? ByteCountFormatter {
            formatter = cached
        } else {
            let created = ByteCountFormatter()
            created.countStyle = .memory
            created.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
            created.includesUnit = true
            created.isAdaptive = true
            dictionary[memoryByteFormatterThreadKey] = created
            formatter = created
        }
        return formatter.string(fromByteCount: max(0, value))
    }

    public static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f%%", value)
    }

    public static func cpuPercent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let clamped = max(0, value)
        if clamped >= 100 {
            return String(format: "%.0f%%", clamped)
        }
        return String(format: "%.1f%%", clamped)
    }

    public static func age(from date: Date?, relativeTo now: Date = Date()) -> String {
        guard let date else { return "时间未知" }
        let interval = max(0, now.timeIntervalSince(date))
        let days = Int(interval / 86_400)
        if days == 0 { return "今天" }
        if days < 30 { return CoreText.format("%@ 天前", "\(days)") }
        if days < 365 { return CoreText.format("%@ 个月前", "\(days / 30)") }
        return CoreText.format("%@ 年前", "\(days / 365)")
    }

    /// Formats a past timestamp using locale-aware past-tense phrasing
    /// (e.g. "11小时前", "11 hours ago") instead of duration-only Text(.relative).
    public static func relativePastTime(
        from date: Date,
        relativeTo now: Date = Date(),
        locale: Locale = .current
    ) -> String {
        let elapsed = max(1, now.timeIntervalSince(date))
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .numeric
        return formatter.localizedString(fromTimeInterval: -elapsed)
    }

    /// Trims trailing Chinese/ASCII sentence terminators so composed
    /// accessibility strings never emit doubled punctuation ("。。" / "..").
    public static func strippingTrailingSentencePunctuation(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = value.last, last == "。" || last == "." || last == "；" || last == ";" {
            value.removeLast()
        }
        return value
    }
}

/// 单一版本来源：App、扫描服务、登录项、命令行工具、小组件扩展、温控助手与 MCP 的用户可见版本号。
/// 发版时同步更新此处与五份 Resources/*Info.plist。
public enum CleanNestVersion {
    public static let current = "0.21.0"
    public static let build = "87"
}

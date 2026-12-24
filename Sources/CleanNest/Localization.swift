import Foundation
import CleanNestCore

/// Localizes dynamic UI labels while preserving runtime data and unknown keys.
/// SwiftUI already localizes string literals; shared components receive String,
/// so they use this bridge to participate in the same String Catalog.
enum CNL10n {
    /// Optional localization bundle override used exclusively by deterministic multi-locale
    /// tests and offline verification captures (always `nil` in normal production runs).
    static var bundleOverride: Bundle? = nil

    static func string(_ key: String) -> String {
        (bundleOverride ?? Bundle.main).localizedString(forKey: key, value: key, table: nil)
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: string(key), locale: Locale.current, arguments: arguments)
    }

    static func render(_ message: ProLocalizedMessage) -> String {
        let localizedTemplate = string(message.key)
        return ProLocalizedMessage.interpolate(template: localizedTemplate, arguments: message.arguments)
    }

    static func metricsDiagnostic(_ value: String) -> String {
        let retentionPrefix = "每 60 秒本机采样；保留 "
        let retentionSuffix = " 天，不上传。"
        if value.hasPrefix(retentionPrefix), value.hasSuffix(retentionSuffix) {
            let rawDays = value.dropFirst(retentionPrefix.count).dropLast(retentionSuffix.count)
            if let days = Int(rawDays) {
                return format("每 60 秒本机采样；保留 %d 天，不上传。", days)
            }
        }

        let pointsPrefix = "每 60 秒本机采样；当前显示 "
        let pointsSuffix = " 个数据点。"
        if value.hasPrefix(pointsPrefix), value.hasSuffix(pointsSuffix) {
            let rawCount = value.dropFirst(pointsPrefix.count).dropLast(pointsSuffix.count)
            if let count = Int(rawCount) {
                return format("每 60 秒本机采样；当前显示 %d 个数据点。", count)
            }
        }

        return string(value)
    }

    static func age(_ value: String) -> String {
        for key in ["%@ 天前", "%@ 个月前", "%@ 年前"] {
            let suffix = String(key.dropFirst(2))
            if value.hasSuffix(suffix) {
                let count = String(value.dropLast(suffix.count))
                if Int(count) != nil { return format(key, count) }
            }
        }
        return string(value)
    }

    static func maintenanceText(_ value: String) -> String {
        let templates = [
            "无法读取 %@ 的进程状态。",
            "%@ 正在运行（PID %@）。",
            "%@ 正在运行。",
            "没有发现当前用户的 %@ 进程。",
            "其余相关服务正在运行，但缺少 %@；执行时将安全拉起缺失服务并重载关联组件。",
            "%@（PID %@）资源占用异常（%@）。",
            "检测到 %@ 个 Quick Look 辅助进程堆积。",
            "Quick Look 辅助进程运行正常（%@ 个，占用 %@）。",
            "当前物理内存约 %@。进程存在不等于界面一定响应；CleanNest 无法读取你的点击或窗口内容。",
            "旧进程已退出，%@ 已以新 PID 恢复；如果画面仍卡住，请按恢复说明处理。",
            "缺失的 %@ 已重新拉起并恢复运行。",
            "仅部分服务已换新（%@），%@ 仍保留旧进程 PID；若画面仍异常，请按恢复说明处理。",
            "附注：Spotlight 索引进程 mds_stores（PID %@）当前负载偏高（%@），可能同时影响文件预览或访达刷新。"
        ]
        for key in templates {
            guard let arguments = interpolationArguments(for: value, template: key) else { continue }
            if arguments.count == 1 { return format(key, arguments[0]) }
            if arguments.count == 2 { return format(key, arguments[0], arguments[1]) }
            if arguments.count == 3 { return format(key, arguments[0], arguments[1], arguments[2]) }
        }
        return string(value)
    }

    private static func interpolationArguments(for value: String, template: String) -> [String]? {
        let segments = template.components(separatedBy: "%@")
        guard segments.count > 1 else { return nil }
        var remainder = Substring(value)
        var arguments: [String] = []
        for (index, segment) in segments.enumerated() {
            if index == 0 {
                guard remainder.hasPrefix(segment) else { return nil }
                remainder = remainder.dropFirst(segment.count)
            } else if index == segments.count - 1 {
                guard remainder.hasSuffix(segment) else { return nil }
                let end = remainder.index(remainder.endIndex, offsetBy: -segment.count)
                arguments.append(String(remainder[..<end]))
                remainder = remainder[end...]
            } else {
                guard let range = remainder.range(of: segment) else { return nil }
                arguments.append(String(remainder[..<range.lowerBound]))
                remainder = remainder[range.upperBound...]
            }
        }
        return arguments
    }

    static func batteryStatus(_ value: String) -> String {
        value.split(separator: "·").map { rawPart in
            let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if part.hasPrefix("最大容量 "), part.hasSuffix("%"),
               let capacity = Int(part.dropFirst("最大容量 ".count).dropLast()) {
                return format("最大容量 %d%%", capacity)
            }
            if part.hasSuffix(" 次循环"),
               let cycles = Int(part.dropLast(" 次循环".count)) {
                return format("%d 次循环", cycles)
            }
            if part.hasPrefix("预计剩余 ") {
                return format("预计剩余 %@", String(part.dropFirst("预计剩余 ".count)))
            }
            return string(part)
        }.joined(separator: " · ")
    }

    static func memoryAnalysisText(_ value: String) -> String {
        let compressedPrefix = "压缩内存约 "
        let compressedSuffix = "：这是系统压缩暂时不用的数据，不是可以删除的文件缓存。"
        if value.hasPrefix(compressedPrefix), value.hasSuffix(compressedSuffix) {
            let amount = value.dropFirst(compressedPrefix.count).dropLast(compressedSuffix.count)
            return format("压缩内存约 %@：这是系统压缩暂时不用的数据，不是可以删除的文件缓存。", String(amount))
        }

        let swapPrefix = "交换空间已使用 "
        let swapSuffix = "；单次看到已有占用不代表此刻仍在频繁交换，应结合压力状态和持续卡顿判断。"
        if value.hasPrefix(swapPrefix), value.hasSuffix(swapSuffix) {
            let amount = value.dropFirst(swapPrefix.count).dropLast(swapSuffix.count)
            return format("交换空间已使用 %@；单次看到已有占用不代表此刻仍在频繁交换，应结合压力状态和持续卡顿判断。", String(amount))
        }

        let topPrefix = "本次单个内存足迹最高的是 "
        let topSeparator = "，约 "
        let topSuffix = "；可刷新后观察是否持续增长。"
        if value.hasPrefix(topPrefix), value.hasSuffix(topSuffix) {
            let body = value.dropFirst(topPrefix.count).dropLast(topSuffix.count)
            if let separatorRange = body.range(of: topSeparator) {
                let name = String(body[..<separatorRange.lowerBound])
                let amount = String(body[separatorRange.upperBound...])
                return format("本次单个内存足迹最高的是 %@，约 %@；可刷新后观察是否持续增长。", name, amount)
            }
        }

        return string(value)
    }

    static func processPurpose(_ value: String) -> String {
        let helperSuffix = "”的辅助进程；未读取命令行参数，无法确认更具体的职责。"
        if value.hasPrefix("“"), value.hasSuffix(helperSuffix) {
            let name = value.dropFirst().dropLast(helperSuffix.count)
            return format("“%@”的辅助进程；未读取命令行参数，无法确认更具体的职责。", String(name))
        }

        let appSuffix = "”的应用进程。"
        if value.hasPrefix("“"), value.hasSuffix(appSuffix) {
            let name = value.dropFirst().dropLast(appSuffix.count)
            return format("“%@”的应用进程。", String(name))
        }

        return string(value)
    }
}

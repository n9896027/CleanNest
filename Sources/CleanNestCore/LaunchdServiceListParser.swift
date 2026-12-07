import Foundation

/// Last exit status reported by `launchctl list` or `launchctl print`.
public enum LaunchdLastExit: Codable, Hashable, Sendable {
    /// Reported as `"-"` or unparseable; never coerced to `0`.
    case unknown
    /// Non-negative exit status code (`>= 0`).
    case exited(code: Int32)
    /// Terminated by a signal (negative integer in `launchctl list`, stored as positive signal number).
    case signaled(signal: Int32)
}

/// Parsed service row from `launchctl list` or `launchctl print gui/<uid>`.
public struct LaunchdServiceRow: Codable, Hashable, Sendable {
    public let label: String
    /// Process ID when running (`> 0`); `"-"` and `"0"` both map to `nil`.
    public let processID: Int32?
    public let lastExit: LaunchdLastExit

    public init(label: String, processID: Int32?, lastExit: LaunchdLastExit) {
        self.label = label
        self.processID = processID
        self.lastExit = lastExit
    }
}

/// Shared pure parser for both `launchctl list` tabular output and
/// `launchctl print gui/<uid>` (`services = { ... }`) output.
public enum LaunchdServiceListParser {
    /// Parses `launchctl list` or `launchctl print gui/<uid>` output into
    /// deduplicated rows filtered by `LocalModelSupervisorControlPolicy.isSafeLabel`.
    public static func parse(_ output: String) -> [LaunchdServiceRow] {
        var rows: [LaunchdServiceRow] = []
        var seenLabels = Set<String>()

        let hasServicesSection = output.contains("services = {")
        var inServicesSection = !hasServicesSection

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if hasServicesSection {
                if trimmed == "services = {" {
                    inServicesSection = true
                    continue
                }
                if inServicesSection && trimmed == "}" {
                    inServicesSection = false
                    continue
                }
                guard inServicesSection else { continue }
            }

            let fields = trimmed.split(omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard fields.count == 3,
                  fields[0] == "-" || Int32(fields[0]) != nil else {
                continue
            }

            let label = String(fields[2])
            guard label != "Label",
                  LocalModelSupervisorControlPolicy.isSafeLabel(label),
                  seenLabels.insert(label).inserted else {
                continue
            }

            let pid = Int32(fields[0]).flatMap { $0 > 0 ? $0 : nil }
            let lastExit = parseLastExit(fields[1])

            rows.append(
                LaunchdServiceRow(
                    label: label,
                    processID: pid,
                    lastExit: lastExit
                )
            )
        }

        return rows
    }

    private static func parseLastExit(_ token: Substring) -> LaunchdLastExit {
        if token == "-" {
            return .unknown
        }
        guard let value = Int32(token) else {
            return .unknown
        }
        if value >= 0 {
            return .exited(code: value)
        }
        // Guard against Int32.min negation overflow.
        if value == Int32.min {
            return .unknown
        }
        return .signaled(signal: -value)
    }
}

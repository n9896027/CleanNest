import Darwin
import Foundation

// MARK: - Public DTOs

public enum AutomationPrecheckState: String, Codable, Hashable, Sendable {
    case gated
    case missingPrecheck
    case notApplicable
    case uncertain
}

public enum AutomationPrecheckReason: String, Codable, Hashable, Sendable {
    case unrecognizedSchedule
}

public struct AutomationPrecheckFinding: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let minimumIntervalSeconds: Int?
    public let state: AutomationPrecheckState
    public let reasons: [AutomationPrecheckReason]

    public init(
        id: String,
        displayName: String,
        minimumIntervalSeconds: Int?,
        state: AutomationPrecheckState,
        reasons: [AutomationPrecheckReason] = []
    ) {
        self.id = id
        self.displayName = displayName
        self.minimumIntervalSeconds = minimumIntervalSeconds
        self.state = state
        self.reasons = reasons
    }
}

public enum AutomationInventoryAvailability: String, Codable, Hashable, Sendable {
    case available
    case orcaNotInstalled
    case untrustedExecutable
    case commandFailed
    case malformedOutput
}

public struct AutomationPrecheckReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let availability: AutomationInventoryAvailability
    public let findings: [AutomationPrecheckFinding]

    public var missingPrecheckCount: Int {
        findings.filter { $0.state == .missingPrecheck }.count
    }

    public init(
        capturedAt: Date = Date(),
        availability: AutomationInventoryAvailability,
        findings: [AutomationPrecheckFinding]
    ) {
        self.capturedAt = capturedAt
        self.availability = availability
        self.findings = findings
    }
}

// MARK: - Precheck Template Generator (Pure Text, Zero Disk I/O)

public enum AutomationPrecheckTemplate {
    private static let shellTemplate = """
#!/bin/sh
# 零 Token 状态指纹门禁：状态没变就跳过本次唤醒。
# 用法：把 PROBE 换成能代表“有没有新活”的只读命令，再把本脚本路径填进 --precheck。
set -eu
STATE_DIR="$HOME/.orca/ade-precheck-state"
STATE_FILE="$STATE_DIR/__STATE_KEY__.sha256"
mkdir -p "$STATE_DIR"

probe() {
  # 示例：gh pr list --json number,updatedAt
  PROBE
}

# 探针失败时放行，宁可多跑一次，也不让自动化静默失效
if ! raw="$(probe 2>/dev/null)"; then
  echo "precheck: probe failed, running anyway" >&2
  exit 0
fi

# 去掉相对时间与时间戳漂移，避免“3 分钟前”这类文本让指纹每次都变
normalized="$(printf '%s' "$raw" \\
  | sed -E 's/[0-9]+ (second|minute|hour|day|week|month|year)s? ago/<rel>/g' \\
  | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+(Z|[+-][0-9:]+)?/<ts>/g')"
current="$(printf '%s' "$normalized" | /usr/bin/shasum -a 256 | cut -d' ' -f1)"
previous="$(cat "$STATE_FILE" 2>/dev/null || true)"

if [ "$current" = "$previous" ]; then
  exit 1          # 状态未变：跳过
fi
printf '%s\\n' "$current" > "$STATE_FILE.tmp" && mv "$STATE_FILE.tmp" "$STATE_FILE"
exit 0            # 状态有变或首次运行：继续
"""

    /// Pure function returning shell script text for a state-fingerprint precheck gate.
    /// Never persists anything to disk and never executes external commands.
    public static func fingerprintGate(stateKey: String) -> String {
        let sanitized = sanitizeStateKey(stateKey)
        return shellTemplate.replacingOccurrences(of: "__STATE_KEY__", with: sanitized)
    }

    internal static func sanitizeStateKey(_ raw: String) -> String {
        var filtered = String()
        filtered.reserveCapacity(min(raw.count, 80))
        for scalar in raw.unicodeScalars {
            let v = scalar.value
            let isASCIIAlphaNum =
                (v >= 0x30 && v <= 0x39)
                || (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
            if isASCIIAlphaNum || v == 0x5F || v == 0x2D {
                filtered.unicodeScalars.append(scalar)
                if filtered.count >= 80 {
                    break
                }
            }
        }
        return filtered.isEmpty ? "default" : filtered
    }
}

// MARK: - Advisor

/// Strictly read-only advisor for detecting hourly-or-faster Orca automations
/// that lack a `--precheck` gate.
public struct AutomationPrecheckAdvisor: Sendable {
    public static let orcaExecutablePath = "/Applications/Orca.app/Contents/Resources/bin/orca"
    public static let orcaArguments: [String] = ["automations", "list", "--json"]
    public static let defaultTimeout: TimeInterval = 3.0
    public static let maximumStdoutBytes: Int = 1_048_576
    public static let highFrequencyThresholdSeconds: Int = 3_600

    public enum RawInventoryResult: Equatable, Sendable {
        case data(Data)
        case unavailable(AutomationInventoryAvailability)
    }

    public typealias InventoryProvider = @Sendable () async -> RawInventoryResult

    private let inventoryProvider: InventoryProvider
    private let now: @Sendable () -> Date

    /// Public initializer never accepts an external executable path.
    /// Default provider runs the hardcoded `orcaExecutablePath` with fixed arguments,
    /// trust checks, 3-second timeout, and 1 MiB stdout cap.
    public init(
        inventoryProvider: InventoryProvider? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.inventoryProvider = inventoryProvider ?? {
            await Self.fetchInventoryFromFixedExecutable(
                executablePath: Self.orcaExecutablePath,
                arguments: Self.orcaArguments,
                timeout: Self.defaultTimeout,
                maximumStdoutBytes: Self.maximumStdoutBytes
            )
        }
        self.now = now
    }

    public func audit() async -> AutomationPrecheckReport {
        if Task.isCancelled {
            return AutomationPrecheckReport(
                capturedAt: now(),
                availability: .commandFailed,
                findings: []
            )
        }

        let rawResult = await inventoryProvider()
        switch rawResult {
        case .unavailable(let reason):
            return AutomationPrecheckReport(
                capturedAt: now(),
                availability: reason,
                findings: []
            )

        case .data(let data):
            guard data.count <= Self.maximumStdoutBytes else {
                return AutomationPrecheckReport(
                    capturedAt: now(),
                    availability: .malformedOutput,
                    findings: []
                )
            }
            guard let wires = Self.decodeAutomations(from: data) else {
                return AutomationPrecheckReport(
                    capturedAt: now(),
                    availability: .malformedOutput,
                    findings: []
                )
            }

            let findings = wires
                .map(Self.evaluateAutomation)
                .sorted { $0.id < $1.id }

            return AutomationPrecheckReport(
                capturedAt: now(),
                availability: .available,
                findings: findings
            )
        }
    }

    // MARK: - Executable Trust & Bounded Subprocess

    /// Verifies that `path` is a non-symlink regular file owned by current/effective user or root,
    /// not group/world writable (`0o022`), and executable (`X_OK`).
    /// Returns `nil` when trusted, or the failure `AutomationInventoryAvailability` otherwise.
    internal static func checkExecutableTrust(
        atPath path: String,
        currentUID: uid_t = Darwin.getuid(),
        effectiveUID: uid_t = Darwin.geteuid()
    ) -> AutomationInventoryAvailability? {
        var st = stat()
        let lstatResult = path.withCString { Darwin.lstat($0, &st) }
        if lstatResult != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .orcaNotInstalled
            }
            return .untrustedExecutable
        }

        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return .untrustedExecutable
        }

        let ownerAllowed = (st.st_uid == currentUID)
            || (st.st_uid == effectiveUID)
            || (st.st_uid == 0)
        guard ownerAllowed else {
            return .untrustedExecutable
        }

        guard (st.st_mode & 0o022) == 0 else {
            return .untrustedExecutable
        }

        guard path.withCString({ Darwin.access($0, X_OK) }) == 0 else {
            return .untrustedExecutable
        }

        return nil
    }

    internal static func fetchInventoryFromFixedExecutable(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumStdoutBytes: Int
    ) async -> RawInventoryResult {
        if let trustFailure = checkExecutableTrust(atPath: executablePath) {
            return .unavailable(trustFailure)
        }

        let outcome = await LaunchAgentDeepAuditor.runBoundedSubprocess(
            executablePath: executablePath,
            arguments: arguments,
            timeout: timeout,
            maximumStdoutBytes: maximumStdoutBytes
        )

        switch outcome {
        case .succeeded(let data):
            if data.count > maximumStdoutBytes {
                return .unavailable(.malformedOutput)
            }
            return .data(data)

        case .exceededOutputLimit:
            return .unavailable(.malformedOutput)

        case .nonZeroExit, .signaled, .timedOut, .cancelled, .unavailable, .readError:
            return .unavailable(.commandFailed)
        }
    }

    // MARK: - Wire Decoding (Zero `prompt` Key, Zero Command Text Retention)

    private struct AnyDecodableDiscard: Decodable {
        init(from decoder: Decoder) throws {
            if var unkeyed = try? decoder.unkeyedContainer() {
                while !unkeyed.isAtEnd {
                    _ = try unkeyed.decode(AnyDecodableDiscard.self)
                }
            } else if let keyed = try? decoder.container(keyedBy: DynamicCodingKey.self) {
                for key in keyed.allKeys {
                    _ = try keyed.decode(AnyDecodableDiscard.self, forKey: key)
                }
            } else if let single = try? decoder.singleValueContainer() {
                if single.decodeNil() {
                    return
                }
                if (try? single.decode(Bool.self)) != nil { return }
                if (try? single.decode(Int64.self)) != nil { return }
                if (try? single.decode(Double.self)) != nil { return }
                if (try? single.decode(String.self)) != nil { return }
            }
        }
    }

    private struct DynamicCodingKey: CodingKey {
        var stringValue: String
        var intValue: Int?

        init?(stringValue: String) {
            self.stringValue = stringValue
            self.intValue = nil
        }

        init?(intValue: Int) {
            self.stringValue = "\(intValue)"
            self.intValue = intValue
        }
    }

    /// Decodes presence only; never stores command or trigger text.
    private struct PresenceOnly: Decodable {
        let isPresent: Bool

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer() {
                if single.decodeNil() {
                    self.isPresent = false
                    return
                }
                if let boolValue = try? single.decode(Bool.self) {
                    self.isPresent = boolValue
                    return
                }
                if let stringValue = try? single.decode(String.self) {
                    self.isPresent = !stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    return
                }
                if (try? single.decode(Int64.self)) != nil || (try? single.decode(Double.self)) != nil {
                    self.isPresent = true
                    return
                }
            }

            if var unkeyed = try? decoder.unkeyedContainer() {
                var count = 0
                while !unkeyed.isAtEnd {
                    _ = try unkeyed.decode(AnyDecodableDiscard.self)
                    count += 1
                }
                self.isPresent = count > 0
                return
            }

            if let keyed = try? decoder.container(keyedBy: DynamicCodingKey.self) {
                if let commandKey = DynamicCodingKey(stringValue: "command"),
                   keyed.contains(commandKey) {
                    if let commandText = try? keyed.decodeIfPresent(String.self, forKey: commandKey) {
                        self.isPresent = !commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    } else {
                        self.isPresent = false
                    }
                    return
                }
                self.isPresent = !keyed.allKeys.isEmpty
                return
            }

            self.isPresent = false
        }
    }

    private struct OrcaAutomationWire: Decodable {
        let id: String
        let name: String?
        let enabled: Bool?
        let rrule: String?
        let precheck: PresenceOnly?
        let once: PresenceOnly?
        let on: PresenceOnly?

        // `prompt` is intentionally excluded from `CodingKeys` and never decoded into any DTO.
        private enum CodingKeys: String, CodingKey {
            case id
            case name
            case enabled
            case rrule
            case precheck
            case once
            case on
        }
    }

    private struct TopLevelAutomationsEnvelope: Decodable {
        let automations: [OrcaAutomationWire]
    }

    private struct ResultWrappedAutomationsEnvelope: Decodable {
        struct ResultBody: Decodable {
            let automations: [OrcaAutomationWire]
        }
        let result: ResultBody
    }

    private static func decodeAutomations(from data: Data) -> [OrcaAutomationWire]? {
        let decoder = JSONDecoder()
        if let direct = try? decoder.decode([OrcaAutomationWire].self, from: data) {
            return direct
        }
        if let wrapped = try? decoder.decode(ResultWrappedAutomationsEnvelope.self, from: data) {
            return wrapped.result.automations
        }
        if let envelope = try? decoder.decode(TopLevelAutomationsEnvelope.self, from: data) {
            return envelope.automations
        }
        return nil
    }

    // MARK: - Evaluation & Schedule Parsing

    private static func evaluateAutomation(_ wire: OrcaAutomationWire) -> AutomationPrecheckFinding {
        let cleanedID = sanitizeDisplayName(wire.id, maximumLength: 120)
        let rawName = wire.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenName = (rawName?.isEmpty == false ? rawName! : cleanedID)
        let displayName = sanitizeDisplayName(chosenName, maximumLength: 120)

        let hasEventTrigger = wire.on?.isPresent == true
        let hasOnceTrigger = wire.once?.isPresent == true
        if hasEventTrigger || hasOnceTrigger {
            return AutomationPrecheckFinding(
                id: cleanedID,
                displayName: displayName,
                minimumIntervalSeconds: nil,
                state: .notApplicable,
                reasons: []
            )
        }

        guard let rrule = wire.rrule,
              let minInterval = minimumIntervalSeconds(forSchedule: rrule) else {
            return AutomationPrecheckFinding(
                id: cleanedID,
                displayName: displayName,
                minimumIntervalSeconds: nil,
                state: .uncertain,
                reasons: [.unrecognizedSchedule]
            )
        }

        let isEnabled = (wire.enabled == true)
        if isEnabled && minInterval <= highFrequencyThresholdSeconds {
            let hasPrecheck = wire.precheck?.isPresent == true
            return AutomationPrecheckFinding(
                id: cleanedID,
                displayName: displayName,
                minimumIntervalSeconds: minInterval,
                state: hasPrecheck ? .gated : .missingPrecheck,
                reasons: []
            )
        }

        return AutomationPrecheckFinding(
            id: cleanedID,
            displayName: displayName,
            minimumIntervalSeconds: minInterval,
            state: .notApplicable,
            reasons: []
        )
    }

    /// Parses either an RFC 5545 `RRULE` string or a standard 5-field Cron expression (`<min> <hour> * * <dow>`).
    internal static func minimumIntervalSeconds(forSchedule raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let upper = trimmed.uppercased()
        if upper.hasPrefix("RRULE:") || upper.contains("FREQ=") {
            return parseRRuleMinimumIntervalSeconds(upper)
        }

        return parseFiveFieldCronMinimumIntervalSeconds(trimmed)
    }

    private static func parseRRuleMinimumIntervalSeconds(_ upper: String) -> Int? {
        let body = upper.hasPrefix("RRULE:") ? String(upper.dropFirst(6)) : upper
        let parts = body.split(separator: ";", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }

        var params: [String: String] = [:]
        for part in parts {
            let piece = part.trimmingCharacters(in: .whitespaces)
            if piece.isEmpty {
                continue
            }
            guard let eqIdx = piece.firstIndex(of: "=") else {
                return nil
            }
            let key = String(piece[..<eqIdx]).trimmingCharacters(in: .whitespaces)
            let value = String(piece[piece.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !value.isEmpty, params[key] == nil else {
                return nil
            }
            params[key] = value
        }

        guard let freq = params["FREQ"] else {
            return nil
        }

        let interval: Int
        if let rawInterval = params["INTERVAL"] {
            guard let parsed = Int(rawInterval), parsed >= 1 else {
                return nil
            }
            interval = parsed
        } else {
            interval = 1
        }

        var byMinutes: [Int]?
        if let rawByMinute = params["BYMINUTE"] {
            guard let parsed = parseIntegerList(rawByMinute, range: 0...59) else {
                return nil
            }
            byMinutes = parsed
        }

        var byHours: [Int]?
        if let rawByHour = params["BYHOUR"] {
            guard let parsed = parseIntegerList(rawByHour, range: 0...23) else {
                return nil
            }
            byHours = parsed
        }

        var byDays: [Int]?
        if let rawByDay = params["BYDAY"] {
            guard let parsed = parseRRuleByDay(rawByDay) else {
                return nil
            }
            byDays = parsed
        }

        switch freq {
        case "SECONDLY":
            return interval

        case "MINUTELY":
            if let hours = byHours {
                let mins = byMinutes ?? Array(0...59)
                let dayMinutes = cartesianDayMinutes(hours: hours, minutes: mins)
                guard !dayMinutes.isEmpty else { return nil }
                if interval == 1 {
                    return minCyclicGap(sortedValues: dayMinutes, period: 1_440) * 60
                }
                return max(interval * 60, minCyclicGap(sortedValues: dayMinutes, period: 1_440) * 60)
            }
            if let mins = byMinutes, interval == 1 {
                return minCyclicGap(sortedValues: mins, period: 60) * 60
            }
            return interval * 60

        case "HOURLY":
            if let mins = byMinutes, !mins.isEmpty {
                if interval == 1 {
                    return minCyclicGap(sortedValues: mins, period: 60) * 60
                }
                return minSpanGap(sortedValues: mins, cycleLength: interval * 60) * 60
            }
            return interval * 3_600

        case "DAILY":
            let dayMinutes = buildDayMinutes(byHours: byHours, byMinutes: byMinutes)
            if interval == 1 {
                return minCyclicGap(sortedValues: dayMinutes, period: 1_440) * 60
            }
            return minSpanGap(sortedValues: dayMinutes, cycleLength: interval * 1_440) * 60

        case "WEEKLY":
            let days = byDays ?? [0]
            let dayMinutes = buildDayMinutes(byHours: byHours, byMinutes: byMinutes)
            var weekMinutes: [Int] = []
            weekMinutes.reserveCapacity(days.count * dayMinutes.count)
            for d in days {
                for m in dayMinutes {
                    weekMinutes.append(d * 1_440 + m)
                }
            }
            weekMinutes.sort()
            guard !weekMinutes.isEmpty else { return nil }
            if interval == 1 {
                return minCyclicGap(sortedValues: weekMinutes, period: 10_080) * 60
            }
            return minSpanGap(sortedValues: weekMinutes, cycleLength: interval * 10_080) * 60

        default:
            return nil
        }
    }

    private static func buildDayMinutes(byHours: [Int]?, byMinutes: [Int]?) -> [Int] {
        switch (byHours, byMinutes) {
        case (let hours?, let mins?):
            return cartesianDayMinutes(hours: hours, minutes: mins)
        case (let hours?, nil):
            return hours.map { $0 * 60 }
        case (nil, let mins?):
            return mins
        case (nil, nil):
            return [0]
        }
    }

    private static func cartesianDayMinutes(hours: [Int], minutes: [Int]) -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(hours.count * minutes.count)
        for h in hours {
            for m in minutes {
                result.append(h * 60 + m)
            }
        }
        result.sort()
        return result
    }

    private static func parseIntegerList(_ raw: String, range: ClosedRange<Int>) -> [Int]? {
        let tokens = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard !tokens.isEmpty else { return nil }
        var values = Set<Int>()
        for token in tokens {
            guard let num = Int(token.trimmingCharacters(in: .whitespaces)),
                  range.contains(num) else {
                return nil
            }
            values.insert(num)
        }
        return values.sorted()
    }

    private static func parseRRuleByDay(_ raw: String) -> [Int]? {
        let dayMap: [String: Int] = [
            "SU": 0, "MO": 1, "TU": 2, "WE": 3, "TH": 4, "FR": 5, "SA": 6
        ]
        let tokens = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard !tokens.isEmpty else { return nil }
        var days = Set<Int>()
        for token in tokens {
            let s = token.trimmingCharacters(in: .whitespaces)
            guard s.count >= 2 else { return nil }
            let suffix = String(s.suffix(2))
            guard let dayIndex = dayMap[suffix] else { return nil }
            let prefix = String(s.dropLast(2))
            if !prefix.isEmpty, Int(prefix) == nil {
                return nil
            }
            days.insert(dayIndex)
        }
        return days.sorted()
    }

    private static func parseFiveFieldCronMinimumIntervalSeconds(_ raw: String) -> Int? {
        let fields = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard fields.count == 5 else {
            return nil
        }

        // Only handle standard `<min> <hour> * * <dow>` deterministically.
        guard fields[2] == "*", fields[3] == "*" else {
            return nil
        }

        guard let minutes = parseCronField(fields[0], range: 0...59, nameMap: [:]),
              let hours = parseCronField(fields[1], range: 0...23, nameMap: [:]),
              let rawDow = parseCronField(
                fields[4],
                range: 0...7,
                nameMap: [
                    "SUN": 0, "MON": 1, "TUE": 2, "WED": 3, "THU": 4, "FRI": 5, "SAT": 6
                ]
              ) else {
            return nil
        }

        let dows = Set(rawDow.map { $0 == 7 ? 0 : $0 }).sorted()
        guard !minutes.isEmpty, !hours.isEmpty, !dows.isEmpty else {
            return nil
        }

        let dayMinutes = cartesianDayMinutes(hours: hours, minutes: minutes)
        if dows.count == 7 {
            return minCyclicGap(sortedValues: dayMinutes, period: 1_440) * 60
        }

        var weekMinutes: [Int] = []
        weekMinutes.reserveCapacity(dows.count * dayMinutes.count)
        for d in dows {
            for m in dayMinutes {
                weekMinutes.append(d * 1_440 + m)
            }
        }
        weekMinutes.sort()
        return minCyclicGap(sortedValues: weekMinutes, period: 10_080) * 60
    }

    private static func parseCronField(
        _ field: String,
        range: ClosedRange<Int>,
        nameMap: [String: Int]
    ) -> [Int]? {
        let segments = field.split(separator: ",", omittingEmptySubsequences: false)
        guard !segments.isEmpty else { return nil }

        var values = Set<Int>()
        for rawSeg in segments {
            let seg = rawSeg.trimmingCharacters(in: .whitespaces).uppercased()
            guard !seg.isEmpty else { return nil }

            let stepParts = seg.split(separator: "/", omittingEmptySubsequences: false)
            guard stepParts.count == 1 || stepParts.count == 2 else { return nil }

            let step: Int
            if stepParts.count == 2 {
                guard let parsedStep = Int(stepParts[1]), parsedStep >= 1 else {
                    return nil
                }
                step = parsedStep
            } else {
                step = 1
            }

            let base = String(stepParts[0])
            if base == "*" {
                var v = range.lowerBound
                while v <= range.upperBound {
                    values.insert(v)
                    v += step
                }
            } else if base.contains("-") {
                let bounds = base.split(separator: "-", omittingEmptySubsequences: false)
                guard bounds.count == 2,
                      let start = parseCronAtom(String(bounds[0]), range: range, nameMap: nameMap),
                      let end = parseCronAtom(String(bounds[1]), range: range, nameMap: nameMap),
                      start <= end else {
                    return nil
                }
                var v = start
                while v <= end {
                    values.insert(v)
                    v += step
                }
            } else {
                guard let single = parseCronAtom(base, range: range, nameMap: nameMap) else {
                    return nil
                }
                if stepParts.count == 2 {
                    var v = single
                    while v <= range.upperBound {
                        values.insert(v)
                        v += step
                    }
                } else {
                    values.insert(single)
                }
            }
        }

        return values.sorted()
    }

    private static func parseCronAtom(
        _ token: String,
        range: ClosedRange<Int>,
        nameMap: [String: Int]
    ) -> Int? {
        if let mapped = nameMap[token], range.contains(mapped) {
            return mapped
        }
        if let num = Int(token), range.contains(num) {
            return num
        }
        return nil
    }

    private static func minCyclicGap(sortedValues: [Int], period: Int) -> Int {
        guard !sortedValues.isEmpty else { return period }
        if sortedValues.count == 1 {
            return period
        }
        var best = period - sortedValues[sortedValues.count - 1] + sortedValues[0]
        for i in 1..<sortedValues.count {
            let diff = sortedValues[i] - sortedValues[i - 1]
            if diff > 0 && diff < best {
                best = diff
            }
        }
        return best
    }

    private static func minSpanGap(sortedValues: [Int], cycleLength: Int) -> Int {
        guard !sortedValues.isEmpty else { return cycleLength }
        if sortedValues.count == 1 {
            return cycleLength
        }
        var best = cycleLength - sortedValues[sortedValues.count - 1] + sortedValues[0]
        for i in 1..<sortedValues.count {
            let diff = sortedValues[i] - sortedValues[i - 1]
            if diff > 0 && diff < best {
                best = diff
            }
        }
        return best
    }

    private static func sanitizeDisplayName(_ raw: String, maximumLength: Int) -> String {
        var cleaned = String()
        cleaned.reserveCapacity(min(raw.count, maximumLength))
        for scalar in raw.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                continue
            }
            if CharacterSet.controlCharacters.contains(scalar) {
                continue
            }
            cleaned.unicodeScalars.append(scalar)
        }
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= maximumLength {
            return trimmed
        }
        return String(trimmed.prefix(maximumLength))
    }
}

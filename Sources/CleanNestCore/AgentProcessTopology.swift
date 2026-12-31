import CryptoKit
import Darwin
import Foundation

// MARK: - Command Argument Redaction (Zero-Leak Boundary)

/// Pure redaction utility that strips environment values, secret flag values,
/// URL credentials, bearer/header secrets, high-confidence token prefixes, and
/// current-user home directory absolute paths before any process metadata enters
/// structs, logs, UI, CLI, or MCP JSON payloads.
public enum CommandArgumentRedactor {
    public static let redactedPlaceholder = "<redacted>"

    private static let secretKeyMarkers: [String] = [
        "key",
        "token",
        "secret",
        "password",
        "passwd",
        "pwd",
        "bearer",
        "auth",
        "credential",
        "cred",
        "cookie",
        "session",
        "private",
        "jwt",
        "oauth",
        "signing",
        "pat"
    ]

    private static let harmlessEnvKeys: Set<String> = [
        "NODE_ENV",
        "DEBUG",
        "PORT",
        "HOST",
        "TZ",
        "LANG",
        "LC_ALL",
        "CI",
        "NO_COLOR",
        "FORCE_COLOR",
        "UV_NO_SYNC",
        "PYTHONUNBUFFERED",
        "PYTHONDONTWRITEBYTECODE",
        "TERM"
    ]

    private static let urlCredentialRegex = try! NSRegularExpression(
        pattern: #"(://)([^\s/?#]+)@"#,
        options: []
    )

    private static let querySecretRegex = try! NSRegularExpression(
        pattern: #"([?&][A-Za-z0-9_.-]*(?:key|token|secret|password|passwd|pwd|bearer|auth|credential|cookie|session|jwt|oauth|pat)[A-Za-z0-9_.-]*=)([^&#\s]*)"#,
        options: [.caseInsensitive]
    )

    private static let bearerRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(bearer)\s+([^\s,;\"']+)"#,
        options: []
    )

    private static let basicAuthRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(basic)\s+([A-Za-z0-9+/=]{8,})"#,
        options: []
    )

    private static let jsonSecretRegex = try! NSRegularExpression(
        pattern: #"(\"[^\"]*(?:key|token|secret|password|passwd|pwd|bearer|auth|credential|cookie|session|private|jwt|oauth|pat)[^\"]*\"\s*:\s*\")([^\"]*)(\")"#,
        options: [.caseInsensitive]
    )

    private static let knownSecretTokenRegex = try! NSRegularExpression(
        pattern: #"\b(?:sk-(?:proj-|ant-api\d+-|ant-|live-|test-)?[A-Za-z0-9_-]{12,}|gh[pousr]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{16,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b"#,
        options: []
    )

    /// Redacts an entire argument array, handling both `--flag=value` and
    /// two-token `--flag value` secret pairs.
    public static func redact(
        arguments: [String],
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> [String] {
        var result: [String] = []
        result.reserveCapacity(arguments.count)
        var redactNextValue = false

        for rawArg in arguments {
            let cleaned = stripControlCharacters(rawArg)
            if redactNextValue {
                redactNextValue = false
                result.append(redactedPlaceholder)
                continue
            }

            if isSecretValueFlag(cleaned) {
                result.append(cleaned)
                redactNextValue = true
                continue
            }

            result.append(redact(string: cleaned, homeDirectory: homeDirectory))
        }

        return result
    }

    /// Redacts a single string (argument, header, assignment, URL, or path).
    public static func redact(
        string rawValue: String,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        var value = stripControlCharacters(rawValue)
        guard !value.isEmpty else { return value }

        // 1. Key=Value assignments (both --flag=value and ENV_VAR=value).
        //    Only treat as key=value when the left side is an actual flag or
        //    identifier (never split a URL like `https://u:p@host?api_key=123`).
        if let equalsIndex = value.firstIndex(of: "=") {
            let lhs = String(value[..<equalsIndex])
            let rhs = String(value[value.index(after: equalsIndex)...])
            if isAssignmentKey(lhs) {
                if shouldRedactAssignment(key: lhs) {
                    return "\(lhs)=\(redactedPlaceholder)"
                }
                if isUppercaseEnvAssignmentKey(lhs) && !harmlessEnvKeys.contains(lhs) {
                    return "\(lhs)=\(redactedPlaceholder)"
                }
                // Non-secret flag=value still needs RHS scrubbed for headers, URLs, tokens, and home paths.
                let safeRHS = redactHeaderIfNeeded(rhs)
                    ?? redactInlineSecretsAndPaths(in: rhs, homeDirectory: homeDirectory)
                return "\(lhs)=\(safeRHS)"
            }
        }

        // 2. HTTP / API Header strings like "Authorization: Bearer ..." or "X-Api-Key: ..."
        if let redactedHeader = redactHeaderIfNeeded(value) {
            return redactedHeader
        }

        value = redactInlineSecretsAndPaths(in: value, homeDirectory: homeDirectory)
        return value
    }

    /// Redacts the current user's home directory prefix to `~` in a file path.
    public static func redactPath(
        _ rawPath: String?,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String? {
        guard let rawPath else { return nil }
        let cleaned = stripControlCharacters(rawPath).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return redactHomeDirectory(in: cleaned, homeDirectory: homeDirectory)
    }

    /// Builds a short, strictly redacted command summary suitable for UI, logs,
    /// CLI tables, and MCP JSON output.
    public static func sanitizedCommandSummary(
        executablePath: String?,
        arguments: [String],
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        maxArguments: Int = 8,
        maxLength: Int = 240
    ) -> String {
        let redactedArgs = redact(
            arguments: Array(arguments.prefix(max(1, maxArguments))),
            homeDirectory: homeDirectory
        )
        let components: [String]
        if redactedArgs.isEmpty {
            if let path = redactPath(executablePath, homeDirectory: homeDirectory) {
                components = [path]
            } else {
                components = []
            }
        } else {
            var normalized = redactedArgs
            if let first = normalized.first {
                let basename = URL(fileURLWithPath: first).lastPathComponent
                if !basename.isEmpty && first.contains("/") {
                    normalized[0] = basename
                }
            }
            components = normalized
        }

        var summary = components
            .map { truncate($0, maxLength: 96) }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if arguments.count > maxArguments && !summary.isEmpty {
            summary += " …"
        }
        return truncate(summary, maxLength: maxLength)
    }

    // MARK: - Private Helpers

    private static func redactInlineSecretsAndPaths(
        in input: String,
        homeDirectory: String
    ) -> String {
        var value = input
        value = replacingMatches(urlCredentialRegex, in: value, template: "$1\(redactedPlaceholder)@")
        value = replacingMatches(querySecretRegex, in: value, template: "$1\(redactedPlaceholder)")
        value = replacingMatches(bearerRegex, in: value, template: "$1 \(redactedPlaceholder)")
        value = replacingMatches(basicAuthRegex, in: value, template: "$1 \(redactedPlaceholder)")
        value = replacingMatches(jsonSecretRegex, in: value, template: "$1\(redactedPlaceholder)$3")
        value = replacingMatches(knownSecretTokenRegex, in: value, template: redactedPlaceholder)
        value = redactHomeDirectory(in: value, homeDirectory: homeDirectory)
        return value
    }

    private static func isAssignmentKey(_ key: String) -> Bool {
        guard !key.isEmpty, key.count <= 96 else { return false }
        guard !key.contains("/"), !key.contains(":"), !key.contains("?") else { return false }
        let stripped = key.drop(while: { $0 == "-" })
        guard let first = stripped.first, first.isASCII, first.isLetter || first == "_" else {
            return false
        }
        return stripped.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
                || (scalar.value >= 48 && scalar.value <= 57)
                || scalar.value == 95
                || scalar.value == 45
                || scalar.value == 46
        }
    }

    private static func redactHeaderIfNeeded(_ value: String) -> String? {
        guard let colonIndex = value.firstIndex(of: ":"), !value.contains("://") else {
            return nil
        }
        let headerName = String(value[..<colonIndex]).trimmingCharacters(in: .whitespaces)
        let headerValue = String(value[value.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)
        guard isHeaderName(headerName), containsSecretMarker(in: headerName) else {
            return nil
        }
        if headerValue.lowercased().hasPrefix("bearer ") {
            return "\(headerName): Bearer \(redactedPlaceholder)"
        }
        if headerValue.lowercased().hasPrefix("basic ") {
            return "\(headerName): Basic \(redactedPlaceholder)"
        }
        return "\(headerName): \(redactedPlaceholder)"
    }

    private static func isSecretValueFlag(_ argument: String) -> Bool {
        guard argument.hasPrefix("-"), !argument.contains("=") else { return false }
        let stripped = String(argument.drop(while: { $0 == "-" })).lowercased()
        guard stripped.count >= 3 else { return false }
        if stripped == "pass" { return true }
        return containsSecretMarker(in: stripped)
    }

    private static func shouldRedactAssignment(key: String) -> Bool {
        let stripped = String(key.drop(while: { $0 == "-" })).lowercased()
        guard !stripped.isEmpty else { return false }
        if stripped == "pass" { return true }
        return containsSecretMarker(in: stripped)
    }

    private static func containsSecretMarker(in key: String) -> Bool {
        let lowered = key.lowercased()
        return secretKeyMarkers.contains { lowered.contains($0) }
    }

    private static func isUppercaseEnvAssignmentKey(_ key: String) -> Bool {
        guard key.count >= 2, let first = key.first, first.isASCII, first.isUppercase else {
            return false
        }
        return key.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 65 && scalar.value <= 90) // A-Z
                || (scalar.value >= 48 && scalar.value <= 57) // 0-9
                || scalar.value == 95 // _
        }
    }

    private static func isHeaderName(_ text: String) -> Bool {
        guard !text.isEmpty, text.count <= 64 else { return false }
        return text.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
                || (scalar.value >= 48 && scalar.value <= 57)
                || scalar.value == 45
                || scalar.value == 95
        }
    }

    private static func redactHomeDirectory(in input: String, homeDirectory: String) -> String {
        let normalizedHome = normalizeHomePath(homeDirectory)
        guard normalizedHome.count > 1 else { return input }

        var candidates = [normalizedHome]
        let resolvedHome = normalizeHomePath(URL(fileURLWithPath: normalizedHome).resolvingSymlinksInPath().path)
        if resolvedHome.count > 1 && resolvedHome != normalizedHome {
            candidates.append(resolvedHome)
        }

        var output = input
        for home in candidates {
            output = replaceHomeOccurrences(in: output, home: home)
        }
        return output
    }

    private static func normalizeHomePath(_ path: String) -> String {
        var trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.count > 1 && trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    private static func replaceHomeOccurrences(in input: String, home: String) -> String {
        guard input.contains(home) else { return input }
        var result = ""
        result.reserveCapacity(input.count)
        var cursor = input.startIndex

        while cursor < input.endIndex {
            if let match = input.range(of: home, range: cursor..<input.endIndex) {
                let boundaryValid: Bool
                if match.upperBound == input.endIndex {
                    boundaryValid = true
                } else {
                    let nextChar = input[match.upperBound]
                    boundaryValid = nextChar == "/"
                        || nextChar == ":"
                        || nextChar == ","
                        || nextChar == "\""
                        || nextChar == "'"
                        || nextChar == ")"
                        || nextChar == "]"
                        || nextChar.isWhitespace
                }

                if boundaryValid {
                    result.append(contentsOf: input[cursor..<match.lowerBound])
                    result.append("~")
                    cursor = match.upperBound
                } else {
                    result.append(contentsOf: input[cursor..<match.upperBound])
                    cursor = match.upperBound
                }
            } else {
                result.append(contentsOf: input[cursor..<input.endIndex])
                break
            }
        }
        return result
    }

    private static func replacingMatches(
        _ regex: NSRegularExpression,
        in value: String,
        template: String
    ) -> String {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.stringByReplacingMatches(in: value, options: [], range: range, withTemplate: template)
    }

    private static func stripControlCharacters(_ input: String) -> String {
        String(input.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) || scalar == " "
        })
    }

    private static func truncate(_ input: String, maxLength: Int) -> String {
        guard maxLength > 1, input.count > maxLength else { return input }
        return String(input.prefix(maxLength - 1)) + "…"
    }
}

// MARK: - Cryptographic Path Fingerprint & Shared Safety Guard

public enum AgentProcessPathFingerprint {
    public static func sha256(_ rawPath: String) -> String {
        let digest = SHA256.hash(data: Data(rawPath.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public enum AgentProcessSafetyGuard {
    /// Darwin `NODEV` cast to `UInt32` (`(dev_t)(-1)` is unavailable in Swift).
    public static let noTTYDevice: UInt32 = UInt32(bitPattern: Int32(-1))

    private static let criticalProcessNames: Set<String> = [
        "kernel_task", "launchd", "loginwindow", "windowserver",
        "runningboardd", "tccd", "cfprefsd", "distnoted",
        "coreservicesd", "pboard", "sharedfilelistd", "usernoted",
        "powerd", "securityd", "trustd", "coreaudiod", "bluetoothd",
        "mds", "mds_stores", "finder", "dock", "systemuiserver",
        "controlcenter", "notificationcenter",
        "cleannest", "cleannestscanner", "cleannestloginitem"
    ]

    private static let protectedPathFragments: [String] = [
        "/system/library/coreservices/finder.app/",
        "/system/library/coreservices/dock.app/",
        "/system/library/coreservices/systemuiserver.app/",
        "/system/library/coreservices/controlcenter.app/",
        "/system/library/coreservices/notificationcenter.app/",
        "/system/library/frameworks/",
        "/system/library/privateframeworks/"
    ]

    public static func isCriticalSystemProcess(name: String, executablePath: String?) -> Bool {
        let loweredName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if criticalProcessNames.contains(loweredName) {
            return true
        }
        guard let loweredPath = executablePath?.lowercased() else { return false }
        return protectedPathFragments.contains { loweredPath.contains($0) }
    }

    public static func ancestorPIDs(startingAt currentPID: Int32) -> Set<Int32> {
        var result = Set<Int32>([0, 1])
        var visited = Set<Int32>()
        var cursor = currentPID

        while cursor > 1, visited.insert(cursor).inserted {
            guard let info = AgentProcessDarwinProbe.bsdInfo(pid: cursor) else { break }
            let parent = Int32(bitPattern: info.pbi_ppid)
            guard parent > 0, parent != cursor else { break }
            result.insert(parent)
            cursor = parent
        }
        return result
    }
}

// MARK: - Core Topology Domain Models

public enum AgentProcessRole: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case agentHost
    case mcpServer
    case headlessBrowser
    case agentWorker

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .agentHost: return "Agent 宿主"
        case .mcpServer: return "MCP 服务"
        case .headlessBrowser: return "无头浏览器"
        case .agentWorker: return "Agent 子进程"
        }
    }
}

public enum AgentProcessDisposition: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case activeAttached
    case managedService
    case orphanedCandidate

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .activeAttached: return "活跃挂载"
        case .managedService: return "受管守护"
        case .orphanedCandidate: return "孤儿候选"
        }
    }
}

public struct AgentProcessAncestor: Equatable, Hashable, Codable, Sendable {
    public let pid: Int32
    public let name: String
    public let isKnownHost: Bool
    public let isInteractiveTerminal: Bool

    public init(
        pid: Int32,
        name: String,
        isKnownHost: Bool = false,
        isInteractiveTerminal: Bool = false
    ) {
        self.pid = pid
        self.name = name
        self.isKnownHost = isKnownHost
        self.isInteractiveTerminal = isInteractiveTerminal
    }
}

public struct AgentProcessNode: Identifiable, Equatable, Codable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let processGroupID: Int32
    public let ownerUserID: UInt32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let name: String
    public let displayName: String
    /// Always redacted for current-user home directory paths (`~/...`).
    public let executablePath: String?
    /// SHA-256 digest of the exact raw executable path for strict reaper
    /// identity re-verification without ever retaining raw home paths.
    public let executablePathFingerprint: String?
    public let role: AgentProcessRole
    public let disposition: AgentProcessDisposition
    public let matchedSignature: String
    public let packageHint: String?
    public let redactedCommandSummary: String
    public let physicalFootprintBytes: Int64
    public let residentBytes: Int64
    public let cpuPercent: Double?
    public let ageSeconds: TimeInterval
    public let hasControllingTTY: Bool
    public let hasActiveParentPipe: Bool
    public let isWithinOrphanGracePeriod: Bool
    public let anchorHostPID: Int32?
    public let anchorHostName: String?
    public let ancestorChain: [AgentProcessAncestor]
    public let launchAgentLabel: String?
    public let reason: String
    public let terminationImpact: String

    public init(
        pid: Int32,
        parentPID: Int32,
        processGroupID: Int32 = 0,
        ownerUserID: UInt32,
        startSeconds: UInt64,
        startMicroseconds: UInt64 = 0,
        name: String,
        displayName: String? = nil,
        executablePath: String?,
        executablePathFingerprint: String? = nil,
        role: AgentProcessRole,
        disposition: AgentProcessDisposition,
        matchedSignature: String,
        packageHint: String? = nil,
        redactedCommandSummary: String,
        physicalFootprintBytes: Int64,
        residentBytes: Int64 = 0,
        cpuPercent: Double? = nil,
        ageSeconds: TimeInterval,
        hasControllingTTY: Bool = false,
        hasActiveParentPipe: Bool = false,
        isWithinOrphanGracePeriod: Bool = false,
        anchorHostPID: Int32? = nil,
        anchorHostName: String? = nil,
        ancestorChain: [AgentProcessAncestor] = [],
        launchAgentLabel: String? = nil,
        reason: String,
        terminationImpact: String,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.processGroupID = processGroupID
        self.ownerUserID = ownerUserID
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        let sanitizedName = CommandArgumentRedactor.redact(string: name, homeDirectory: homeDirectory)
        self.name = sanitizedName
        let rawDisplay = displayName ?? packageHint ?? sanitizedName
        self.displayName = CommandArgumentRedactor.redact(string: rawDisplay, homeDirectory: homeDirectory)

        if let executablePathFingerprint {
            self.executablePathFingerprint = executablePathFingerprint
        } else if let rawPath = executablePath,
                  !rawPath.isEmpty,
                  !rawPath.hasPrefix("~") {
            self.executablePathFingerprint = AgentProcessPathFingerprint.sha256(rawPath)
        } else {
            self.executablePathFingerprint = nil
        }

        self.executablePath = CommandArgumentRedactor.redactPath(
            executablePath,
            homeDirectory: homeDirectory
        )
        self.role = role
        self.disposition = disposition
        self.matchedSignature = CommandArgumentRedactor.redact(
            string: matchedSignature,
            homeDirectory: homeDirectory
        )
        self.packageHint = packageHint.map {
            CommandArgumentRedactor.redact(string: $0, homeDirectory: homeDirectory)
        }
        self.redactedCommandSummary = CommandArgumentRedactor.redact(
            string: redactedCommandSummary,
            homeDirectory: homeDirectory
        )
        self.physicalFootprintBytes = max(0, physicalFootprintBytes)
        self.residentBytes = max(0, residentBytes)
        if let cpuPercent, cpuPercent.isFinite, cpuPercent >= 0 {
            self.cpuPercent = cpuPercent
        } else {
            self.cpuPercent = nil
        }
        self.ageSeconds = max(0, ageSeconds.isFinite ? ageSeconds : 0)
        self.hasControllingTTY = hasControllingTTY
        self.hasActiveParentPipe = hasActiveParentPipe
        self.isWithinOrphanGracePeriod = isWithinOrphanGracePeriod
        self.anchorHostPID = anchorHostPID
        self.anchorHostName = anchorHostName.map {
            CommandArgumentRedactor.redact(string: $0, homeDirectory: homeDirectory)
        }
        self.ancestorChain = ancestorChain
        self.launchAgentLabel = launchAgentLabel
        self.reason = CommandArgumentRedactor.redact(string: reason, homeDirectory: homeDirectory)
        self.terminationImpact = CommandArgumentRedactor.redact(
            string: terminationImpact,
            homeDirectory: homeDirectory
        )
    }

    public var id: String {
        "\(pid):\(startSeconds):\(startMicroseconds)"
    }

    public var identityKey: ProcessIdentityKey {
        ProcessIdentityKey(
            pid: pid,
            startSeconds: startSeconds,
            startMicroseconds: startMicroseconds
        )
    }

    public var startedAt: Date {
        Date(
            timeIntervalSince1970: TimeInterval(startSeconds)
                + TimeInterval(startMicroseconds) / 1_000_000.0
        )
    }

    public var isReapableOrphan: Bool {
        disposition == .orphanedCandidate
            && role != .agentHost
            && parentPID == 1
            && !hasControllingTTY
            && !hasActiveParentPipe
            && launchAgentLabel == nil
            && executablePath != nil
    }

    public var formattedMemory: String {
        CleanNestFormatting.memoryBytes(physicalFootprintBytes)
    }

    public var formattedAge: String {
        Self.formatDuration(ageSeconds)
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.isFinite ? seconds : 0))
        if clamped < 60 {
            return CoreText.format("%@ 秒", "\(clamped)")
        }
        let minutes = clamped / 60
        if minutes < 60 {
            return CoreText.format("%@ 分钟", "\(minutes)")
        }
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours < 24 {
            return remainingMinutes == 0 ? CoreText.format("%@ 小时", "\(hours)") : CoreText.format("%@ 小时 %@ 分钟", "\(hours)", "\(remainingMinutes)")
        }
        let days = hours / 24
        let remainingHours = hours % 24
        return remainingHours == 0 ? CoreText.format("%@ 天", "\(days)") : CoreText.format("%@ 天 %@ 小时", "\(days)", "\(remainingHours)")
    }
}

public struct AgentProcessTopologyGroup: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let title: String
    public let hostPID: Int32?
    public let hostName: String?
    public let disposition: AgentProcessDisposition
    public let nodes: [AgentProcessNode]
    public let totalPhysicalFootprintBytes: Int64

    public init(
        id: String,
        title: String,
        hostPID: Int32?,
        hostName: String?,
        disposition: AgentProcessDisposition,
        nodes: [AgentProcessNode]
    ) {
        self.id = id
        self.title = title
        self.hostPID = hostPID
        self.hostName = hostName
        self.disposition = disposition
        self.nodes = nodes
        self.totalPhysicalFootprintBytes = nodes.reduce(0) { $0 + max(0, $1.physicalFootprintBytes) }
    }
}

public struct AgentProcessTopologySnapshot: Equatable, Codable, Sendable {
    public let capturedAt: Date
    public let nodes: [AgentProcessNode]
    public let hostGroups: [AgentProcessTopologyGroup]
    public let orphanMinimumAgeSeconds: TimeInterval
    public let totalScannedProcessCount: Int
    public let launchAgentQuerySucceeded: Bool
    public let diagnostic: String

    public init(
        capturedAt: Date = Date(),
        nodes: [AgentProcessNode],
        hostGroups: [AgentProcessTopologyGroup],
        orphanMinimumAgeSeconds: TimeInterval = AgentProcessTopologyScanner.defaultOrphanMinimumAgeSeconds,
        totalScannedProcessCount: Int,
        launchAgentQuerySucceeded: Bool,
        diagnostic: String
    ) {
        self.capturedAt = capturedAt
        self.nodes = nodes
        self.hostGroups = hostGroups
        self.orphanMinimumAgeSeconds = orphanMinimumAgeSeconds
        self.totalScannedProcessCount = max(0, totalScannedProcessCount)
        self.launchAgentQuerySucceeded = launchAgentQuerySucceeded
        self.diagnostic = diagnostic
    }

    public static let empty = AgentProcessTopologySnapshot(
        capturedAt: .distantPast,
        nodes: [],
        hostGroups: [],
        orphanMinimumAgeSeconds: AgentProcessTopologyScanner.defaultOrphanMinimumAgeSeconds,
        totalScannedProcessCount: 0,
        launchAgentQuerySucceeded: true,
        diagnostic: "尚未扫描 Agent 与 MCP 进程拓扑。"
    )

    public var activeAttachedNodes: [AgentProcessNode] {
        nodes.filter { $0.disposition == .activeAttached }
    }

    public var managedServiceNodes: [AgentProcessNode] {
        nodes.filter { $0.disposition == .managedService }
    }

    public var orphanedCandidates: [AgentProcessNode] {
        nodes.filter { $0.disposition == .orphanedCandidate }
    }

    public var hostNodes: [AgentProcessNode] {
        nodes.filter { $0.role == .agentHost }
    }

    public var orphanCount: Int {
        orphanedCandidates.count
    }

    public var totalPhysicalFootprintBytes: Int64 {
        nodes.reduce(0) { $0 + max(0, $1.physicalFootprintBytes) }
    }

    public var reclaimableOrphanBytes: Int64 {
        orphanedCandidates.reduce(0) { $0 + max(0, $1.physicalFootprintBytes) }
    }
}

// MARK: - Ephemeral Injection Records (In-Memory Only, Never Codable/Persisted)

public struct AgentProcessRawRecord: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let processGroupID: Int32
    public let ownerUserID: UInt32
    public let flags: UInt32
    public let controllingTTYDevice: UInt32
    public let controllingTTYProcessGroupID: UInt32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let processName: String
    public let executablePath: String?
    public let rawArguments: [String]
    public let physicalFootprintBytes: Int64
    public let residentBytes: Int64
    public let cpuPercent: Double?
    public let hasActiveParentPipe: Bool

    public init(
        pid: Int32,
        parentPID: Int32,
        processGroupID: Int32 = 0,
        ownerUserID: UInt32,
        flags: UInt32 = 0,
        controllingTTYDevice: UInt32 = AgentProcessSafetyGuard.noTTYDevice,
        controllingTTYProcessGroupID: UInt32 = 0,
        startSeconds: UInt64,
        startMicroseconds: UInt64 = 0,
        processName: String,
        executablePath: String?,
        rawArguments: [String] = [],
        physicalFootprintBytes: Int64 = 0,
        residentBytes: Int64 = 0,
        cpuPercent: Double? = nil,
        hasActiveParentPipe: Bool = false
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.processGroupID = processGroupID
        self.ownerUserID = ownerUserID
        self.flags = flags
        self.controllingTTYDevice = controllingTTYDevice
        self.controllingTTYProcessGroupID = controllingTTYProcessGroupID
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.processName = processName
        self.executablePath = executablePath
        self.rawArguments = rawArguments
        self.physicalFootprintBytes = physicalFootprintBytes
        self.residentBytes = residentBytes
        self.cpuPercent = cpuPercent
        self.hasActiveParentPipe = hasActiveParentPipe
    }
}

public struct AgentLaunchAgentRecord: Equatable, Hashable, Sendable {
    public let label: String
    public let processID: Int32?
    public let programPath: String?
    public let programArguments: [String]
    public let isUserDomain: Bool

    public init(
        label: String,
        processID: Int32? = nil,
        programPath: String? = nil,
        programArguments: [String] = [],
        isUserDomain: Bool = true
    ) {
        self.label = label
        self.processID = processID
        self.programPath = programPath
        self.programArguments = programArguments
        self.isUserDomain = isUserDomain
    }
}

public struct AgentLaunchAgentInventory: Equatable, Sendable {
    public let records: [AgentLaunchAgentRecord]
    public let querySucceeded: Bool

    public init(records: [AgentLaunchAgentRecord], querySucceeded: Bool) {
        self.records = records
        self.querySucceeded = querySucceeded
    }
}

// MARK: - Native Darwin Probe Helpers (Read-Only)

public enum AgentProcessDarwinProbe {
    public static func allProcessIDs() -> [Int32] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        var capacity = max(Int(estimatedCount) + 64, 256)
        let maximumCapacity = 65_536
        while capacity <= maximumCapacity {
            var buffer = [pid_t](repeating: 0, count: capacity)
            let returnedCount = buffer.withUnsafeMutableBytes { bytes in
                proc_listallpids(bytes.baseAddress, Int32(bytes.count))
            }
            guard returnedCount >= 0 else { return [] }
            if Int(returnedCount) < capacity || capacity == maximumCapacity {
                let validCount = min(Int(returnedCount), capacity)
                var pids: [Int32] = []
                pids.reserveCapacity(validCount)
                for idx in 0..<validCount where buffer[idx] > 0 {
                    pids.append(Int32(buffer[idx]))
                }
                return pids
            }
            capacity = min(capacity * 2, maximumCapacity)
        }
        return []
    }

    public static func bsdInfo(pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let expectedSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let copied = withUnsafeMutablePointer(to: &info) {
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, $0, expectedSize)
        }
        guard copied == expectedSize, info.pbi_pid == UInt32(bitPattern: pid) else { return nil }
        return info
    }

    public static func executablePath(pid: Int32) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(MAXPATHLEN) * 4) { buffer in
            guard let baseAddress = buffer.baseAddress else { return nil }
            let length = proc_pidpath(pid, baseAddress, UInt32(buffer.count))
            guard length > 0 else { return nil }
            baseAddress[min(Int(length), buffer.count - 1)] = 0
            let path = String(cString: baseAddress)
            return path.isEmpty ? nil : path
        }
    }

    public static func processName(pid: Int32, executablePath: String?) -> String {
        let reported: String? = withUnsafeTemporaryAllocation(of: CChar.self, capacity: 1_024) { buffer in
            guard let baseAddress = buffer.baseAddress else { return nil }
            let length = proc_name(pid, baseAddress, UInt32(buffer.count))
            guard length > 0 else { return nil }
            baseAddress[min(Int(length), buffer.count - 1)] = 0
            let trimmed = String(cString: baseAddress).trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let resolved = ProcessMemoryInspector.resolveProcessName(
            reportedName: reported,
            executablePath: executablePath
        ) {
            return resolved
        }
        return "pid-\(pid)"
    }

    public static func resourceUsage(
        pid: Int32
    ) -> (physicalFootprint: Int64, resident: Int64, cpuTime: ProcessCPUTimeReading?) {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        if result == 0 {
            let resident = clampedInt64(usage.ri_resident_size)
            let footprint = clampedInt64(usage.ri_phys_footprint)
            let cpuTime = ProcessCPUTimeReading(
                userTicks: usage.ri_user_time,
                systemTicks: usage.ri_system_time
            )
            return (footprint > 0 ? footprint : resident, resident, cpuTime)
        }

        var taskInfo = proc_taskinfo()
        let expectedSize = Int32(MemoryLayout<proc_taskinfo>.size)
        let taskResult = withUnsafeMutablePointer(to: &taskInfo) {
            proc_pidinfo(pid, PROC_PIDTASKINFO, 0, $0, expectedSize)
        }
        guard taskResult == expectedSize else { return (0, 0, nil) }
        let resident = clampedInt64(taskInfo.pti_resident_size)
        let cpuTime = ProcessCPUTimeReading(
            userTicks: taskInfo.pti_total_user,
            systemTicks: taskInfo.pti_total_system
        )
        return (resident, resident, cpuTime)
    }

    /// Reads `argv[0..<argc]` via `sysctl([CTL_KERN, KERN_PROCARGS2, pid])` in
    /// memory only, strictly skipping `envp[]` and zeroing the raw kernel
    /// buffer on exit.
    public static func readArgumentsInMemory(
        pid: Int32,
        maxArguments: Int = 64,
        maxBufferBytes: Int = 524_288
    ) -> [String] {
        guard pid > 0 else { return [] }
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var requiredSize: Int = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &requiredSize, nil, 0) == 0,
              requiredSize > MemoryLayout<Int32>.size else {
            return []
        }

        let allocationSize = min(max(requiredSize, 4_096), maxBufferBytes)
        var buffer = [UInt8](repeating: 0, count: allocationSize)
        defer {
            buffer.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress {
                    Darwin.bzero(base, raw.count)
                }
            }
        }

        var actualSize = allocationSize
        let status = buffer.withUnsafeMutableBytes { raw -> Int32 in
            sysctl(&mib, UInt32(mib.count), raw.baseAddress, &actualSize, nil, 0)
        }
        guard status == 0, actualSize > MemoryLayout<Int32>.size else {
            return []
        }

        let validLength = min(actualSize, allocationSize)
        return buffer.withUnsafeBufferPointer { pointer in
            let slice = UnsafeBufferPointer(start: pointer.baseAddress, count: validLength)
            return parseProcArgs2Buffer(slice, maxArguments: maxArguments)?.arguments ?? []
        }
    }

    /// Pure parser for a Darwin `KERN_PROCARGS2` binary layout:
    /// `[int32 argc][exec_path\0][\0 padding][argv[0]\0...argv[argc-1]\0][envp...]`
    /// Stops strictly after `argc` arguments and never decodes `envp[]`.
    public static func parseProcArgs2Buffer(
        _ bytes: [UInt8],
        maxArguments: Int = 64
    ) -> (execPath: String?, arguments: [String])? {
        bytes.withUnsafeBufferPointer { parseProcArgs2Buffer($0, maxArguments: maxArguments) }
    }

    public static func parseProcArgs2Buffer(
        _ bytes: UnsafeBufferPointer<UInt8>,
        maxArguments: Int = 64
    ) -> (execPath: String?, arguments: [String])? {
        let headerSize = MemoryLayout<Int32>.size
        guard bytes.count >= headerSize, let base = bytes.baseAddress else { return nil }

        var rawArgc: Int32 = 0
        withUnsafeMutableBytes(of: &rawArgc) { dst in
            dst.copyBytes(from: UnsafeRawBufferPointer(start: base, count: headerSize))
        }
        guard rawArgc >= 0, rawArgc <= 4_096 else { return nil }

        var cursor = headerSize
        // 1. Read exec_path up to first NUL byte.
        let execStart = cursor
        while cursor < bytes.count && bytes[cursor] != 0 {
            cursor += 1
        }
        let execPath: String?
        if cursor > execStart {
            execPath = String(decoding: bytes[execStart..<cursor], as: UTF8.self)
        } else {
            execPath = nil
        }

        // 2. Skip NUL terminator and alignment NUL padding after exec_path.
        while cursor < bytes.count && bytes[cursor] == 0 {
            cursor += 1
        }

        // 3. Read strictly up to `min(argc, maxArguments)` NUL-terminated argv strings.
        // Never advance into envp[].
        let targetCount = min(Int(rawArgc), max(0, maxArguments))
        var arguments: [String] = []
        arguments.reserveCapacity(targetCount)

        for _ in 0..<targetCount {
            guard cursor < bytes.count else { break }
            let argStart = cursor
            while cursor < bytes.count && bytes[cursor] != 0 {
                cursor += 1
            }
            let arg = String(decoding: bytes[argStart..<cursor], as: UTF8.self)
            arguments.append(arg)
            if cursor < bytes.count {
                cursor += 1 // Skip single NUL separator between argv[i] and argv[i+1]
            }
        }

        return (execPath, arguments)
    }

    /// Checks whether a candidate process has an active external peer connected
    /// to its stdin (FD 0) or stdout (FD 1) pipe, filtering out internal
    /// self-pipes (such as libuv/asyncio wake-up pipes owned by the same PID).
    public static func hasActiveExternalStdioPipe(pid: Int32) -> Bool {
        guard pid > 0 else { return false }

        // Fast check: if neither FD 0 nor FD 1 is a pipe with a non-zero peer,
        // avoid enumerating the entire FD table.
        var stdioPeers: [UInt64] = []
        for fd: Int32 in [0, 1] {
            if let info = pipeHandles(pid: pid, fd: fd),
               info.peerHandle != 0,
               info.peerHandle != info.handle {
                stdioPeers.append(info.peerHandle)
            }
        }
        guard !stdioPeers.isEmpty else { return false }

        // Collect all pipe handles owned by this process to rule out self-pipes.
        let ownHandles = ownPipeHandles(pid: pid)
        return stdioPeers.contains { peer in !ownHandles.contains(peer) }
    }

    public static func hasActiveControllingTTY(
        controllingTTYDevice: UInt32,
        controllingTTYProcessGroupID: UInt32,
        otherLiveProcessesShareTTY: Bool = false
    ) -> Bool {
        guard controllingTTYDevice != 0,
              controllingTTYDevice != AgentProcessSafetyGuard.noTTYDevice else {
            return false
        }
        if (controllingTTYProcessGroupID == 0 || controllingTTYProcessGroupID == AgentProcessSafetyGuard.noTTYDevice)
            && !otherLiveProcessesShareTTY {
            return false
        }
        return true
    }

    private static func pipeHandles(pid: Int32, fd: Int32) -> (handle: UInt64, peerHandle: UInt64)? {
        var fdInfo = pipe_fdinfo()
        let expectedSize = Int32(MemoryLayout<pipe_fdinfo>.size)
        let copied = withUnsafeMutablePointer(to: &fdInfo) {
            proc_pidfdinfo(pid, fd, PROC_PIDFDPIPEINFO, $0, expectedSize)
        }
        guard copied == expectedSize else { return nil }
        return (fdInfo.pipeinfo.pipe_handle, fdInfo.pipeinfo.pipe_peerhandle)
    }

    private static func ownPipeHandles(pid: Int32) -> Set<UInt64> {
        let initialBytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard initialBytes > 0 else { return [] }

        let stride = MemoryLayout<proc_fdinfo>.stride
        let count = min(Int(initialBytes) / max(1, stride) + 16, 4_096)
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: count)
        let copiedBytes = fds.withUnsafeMutableBytes { raw in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
        }
        guard copiedBytes > 0 else { return [] }

        let actualCount = min(Int(copiedBytes) / max(1, stride), count)
        var handles = Set<UInt64>()
        for index in 0..<actualCount {
            guard fds[index].proc_fdtype == UInt32(PROX_FDTYPE_PIPE) else { continue }
            if let info = pipeHandles(pid: pid, fd: fds[index].proc_fd), info.handle != 0 {
                handles.insert(info.handle)
            }
        }
        return handles
    }

    private static func clampedInt64(_ value: UInt64) -> Int64 {
        value > UInt64(Int64.max) ? Int64.max : Int64(value)
    }
}

// MARK: - Topology Scanner & Classifier

public struct AgentProcessTopologyScanner: Sendable {
    public static let defaultOrphanMinimumAgeSeconds: TimeInterval = 900 // 15 minutes

    private struct HostMatch {
        let name: String
        let isAIHost: Bool
        let isTerminalApp: Bool
        let isHelperProcess: Bool
        let signature: String
    }

    private struct SignatureClassification {
        let role: AgentProcessRole
        let displayName: String
        let packageHint: String?
        let signature: String
    }

    private struct ApplicationBundleDescriptor {
        let appName: String
        let isHelper: Bool
    }

    private let currentUserID: UInt32
    private let currentProcessID: Int32
    private let protectedAncestorPIDs: Set<Int32>
    private let homeDirectory: String

    public init(
        currentUserID: UInt32 = UInt32(getuid()),
        currentProcessID: Int32 = getpid(),
        protectedAncestorPIDs: Set<Int32>? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.currentUserID = currentUserID
        self.currentProcessID = currentProcessID
        self.protectedAncestorPIDs = protectedAncestorPIDs
            ?? AgentProcessSafetyGuard.ancestorPIDs(startingAt: currentProcessID)
        self.homeDirectory = homeDirectory
    }

    /// Runs a live Darwin + LaunchAgents scan off `MainActor`.
    public func scan(
        orphanMinimumAgeSeconds: TimeInterval = AgentProcessTopologyScanner.defaultOrphanMinimumAgeSeconds,
        previousCPUBaseline: ProcessMemoryInspector.ProcessSampleBaseline? = nil
    ) async -> AgentProcessTopologySnapshot {
        let scanner = self
        return await Task.detached(priority: .utility) {
            scanner.scanSync(
                orphanMinimumAgeSeconds: orphanMinimumAgeSeconds,
                previousCPUBaseline: previousCPUBaseline
            )
        }.value
    }

    /// Synchronous live scan (call only from background threads / CLI / actors).
    public func scanSync(
        orphanMinimumAgeSeconds: TimeInterval = AgentProcessTopologyScanner.defaultOrphanMinimumAgeSeconds,
        previousCPUBaseline: ProcessMemoryInspector.ProcessSampleBaseline? = nil,
        now: Date = Date()
    ) -> AgentProcessTopologySnapshot {
        let nowUptime = DispatchTime.now().uptimeNanoseconds
        let elapsedNanoseconds: UInt64?
        if let previousCPUBaseline,
           nowUptime > previousCPUBaseline.capturedUptimeNanoseconds,
           nowUptime - previousCPUBaseline.capturedUptimeNanoseconds >= 50_000_000 {
            elapsedNanoseconds = nowUptime - previousCPUBaseline.capturedUptimeNanoseconds
        } else {
            elapsedNanoseconds = nil
        }

        let logicalCPUs = max(1, ProcessInfo.processInfo.processorCount)
        let allPIDs = AgentProcessDarwinProbe.allProcessIDs()
        var rawRecords: [AgentProcessRawRecord] = []
        rawRecords.reserveCapacity(allPIDs.count)

        for pid in allPIDs where pid > 0 {
            guard let info = AgentProcessDarwinProbe.bsdInfo(pid: pid) else { continue }
            let ownerUID = UInt32(info.pbi_uid)
            let parentPID = Int32(bitPattern: info.pbi_ppid)

            // For non-current-user processes (e.g., setuid `login` between Terminal.app and zsh),
            // retain ONLY lightweight parent-chain link metadata; never inspect args or emit nodes.
            guard ownerUID == currentUserID else {
                let name = AgentProcessDarwinProbe.processName(pid: pid, executablePath: nil)
                rawRecords.append(
                    AgentProcessRawRecord(
                        pid: pid,
                        parentPID: parentPID,
                        processGroupID: Int32(bitPattern: info.pbi_pgid),
                        ownerUserID: ownerUID,
                        flags: info.pbi_flags,
                        controllingTTYDevice: info.e_tdev,
                        controllingTTYProcessGroupID: info.e_tpgid,
                        startSeconds: info.pbi_start_tvsec,
                        startMicroseconds: info.pbi_start_tvusec,
                        processName: name,
                        executablePath: nil,
                        rawArguments: [],
                        physicalFootprintBytes: 0,
                        residentBytes: 0,
                        cpuPercent: nil,
                        hasActiveParentPipe: false
                    )
                )
                continue
            }

            let path = AgentProcessDarwinProbe.executablePath(pid: pid)
            let name = AgentProcessDarwinProbe.processName(pid: pid, executablePath: path)
            let usage = AgentProcessDarwinProbe.resourceUsage(pid: pid)
            let identityKey = ProcessIdentityKey(
                pid: pid,
                startSeconds: info.pbi_start_tvsec,
                startMicroseconds: info.pbi_start_tvusec
            )

            let cpuPercent: Double?
            if let elapsedNanoseconds,
               let currentCPU = usage.cpuTime,
               let previousCPU = previousCPUBaseline?.cpuTimes[identityKey] {
                cpuPercent = ProcessCPUMath.cpuPercent(
                    previous: previousCPU,
                    current: currentCPU,
                    elapsedNanoseconds: elapsedNanoseconds,
                    maxLogicalCPUs: logicalCPUs
                )
            } else {
                cpuPercent = nil
            }

            let arguments: [String]
            if Self.shouldSkipProcArgsRead(executablePath: path) {
                arguments = []
            } else {
                arguments = AgentProcessDarwinProbe.readArgumentsInMemory(pid: pid)
            }

            // Only inspect stdio pipes for `ppid == 1` candidate processes to keep overhead minimal.
            let hasActivePipe: Bool
            if parentPID == 1,
               let classification = Self.classifyProcess(
                name: name,
                executablePath: path,
                rawArguments: arguments,
                hasControllingTTY: AgentProcessDarwinProbe.hasActiveControllingTTY(
                    controllingTTYDevice: info.e_tdev,
                    controllingTTYProcessGroupID: info.e_tpgid
                )
               ),
               classification.role != .agentHost {
                hasActivePipe = AgentProcessDarwinProbe.hasActiveExternalStdioPipe(pid: pid)
            } else {
                hasActivePipe = false
            }

            rawRecords.append(
                AgentProcessRawRecord(
                    pid: pid,
                    parentPID: parentPID,
                    processGroupID: Int32(bitPattern: info.pbi_pgid),
                    ownerUserID: ownerUID,
                    flags: info.pbi_flags,
                    controllingTTYDevice: info.e_tdev,
                    controllingTTYProcessGroupID: info.e_tpgid,
                    startSeconds: info.pbi_start_tvsec,
                    startMicroseconds: info.pbi_start_tvusec,
                    processName: name,
                    executablePath: path,
                    rawArguments: arguments,
                    physicalFootprintBytes: usage.physicalFootprint,
                    residentBytes: usage.resident,
                    cpuPercent: cpuPercent,
                    hasActiveParentPipe: hasActivePipe
                )
            )
        }

        let launchAgents = Self.captureLaunchAgents(
            currentUserID: currentUserID,
            homeDirectory: homeDirectory
        )

        return buildSnapshot(
            rawProcesses: rawRecords,
            launchAgents: launchAgents,
            orphanMinimumAgeSeconds: orphanMinimumAgeSeconds,
            now: now
        )
    }

    /// Pure deterministic topology builder — designed for direct unit testing
    /// with dependency-injected process records and LaunchAgent snapshots.
    public func buildSnapshot(
        rawProcesses: [AgentProcessRawRecord],
        launchAgents: AgentLaunchAgentInventory,
        orphanMinimumAgeSeconds: TimeInterval = AgentProcessTopologyScanner.defaultOrphanMinimumAgeSeconds,
        now: Date = Date()
    ) -> AgentProcessTopologySnapshot {
        let effectiveThreshold = max(0, orphanMinimumAgeSeconds.isFinite ? orphanMinimumAgeSeconds : Self.defaultOrphanMinimumAgeSeconds)
        let byPID = Dictionary(
            rawProcesses.map { ($0.pid, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Track TTY device usage across current-user processes so we can
        // distinguish live controlling TTYs from stale detached descriptors.
        var ttyProcessCounts: [UInt32: Int] = [:]
        var currentUserProcessCount = 0
        for record in byPID.values where record.ownerUserID == currentUserID {
            currentUserProcessCount += 1
            if record.controllingTTYDevice != 0
                && record.controllingTTYDevice != AgentProcessSafetyGuard.noTTYDevice {
                ttyProcessCounts[record.controllingTTYDevice, default: 0] += 1
            }
        }

        func recordHasControllingTTY(_ record: AgentProcessRawRecord) -> Bool {
            let sharedCount = ttyProcessCounts[record.controllingTTYDevice] ?? 0
            return AgentProcessDarwinProbe.hasActiveControllingTTY(
                controllingTTYDevice: record.controllingTTYDevice,
                controllingTTYProcessGroupID: record.controllingTTYProcessGroupID,
                otherLiveProcessesShareTTY: sharedCount > 1
            )
        }

        let launchAgentByPID: [Int32: AgentLaunchAgentRecord] = Dictionary(
            launchAgents.records.compactMap { entry in
                entry.processID.map { ($0, entry) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        var nodes: [AgentProcessNode] = []

        for record in byPID.values where record.ownerUserID == currentUserID {
            guard record.pid > 1 else { continue }
            let hasTTY = recordHasControllingTTY(record)

            guard let classification = Self.classifyProcess(
                name: record.processName,
                executablePath: record.executablePath,
                rawArguments: record.rawArguments,
                hasControllingTTY: hasTTY
            ) else {
                continue
            }

            let startDate = Date(
                timeIntervalSince1970: TimeInterval(record.startSeconds)
                    + TimeInterval(record.startMicroseconds) / 1_000_000.0
            )
            let ageSeconds = max(0, now.timeIntervalSince(startDate))

            let ancestorResolution = resolveAncestors(
                for: record,
                byPID: byPID,
                hasControllingTTY: recordHasControllingTTY
            )

            let matchedLaunchAgent = Self.matchLaunchAgent(
                for: record,
                byPID: launchAgentByPID,
                allLaunchAgents: launchAgents.records
            )

            let isSelfOrProtected = record.pid == currentProcessID
                || protectedAncestorPIDs.contains(record.pid)
                || (record.flags & UInt32(PROC_FLAG_SYSTEM)) != 0
                || AgentProcessSafetyGuard.isCriticalSystemProcess(
                    name: record.processName,
                    executablePath: record.executablePath
                )

            let disposition: AgentProcessDisposition
            var launchAgentLabel: String? = nil
            var anchorHostPID: Int32? = ancestorResolution.anchorHostPID
            var anchorHostName: String? = ancestorResolution.anchorHostName
            var isWithinGracePeriod = false
            let reason: String
            let impact: String

            if classification.role == .agentHost {
                disposition = .activeAttached
                anchorHostPID = record.pid
                anchorHostName = classification.displayName
                reason = "当前运行中的 Agent 宿主进程，锁定保护。"
                impact = "宿主应用受保护，不通过孤儿回收器结束。"
            } else if isSelfOrProtected {
                disposition = .activeAttached
                reason = "受 CleanNest 安全策略保护的系统或自身关联进程，锁定保护。"
                impact = "受系统或自身边界保护，禁止结束。"
            } else if record.parentPID > 1 {
                disposition = .activeAttached
                if let hostName = anchorHostName, let hostPID = anchorHostPID {
                    reason = CoreText.format("由 %@ (PID %@) 活跃挂载，锁定保护。", "\(hostName)", "\(hostPID)")
                } else {
                    reason = CoreText.format("父进程 (PID %@) 仍在运行，属于活跃子进程，锁定保护。", "\(record.parentPID)")
                }
                impact = "仍挂载在活跃父进程下，结束会中断正在进行的 Agent 会话。"
            } else if let agent = matchedLaunchAgent {
                disposition = .managedService
                launchAgentLabel = agent.label
                anchorHostPID = nil
                anchorHostName = nil
                reason = CoreText.format("由 launchd 服务 %@ 托管，属于受管守护进程，不视为崩溃孤儿。", "\(agent.label)")
                impact = "受 launchd 托管；直接结束进程可能被自动拉起，请前往守护服务管理。"
            } else if !launchAgents.querySucceeded {
                disposition = .managedService
                anchorHostPID = nil
                anchorHostName = nil
                reason = "未能完成 launchctl 守护服务核验，按 fail-closed 原则暂归为受管守护，禁止误判为孤儿。"
                impact = "守护服务核验未完成，暂不提供回收操作。"
            } else if hasTTY {
                disposition = .activeAttached
                if anchorHostName == nil {
                    anchorHostName = "交互式终端 (TTY)"
                }
                reason = "仍绑定活跃控制终端（TTY），不视为孤儿进程，锁定保护。"
                impact = "该进程关联终端会话，结束会中断终端任务。"
            } else if record.hasActiveParentPipe {
                disposition = .activeAttached
                if anchorHostName == nil {
                    anchorHostName = "活跃管道宿主"
                }
                reason = "标准输入/输出管道仍连接着存活的宿主进程，锁定保护。"
                impact = "仍有活跃宿主通过管道与该进程通信，结束会中断工具调用。"
            } else if ageSeconds < effectiveThreshold {
                disposition = .activeAttached
                isWithinGracePeriod = true
                let remaining = max(1, Int(ceil((effectiveThreshold - ageSeconds) / 60.0)))
                reason = CoreText.format("已由 launchd 收养，但仅运行 %@（未满 %@ 观察期，还需约 %@ 分钟），暂锁定保护。", "\(AgentProcessNode.formatDuration(ageSeconds))", "\(AgentProcessNode.formatDuration(effectiveThreshold))", "\(remaining)")
                impact = "处于新近脱离观察期，暂不建议回收。"
            } else if record.executablePath == nil || record.executablePath?.isEmpty == true {
                disposition = .managedService
                reason = "未能获取可执行文件路径，无法完成四元组防复用校验，按 fail-closed 原则暂不开放回收。"
                impact = "缺少可执行路径证据，不提供回收操作。"
            } else {
                disposition = .orphanedCandidate
                anchorHostPID = nil
                anchorHostName = nil
                reason = CoreText.format("原父进程已退出并由 launchd 收养，无活跃控制终端与父管道，已持续孤立 %@，且精确命中已验证 %@ 特征。", "\(AgentProcessNode.formatDuration(ageSeconds))", "\(classification.role.displayName)")
                impact = Self.terminationImpact(for: classification.role, displayName: classification.displayName)
            }

            let redactedSummary = CommandArgumentRedactor.sanitizedCommandSummary(
                executablePath: record.executablePath,
                arguments: record.rawArguments,
                homeDirectory: homeDirectory
            )

            let fingerprint = record.executablePath.flatMap { path in
                path.isEmpty ? nil : AgentProcessPathFingerprint.sha256(path)
            }

            nodes.append(
                AgentProcessNode(
                    pid: record.pid,
                    parentPID: record.parentPID,
                    processGroupID: record.processGroupID,
                    ownerUserID: record.ownerUserID,
                    startSeconds: record.startSeconds,
                    startMicroseconds: record.startMicroseconds,
                    name: record.processName,
                    displayName: classification.displayName,
                    executablePath: record.executablePath,
                    executablePathFingerprint: fingerprint,
                    role: classification.role,
                    disposition: disposition,
                    matchedSignature: classification.signature,
                    packageHint: classification.packageHint,
                    redactedCommandSummary: redactedSummary,
                    physicalFootprintBytes: record.physicalFootprintBytes,
                    residentBytes: record.residentBytes,
                    cpuPercent: record.cpuPercent,
                    ageSeconds: ageSeconds,
                    hasControllingTTY: hasTTY,
                    hasActiveParentPipe: record.hasActiveParentPipe,
                    isWithinOrphanGracePeriod: isWithinGracePeriod,
                    anchorHostPID: anchorHostPID,
                    anchorHostName: anchorHostName,
                    ancestorChain: ancestorResolution.chain,
                    launchAgentLabel: launchAgentLabel,
                    reason: reason,
                    terminationImpact: impact,
                    homeDirectory: homeDirectory
                )
            )
        }

        // Propagate orphan status downward along the process tree: if a parent
        // or anchor host process is itself an orphaned candidate (for example,
        // a PPID=1 Headless Chrome root), its direct Helper descendants belong
        // to the same orphaned tree rather than being protected as active.
        if launchAgents.querySucceeded {
            var orphanPIDs = Set(
                nodes.filter { $0.disposition == .orphanedCandidate }.map(\.pid)
            )
            for _ in 0..<16 {
                var promotedAny = false
                for index in nodes.indices {
                    let node = nodes[index]
                    guard node.disposition == .activeAttached,
                          node.role != .agentHost,
                          !node.hasControllingTTY,
                          !node.isWithinOrphanGracePeriod,
                          node.launchAgentLabel == nil,
                          node.pid != currentProcessID,
                          !protectedAncestorPIDs.contains(node.pid),
                          let execPath = node.executablePath, !execPath.isEmpty,
                          !AgentProcessSafetyGuard.isCriticalSystemProcess(
                              name: node.name,
                              executablePath: execPath
                          ) else {
                        continue
                    }
                    let parentIsOrphan = orphanPIDs.contains(node.parentPID)
                    let anchorIsOrphan = node.anchorHostPID.map { orphanPIDs.contains($0) } ?? false
                    guard parentIsOrphan || anchorIsOrphan else { continue }

                    let orphanRootPID = parentIsOrphan ? node.parentPID : (node.anchorHostPID ?? node.parentPID)
                    let promotedReason = CoreText.format(
                        "所属父/宿主进程 (PID %@) 已被判为孤儿进程，归入同一孤儿进程树可一并回收。",
                        "\(orphanRootPID)"
                    )
                    nodes[index] = AgentProcessNode(
                        pid: node.pid,
                        parentPID: node.parentPID,
                        processGroupID: node.processGroupID,
                        ownerUserID: node.ownerUserID,
                        startSeconds: node.startSeconds,
                        startMicroseconds: node.startMicroseconds,
                        name: node.name,
                        displayName: node.displayName,
                        executablePath: node.executablePath,
                        executablePathFingerprint: node.executablePathFingerprint,
                        role: node.role,
                        disposition: .orphanedCandidate,
                        matchedSignature: node.matchedSignature,
                        packageHint: node.packageHint,
                        redactedCommandSummary: node.redactedCommandSummary,
                        physicalFootprintBytes: node.physicalFootprintBytes,
                        residentBytes: node.residentBytes,
                        cpuPercent: node.cpuPercent,
                        ageSeconds: node.ageSeconds,
                        hasControllingTTY: node.hasControllingTTY,
                        hasActiveParentPipe: node.hasActiveParentPipe,
                        isWithinOrphanGracePeriod: node.isWithinOrphanGracePeriod,
                        anchorHostPID: nil,
                        anchorHostName: nil,
                        ancestorChain: node.ancestorChain,
                        launchAgentLabel: nil,
                        reason: promotedReason,
                        terminationImpact: Self.terminationImpact(for: node.role, displayName: node.displayName),
                        homeDirectory: homeDirectory
                    )
                    orphanPIDs.insert(node.pid)
                    promotedAny = true
                }
                if !promotedAny { break }
            }
        }

        nodes.sort(by: Self.sortNodes)
        let hostGroups = Self.buildHostGroups(from: nodes)
        let orphanCount = nodes.filter { $0.disposition == .orphanedCandidate }.count
        let activeCount = nodes.filter { $0.disposition == .activeAttached }.count
        let managedCount = nodes.filter { $0.disposition == .managedService }.count

        let diagnostic: String
        if !launchAgents.querySucceeded {
            diagnostic = CoreText.format("launchctl 守护核验失败（已按 fail-closed 禁用孤儿判定）；共识别 %@ 个相关进程。", "\(nodes.count)")
        } else if orphanCount > 0 {
            let reclaimable = CleanNestFormatting.memoryBytes(
                nodes.filter { $0.disposition == .orphanedCandidate }
                    .reduce(0) { $0 + $1.physicalFootprintBytes }
            )
            diagnostic = CoreText.format("发现 %@ 个可审慎回收的孤儿进程（约 %@ 物理内存），另有 %@ 个活跃挂载进程与 %@ 个受管守护进程。", "\(orphanCount)", "\(reclaimable)", "\(activeCount)", "\(managedCount)")
        } else if nodes.isEmpty {
            diagnostic = "当前未发现运行中的 Agent 宿主、MCP 服务或无头浏览器进程。"
        } else {
            diagnostic = CoreText.format("当前发现 %@ 个活跃挂载进程与 %@ 个受管守护进程，未发现孤儿候选进程。", "\(activeCount)", "\(managedCount)")
        }

        return AgentProcessTopologySnapshot(
            capturedAt: now,
            nodes: nodes,
            hostGroups: hostGroups,
            orphanMinimumAgeSeconds: effectiveThreshold,
            totalScannedProcessCount: currentUserProcessCount,
            launchAgentQuerySucceeded: launchAgents.querySucceeded,
            diagnostic: diagnostic
        )
    }

    // MARK: - LaunchAgent Discovery & Parsing

    /// Parses `launchctl print gui/<uid>` output strictly inside the
    /// `services = { ... }` block (ignoring `unmanaged processes = { ... }`,
    /// `endpoints = { ... }`, and `disabled services = { ... }`), or flat
    /// `launchctl list` output when no section header is present.
    public static func parseLaunchctlServicesOutput(_ output: String) -> [AgentLaunchAgentRecord] {
        LaunchdServiceListParser.parse(output).map { row in
            AgentLaunchAgentRecord(
                label: row.label,
                processID: row.processID,
                programPath: nil,
                programArguments: [],
                isUserDomain: true
            )
        }
    }

    private static func captureLaunchAgents(
        currentUserID: UInt32,
        homeDirectory: String
    ) -> AgentLaunchAgentInventory {
        let domain = "gui/\(currentUserID)"
        var listResult = runBoundedLaunchctl(arguments: ["print", domain], timeoutSeconds: 2.0)
        if listResult.exitCode != 0 {
            listResult = runBoundedLaunchctl(arguments: ["list"], timeoutSeconds: 2.0)
        }

        let querySucceeded = listResult.exitCode == 0
        let runningJobs = querySucceeded ? parseLaunchctlServicesOutput(listResult.output) : []
        let runningByLabel = Dictionary(
            runningJobs.map { ($0.label, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var merged: [AgentLaunchAgentRecord] = []
        var representedLabels = Set<String>()

        let roots: [(URL, Bool)] = [
            (URL(fileURLWithPath: homeDirectory).appendingPathComponent("Library/LaunchAgents", isDirectory: true), true),
            (URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true), false)
        ]

        for (root, isUserDomain) in roots {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )) ?? []

            for url in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).prefix(2_048) {
                guard url.pathExtension.lowercased() == "plist",
                      let parsed = readLaunchAgentPlist(
                        at: url,
                        root: root,
                        isUserDomain: isUserDomain,
                        runningByLabel: runningByLabel
                      ) else { continue }
                merged.append(parsed)
                representedLabels.insert(parsed.label)
            }
        }

        for job in runningJobs where !representedLabels.contains(job.label) {
            // Skip LaunchServices GUI app entries (`application.<bundleID>...`) unless
            // backed by a LaunchAgent plist above, so GUI apps remain normal hosts.
            if job.label.hasPrefix("application.") { continue }
            merged.append(job)
        }

        return AgentLaunchAgentInventory(records: merged, querySucceeded: querySucceeded)
    }

    private static func readLaunchAgentPlist(
        at url: URL,
        root: URL,
        isUserDomain: Bool,
        runningByLabel: [String: AgentLaunchAgentRecord]
    ) -> AgentLaunchAgentRecord? {
        guard url.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL,
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              (values.fileSize ?? 0) <= 524_288,
              case .success(let fields) = LaunchdPlistAllowlistReader.read(
                at: url,
                maximumFileBytes: 524_288,
                argumentPolicy: .all(maximumCount: 64, maximumBytesEach: 4_096)
              ),
              let label = fields.label,
              LocalModelSupervisorControlPolicy.isSafeLabel(label) else {
            return nil
        }

        let programArguments = fields.programArguments
        let programPath = fields.program ?? programArguments.first
        let running = runningByLabel[label]
        return AgentLaunchAgentRecord(
            label: label,
            processID: running?.processID,
            programPath: programPath,
            programArguments: programArguments,
            isUserDomain: isUserDomain
        )
    }

    private static func runBoundedLaunchctl(
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) -> (exitCode: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return (-1, "")
        }

        final class Box: @unchecked Sendable {
            var data = Data()
            var exitCode: Int32 = -1
        }
        let box = Box()
        let semaphore = DispatchSemaphore(value: 0)

        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            box.exitCode = process.terminationStatus
            semaphore.signal()
        }

        let waitResult = semaphore.wait(timeout: .now() + max(0.2, timeoutSeconds))
        if waitResult == .timedOut {
            if process.isRunning {
                process.terminate()
            }
            return (-1, "")
        }

        guard box.data.count <= 4 * 1_024 * 1_024 else {
            return (-1, "")
        }
        return (box.exitCode, String(decoding: box.data, as: UTF8.self))
    }

    private static let genericRuntimeExecutables: Set<String> = [
        "sh", "bash", "zsh", "fish", "env",
        "node", "bun", "deno", "npx", "bunx", "tsx",
        "python", "python3", "uv", "uvx", "ruby", "perl", "java"
    ]

    private static func matchLaunchAgent(
        for record: AgentProcessRawRecord,
        byPID: [Int32: AgentLaunchAgentRecord],
        allLaunchAgents: [AgentLaunchAgentRecord]
    ) -> AgentLaunchAgentRecord? {
        // 1. Exact running PID match from launchctl services table.
        if let exact = byPID[record.pid], !exact.label.hasPrefix("application.") {
            return exact
        }

        // 2. Program/ProgramArguments exact match against registered LaunchAgent plists.
        guard let execPath = record.executablePath, !execPath.isEmpty else { return nil }
        let execBasename = URL(fileURLWithPath: execPath).lastPathComponent.lowercased()

        for agent in allLaunchAgents {
            if agent.label.hasPrefix("application.") { continue }
            guard let agentProgram = agent.programPath, !agentProgram.isEmpty else { continue }
            let agentBasename = URL(fileURLWithPath: agentProgram).lastPathComponent.lowercased()

            let programMatches = agentProgram == execPath || agentBasename == execBasename
            guard programMatches else { continue }

            // Non-generic dedicated binary (e.g. `/opt/homebrew/bin/ollama`, `/usr/local/bin/my-mcp-daemon`)
            if !genericRuntimeExecutables.contains(execBasename) && !execBasename.hasPrefix("python3.") {
                return agent
            }

            // Generic runtime (`node`/`python3`/`uvx`/`npx`): require at least one specific
            // script/package argument from the plist to match the live process's arguments.
            let plistTargetArgs = agent.programArguments.dropFirst().filter { !$0.hasPrefix("-") && !$0.isEmpty }
            if !plistTargetArgs.isEmpty {
                let liveArgSet = Set(record.rawArguments.dropFirst())
                if plistTargetArgs.allSatisfy({ liveArgSet.contains($0) }) {
                    return agent
                }
            }
        }

        return nil
    }

    // MARK: - Ancestor Chain Resolution

    private struct AncestorResolution {
        let chain: [AgentProcessAncestor]
        let anchorHostPID: Int32?
        let anchorHostName: String?
    }

    private func resolveAncestors(
        for record: AgentProcessRawRecord,
        byPID: [Int32: AgentProcessRawRecord],
        hasControllingTTY: (AgentProcessRawRecord) -> Bool
    ) -> AncestorResolution {
        var chain: [AgentProcessAncestor] = []
        var visited = Set<Int32>([record.pid])
        var cursor = record.parentPID

        var nearestAIHost: (pid: Int32, name: String, isHelper: Bool)?
        var topLevelAIHost: (pid: Int32, name: String)?
        var nearestTerminalApp: (pid: Int32, name: String)?
        var nearestInteractiveShell: (pid: Int32, name: String)?
        var immediateParent: (pid: Int32, name: String)?

        for _ in 0..<64 {
            guard cursor > 0 else { break }
            if cursor == 1 {
                chain.append(AgentProcessAncestor(pid: 1, name: "launchd"))
                break
            }
            guard visited.insert(cursor).inserted else { break }
            guard let ancestor = byPID[cursor] else {
                chain.append(AgentProcessAncestor(pid: cursor, name: "pid-\(cursor)"))
                if immediateParent == nil {
                    immediateParent = (cursor, "pid-\(cursor)")
                }
                break
            }

            let ancestorHasTTY = hasControllingTTY(ancestor)
            let hostMatch = Self.matchKnownHostAnchor(
                name: ancestor.processName,
                executablePath: ancestor.executablePath,
                rawArguments: ancestor.rawArguments,
                hasControllingTTY: ancestorHasTTY
            )
            let isInteractiveShell = Self.isInteractiveShell(
                name: ancestor.processName,
                executablePath: ancestor.executablePath,
                hasControllingTTY: ancestorHasTTY
            )

            let displayName = hostMatch?.name ?? ancestor.processName
            chain.append(
                AgentProcessAncestor(
                    pid: ancestor.pid,
                    name: displayName,
                    isKnownHost: hostMatch?.isAIHost == true,
                    isInteractiveTerminal: hostMatch?.isTerminalApp == true || isInteractiveShell
                )
            )

            if immediateParent == nil {
                immediateParent = (ancestor.pid, displayName)
            }

            if let hostMatch {
                if hostMatch.isAIHost {
                    if nearestAIHost == nil {
                        nearestAIHost = (ancestor.pid, hostMatch.name, hostMatch.isHelperProcess)
                    }
                    // Prefer the main app PID over an intermediate Electron Helper PID of the same app
                    if !hostMatch.isHelperProcess && (topLevelAIHost == nil || topLevelAIHost?.name == hostMatch.name) {
                        topLevelAIHost = (ancestor.pid, hostMatch.name)
                    }
                } else if hostMatch.isTerminalApp, nearestTerminalApp == nil {
                    nearestTerminalApp = (ancestor.pid, hostMatch.name)
                }
            } else if isInteractiveShell, nearestInteractiveShell == nil {
                nearestInteractiveShell = (ancestor.pid, "\(Self.normalizedShellName(ancestor.processName)) (TTY)")
            }

            cursor = ancestor.parentPID
        }

        let resolvedHost: (pid: Int32, name: String)?
        if let aiHost = nearestAIHost {
            if aiHost.isHelper, let mainHost = topLevelAIHost, mainHost.name == aiHost.name {
                resolvedHost = mainHost
            } else {
                resolvedHost = (aiHost.pid, aiHost.name)
            }
        } else if let terminal = nearestTerminalApp {
            resolvedHost = terminal
        } else if let shell = nearestInteractiveShell {
            resolvedHost = shell
        } else if record.parentPID > 1 {
            resolvedHost = immediateParent
        } else {
            resolvedHost = nil
        }

        return AncestorResolution(
            chain: chain,
            anchorHostPID: resolvedHost?.pid,
            anchorHostName: resolvedHost?.name
        )
    }

    // MARK: - Verified Signature & Host Classification (Strict Fail-Closed Allowlist)

    private static func shouldSkipProcArgsRead(executablePath: String?) -> Bool {
        guard let path = executablePath?.lowercased() else { return false }
        if path.hasPrefix("/system/library/") { return true }
        if path.hasPrefix("/system/applications/") { return true }
        return false
    }

    private static func classifyProcess(
        name: String,
        executablePath: String?,
        rawArguments: [String],
        hasControllingTTY: Bool
    ) -> SignatureClassification? {
        // Never classify CleanNest itself or local model servers as orphanable MCPs.
        if isExcludedLocalModelRuntime(name: name, executablePath: executablePath, rawArguments: rawArguments) {
            return nil
        }

        // 1. Check explicit MCP Server signatures first (e.g., `codex mcp-server`,
        //    `claude mcp serve`, `@modelcontextprotocol/*`, `mcp-server-*`, `@playwright/mcp`).
        if let mcp = matchMCPServer(name: name, executablePath: executablePath, rawArguments: rawArguments) {
            return mcp
        }

        // 2. Check explicit headless/non-interactive Agent Worker signatures
        //    (e.g., `claude --print`, `codex exec`, `antigravity-acp`, `cursor-agent`).
        if let worker = matchAgentWorker(name: name, executablePath: executablePath, rawArguments: rawArguments) {
            return worker
        }

        // 3. Check explicit Headless Browser / Automation signatures
        //    (never normal desktop Chrome/Safari/Firefox).
        if let browser = matchHeadlessBrowser(name: name, executablePath: executablePath, rawArguments: rawArguments) {
            return browser
        }

        // 4. Check primary AI Agent Hosts (main app processes and interactive AI CLIs).
        if let host = matchKnownHostAnchor(
            name: name,
            executablePath: executablePath,
            rawArguments: rawArguments,
            hasControllingTTY: hasControllingTTY
        ), host.isAIHost, !host.isHelperProcess {
            return SignatureClassification(
                role: .agentHost,
                displayName: host.name,
                packageHint: nil,
                signature: host.signature
            )
        }

        return nil
    }

    private static func isExcludedLocalModelRuntime(
        name: String,
        executablePath: String?,
        rawArguments: [String]
    ) -> Bool {
        let execLower = executableBasename(name: name, executablePath: executablePath)
        let localModelBinaries: Set<String> = [
            "ollama", "omlx", "omlx-server", "mlx-serve", "mlx-lm-server",
            "llama-server", "llama_server", "lm-studio", "lmstudio"
        ]
        if localModelBinaries.contains(execLower) { return true }
        if let loweredPath = executablePath?.lowercased(),
           loweredPath.contains("/ollama.app/") || loweredPath.contains("/lm studio.app/") {
            return true
        }
        if isPythonRunner(execLower) {
            let loweredArgs = rawArguments.dropFirst().map { $0.lowercased() }
            if loweredArgs.contains(where: {
                $0 == "mlx_lm.server" || $0 == "mlx-lm-server" || $0 == "mlx-serve"
                    || $0 == "omlx" || $0.hasSuffix("/mlx_lm/server.py")
            }) {
                return true
            }
        }
        return false
    }

    private static func matchKnownHostAnchor(
        name: String,
        executablePath: String?,
        rawArguments: [String],
        hasControllingTTY: Bool
    ) -> HostMatch? {
        if let appBundle = applicationBundle(from: executablePath) {
            let loweredApp = appBundle.appName.lowercased()
            switch loweredApp {
            case "claude":
                return HostMatch(name: "Claude", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:claude")
            case "codex":
                return HostMatch(name: "Codex", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:codex")
            case "cursor":
                return HostMatch(name: "Cursor", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:cursor")
            case "windsurf":
                return HostMatch(name: "Windsurf", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:windsurf")
            case "antigravity":
                return HostMatch(name: "Antigravity", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:antigravity")
            case "t3 code", "t3code":
                return HostMatch(name: "T3 Code", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:t3-code")
            case "zed", "zed preview":
                return HostMatch(name: "Zed", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:zed")
            case "visual studio code", "visual studio code - insiders", "code", "code - insiders":
                return HostMatch(name: "VS Code", isAIHost: true, isTerminalApp: false, isHelperProcess: appBundle.isHelper, signature: "host:app:vscode")
            case "terminal":
                return HostMatch(name: "Terminal", isAIHost: false, isTerminalApp: true, isHelperProcess: appBundle.isHelper, signature: "host:terminal:terminal")
            case "iterm", "iterm2":
                return HostMatch(name: "iTerm2", isAIHost: false, isTerminalApp: true, isHelperProcess: appBundle.isHelper, signature: "host:terminal:iterm2")
            case "ghostty":
                return HostMatch(name: "Ghostty", isAIHost: false, isTerminalApp: true, isHelperProcess: appBundle.isHelper, signature: "host:terminal:ghostty")
            case "warp", "warpterminal":
                return HostMatch(name: "Warp", isAIHost: false, isTerminalApp: true, isHelperProcess: appBundle.isHelper, signature: "host:terminal:warp")
            case "alacritty":
                return HostMatch(name: "Alacritty", isAIHost: false, isTerminalApp: true, isHelperProcess: appBundle.isHelper, signature: "host:terminal:alacritty")
            case "kitty":
                return HostMatch(name: "kitty", isAIHost: false, isTerminalApp: true, isHelperProcess: appBundle.isHelper, signature: "host:terminal:kitty")
            case "wezterm":
                return HostMatch(name: "WezTerm", isAIHost: false, isTerminalApp: true, isHelperProcess: appBundle.isHelper, signature: "host:terminal:wezterm")
            default:
                break
            }
        }

        let execLower = executableBasename(name: name, executablePath: executablePath)
        let loweredName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Interactive AI CLI hosts
        if execLower == "claude" || loweredName == "claude" || matchesNodeCLITarget(execLower: execLower, rawArguments: rawArguments, targets: ["@anthropic-ai/claude-code", "claude-code", "claude"]) {
            return HostMatch(name: "Claude Code", isAIHost: true, isTerminalApp: false, isHelperProcess: false, signature: "host:cli:claude")
        }
        if execLower == "codex" || loweredName == "codex" || matchesNodeCLITarget(execLower: execLower, rawArguments: rawArguments, targets: ["@openai/codex", "codex"]) {
            return HostMatch(name: "Codex CLI", isAIHost: true, isTerminalApp: false, isHelperProcess: false, signature: "host:cli:codex")
        }
        if execLower == "t3-code" || execLower == "t3code" {
            return HostMatch(name: "T3 Code", isAIHost: true, isTerminalApp: false, isHelperProcess: false, signature: "host:cli:t3-code")
        }
        if execLower == "agy" || execLower == "antigravity" {
            return HostMatch(name: "Antigravity", isAIHost: true, isTerminalApp: false, isHelperProcess: false, signature: "host:cli:antigravity")
        }
        if execLower == "zed" {
            return HostMatch(name: "Zed", isAIHost: true, isTerminalApp: false, isHelperProcess: false, signature: "host:cli:zed")
        }
        if execLower == "code-tunnel" {
            return HostMatch(name: "VS Code", isAIHost: true, isTerminalApp: false, isHelperProcess: false, signature: "host:cli:vscode")
        }

        // Terminal CLI / multiplexer anchors
        switch execLower {
        case "ghostty":
            return HostMatch(name: "Ghostty", isAIHost: false, isTerminalApp: true, isHelperProcess: false, signature: "host:terminal:ghostty")
        case "warp", "warpterminal":
            return HostMatch(name: "Warp", isAIHost: false, isTerminalApp: true, isHelperProcess: false, signature: "host:terminal:warp")
        case "iterm2", "itermserver":
            return HostMatch(name: "iTerm2", isAIHost: false, isTerminalApp: true, isHelperProcess: false, signature: "host:terminal:iterm2")
        case "alacritty":
            return HostMatch(name: "Alacritty", isAIHost: false, isTerminalApp: true, isHelperProcess: false, signature: "host:terminal:alacritty")
        case "kitty":
            return HostMatch(name: "kitty", isAIHost: false, isTerminalApp: true, isHelperProcess: false, signature: "host:terminal:kitty")
        case "wezterm-gui":
            return HostMatch(name: "WezTerm", isAIHost: false, isTerminalApp: true, isHelperProcess: false, signature: "host:terminal:wezterm")
        case "tmux", "zellij", "screen":
            if hasControllingTTY || execLower == "tmux" || execLower == "zellij" {
                return HostMatch(name: execLower, isAIHost: false, isTerminalApp: true, isHelperProcess: false, signature: "host:multiplexer:\(execLower)")
            }
        default:
            break
        }

        return nil
    }

    private static let interactiveShellNames: Set<String> = [
        "zsh", "bash", "fish", "sh", "tcsh", "csh", "ksh", "nu", "nushell", "pwsh", "elvish"
    ]

    private static func normalizedShellName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("-") ? String(trimmed.dropFirst()) : trimmed
    }

    private static func isInteractiveShell(
        name: String,
        executablePath: String?,
        hasControllingTTY: Bool
    ) -> Bool {
        guard hasControllingTTY else { return false }
        let shellName = normalizedShellName(name).lowercased()
        if interactiveShellNames.contains(shellName) { return true }
        if let executablePath {
            let execName = URL(fileURLWithPath: executablePath).lastPathComponent.lowercased()
            if interactiveShellNames.contains(execName) { return true }
        }
        return false
    }

    // MARK: - Verified MCP Server Matcher

    private static func matchMCPServer(
        name: String,
        executablePath: String?,
        rawArguments: [String]
    ) -> SignatureClassification? {
        let execLower = executableBasename(name: name, executablePath: executablePath)

        // Unwrap `/usr/bin/env [VAR=VAL ...] <innerCmd> ...`
        let effective = unwrapEnvInvocation(
            execLower: execLower,
            executablePath: executablePath,
            rawArguments: rawArguments
        )

        // 1. Direct MCP CLI subcommands (`claude mcp serve`, `codex mcp-server`, `codex mcp`)
        if effective.execLower == "codex" || matchesNodeCLITarget(execLower: effective.execLower, rawArguments: effective.arguments, targets: ["@openai/codex", "codex"]) {
            let subcommands = positionalTokens(from: effective.arguments, skipCount: effective.execLower == "codex" ? 1 : 2)
            if let first = subcommands.first?.lowercased(),
               first == "mcp-server" || first == "mcp" {
                return SignatureClassification(
                    role: .mcpServer,
                    displayName: "Codex MCP Server",
                    packageHint: "codex-mcp-server",
                    signature: "mcp:cli:codex-mcp-server"
                )
            }
        }
        if effective.execLower == "claude" || matchesNodeCLITarget(execLower: effective.execLower, rawArguments: effective.arguments, targets: ["@anthropic-ai/claude-code", "claude-code", "claude"]) {
            let subcommands = positionalTokens(from: effective.arguments, skipCount: effective.execLower == "claude" ? 1 : 2)
            if subcommands.count >= 2,
               subcommands[0].lowercased() == "mcp",
               subcommands[1].lowercased() == "serve" {
                return SignatureClassification(
                    role: .mcpServer,
                    displayName: "Claude MCP Server",
                    packageHint: "claude-mcp-serve",
                    signature: "mcp:cli:claude-mcp-serve"
                )
            }
        }

        // 2. Direct standalone MCP binary (e.g. `mcp-server-filesystem`, `github-mcp-server`, `mcp-remote`, `fastmcp`)
        if let directHint = extractVerifiedMCPToken(effective.execLower) {
            return SignatureClassification(
                role: .mcpServer,
                displayName: directHint,
                packageHint: directHint,
                signature: "mcp:binary:\(directHint)"
            )
        }

        // 3. Dedicated MCP executable path under known MCP tool directories
        if let rawPath = effective.executablePath,
           let pathHint = extractVerifiedMCPPackageFromPath(rawPath) {
            return SignatureClassification(
                role: .mcpServer,
                displayName: pathHint,
                packageHint: pathHint,
                signature: "mcp:path:\(pathHint)"
            )
        }

        // 4. Verified runners (`node`, `npx`, `bun`, `bunx`, `deno`, `tsx`, `uv`, `uvx`, `python`, `python3`, `pipx`)
        //    Inspect ONLY the runner's target package / script / module argument — NEVER arbitrary flag values.
        guard isSupportedScriptOrPackageRunner(effective.execLower) else {
            return nil
        }

        let targetTokens = extractRunnerTargetTokens(
            runner: effective.execLower,
            arguments: effective.arguments
        )
        for token in targetTokens {
            if let pkgHint = extractVerifiedMCPToken(token) ?? extractVerifiedMCPPackageFromPath(token) {
                return SignatureClassification(
                    role: .mcpServer,
                    displayName: pkgHint,
                    packageHint: pkgHint,
                    signature: "mcp:runner:\(effective.execLower):\(pkgHint)"
                )
            }
        }

        return nil
    }

    private static let exactMCPNames: Set<String> = [
        "mcp-server",
        "mcp_server",
        "mcp-remote",
        "mcp-proxy",
        "mcp-inspector",
        "fastmcp",
        "cleannestmcp"
    ]

    private static func extractVerifiedMCPToken(_ rawToken: String) -> String? {
        let trimmed = rawToken.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-") else { return nil }

        // Handle scoped npm packages like `@modelcontextprotocol/server-filesystem@1.0.0`
        // or `@playwright/mcp@latest` or `@upstash/context7-mcp`.
        if trimmed.hasPrefix("@") {
            let withoutVersion = stripPackageVersionSuffix(trimmed)
            let lowered = withoutVersion.lowercased()
            if lowered.hasPrefix("@modelcontextprotocol/")
                || lowered == "@playwright/mcp"
                || lowered.contains("/mcp-")
                || lowered.hasSuffix("/mcp")
                || lowered.hasSuffix("-mcp")
                || lowered.hasSuffix("-mcp-server") {
                return withoutVersion
            }
            return nil
        }

        // If it's a path, inspect ONLY its basename here (path-level package dirs are handled separately).
        let basename = trimmed.contains("/")
            ? URL(fileURLWithPath: trimmed).lastPathComponent
            : stripPackageVersionSuffix(trimmed)
        let lowered = basename.lowercased()
        let stem = stripScriptExtension(lowered)

        if exactMCPNames.contains(stem) {
            return basename
        }
        if stem.hasPrefix("mcp-server-") || stem.hasPrefix("mcp_server_") || stem.hasPrefix("mcp-server") {
            return basename
        }
        if stem.hasSuffix("-mcp-server") || stem.hasSuffix("_mcp_server") {
            return basename
        }
        if stem.hasSuffix("-mcp") || stem.hasSuffix("_mcp") {
            return basename
        }
        if stem.hasPrefix("mcp-") && stem.count > 4 {
            // Verified `mcp-*` package/tool prefix (e.g. `mcp-filesystem`, `mcp-playwright`, `mcp-fetch`)
            return basename
        }
        if stem.hasPrefix("mcp_") && stem.count > 4 {
            return basename
        }
        return nil
    }

    private static func extractVerifiedMCPPackageFromPath(_ rawPath: String) -> String? {
        let lowered = rawPath.lowercased()

        // Match `.../node_modules/@modelcontextprotocol/<pkg>/...`
        if let range = lowered.range(of: "/node_modules/@modelcontextprotocol/") {
            let remainder = rawPath[range.upperBound...]
            let packageName = remainder.split(separator: "/").first.map(String.init) ?? ""
            if !packageName.isEmpty {
                return "@modelcontextprotocol/\(packageName)"
            }
        }

        // Match `.../node_modules/@<scope>/<pkg>/...` where `<pkg>` is an MCP server package
        if let range = lowered.range(of: "/node_modules/@") {
            let parts = rawPath[range.upperBound...].split(separator: "/")
            if parts.count >= 2 {
                let scoped = "@\(parts[0])/\(parts[1])"
                if let verified = extractVerifiedMCPToken(scoped) {
                    return verified
                }
            }
        }

        // Match `.../node_modules/<pkg>/...` where `<pkg>` is a verified MCP package
        if let range = lowered.range(of: "/node_modules/") {
            let remainder = rawPath[range.upperBound...]
            let firstSegment = remainder.split(separator: "/").first.map(String.init) ?? ""
            if !firstSegment.isEmpty && firstSegment != ".bin" {
                if let verified = extractVerifiedMCPToken(firstSegment) {
                    return verified
                }
            }
        }

        // Match `.../uv/tools/<pkg>/...` or `.../pipx/venvs/<pkg>/...`
        for marker in ["/uv/tools/", "/pipx/venvs/", "/.npm/_npx/"] {
            if let range = lowered.range(of: marker) {
                let segments = rawPath[range.upperBound...].split(separator: "/").map(String.init)
                for segment in segments.prefix(3) {
                    if let verified = extractVerifiedMCPToken(segment) {
                        return verified
                    }
                }
            }
        }

        return nil
    }

    // MARK: - Verified Headless Browser Matcher

    private static let dedicatedHeadlessBinaries: Set<String> = [
        "chrome-headless-shell",
        "headless_shell",
        "chromedriver",
        "geckodriver",
        "safaridriver",
        "msedgedriver"
    ]

    private static let knownBrowserExecutables: Set<String> = [
        "chromium",
        "google chrome",
        "google chrome for testing",
        "chrome",
        "firefox",
        "webkit",
        "microsoft edge",
        "brave browser"
    ]

    private static func matchHeadlessBrowser(
        name: String,
        executablePath: String?,
        rawArguments: [String]
    ) -> SignatureClassification? {
        let execLower = executableBasename(name: name, executablePath: executablePath)
        let loweredPath = executablePath?.lowercased() ?? ""

        // 1. Dedicated headless / WebDriver binaries
        if dedicatedHeadlessBinaries.contains(execLower) {
            return SignatureClassification(
                role: .headlessBrowser,
                displayName: execLower == "headless_shell" ? "Chrome Headless Shell" : execLower,
                packageHint: execLower,
                signature: "browser:headless-binary:\(execLower)"
            )
        }

        // 2. Playwright driver / CLI runner (`playwright run-driver`, `playwright-core/cli.js`)
        if isSupportedScriptOrPackageRunner(execLower) || execLower == "playwright" {
            let targets = extractRunnerTargetTokens(runner: execLower, arguments: rawArguments)
            let joinedTargets = targets.map { $0.lowercased() }
            if execLower == "playwright"
                || joinedTargets.contains(where: {
                    $0.contains("playwright-core/cli.js")
                        || $0.contains("playwright/cli.js")
                        || $0.hasSuffix("/playwright")
                        || $0 == "playwright"
                        || $0.contains("/node_modules/playwright/")
                        || $0.contains("/node_modules/playwright-core/")
                }) {
                return SignatureClassification(
                    role: .headlessBrowser,
                    displayName: "Playwright Driver",
                    packageHint: "playwright",
                    signature: "browser:playwright-driver"
                )
            }
        }

        // 3. Browser binary ONLY with explicit Playwright/Puppeteer cache path OR explicit `--headless` flag
        //    (NEVER match normal desktop Chrome/Safari/Firefox browsing!).
        let isBrowserProcess = knownBrowserExecutables.contains(execLower)
            || loweredPath.contains("/chromium.app/")
            || loweredPath.contains("/google chrome.app/")
            || loweredPath.contains("/google chrome for testing.app/")
        guard isBrowserProcess else { return nil }

        // Avoid matching Electron/Chrome child helpers (`--type=renderer`, `--type=gpu-process`, etc.)
        // as standalone headless browsers when their parent browser is still alive? No: if a renderer
        // itself got orphaned (`ppid == 1`) from Playwright, keeping it detectable is fine; normal
        // desktop Chrome helpers never have `--headless` or `ms-playwright/` path anyway!
        let hasHeadlessFlag = rawArguments.contains { arg in
            let lowered = arg.lowercased()
            return lowered == "--headless" || lowered.hasPrefix("--headless=")
        }
        let isPlaywrightCache = loweredPath.contains("/ms-playwright/")
            || loweredPath.contains("/playwright-browsers/")
        let isPuppeteerCache = loweredPath.contains("/.cache/puppeteer/")
            || loweredPath.contains("/google chrome for testing.app/")

        if isPlaywrightCache {
            return SignatureClassification(
                role: .headlessBrowser,
                displayName: "Playwright Chromium",
                packageHint: "playwright-chromium",
                signature: "browser:playwright-cache"
            )
        }
        if isPuppeteerCache && (hasHeadlessFlag || rawArguments.contains(where: { $0.hasPrefix("--remote-debugging-") })) {
            return SignatureClassification(
                role: .headlessBrowser,
                displayName: "Puppeteer Headless Chrome",
                packageHint: "puppeteer-chrome",
                signature: "browser:puppeteer-headless"
            )
        }
        if hasHeadlessFlag {
            return SignatureClassification(
                role: .headlessBrowser,
                displayName: "Headless \(name)",
                packageHint: "headless-\(execLower)",
                signature: "browser:flag:headless:\(execLower)"
            )
        }

        return nil
    }

    // MARK: - Verified Agent Worker Matcher

    private static let dedicatedAgentWorkerBinaries: [String: String] = [
        "antigravity-acp": "Antigravity ACP Worker",
        "claude-code-worker": "Claude Code Worker",
        "codex-worker": "Codex Worker",
        "codex-acp": "Codex ACP Worker",
        "t3-code-worker": "T3 Code Worker",
        "cursor-agent": "Cursor Agent Worker",
        "windsurf-language-server": "Windsurf Language Server",
        "codeium_language_server": "Codeium Language Server",
        "copilot-language-server": "Copilot Language Server",
        "github-copilot-agent": "GitHub Copilot Agent",
        "cline-core": "Cline Agent Core",
        "goose-agent": "Goose Agent Worker",
        "amp-worker": "Amp Agent Worker",
        "opencode-worker": "OpenCode Worker"
    ]

    private static func matchAgentWorker(
        name: String,
        executablePath: String?,
        rawArguments: [String]
    ) -> SignatureClassification? {
        let execLower = executableBasename(name: name, executablePath: executablePath)
        let effective = unwrapEnvInvocation(
            execLower: execLower,
            executablePath: executablePath,
            rawArguments: rawArguments
        )

        if let label = dedicatedAgentWorkerBinaries[effective.execLower] {
            return SignatureClassification(
                role: .agentWorker,
                displayName: label,
                packageHint: effective.execLower,
                signature: "worker:binary:\(effective.execLower)"
            )
        }

        // Language server binaries located strictly inside known AI agent vendor directories
        if let loweredPath = effective.executablePath?.lowercased(),
           (effective.execLower.hasPrefix("language_server_macos") || effective.execLower == "language_server"),
           (loweredPath.contains("/.codeium/") || loweredPath.contains("/.windsurf/")
                || loweredPath.contains("/.cursor/") || loweredPath.contains("/.antigravity/")) {
            return SignatureClassification(
                role: .agentWorker,
                displayName: "Agent Language Server",
                packageHint: effective.execLower,
                signature: "worker:path:agent-language-server"
            )
        }

        // Non-interactive Claude Code sub-agent worker (`claude -p`, `claude --print`, `--output-format stream-json`, `--sdk-url`)
        if effective.execLower == "claude"
            || matchesNodeCLITarget(execLower: effective.execLower, rawArguments: effective.arguments, targets: ["@anthropic-ai/claude-code", "claude-code", "claude"]) {
            let loweredArgs = effective.arguments.dropFirst().map { $0.lowercased() }
            let isNonInteractive = loweredArgs.contains(where: { arg in
                arg == "-p"
                    || arg == "--print"
                    || arg == "--sdk-url"
                    || arg.hasPrefix("--sdk-url=")
                    || arg == "stream-json"
                    || arg == "--output-format=stream-json"
            })
            if isNonInteractive {
                return SignatureClassification(
                    role: .agentWorker,
                    displayName: "Claude Headless Worker",
                    packageHint: "claude-worker",
                    signature: "worker:cli:claude-headless"
                )
            }
        }

        // Non-interactive Codex sub-agent worker (`codex exec`, `codex app-server`, `codex proto`)
        if effective.execLower == "codex"
            || matchesNodeCLITarget(execLower: effective.execLower, rawArguments: effective.arguments, targets: ["@openai/codex", "codex"]) {
            let subcommands = positionalTokens(from: effective.arguments, skipCount: effective.execLower == "codex" ? 1 : 2)
            if let first = subcommands.first?.lowercased(),
               first == "exec" || first == "app-server" || first == "proto" {
                return SignatureClassification(
                    role: .agentWorker,
                    displayName: "Codex \(first) Worker",
                    packageHint: "codex-\(first)",
                    signature: "worker:cli:codex-\(first)"
                )
            }
        }

        // Verified agent SDK runners (`@anthropic-ai/claude-agent-sdk`, `claude-agent-sdk`)
        if isSupportedScriptOrPackageRunner(effective.execLower) {
            let targets = extractRunnerTargetTokens(runner: effective.execLower, arguments: effective.arguments)
            for token in targets {
                let lowered = token.lowercased()
                if lowered.contains("@anthropic-ai/claude-agent-sdk")
                    || lowered.contains("claude-agent-sdk")
                    || lowered.contains("codex-acp")
                    || lowered.contains("antigravity-acp") {
                    let hint = URL(fileURLWithPath: token).lastPathComponent
                    return SignatureClassification(
                        role: .agentWorker,
                        displayName: hint.isEmpty ? "Agent SDK Worker" : hint,
                        packageHint: hint.isEmpty ? nil : hint,
                        signature: "worker:runner:\(effective.execLower)"
                    )
                }
            }
        }

        return nil
    }

    // MARK: - Runner & Path Parsing Utilities

    private static func unwrapEnvInvocation(
        execLower: String,
        executablePath: String?,
        rawArguments: [String]
    ) -> (execLower: String, executablePath: String?, arguments: [String]) {
        guard execLower == "env", rawArguments.count >= 2 else {
            return (execLower, executablePath, rawArguments)
        }
        var index = 1
        while index < rawArguments.count {
            let token = rawArguments[index]
            if token == "-S" || token == "-u" || token == "-C" {
                index += 2
                continue
            }
            if token.hasPrefix("-") || token.contains("=") {
                index += 1
                continue
            }
            let innerExec = URL(fileURLWithPath: token).lastPathComponent.lowercased()
            let innerPath = token.contains("/") ? token : nil
            return (innerExec, innerPath, Array(rawArguments[index...]))
        }
        return (execLower, executablePath, rawArguments)
    }

    private static func isPythonRunner(_ execLower: String) -> Bool {
        execLower == "python" || execLower == "python3" || execLower.hasPrefix("python3.")
    }

    private static func isSupportedScriptOrPackageRunner(_ execLower: String) -> Bool {
        if isPythonRunner(execLower) { return true }
        switch execLower {
        case "node", "npx", "bun", "bunx", "deno", "tsx", "uv", "uvx", "pipx", "npm", "pnpm":
            return true
        default:
            return false
        }
    }

    private static func matchesNodeCLITarget(
        execLower: String,
        rawArguments: [String],
        targets: Set<String>
    ) -> Bool {
        guard execLower == "node" || execLower == "bun" || execLower == "npx" || execLower == "bunx" else {
            return false
        }
        let tokens = extractRunnerTargetTokens(runner: execLower, arguments: rawArguments)
        for token in tokens {
            let lowered = stripPackageVersionSuffix(token).lowercased()
            let base = URL(fileURLWithPath: lowered).lastPathComponent
            if targets.contains(lowered) || targets.contains(base) {
                return true
            }
        }
        return false
    }

    /// Extracts ONLY the target package/script/module token(s) invoked by a
    /// runner (`node`, `npx`, `uvx`, `python3`, etc.), intentionally ignoring
    /// trailing arguments passed to the target script so ordinary scripts
    /// cannot false-positive on flag values.
    private static func extractRunnerTargetTokens(
        runner: String,
        arguments: [String]
    ) -> [String] {
        guard arguments.count >= 2 else { return [] }
        var targets: [String] = []
        var index = 1

        if isPythonRunner(runner) {
            while index < arguments.count {
                let arg = arguments[index]
                if arg == "-m" {
                    if index + 1 < arguments.count {
                        targets.append(arguments[index + 1])
                    }
                    break
                }
                if arg == "-c" || arg == "-" {
                    break
                }
                if arg == "-W" || arg == "-X" {
                    index += 2
                    continue
                }
                if arg.hasPrefix("-") {
                    index += 1
                    continue
                }
                targets.append(arg)
                break
            }
            return targets
        }

        if runner == "uv" || runner == "uvx" || runner == "pipx" {
            while index < arguments.count {
                let arg = arguments[index]
                if arg == "run" || arg == "tool" {
                    index += 1
                    continue
                }
                if arg == "--from" || arg == "--with" || arg == "-p" || arg == "--python" {
                    if arg == "--from", index + 1 < arguments.count {
                        targets.append(arguments[index + 1])
                    }
                    index += 2
                    continue
                }
                if arg.hasPrefix("--from=") {
                    targets.append(String(arg.dropFirst("--from=".count)))
                    index += 1
                    continue
                }
                if arg.hasPrefix("-") {
                    index += 1
                    continue
                }
                targets.append(arg)
                break
            }
            return targets
        }

        if runner == "npx" || runner == "bunx" || runner == "npm" || runner == "pnpm" {
            while index < arguments.count {
                let arg = arguments[index]
                if (runner == "npm" || runner == "pnpm") && (arg == "exec" || arg == "dlx" || arg == "run") {
                    index += 1
                    continue
                }
                if arg == "-p" || arg == "--package" {
                    if index + 1 < arguments.count {
                        targets.append(arguments[index + 1])
                    }
                    index += 2
                    continue
                }
                if arg.hasPrefix("--package=") {
                    targets.append(String(arg.dropFirst("--package=".count)))
                    index += 1
                    continue
                }
                if arg == "-c" || arg == "--call" {
                    index += 2
                    continue
                }
                if arg.hasPrefix("-") {
                    index += 1
                    continue
                }
                targets.append(arg)
                break
            }
            return targets
        }

        // `node`, `bun`, `deno`, `tsx`
        while index < arguments.count {
            let arg = arguments[index]
            if (runner == "deno" || runner == "bun") && arg == "run" {
                index += 1
                continue
            }
            if arg == "-e" || arg == "--eval" || arg == "-p" || arg == "--print" {
                break
            }
            if arg == "-r" || arg == "--require" || arg == "--import" || arg == "--loader"
                || arg == "--conditions" || arg == "-C" || arg == "--env-file" {
                index += 2
                continue
            }
            if arg.hasPrefix("-") {
                index += 1
                continue
            }
            targets.append(arg)
            break
        }
        return targets
    }

    private static func positionalTokens(from arguments: [String], skipCount: Int) -> [String] {
        guard arguments.count > skipCount else { return [] }
        var result: [String] = []
        for token in arguments.dropFirst(skipCount) {
            if token.hasPrefix("-") { continue }
            result.append(token)
            if result.count >= 3 { break }
        }
        return result
    }

    private static func executableBasename(name: String, executablePath: String?) -> String {
        if let executablePath, !executablePath.isEmpty {
            let last = URL(fileURLWithPath: executablePath).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !last.isEmpty {
                return last.lowercased()
            }
        }
        return name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func applicationBundle(from executablePath: String?) -> ApplicationBundleDescriptor? {
        guard let executablePath, !executablePath.isEmpty else { return nil }
        let components = URL(fileURLWithPath: executablePath).pathComponents
        guard let appIndex = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else {
            return nil
        }
        let appComponent = components[appIndex]
        let appName = String(appComponent.dropLast(4))
        guard !appName.isEmpty else { return nil }
        let later = components.dropFirst(appIndex + 1)
        let isHelper = later.contains { $0.lowercased().hasSuffix(".app") }
            || later.contains("Frameworks")
            || later.contains("Helpers")
            || later.contains("XPCServices")
            || later.contains("PlugIns")
        return ApplicationBundleDescriptor(appName: appName, isHelper: isHelper)
    }

    private static func stripPackageVersionSuffix(_ token: String) -> String {
        guard !token.isEmpty else { return token }
        if token.hasPrefix("@") {
            guard let slash = token.firstIndex(of: "/") else { return token }
            let afterSlash = token[token.index(after: slash)...]
            if let atVersion = afterSlash.firstIndex(of: "@") {
                return String(token[..<atVersion])
            }
            return token
        }
        if let atVersion = token.firstIndex(of: "@") {
            return String(token[..<atVersion])
        }
        return token
    }

    private static func stripScriptExtension(_ name: String) -> String {
        for ext in [".js", ".mjs", ".cjs", ".ts", ".mts", ".py", ".sh"] where name.hasSuffix(ext) {
            return String(name.dropLast(ext.count))
        }
        return name
    }

    private static func terminationImpact(for role: AgentProcessRole, displayName: String) -> String {
        switch role {
        case .mcpServer:
            return CoreText.format("结束孤立的 MCP 服务「%@」会释放其占用的物理内存；不会修改磁盘上的项目文件、数据库配置或 Agent 历史记录。", "\(displayName)")
        case .headlessBrowser:
            return CoreText.format("结束孤立的无头浏览器「%@」会释放其占用的内存；不影响你当前正在使用的常规桌面浏览器窗口。", "\(displayName)")
        case .agentWorker:
            return CoreText.format("结束孤立的 Agent 子进程「%@」会释放其占用的内存；若某个外部脚本仍在等待其输出结果，该任务会中止。", "\(displayName)")
        case .agentHost:
            return "宿主应用受保护，不提供孤儿回收操作。"
        }
    }

    private static func sortNodes(_ lhs: AgentProcessNode, _ rhs: AgentProcessNode) -> Bool {
        let lhsRank = dispositionRank(lhs.disposition)
        let rhsRank = dispositionRank(rhs.disposition)
        if lhsRank != rhsRank { return lhsRank < rhsRank }
        if lhs.role == .agentHost, rhs.role != .agentHost { return true }
        if lhs.role != .agentHost, rhs.role == .agentHost { return false }
        if lhs.physicalFootprintBytes != rhs.physicalFootprintBytes {
            return lhs.physicalFootprintBytes > rhs.physicalFootprintBytes
        }
        return lhs.pid < rhs.pid
    }

    private static func dispositionRank(_ disposition: AgentProcessDisposition) -> Int {
        switch disposition {
        case .orphanedCandidate: return 0
        case .activeAttached: return 1
        case .managedService: return 2
        }
    }

    private static func buildHostGroups(from nodes: [AgentProcessNode]) -> [AgentProcessTopologyGroup] {
        var groups: [AgentProcessTopologyGroup] = []

        let orphans = nodes.filter { $0.disposition == .orphanedCandidate }
        if !orphans.isEmpty {
            groups.append(
                AgentProcessTopologyGroup(
                    id: "orphans",
                    title: "孤儿候选进程",
                    hostPID: nil,
                    hostName: nil,
                    disposition: .orphanedCandidate,
                    nodes: orphans
                )
            )
        }

        let active = nodes.filter { $0.disposition == .activeAttached }
        var activeBuckets: [String: (hostPID: Int32?, hostName: String, nodes: [AgentProcessNode])] = [:]
        for node in active {
            let key: String
            let title: String
            let hostPID: Int32?
            if let anchorPID = node.anchorHostPID, let anchorName = node.anchorHostName {
                key = "host:\(anchorPID)"
                title = anchorName
                hostPID = anchorPID
            } else if let anchorName = node.anchorHostName {
                key = "anchor:\(anchorName)"
                title = anchorName
                hostPID = nil
            } else {
                key = "active:unanchored"
                title = "其他活跃进程"
                hostPID = nil
            }
            if var existing = activeBuckets[key] {
                existing.nodes.append(node)
                activeBuckets[key] = existing
            } else {
                activeBuckets[key] = (hostPID, title, [node])
            }
        }

        let activeGroups = activeBuckets.map { key, bucket in
            AgentProcessTopologyGroup(
                id: key,
                title: bucket.hostName,
                hostPID: bucket.hostPID,
                hostName: bucket.hostName,
                disposition: .activeAttached,
                nodes: bucket.nodes.sorted(by: sortNodes)
            )
        }
        .sorted { lhs, rhs in
            if lhs.totalPhysicalFootprintBytes != rhs.totalPhysicalFootprintBytes {
                return lhs.totalPhysicalFootprintBytes > rhs.totalPhysicalFootprintBytes
            }
            return lhs.title < rhs.title
        }
        groups.append(contentsOf: activeGroups)

        let managed = nodes.filter { $0.disposition == .managedService }
        if !managed.isEmpty {
            groups.append(
                AgentProcessTopologyGroup(
                    id: "managed-services",
                    title: "受管 LaunchAgent 守护",
                    hostPID: nil,
                    hostName: nil,
                    disposition: .managedService,
                    nodes: managed
                )
            )
        }

        return groups
    }
}

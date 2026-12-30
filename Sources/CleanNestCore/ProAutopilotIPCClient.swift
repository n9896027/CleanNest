import Darwin
import Foundation

// MARK: - Pro Autopilot MCP Tool Catalog & Strict Argument Validation

public struct ProAutopilotMCPToolDescriptor: Identifiable, Equatable, Sendable {
    public let name: String
    public let title: String
    public let description: String
    public let properties: [String: JSONValue]
    public let required: [String]
    public let readOnlyHint: Bool
    public let destructiveHint: Bool
    public let idempotentHint: Bool

    public var id: String { name }

    public var mcpJSON: JSONValue {
        var inputSchema: [String: JSONValue] = [
            "$schema": .string("https://json-schema.org/draft/2020-12/schema"),
            "type": .string("object"),
            "properties": .object(properties),
            "additionalProperties": .bool(false)
        ]
        if !required.isEmpty {
            inputSchema["required"] = .array(required.map(JSONValue.string))
        }
        return .object([
            "name": .string(name),
            "title": .string(title),
            "description": .string(description),
            "inputSchema": .object(inputSchema),
            "outputSchema": .object(["type": .string("object")]),
            "annotations": .object([
                "readOnlyHint": .bool(readOnlyHint),
                "destructiveHint": .bool(destructiveHint),
                "idempotentHint": .bool(idempotentHint),
                "openWorldHint": .bool(false)
            ])
        ])
    }
}

public enum ProAutopilotMCPToolCatalog {
    public static let domainEnumValues: [JSONValue] = ProAutopilotDomain.allCases.map { .string($0.rawValue) }
    public static let candidateTokenPattern = "^cand_[a-z0-9_]+_[0-9a-f]{24}$"

    public static let toolDescriptors: [ProAutopilotMCPToolDescriptor] = [
        .init(
            name: "cleannest.pro_discover_candidates",
            title: "Discover tokenized Pro optimization candidates",
            description: "Scans local reclaimable candidates filtered by the shared protection ledger and issues short-lived (15 min) HMAC candidate tokens bound to live file/process identity. Zero path or PID inputs.",
            properties: [
                "domains": .object([
                    "type": .string("array"),
                    "items": .object(["type": .string("string"), "enum": .array(domainEnumValues)]),
                    "maxItems": .number(Double(ProAutopilotDomain.allCases.count))
                ]),
                "fresh": .object(["type": .string("boolean")]),
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(100)])
            ],
            required: [],
            readOnlyHint: true,
            destructiveHint: false,
            idempotentHint: true
        ),
        .init(
            name: "cleannest.pro_submit_plan",
            title: "Submit tokenized Pro optimization plan",
            description: "Submits an optimization plan referencing only issued candidate_token values and a 10-280 char rationale per action. Pre-authorized Tier 0 actions execute to Trash or defer until lock release; Tier 1 actions open a native approval card.",
            properties: [
                "snapshot_id": .object(["type": .string("string"), "minLength": .number(8), "maxLength": .number(80)]),
                "goal_summary": .object(["type": .string("string"), "minLength": .number(4), "maxLength": .number(200)]),
                "actions": .object([
                    "type": .string("array"),
                    "minItems": .number(1),
                    "maxItems": .number(50),
                    "items": .object([
                        "type": .string("object"),
                        "additionalProperties": .bool(false),
                        "required": .array([.string("candidate_token"), .string("rationale")]),
                        "properties": .object([
                            "candidate_token": .object(["type": .string("string"), "pattern": .string(candidateTokenPattern)]),
                            "execution_mode": .object(["type": .string("string"), "enum": .array([.string("now"), .string("defer_until_unlocked")])]),
                            "rationale": .object(["type": .string("string"), "minLength": .number(10), "maxLength": .number(280)])
                        ])
                    ])
                ])
            ],
            required: ["snapshot_id", "goal_summary", "actions"],
            readOnlyHint: false,
            destructiveHint: false,
            idempotentHint: false
        ),
        .init(
            name: "cleannest.pro_plan_status",
            title: "Query Pro optimization plan and reconciliation status",
            description: "Non-blocking query for Tier 1 approval progress, deferred exit-triggered cleanup queue status, and 3-metric APFS space reconciliation receipts.",
            properties: [
                "plan_id": .object(["type": .string("string"), "minLength": .number(6), "maxLength": .number(80)]),
                "transaction_id": .object(["type": .string("string"), "minLength": .number(6), "maxLength": .number(80)])
            ],
            required: [],
            readOnlyHint: true,
            destructiveHint: false,
            idempotentHint: true
        ),
        .init(
            name: "cleannest.pro_undo_transaction",
            title: "Undo a CleanNest cleanup transaction or Turbo session",
            description: "Restores trashed items in place with strict st_dev/st_ino identity verification or reopens paused background apps. Permanently exempt from license checks.",
            properties: [
                "transaction_id": .object(["type": .string("string"), "minLength": .number(6), "maxLength": .number(80)]),
                "item_ids": .object([
                    "type": .string("array"),
                    "items": .object(["type": .string("string"), "minLength": .number(1), "maxLength": .number(120)]),
                    "maxItems": .number(100)
                ])
            ],
            required: ["transaction_id"],
            readOnlyHint: false,
            destructiveHint: false,
            idempotentHint: false
        ),
        .init(
            name: "cleannest.pro_manage_preferences",
            title: "Inspect or monotonically tighten local protection shields",
            description: "Lists or tightens local cross-AI protection shields and retention floors using issued target_token values. Strictly monotonic: removing or weakening protections is refused.",
            properties: [
                "action": .object([
                    "type": .string("string"),
                    "enum": .array([.string("list"), .string("add_protect_shield"), .string("raise_retention_days")])
                ]),
                "target_token": .object(["type": .string("string"), "pattern": .string(candidateTokenPattern)]),
                "domain": .object(["type": .string("string"), "enum": .array(domainEnumValues)]),
                "days": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(365)])
            ],
            required: ["action"],
            readOnlyHint: false,
            destructiveHint: false,
            idempotentHint: false
        )
    ]

    public static let toolNames: Set<String> = Set(toolDescriptors.map(\.name))

    public static func descriptor(named name: String) -> ProAutopilotMCPToolDescriptor? {
        toolDescriptors.first { $0.name == name }
    }

    /// Strict fail-closed argument validator enforcing zero-path, zero-PID,
    /// `additionalProperties: false`, token regex, and rationale bounds.
    public static func accepts(_ arguments: [String: JSONValue], for tool: ProAutopilotMCPToolDescriptor) -> Bool {
        let allowedKeys = Set(tool.properties.keys)
        guard allowedKeys.isSuperset(of: arguments.keys) else { return false }
        for req in tool.required where arguments[req] == nil {
            return false
        }

        switch tool.name {
        case "cleannest.pro_discover_candidates":
            if let domainsVal = arguments["domains"] {
                guard case .array(let items) = domainsVal,
                      items.count <= ProAutopilotDomain.allCases.count else { return false }
                let valid = Set(ProAutopilotDomain.allCases.map(\.rawValue))
                for item in items {
                    guard let s = item.stringValue, valid.contains(s) else { return false }
                }
            }
            if let freshVal = arguments["fresh"], freshVal.boolValue == nil { return false }
            if let limitVal = arguments["limit"] {
                guard let n = limitVal.numberValue, let i = Int(exactly: n), (1...100).contains(i) else { return false }
            }
            return true

        case "cleannest.pro_submit_plan":
            guard let snap = arguments["snapshot_id"]?.stringValue,
                  isSafeIdentifier(snap, min: 8, max: 80),
                  let goal = arguments["goal_summary"]?.stringValue else { return false }
            let cleanGoal = CleanNestText.stripControlCharacters(goal[...], keepingNewlines: false)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard (4...200).contains(cleanGoal.count) else { return false }
            guard case .array(let actions) = arguments["actions"],
                  (1...50).contains(actions.count) else { return false }
            let allowedActionKeys: Set<String> = ["candidate_token", "execution_mode", "rationale"]
            for entry in actions {
                guard let obj = entry.objectValue,
                      allowedActionKeys.isSuperset(of: obj.keys),
                      let token = obj["candidate_token"]?.stringValue,
                      ProAutopilotCandidateTokenValidator.isValid(token),
                      let rationale = obj["rationale"]?.stringValue,
                      ProAutopilotCandidateTokenValidator.sanitizeRationale(rationale) != nil else {
                    return false
                }
                if let modeVal = obj["execution_mode"] {
                    guard let mode = modeVal.stringValue,
                          mode == "now" || mode == "defer_until_unlocked" else { return false }
                }
            }
            return true

        case "cleannest.pro_plan_status":
            if let planID = arguments["plan_id"] {
                guard let s = planID.stringValue, isSafeIdentifier(s, min: 6, max: 80) else { return false }
            }
            if let txID = arguments["transaction_id"] {
                guard let s = txID.stringValue, isSafeIdentifier(s, min: 6, max: 80) else { return false }
            }
            return true

        case "cleannest.pro_undo_transaction":
            guard let txID = arguments["transaction_id"]?.stringValue,
                  isSafeIdentifier(txID, min: 6, max: 80) else { return false }
            if let itemIDsVal = arguments["item_ids"] {
                guard case .array(let arr) = itemIDsVal, arr.count <= 100 else { return false }
                for item in arr {
                    guard let s = item.stringValue, isSafeIdentifier(s, min: 1, max: 120) else { return false }
                }
            }
            return true

        case "cleannest.pro_manage_preferences":
            guard let action = arguments["action"]?.stringValue else { return false }
            switch action {
            case "list":
                return arguments["target_token"] == nil && arguments["days"] == nil && arguments["domain"] == nil
            case "add_protect_shield":
                guard let token = arguments["target_token"]?.stringValue,
                      ProAutopilotCandidateTokenValidator.isValid(token),
                      arguments["days"] == nil else { return false }
                return true
            case "raise_retention_days":
                guard let domainRaw = arguments["domain"]?.stringValue,
                      ProAutopilotDomain(rawValue: domainRaw) != nil,
                      let daysNum = arguments["days"]?.numberValue,
                      let days = Int(exactly: daysNum),
                      (1...365).contains(days) else { return false }
                if let tokenVal = arguments["target_token"] {
                    guard let token = tokenVal.stringValue,
                          ProAutopilotCandidateTokenValidator.isValid(token) else { return false }
                }
                return true
            default:
                return false
            }

        default:
            return false
        }
    }

    private static func isSafeIdentifier(_ value: String, min: Int, max: Int) -> Bool {
        guard value.count >= min, value.count <= max else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57)   // 0-9
                || (scalar.value >= 65 && scalar.value <= 90) // A-Z
                || (scalar.value >= 97 && scalar.value <= 122) // a-z
                || scalar.value == 95 || scalar.value == 45 // _ -
        }
    }
}

// MARK: - UDS IPC Framing & Client

public enum ProAutopilotIPCError: LocalizedError, Equatable, Sendable {
    case socketPathTooLong
    case connectionFailed(String)
    case frameTooLarge
    case protocolViolation(String)
    case brokerUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .socketPathTooLong:
            return "IPC 套接字路径超出系统上限。"
        case .connectionFailed(let detail):
            return CoreText.format("无法连接 CleanNest 本地执行代理：%@", detail)
        case .frameTooLarge:
            return "IPC 消息帧超过 256 KiB 安全上限。"
        case .protocolViolation(let detail):
            return CoreText.format("IPC 协议校验失败：%@", detail)
        case .brokerUnavailable(let detail):
            return CoreText.format("CleanNest 主应用代理暂未就绪：%@", detail)
        }
    }
}

public enum ProAutopilotIPCFraming {
    public static func encodeFrame<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode(value)
        guard payload.count <= ProAutopilotIPCConstants.maximumFrameBytes else {
            throw ProAutopilotIPCError.frameTooLarge
        }
        var length = UInt32(payload.count).bigEndian
        var frame = Data(capacity: 4 + payload.count)
        withUnsafeBytes(of: &length) { frame.append(contentsOf: $0) }
        frame.append(payload)
        return frame
    }

    public static func writeAll(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var written = 0
            while written < rawBuffer.count {
                let n = Darwin.write(fd, base.advanced(by: written), rawBuffer.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw ProAutopilotIPCError.connectionFailed("write errno=\(errno)")
                }
                if n == 0 {
                    throw ProAutopilotIPCError.connectionFailed("EOF during write")
                }
                written += n
            }
        }
    }

    public static func readExact(fd: Int32, count: Int) throws -> Data {
        guard count >= 0, count <= ProAutopilotIPCConstants.maximumFrameBytes else {
            throw ProAutopilotIPCError.frameTooLarge
        }
        var buffer = [UInt8](repeating: 0, count: count)
        var readTotal = 0
        while readTotal < count {
            let n = buffer.withUnsafeMutableBytes { raw in
                Darwin.read(fd, raw.baseAddress!.advanced(by: readTotal), count - readTotal)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw ProAutopilotIPCError.connectionFailed("read errno=\(errno)")
            }
            if n == 0 {
                throw ProAutopilotIPCError.protocolViolation("Unexpected EOF")
            }
            readTotal += n
        }
        return Data(buffer)
    }

    public static func readFrame<T: Decodable>(_ type: T.Type, from fd: Int32) throws -> T {
        let header = try readExact(fd: fd, count: 4)
        let length = header.withUnsafeBytes { raw -> UInt32 in
            let big = raw.load(as: UInt32.self)
            return UInt32(bigEndian: big)
        }
        guard length > 0, Int(length) <= ProAutopilotIPCConstants.maximumFrameBytes else {
            throw ProAutopilotIPCError.frameTooLarge
        }
        let body = try readExact(fd: fd, count: Int(length))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(T.self, from: body)
        } catch {
            throw ProAutopilotIPCError.protocolViolation("Invalid JSON frame")
        }
    }
}

public protocol ProAutopilotBrokerClient: Sendable {
    func send(_ request: ProAutopilotIPCRequest) async throws -> ProAutopilotIPCResponse
}

/// Client-side UDS transport embedded in `CleanNestMCP` (`CleanNestCore` only).
/// Connects strictly to the local `0600` Unix Domain Socket hosted by `CleanNest.app`.
/// Never links `CleanNestMutation` and wakes `CleanNest.app` silently on demand only
/// when a `pro_*` tool is invoked and the socket is not yet listening.
public struct UnixSocketProAutopilotBrokerClient: ProAutopilotBrokerClient, Sendable {
    public typealias SilentWakeHandler = @Sendable () -> Bool

    public let socketURL: URL
    public let wakeTimeoutSeconds: TimeInterval
    public let readTimeoutSeconds: Int
    private let silentWakeHandler: SilentWakeHandler?

    public init(
        socketURL: URL = CleanNestDataPaths.autopilotIPCSocket(),
        wakeTimeoutSeconds: TimeInterval = 5.0,
        readTimeoutSeconds: Int = 30,
        silentWakeHandler: SilentWakeHandler? = nil
    ) {
        self.socketURL = socketURL.standardizedFileURL
        self.wakeTimeoutSeconds = max(0.2, wakeTimeoutSeconds)
        self.readTimeoutSeconds = max(2, readTimeoutSeconds)
        self.silentWakeHandler = silentWakeHandler
    }

    public func send(_ request: ProAutopilotIPCRequest) async throws -> ProAutopilotIPCResponse {
        let socketPath = socketURL.path
        let timeout = readTimeoutSeconds
        let wakeBudget = wakeTimeoutSeconds
        let wakeHandler = silentWakeHandler
        return try await Task.detached(priority: .userInitiated) {
            do {
                return try Self.exchangeOnce(socketPath: socketPath, request: request, timeoutSeconds: timeout)
            } catch {
                let woke = wakeHandler?() ?? Self.defaultSilentWakeCleanNestApp()
                guard woke else {
                    throw ProAutopilotIPCError.brokerUnavailable("CleanNest 主应用未运行且未能自动后台唤醒。")
                }
                let deadline = Date().addingTimeInterval(wakeBudget)
                var lastError: Error = error
                while Date() < deadline {
                    usleep(120_000)
                    do {
                        return try Self.exchangeOnce(socketPath: socketPath, request: request, timeoutSeconds: timeout)
                    } catch {
                        lastError = error
                    }
                }
                throw ProAutopilotIPCError.brokerUnavailable(lastError.localizedDescription)
            }
        }.value
    }

    private static func exchangeOnce(
        socketPath: String,
        request: ProAutopilotIPCRequest,
        timeoutSeconds: Int
    ) throws -> ProAutopilotIPCResponse {
        var addr = sockaddr_un()
        let maxPathLen = MemoryLayout.size(ofValue: addr.sun_path)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < maxPathLen else {
            throw ProAutopilotIPCError.socketPathTooLong
        }

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw ProAutopilotIPCError.connectionFailed("socket errno=\(errno)")
        }
        defer { Darwin.close(fd) }

        var nosigpipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in pathBytes.enumerated() {
                raw[index] = byte
            }
        }
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectResult == 0 else {
            throw ProAutopilotIPCError.connectionFailed("connect errno=\(errno)")
        }

        let frame = try ProAutopilotIPCFraming.encodeFrame(request)
        try ProAutopilotIPCFraming.writeAll(fd: fd, data: frame)
        return try ProAutopilotIPCFraming.readFrame(ProAutopilotIPCResponse.self, from: fd)
    }

    private static func defaultSilentWakeCleanNestApp() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        // If running from inside CleanNest.app/Contents/MacOS/CleanNestMCP, prefer exact bundle path.
        let execURL = URL(fileURLWithPath: CommandLine.arguments.first ?? "").standardizedFileURL
        let maybeAppBundle = execURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if maybeAppBundle.pathExtension == "app",
           FileManager.default.fileExists(atPath: maybeAppBundle.path) {
            process.arguments = ["-g", "-j", maybeAppBundle.path, "--args", "--menubar-only"]
        } else {
            process.arguments = ["-g", "-j", "-b", ProAutopilotIPCConstants.appBundleIdentifier, "--args", "--menubar-only"]
        }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

import Foundation

public enum CLISymlinkState: Equatable, Sendable {
    case linkedToCurrentApp(symlinkPath: String, targetPath: String, inPATH: Bool)
    case linkedToOtherCleanNest(symlinkPath: String, targetPath: String, inPATH: Bool)
    case conflictNonCleanNest(symlinkPath: String, detail: String)
    case notLinked(recommendedPath: String, inPATH: Bool, homebrewBinaryPath: String?)

    public var isReady: Bool {
        if case .linkedToCurrentApp = self { return true }
        return false
    }
}

public enum ManagedMCPClientKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case claudeDesktop
    case cursor
    case windsurf
    case claudeCode
    case codex
    case geminiCLI
    case zed
    case antigravity
    case openCode
    case orca

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claudeDesktop: return "Claude Desktop"
        case .cursor: return "Cursor"
        case .windsurf: return "Windsurf"
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .geminiCLI: return "Gemini CLI"
        case .zed: return "Zed"
        case .antigravity: return "Antigravity"
        case .openCode: return "OpenCode"
        case .orca: return "Orca"
        }
    }

    public var relativeConfigDisplayPath: String {
        switch self {
        case .claudeDesktop:
            return "~/Library/Application Support/Claude/claude_desktop_config.json"
        case .cursor:
            return "~/.cursor/mcp.json"
        case .windsurf:
            return "~/.codeium/windsurf/mcp_config.json"
        case .claudeCode:
            return "~/.claude.json"
        case .codex:
            return "~/.codex/config.toml"
        case .geminiCLI:
            return "~/.gemini/settings.json"
        case .zed:
            return "~/.config/zed/settings.json"
        case .antigravity:
            return "~/.gemini/antigravity/mcp_config.json"
        case .openCode:
            return "~/.config/opencode/opencode.json"
        case .orca:
            return "~/.orca/mcp.json"
        }
    }

    public func configFileURL(homeDirectory: URL) -> URL {
        switch self {
        case .claudeDesktop:
            return homeDirectory
                .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json", isDirectory: false)
        case .cursor:
            return homeDirectory
                .appendingPathComponent(".cursor/mcp.json", isDirectory: false)
        case .windsurf:
            return homeDirectory
                .appendingPathComponent(".codeium/windsurf/mcp_config.json", isDirectory: false)
        case .claudeCode:
            return homeDirectory
                .appendingPathComponent(".claude.json", isDirectory: false)
        case .codex:
            return homeDirectory
                .appendingPathComponent(".codex/config.toml", isDirectory: false)
        case .geminiCLI:
            return homeDirectory
                .appendingPathComponent(".gemini/settings.json", isDirectory: false)
        case .zed:
            return homeDirectory
                .appendingPathComponent(".config/zed/settings.json", isDirectory: false)
        case .antigravity:
            return homeDirectory
                .appendingPathComponent(".gemini/antigravity/mcp_config.json", isDirectory: false)
        case .openCode:
            return homeDirectory
                .appendingPathComponent(".config/opencode/opencode.json", isDirectory: false)
        case .orca:
            return homeDirectory
                .appendingPathComponent(".orca/mcp.json", isDirectory: false)
        }
    }
}

public enum MCPClientRegistrationState: Equatable, Sendable {
    case registeredCurrent(commandPath: String, siblingServerCount: Int)
    case registeredDifferentPath(commandPath: String, siblingServerCount: Int)
    case notRegistered(configExists: Bool, clientDetected: Bool, siblingServerCount: Int)
    case malformedConfig(reason: String)

    public var isRegisteredCurrent: Bool {
        if case .registeredCurrent = self { return true }
        return false
    }

    public var hasAnyRegistration: Bool {
        switch self {
        case .registeredCurrent, .registeredDifferentPath:
            return true
        case .notRegistered, .malformedConfig:
            return false
        }
    }
}

public struct MCPClientStatusSummary: Identifiable, Equatable, Sendable {
    public let client: ManagedMCPClientKind
    public let configPath: String
    public let state: MCPClientRegistrationState

    public var id: String { client.id }

    public init(client: ManagedMCPClientKind, configPath: String, state: MCPClientRegistrationState) {
        self.client = client
        self.configPath = configPath
        self.state = state
    }
}

public enum MCPConfigChangeAction: String, Codable, Sendable {
    case installOrUpdate
    case remove
}

/// Redacted structural preview of an MCP configuration change.
/// Sibling server credentials or unrelated config fields are NEVER exposed in `redactedPreviewText`.
public struct MCPConfigChangePreview: Identifiable, Equatable, Sendable {
    public let id: String
    public let client: ManagedMCPClientKind
    public let action: MCPConfigChangeAction
    public let configURL: URL
    public let configDisplayPath: String
    public let targetExecutablePath: String
    public let existingFilePresent: Bool
    public let expectedModificationDate: Date?
    public let expectedFileSize: UInt64?
    public let siblingServerNames: [String]
    public let redactedPreviewText: String

    public init(
        client: ManagedMCPClientKind,
        action: MCPConfigChangeAction,
        configURL: URL,
        configDisplayPath: String,
        targetExecutablePath: String,
        existingFilePresent: Bool,
        expectedModificationDate: Date?,
        expectedFileSize: UInt64?,
        siblingServerNames: [String],
        redactedPreviewText: String
    ) {
        self.id = "\(client.rawValue)-\(action.rawValue)"
        self.client = client
        self.action = action
        self.configURL = configURL
        self.configDisplayPath = configDisplayPath
        self.targetExecutablePath = targetExecutablePath
        self.existingFilePresent = existingFilePresent
        self.expectedModificationDate = expectedModificationDate
        self.expectedFileSize = expectedFileSize
        self.siblingServerNames = siblingServerNames
        self.redactedPreviewText = redactedPreviewText
    }
}

public enum CLIMCPIntegrationError: LocalizedError, Equatable, Sendable {
    case missingBundledExecutable(String)
    case conflictingTargetExists(String)
    case malformedExistingConfiguration(String)
    case configurationChangedSincePreview(String)
    case backupFailed(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingBundledExecutable(let path):
            return CoreText.format("未找到随 App 内置的可执行文件：%@", "\(path)")
        case .conflictingTargetExists(let detail):
            return detail
        case .malformedExistingConfiguration(let detail):
            return detail
        case .configurationChangedSincePreview(let path):
            return CoreText.format("配置文件在预览后已被外部修改（%@）；为保护现有设置，已中止写入，请重新预览。", "\(path)")
        case .backupFailed(let detail):
            return CoreText.format("写入前创建原配置备份失败：%@", "\(detail)")
        case .writeFailed(let detail):
            return CoreText.format("写入失败：%@", "\(detail)")
        }
    }
}

public struct CLIMCPIntegrationInspector: Sendable {
    public let homeDirectory: URL
    public let pathEnvironment: String

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        pathEnvironment: String = ProcessInfo.processInfo.environment["PATH"] ?? ""
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.pathEnvironment = pathEnvironment
    }

    public var defaultUserBinDirectory: URL {
        homeDirectory.appendingPathComponent(".local/bin", isDirectory: true)
    }

    public var defaultCLISymlinkURL: URL {
        defaultUserBinDirectory.appendingPathComponent("cleannest", isDirectory: false)
    }

    public func inspectCLISymlink(bundledCLIPath: String) -> CLISymlinkState {
        let symlinkURL = defaultCLISymlinkURL
        let symlinkPath = symlinkURL.path
        let normalizedBundled = URL(fileURLWithPath: bundledCLIPath).standardizedFileURL.path
        let binDirPath = defaultUserBinDirectory.standardizedFileURL.path
        let pathEntries = pathEnvironment
            .split(separator: ":")
            .map { URL(fileURLWithPath: String($0)).standardizedFileURL.path }
        let inPATH = pathEntries.contains(binDirPath)

        let fm = FileManager.default
        let homebrewCandidates = ["/opt/homebrew/bin/cleannest", "/usr/local/bin/cleannest"]
        let homebrewHit = homebrewCandidates.first { fm.isExecutableFile(atPath: $0) }

        guard let attrs = try? fm.attributesOfItem(atPath: symlinkPath),
              let fileType = attrs[.type] as? FileAttributeType else {
            return .notLinked(
                recommendedPath: symlinkPath,
                inPATH: inPATH,
                homebrewBinaryPath: homebrewHit
            )
        }

        if fileType == .typeSymbolicLink {
            guard let destination = try? fm.destinationOfSymbolicLink(atPath: symlinkPath) else {
                return .conflictNonCleanNest(
                    symlinkPath: symlinkPath,
                    detail: "目标符号链接无法解析指向路径，已拒绝自动覆盖。"
                )
            }
            let resolvedDestination: String
            if destination.hasPrefix("/") {
                resolvedDestination = URL(fileURLWithPath: destination).standardizedFileURL.path
            } else {
                resolvedDestination = defaultUserBinDirectory
                    .appendingPathComponent(destination)
                    .standardizedFileURL
                    .path
            }

            if resolvedDestination == normalizedBundled {
                return .linkedToCurrentApp(
                    symlinkPath: symlinkPath,
                    targetPath: resolvedDestination,
                    inPATH: inPATH
                )
            }
            if resolvedDestination.hasSuffix("/CleanNest.app/Contents/Helpers/cleannest") {
                return .linkedToOtherCleanNest(
                    symlinkPath: symlinkPath,
                    targetPath: resolvedDestination,
                    inPATH: inPATH
                )
            }
            return .conflictNonCleanNest(
                symlinkPath: symlinkPath,
                detail: CoreText.format("~/.local/bin/cleannest 当前指向其他程序（%@），失败关闭不覆盖。", "\(resolvedDestination)")
            )
        }

        return .conflictNonCleanNest(
            symlinkPath: symlinkPath,
            detail: "~/.local/bin/cleannest 已存在且不是符号链接，失败关闭不覆盖。"
        )
    }

    public func inspectAllMCPClients(bundledMCPPath: String) -> [MCPClientStatusSummary] {
        ManagedMCPClientKind.allCases.map { client in
            inspectMCPClient(client, bundledMCPPath: bundledMCPPath)
        }
    }

    public func inspectMCPClient(
        _ client: ManagedMCPClientKind,
        bundledMCPPath: String
    ) -> MCPClientStatusSummary {
        let configURL = client.configFileURL(homeDirectory: homeDirectory)
        let normalizedBundled = URL(fileURLWithPath: bundledMCPPath).standardizedFileURL.path
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: configURL.path)
        let parentDetected = fm.fileExists(atPath: configURL.deletingLastPathComponent().path)

        guard exists else {
            return MCPClientStatusSummary(
                client: client,
                configPath: client.relativeConfigDisplayPath,
                state: .notRegistered(configExists: false, clientDetected: parentDetected, siblingServerCount: 0)
            )
        }

        switch client {
        case .claudeDesktop, .cursor, .windsurf, .claudeCode, .geminiCLI, .antigravity, .orca:
            guard let data = try? Data(contentsOf: configURL) else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "无法读取配置文件字节。")
                )
            }
            if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 0)
                )
            }
            guard let rootObj = try? JSONSerialization.jsonObject(with: data, options: []),
                  let rootDict = rootObj as? [String: Any] else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "现有 JSON 顶层结构不是有效对象，拒绝修改以保护原配置。")
                )
            }
            if let rawServers = rootDict["mcpServers"], !(rawServers is [String: Any]) {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "现有 mcpServers 字段不是对象，拒绝修改。")
                )
            }
            let servers = (rootDict["mcpServers"] as? [String: Any]) ?? [:]
            let siblingCount = servers.keys.filter { $0 != "cleannest" }.count
            guard let entry = servers["cleannest"] as? [String: Any],
                  let cmd = entry["command"] as? String else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .notRegistered(configExists: true, clientDetected: true, siblingServerCount: siblingCount)
                )
            }
            let normalizedCmd = URL(fileURLWithPath: cmd).standardizedFileURL.path
            if normalizedCmd == normalizedBundled {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .registeredCurrent(commandPath: cmd, siblingServerCount: siblingCount)
                )
            }
            return MCPClientStatusSummary(
                client: client,
                configPath: client.relativeConfigDisplayPath,
                state: .registeredDifferentPath(commandPath: cmd, siblingServerCount: siblingCount)
            )

        case .zed:
            guard let data = try? Data(contentsOf: configURL) else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "无法读取 Zed settings.json 字节。")
                )
            }
            if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 0)
                )
            }
            guard let rootObj = try? JSONSerialization.jsonObject(with: data, options: []),
                  let rootDict = rootObj as? [String: Any] else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "现有 Zed settings.json 含 JSONC 注释或非标准 JSON，为保护你的原注释不丢失已拒绝自动改写。")
                )
            }
            if let rawServers = rootDict["context_servers"], !(rawServers is [String: Any]) {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "现有 context_servers 字段不是对象，拒绝修改。")
                )
            }
            let servers = (rootDict["context_servers"] as? [String: Any]) ?? [:]
            let siblingCount = servers.keys.filter { $0 != "cleannest" }.count
            guard let entry = servers["cleannest"] as? [String: Any],
                  let cmd = Self.extractZedCommandPath(from: entry) else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .notRegistered(configExists: true, clientDetected: true, siblingServerCount: siblingCount)
                )
            }
            let normalizedCmd = URL(fileURLWithPath: cmd).standardizedFileURL.path
            if normalizedCmd == normalizedBundled {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .registeredCurrent(commandPath: cmd, siblingServerCount: siblingCount)
                )
            }
            return MCPClientStatusSummary(
                client: client,
                configPath: client.relativeConfigDisplayPath,
                state: .registeredDifferentPath(commandPath: cmd, siblingServerCount: siblingCount)
            )

        case .openCode:
            guard let data = try? Data(contentsOf: configURL) else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "无法读取 OpenCode 配置文件字节。")
                )
            }
            if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .notRegistered(configExists: true, clientDetected: true, siblingServerCount: 0)
                )
            }
            guard let rootObj = try? JSONSerialization.jsonObject(with: data, options: []),
                  let rootDict = rootObj as? [String: Any] else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "现有 OpenCode 配置含 JSONC 注释或非标准 JSON，已拒绝自动改写。")
                )
            }
            if let rawServers = rootDict["mcp"], !(rawServers is [String: Any]) {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "现有 mcp 字段不是对象，拒绝修改。")
                )
            }
            let servers = (rootDict["mcp"] as? [String: Any]) ?? [:]
            let siblingCount = servers.keys.filter { $0 != "cleannest" }.count
            guard let entry = servers["cleannest"] as? [String: Any],
                  let cmd = Self.extractOpenCodeCommandPath(from: entry) else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .notRegistered(configExists: true, clientDetected: true, siblingServerCount: siblingCount)
                )
            }
            let normalizedCmd = URL(fileURLWithPath: cmd).standardizedFileURL.path
            if normalizedCmd == normalizedBundled {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .registeredCurrent(commandPath: cmd, siblingServerCount: siblingCount)
                )
            }
            return MCPClientStatusSummary(
                client: client,
                configPath: client.relativeConfigDisplayPath,
                state: .registeredDifferentPath(commandPath: cmd, siblingServerCount: siblingCount)
            )

        case .codex:
            guard let rawText = try? String(contentsOf: configURL, encoding: .utf8) else {
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: "无法按 UTF-8 解析 config.toml。")
                )
            }
            switch Self.inspectCodexTOML(rawText) {
            case .failure(let error):
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .malformedConfig(reason: error.localizedDescription)
                )
            case .success(let parsed):
                guard let cmd = parsed.cleannestCommand else {
                    return MCPClientStatusSummary(
                        client: client,
                        configPath: client.relativeConfigDisplayPath,
                        state: .notRegistered(
                            configExists: true,
                            clientDetected: true,
                            siblingServerCount: parsed.siblingServerNames.count
                        )
                    )
                }
                let normalizedCmd = URL(fileURLWithPath: cmd).standardizedFileURL.path
                if normalizedCmd == normalizedBundled {
                    return MCPClientStatusSummary(
                        client: client,
                        configPath: client.relativeConfigDisplayPath,
                        state: .registeredCurrent(
                            commandPath: cmd,
                            siblingServerCount: parsed.siblingServerNames.count
                        )
                    )
                }
                return MCPClientStatusSummary(
                    client: client,
                    configPath: client.relativeConfigDisplayPath,
                    state: .registeredDifferentPath(
                        commandPath: cmd,
                        siblingServerCount: parsed.siblingServerNames.count
                    )
                )
            }
        }
    }

    public func buildMCPChangePreview(
        client: ManagedMCPClientKind,
        action: MCPConfigChangeAction,
        bundledMCPPath: String
    ) throws -> MCPConfigChangePreview {
        let configURL = client.configFileURL(homeDirectory: homeDirectory)
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: configURL.path)
        let attrs = exists ? (try? fm.attributesOfItem(atPath: configURL.path)) : nil
        let mtime = attrs?[.modificationDate] as? Date
        let fsize = (attrs?[.size] as? NSNumber)?.uint64Value

        var siblingNames: [String] = []
        if exists {
            switch client {
            case .claudeDesktop, .cursor, .windsurf, .claudeCode, .geminiCLI, .antigravity, .orca:
                let data = try Data(contentsOf: configURL)
                if !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                    guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
                          let dict = obj as? [String: Any] else {
                        throw CLIMCPIntegrationError.malformedExistingConfiguration(
                            CoreText.format("%@ 不是有效的 JSON 对象，已中止预览。", "\(client.relativeConfigDisplayPath)")
                        )
                    }
                    if let rawServers = dict["mcpServers"], !(rawServers is [String: Any]) {
                        throw CLIMCPIntegrationError.malformedExistingConfiguration(
                            CoreText.format("%@ 中的 mcpServers 不是对象，已中止预览。", "\(client.relativeConfigDisplayPath)")
                        )
                    }
                    let servers = (dict["mcpServers"] as? [String: Any]) ?? [:]
                    siblingNames = servers.keys.filter { $0 != "cleannest" }.sorted()
                }
            case .zed:
                let data = try Data(contentsOf: configURL)
                if !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                    guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
                          let dict = obj as? [String: Any] else {
                        throw CLIMCPIntegrationError.malformedExistingConfiguration(
                            CoreText.format("%@ 含 JSONC 注释或非标准 JSON，为保护你的原注释已中止自动改写。", "\(client.relativeConfigDisplayPath)")
                        )
                    }
                    if let rawServers = dict["context_servers"], !(rawServers is [String: Any]) {
                        throw CLIMCPIntegrationError.malformedExistingConfiguration(
                            CoreText.format("%@ 中的 context_servers 不是对象，已中止预览。", "\(client.relativeConfigDisplayPath)")
                        )
                    }
                    let servers = (dict["context_servers"] as? [String: Any]) ?? [:]
                    siblingNames = servers.keys.filter { $0 != "cleannest" }.sorted()
                }
            case .openCode:
                let data = try Data(contentsOf: configURL)
                if !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                    guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
                          let dict = obj as? [String: Any] else {
                        throw CLIMCPIntegrationError.malformedExistingConfiguration(
                            CoreText.format("%@ 含 JSONC 注释或非标准 JSON，为保护你的原配置已中止自动改写。", "\(client.relativeConfigDisplayPath)")
                        )
                    }
                    if let rawServers = dict["mcp"], !(rawServers is [String: Any]) {
                        throw CLIMCPIntegrationError.malformedExistingConfiguration(
                            CoreText.format("%@ 中的 mcp 不是对象，已中止预览。", "\(client.relativeConfigDisplayPath)")
                        )
                    }
                    let servers = (dict["mcp"] as? [String: Any]) ?? [:]
                    siblingNames = servers.keys.filter { $0 != "cleannest" }.sorted()
                }
            case .codex:
                let rawText = try String(contentsOf: configURL, encoding: .utf8)
                let parsed = try Self.inspectCodexTOML(rawText).get()
                siblingNames = parsed.siblingServerNames
            }
        }

        let previewText = Self.renderRedactedPreview(
            client: client,
            action: action,
            executablePath: bundledMCPPath,
            existingFilePresent: exists,
            siblingNames: siblingNames
        )

        return MCPConfigChangePreview(
            client: client,
            action: action,
            configURL: configURL,
            configDisplayPath: client.relativeConfigDisplayPath,
            targetExecutablePath: bundledMCPPath,
            existingFilePresent: exists,
            expectedModificationDate: mtime,
            expectedFileSize: fsize,
            siblingServerNames: siblingNames,
            redactedPreviewText: previewText
        )
    }

    public struct CodexTOMLInspection: Sendable {
        public let cleannestCommand: String?
        public let siblingServerNames: [String]
        public let sectionLineRange: Range<Int>?
    }

    public static func inspectCodexTOML(_ content: String) -> Result<CodexTOMLInspection, CLIMCPIntegrationError> {
        let lines = content.components(separatedBy: "\n")
        var siblingServers = Set<String>()
        var cleannestStart: Int?
        var cleannestEnd: Int?
        var cleannestCommand: String?

        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") && !trimmed.hasPrefix("[[") {
                let header = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                if let start = cleannestStart, cleannestEnd == nil {
                    if header.hasPrefix("mcp_servers.cleannest.") {
                        return .failure(.malformedExistingConfiguration(
                            CoreText.format("检测到自定义子表 [%@]，为避免破坏手动高级配置，请手动编辑 ~/.codex/config.toml。", "\(header)")
                        ))
                    }
                    cleannestEnd = idx
                    _ = start
                }
                if header == "mcp_servers.cleannest" {
                    if cleannestStart != nil {
                        return .failure(.malformedExistingConfiguration(
                            "~/.codex/config.toml 中存在重复的 [mcp_servers.cleannest] 段落，拒绝自动改写。"
                        ))
                    }
                    cleannestStart = idx
                } else if header.hasPrefix("mcp_servers.") {
                    let remainder = String(header.dropFirst("mcp_servers.".count))
                    if let name = remainder.split(separator: ".").first, !name.isEmpty, name != "cleannest" {
                        siblingServers.insert(String(name))
                    }
                }
                continue
            }

            if cleannestStart != nil && cleannestEnd == nil {
                if let eqIdx = trimmed.firstIndex(of: "=") {
                    let key = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces)
                    var val = trimmed[trimmed.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
                    if key == "command", val.hasPrefix("\""), val.hasSuffix("\""), val.count >= 2 {
                        val.removeFirst()
                        val.removeLast()
                        cleannestCommand = val
                            .replacingOccurrences(of: "\\\"", with: "\"")
                            .replacingOccurrences(of: "\\\\", with: "\\")
                    }
                }
            }
        }

        let range: Range<Int>?
        if let start = cleannestStart {
            range = start..<(cleannestEnd ?? lines.count)
        } else {
            range = nil
        }
        return .success(CodexTOMLInspection(
            cleannestCommand: cleannestCommand,
            siblingServerNames: siblingServers.sorted(),
            sectionLineRange: range
        ))
    }

    public static func extractOpenCodeCommandPath(from entry: [String: Any]) -> String? {
        if let direct = entry["command"] as? String {
            return direct
        }
        if let cmdArray = entry["command"] as? [String],
           let first = cmdArray.first, !first.isEmpty {
            return first
        }
        return nil
    }

    public static func extractZedCommandPath(from entry: [String: Any]) -> String? {
        if let direct = entry["command"] as? String {
            return direct
        }
        if let cmdObj = entry["command"] as? [String: Any],
           let path = cmdObj["path"] as? String {
            return path
        }
        return nil
    }

    private static func renderRedactedPreview(
        client: ManagedMCPClientKind,
        action: MCPConfigChangeAction,
        executablePath: String,
        existingFilePresent: Bool,
        siblingNames: [String]
    ) -> String {
        let siblingSummary = siblingNames.isEmpty
            ? "无其他 MCP 条目"
            : CoreText.format("保留既有 %@ 项（%@ · 内容已脱敏不读取凭据）", "\(siblingNames.count)", "\(siblingNames.joined(separator: ", "))")
        switch (client, action) {
        case (.codex, .installOrUpdate):
            return """
            # 目标文件：\(client.relativeConfigDisplayPath)（\(existingFilePresent ? "备份原文件后更新" : "新建 0600 权限文件")）
            # 既有服务：\(siblingSummary)
            + [mcp_servers.cleannest]
            + command = "\(executablePath)"
            """
        case (.codex, .remove):
            return """
            # 目标文件：\(client.relativeConfigDisplayPath)（备份原文件后移除仅限 cleannest 段落）
            # 既有服务：\(siblingSummary)
            - [mcp_servers.cleannest]
            - command = "\(executablePath)"
            """
        case (.zed, .installOrUpdate):
            return """
            // 目标文件：\(client.relativeConfigDisplayPath)（\(existingFilePresent ? "备份原文件后无损合并" : "新建 0600 权限文件")）
            // 既有服务：\(siblingSummary)
            {
              "context_servers": {
            +   "cleannest": {
            +     "command": { "path": "\(executablePath)", "args": [] }
            +   }
              }
            }
            """
        case (.zed, .remove):
            return """
            // 目标文件：\(client.relativeConfigDisplayPath)（备份原文件后仅移除 context_servers.cleannest）
            // 既有服务：\(siblingSummary)
            {
              "context_servers": {
            -   "cleannest": { ... }
              }
            }
            """
        case (.openCode, .installOrUpdate):
            return """
            // 目标文件：\(client.relativeConfigDisplayPath)（\(existingFilePresent ? "备份原文件后无损合并" : "新建 0600 权限文件")）
            // 既有服务：\(siblingSummary)
            {
              "mcp": {
            +   "cleannest": {
            +     "type": "local",
            +     "command": ["\(executablePath)"],
            +     "enabled": true
            +   }
              }
            }
            """
        case (.openCode, .remove):
            return """
            // 目标文件：\(client.relativeConfigDisplayPath)（备份原文件后仅移除 mcp.cleannest）
            // 既有服务：\(siblingSummary)
            {
              "mcp": {
            -   "cleannest": { ... }
              }
            }
            """
        case (_, .installOrUpdate):
            return """
            // 目标文件：\(client.relativeConfigDisplayPath)（\(existingFilePresent ? "备份原文件后无损合并" : "新建 0600 权限文件")）
            // 既有服务：\(siblingSummary)
            {
              "mcpServers": {
            +   "cleannest": {
            +     "command": "\(executablePath)"
            +   }
              }
            }
            """
        case (_, .remove):
            return """
            // 目标文件：\(client.relativeConfigDisplayPath)（备份原文件后仅移除 mcpServers.cleannest）
            // 既有服务：\(siblingSummary)
            {
              "mcpServers": {
            -   "cleannest": { ... }
              }
            }
            """
        }
    }
}

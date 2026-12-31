import Foundation
import CleanNestCore

public struct CLIMCPMutationOutcome: Equatable, Sendable {
    public let targetPath: String
    public let backupPath: String?
    public let summary: String

    public init(targetPath: String, backupPath: String? = nil, summary: String) {
        self.targetPath = targetPath
        self.backupPath = backupPath
        self.summary = summary
    }
}

public struct CLIMCPIntegrationMutator: Sendable {
    public let inspector: CLIMCPIntegrationInspector

    public init(inspector: CLIMCPIntegrationInspector = CLIMCPIntegrationInspector()) {
        self.inspector = inspector
    }

    public func installCLISymlink(bundledCLIPath: String) throws -> CLIMCPMutationOutcome {
        let fm = FileManager.default
        let normalizedBundled = URL(fileURLWithPath: bundledCLIPath).standardizedFileURL.path
        guard fm.isExecutableFile(atPath: normalizedBundled) else {
            throw CLIMCPIntegrationError.missingBundledExecutable(normalizedBundled)
        }

        let state = inspector.inspectCLISymlink(bundledCLIPath: normalizedBundled)
        if case .conflictNonCleanNest(_, let detail) = state {
            throw CLIMCPIntegrationError.conflictingTargetExists(detail)
        }

        let binDir = inspector.defaultUserBinDirectory
        let symlinkURL = inspector.defaultCLISymlinkURL
        try fm.createDirectory(at: binDir, withIntermediateDirectories: true)

        let stagingURL = binDir.appendingPathComponent(".cleannest-link-\(UUID().uuidString)", isDirectory: false)
        defer { try? fm.removeItem(at: stagingURL) }
        try fm.createSymbolicLink(atPath: stagingURL.path, withDestinationPath: normalizedBundled)

        if (try? fm.attributesOfItem(atPath: symlinkURL.path)) != nil {
            try fm.removeItem(at: symlinkURL)
        }
        try fm.moveItem(at: stagingURL, to: symlinkURL)

        return CLIMCPMutationOutcome(
            targetPath: symlinkURL.path,
            summary: "已将 ~/.local/bin/cleannest 指向当前 CleanNest 只读 CLI。"
        )
    }

    public func removeCLISymlink(bundledCLIPath: String) throws -> CLIMCPMutationOutcome {
        let fm = FileManager.default
        let state = inspector.inspectCLISymlink(bundledCLIPath: bundledCLIPath)
        switch state {
        case .conflictNonCleanNest(_, let detail):
            throw CLIMCPIntegrationError.conflictingTargetExists(detail)
        case .notLinked(let path, _, _):
            return CLIMCPMutationOutcome(targetPath: path, summary: "当前未创建 ~/.local/bin/cleannest 软链。")
        case .linkedToCurrentApp(let path, _, _), .linkedToOtherCleanNest(let path, _, _):
            try fm.removeItem(atPath: path)
            return CLIMCPMutationOutcome(targetPath: path, summary: "已移除 ~/.local/bin/cleannest 软链。")
        }
    }

    public func applyMCPChange(_ preview: MCPConfigChangePreview) throws -> CLIMCPMutationOutcome {
        let fm = FileManager.default
        if preview.action == .installOrUpdate {
            let normalizedMCP = URL(fileURLWithPath: preview.targetExecutablePath).standardizedFileURL.path
            guard fm.isExecutableFile(atPath: normalizedMCP) else {
                throw CLIMCPIntegrationError.missingBundledExecutable(normalizedMCP)
            }
        }

        let configURL = preview.configURL
        let currentlyExists = fm.fileExists(atPath: configURL.path)
        if currentlyExists != preview.existingFilePresent {
            throw CLIMCPIntegrationError.configurationChangedSincePreview(preview.configDisplayPath)
        }
        if currentlyExists {
            let attrs = try fm.attributesOfItem(atPath: configURL.path)
            let mtime = attrs[.modificationDate] as? Date
            let fsize = (attrs[.size] as? NSNumber)?.uint64Value
            if let expectedMtime = preview.expectedModificationDate,
               let mtime,
               abs(mtime.timeIntervalSince(expectedMtime)) > 0.001 {
                throw CLIMCPIntegrationError.configurationChangedSincePreview(preview.configDisplayPath)
            }
            if let expectedSize = preview.expectedFileSize,
               let fsize,
               expectedSize != fsize {
                throw CLIMCPIntegrationError.configurationChangedSincePreview(preview.configDisplayPath)
            }
        }

        let parentDir = configURL.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        var backupPath: String?
        if currentlyExists {
            let stamp = Self.backupTimestamp()
            let backupURL = parentDir.appendingPathComponent(
                "\(configURL.lastPathComponent).cleannest-backup-\(stamp)",
                isDirectory: false
            )
            do {
                try fm.copyItem(at: configURL, to: backupURL)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
                backupPath = backupURL.path
            } catch {
                throw CLIMCPIntegrationError.backupFailed(error.localizedDescription)
            }
        }

        let updatedData: Data
        switch preview.client {
        case .claudeDesktop, .cursor, .windsurf, .claudeCode, .geminiCLI, .antigravity, .orca:
            updatedData = try Self.updatedJSONData(
                existingURL: currentlyExists ? configURL : nil,
                action: preview.action,
                executablePath: preview.targetExecutablePath,
                displayPath: preview.configDisplayPath
            )
        case .zed:
            updatedData = try Self.updatedZedJSONData(
                existingURL: currentlyExists ? configURL : nil,
                action: preview.action,
                executablePath: preview.targetExecutablePath,
                displayPath: preview.configDisplayPath
            )
        case .openCode:
            updatedData = try Self.updatedOpenCodeJSONData(
                existingURL: currentlyExists ? configURL : nil,
                action: preview.action,
                executablePath: preview.targetExecutablePath,
                displayPath: preview.configDisplayPath
            )
        case .codex:
            updatedData = try Self.updatedCodexTOMLData(
                existingURL: currentlyExists ? configURL : nil,
                action: preview.action,
                executablePath: preview.targetExecutablePath
            )
        }

        let stagingURL = parentDir.appendingPathComponent(
            ".\(configURL.lastPathComponent).cleannest-stage-\(UUID().uuidString)",
            isDirectory: false
        )
        defer { try? fm.removeItem(at: stagingURL) }

        do {
            try updatedData.write(to: stagingURL, options: .atomic)
            let preservedPerms: Int
            if currentlyExists,
               let existingPerms = (try? fm.attributesOfItem(atPath: configURL.path))?[.posixPermissions] as? NSNumber {
                preservedPerms = existingPerms.intValue
            } else {
                preservedPerms = 0o600
            }
            try fm.setAttributes([.posixPermissions: preservedPerms], ofItemAtPath: stagingURL.path)
            if currentlyExists {
                _ = try fm.replaceItemAt(configURL, withItemAt: stagingURL)
            } else {
                try fm.moveItem(at: stagingURL, to: configURL)
            }
        } catch {
            throw CLIMCPIntegrationError.writeFailed(error.localizedDescription)
        }

        let summary: String
        switch preview.action {
        case .installOrUpdate:
            summary = "已向 \(preview.client.displayName) 写入只读 CleanNestMCP 配置。"
        case .remove:
            summary = "已从 \(preview.client.displayName) 移除 CleanNestMCP 条目。"
        }
        return CLIMCPMutationOutcome(
            targetPath: configURL.path,
            backupPath: backupPath,
            summary: summary
        )
    }

    private static func updatedJSONData(
        existingURL: URL?,
        action: MCPConfigChangeAction,
        executablePath: String,
        displayPath: String
    ) throws -> Data {
        var rootDict: [String: Any] = [:]
        if let existingURL {
            let raw = try Data(contentsOf: existingURL)
            if !raw.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                guard let parsed = try? JSONSerialization.jsonObject(with: raw, options: []),
                      let dict = parsed as? [String: Any] else {
                    throw CLIMCPIntegrationError.malformedExistingConfiguration(
                        "\(displayPath) 不是有效的 JSON 对象，已拒绝写入。"
                    )
                }
                rootDict = dict
            }
        }

        if let rawServers = rootDict["mcpServers"], !(rawServers is [String: Any]) {
            throw CLIMCPIntegrationError.malformedExistingConfiguration(
                "\(displayPath) 中的 mcpServers 不是对象，已拒绝写入。"
            )
        }

        var servers = (rootDict["mcpServers"] as? [String: Any]) ?? [:]
        switch action {
        case .installOrUpdate:
            servers["cleannest"] = [
                "command": executablePath
            ]
            rootDict["mcpServers"] = servers
        case .remove:
            servers.removeValue(forKey: "cleannest")
            if servers.isEmpty && rootDict.keys.count == 1 && rootDict["mcpServers"] != nil {
                rootDict["mcpServers"] = [String: Any]()
            } else {
                rootDict["mcpServers"] = servers
            }
        }

        var formatted = try JSONSerialization.data(
            withJSONObject: rootDict,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        formatted.append(0x0A)
        return formatted
    }

    private static func updatedZedJSONData(
        existingURL: URL?,
        action: MCPConfigChangeAction,
        executablePath: String,
        displayPath: String
    ) throws -> Data {
        var rootDict: [String: Any] = [:]
        if let existingURL {
            let raw = try Data(contentsOf: existingURL)
            if !raw.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                guard let parsed = try? JSONSerialization.jsonObject(with: raw, options: []),
                      let dict = parsed as? [String: Any] else {
                    throw CLIMCPIntegrationError.malformedExistingConfiguration(
                        "\(displayPath) 含 JSONC 注释或非标准 JSON，为保护你的原注释已拒绝写入。"
                    )
                }
                rootDict = dict
            }
        }

        if let rawServers = rootDict["context_servers"], !(rawServers is [String: Any]) {
            throw CLIMCPIntegrationError.malformedExistingConfiguration(
                "\(displayPath) 中的 context_servers 不是对象，已拒绝写入。"
            )
        }

        var servers = (rootDict["context_servers"] as? [String: Any]) ?? [:]
        switch action {
        case .installOrUpdate:
            servers["cleannest"] = [
                "command": [
                    "path": executablePath,
                    "args": [String]()
                ]
            ]
            rootDict["context_servers"] = servers
        case .remove:
            servers.removeValue(forKey: "cleannest")
            if servers.isEmpty && rootDict.keys.count == 1 && rootDict["context_servers"] != nil {
                rootDict["context_servers"] = [String: Any]()
            } else {
                rootDict["context_servers"] = servers
            }
        }

        var formatted = try JSONSerialization.data(
            withJSONObject: rootDict,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        formatted.append(0x0A)
        return formatted
    }

    private static func updatedOpenCodeJSONData(
        existingURL: URL?,
        action: MCPConfigChangeAction,
        executablePath: String,
        displayPath: String
    ) throws -> Data {
        var rootDict: [String: Any] = [:]
        if let existingURL {
            let raw = try Data(contentsOf: existingURL)
            if !raw.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                guard let parsed = try? JSONSerialization.jsonObject(with: raw, options: []),
                      let dict = parsed as? [String: Any] else {
                    throw CLIMCPIntegrationError.malformedExistingConfiguration(
                        "\(displayPath) 含 JSONC 注释或非标准 JSON，为保护你的原配置已拒绝自动改写。"
                    )
                }
                rootDict = dict
            }
        }

        if let rawServers = rootDict["mcp"], !(rawServers is [String: Any]) {
            throw CLIMCPIntegrationError.malformedExistingConfiguration(
                "\(displayPath) 中的 mcp 字段不是对象，已拒绝写入。"
            )
        }

        var servers = (rootDict["mcp"] as? [String: Any]) ?? [:]
        switch action {
        case .installOrUpdate:
            servers["cleannest"] = [
                "type": "local",
                "command": [executablePath],
                "enabled": true
            ]
            rootDict["mcp"] = servers
        case .remove:
            servers.removeValue(forKey: "cleannest")
            if servers.isEmpty && rootDict.keys.count == 1 && rootDict["mcp"] != nil {
                rootDict["mcp"] = [String: Any]()
            } else {
                rootDict["mcp"] = servers
            }
        }

        var formatted = try JSONSerialization.data(
            withJSONObject: rootDict,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        formatted.append(0x0A)
        return formatted
    }

    private static func updatedCodexTOMLData(
        existingURL: URL?,
        action: MCPConfigChangeAction,
        executablePath: String
    ) throws -> Data {
        let existingText = try existingURL.map { try String(contentsOf: $0, encoding: .utf8) } ?? ""
        let inspection = try CLIMCPIntegrationInspector.inspectCodexTOML(existingText).get()
        var lines = existingText.isEmpty ? [] : existingText.components(separatedBy: "\n")

        let escapedPath = executablePath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let newSection = [
            "[mcp_servers.cleannest]",
            "command = \"\(escapedPath)\""
        ]

        switch action {
        case .installOrUpdate:
            if let range = inspection.sectionLineRange {
                var replacement = newSection
                if range.upperBound < lines.count {
                    replacement.append("")
                }
                lines.replaceSubrange(range, with: replacement)
            } else {
                while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                    lines.removeLast()
                }
                if !lines.isEmpty {
                    lines.append("")
                }
                lines.append(contentsOf: newSection)
            }
        case .remove:
            if let range = inspection.sectionLineRange {
                lines.removeSubrange(range)
                while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                    lines.removeLast()
                }
            }
        }

        let finalString = lines.isEmpty ? "" : (lines.joined(separator: "\n") + "\n")
        return Data(finalString.utf8)
    }

    private static func backupTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return "\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(6).lowercased())"
    }
}

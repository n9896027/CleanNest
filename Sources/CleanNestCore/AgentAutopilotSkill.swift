import Darwin
import Foundation

public enum AgentAutopilotSkillTargetKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case codex
    case claude
    case sharedAgents
    case antigravity

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .codex: return "Codex Skills"
        case .claude: return "Claude Code Skills"
        case .sharedAgents: return "Shared Agent Skills"
        case .antigravity: return "Antigravity Skills"
        }
    }

    public var relativeDirectoryDisplayPath: String {
        switch self {
        case .codex: return "~/.codex/skills/cleannest-autopilot"
        case .claude: return "~/.claude/skills/cleannest-autopilot"
        case .sharedAgents: return "~/.agents/skills/cleannest-autopilot"
        case .antigravity: return "~/.gemini/antigravity/skills/cleannest-autopilot"
        }
    }

    public func installURL(homeDirectory: URL) -> URL {
        switch self {
        case .codex:
            return homeDirectory.appendingPathComponent(".codex/skills/cleannest-autopilot", isDirectory: true)
        case .claude:
            return homeDirectory.appendingPathComponent(".claude/skills/cleannest-autopilot", isDirectory: true)
        case .sharedAgents:
            return homeDirectory.appendingPathComponent(".agents/skills/cleannest-autopilot", isDirectory: true)
        case .antigravity:
            return homeDirectory.appendingPathComponent(".gemini/antigravity/skills/cleannest-autopilot", isDirectory: true)
        }
    }
}

public enum AgentAutopilotSkillInstallState: Equatable, Sendable {
    case linkedToCurrentApp(symlinkPath: String, targetPath: String)
    case linkedToOtherCleanNest(symlinkPath: String, targetPath: String)
    case conflictNonCleanNest(symlinkPath: String, detail: String)
    case notInstalled(symlinkPath: String, parentDetected: Bool)

    public var isLinkedToCurrentApp: Bool {
        if case .linkedToCurrentApp = self { return true }
        return false
    }
}

public struct AgentAutopilotSkillTargetStatus: Identifiable, Equatable, Sendable {
    public let target: AgentAutopilotSkillTargetKind
    public let displayPath: String
    public let state: AgentAutopilotSkillInstallState

    public var id: String { target.id }

    public init(
        target: AgentAutopilotSkillTargetKind,
        displayPath: String,
        state: AgentAutopilotSkillInstallState
    ) {
        self.target = target
        self.displayPath = displayPath
        self.state = state
    }
}

public struct AgentAutopilotSkillBudgetCheck: Equatable, Sendable {
    public static let maximumTotalBytes = 900
    public static let maximumFrontmatterBytes = 240

    public let totalBytes: Int
    public let frontmatterBytes: Int
    public let isWithinBudget: Bool

    public init(totalBytes: Int, frontmatterBytes: Int, isWithinBudget: Bool) {
        self.totalBytes = totalBytes
        self.frontmatterBytes = frontmatterBytes
        self.isWithinBudget = isWithinBudget
    }
}

public struct AgentAutopilotSkillInspector: Sendable {
    public static let skillDirectoryName = "cleannest-autopilot"
    public static let bundleRelativeSkillDirectory = "AgentSkills/cleannest-autopilot"

    public let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory.standardizedFileURL
    }

    public static func defaultBundledSkillDirectory(bundle: Bundle = .main) -> URL? {
        guard let resourcesURL = bundle.resourceURL else { return nil }
        let candidate = resourcesURL
            .appendingPathComponent(bundleRelativeSkillDirectory, isDirectory: true)
            .standardizedFileURL
        guard FileManager.default.fileExists(atPath: candidate.appendingPathComponent("SKILL.md").path) else {
            return nil
        }
        return candidate
    }

    public static func verifySkillBudget(at skillFileURL: URL) throws -> AgentAutopilotSkillBudgetCheck {
        let data = try Data(contentsOf: skillFileURL)
        let bytes = Array(data)
        guard bytes.count >= 8, Array(bytes.prefix(4)) == Array("---\n".utf8) else {
            return AgentAutopilotSkillBudgetCheck(totalBytes: bytes.count, frontmatterBytes: bytes.count, isWithinBudget: false)
        }
        var closingEnd: Int?
        var index = 4
        while index < bytes.count {
            var lineEnd = index
            while lineEnd < bytes.count && bytes[lineEnd] != 0x0A {
                lineEnd += 1
            }
            let nextStart = lineEnd < bytes.count ? lineEnd + 1 : bytes.count
            let line = Array(bytes[index..<lineEnd])
            if line == Array("---".utf8) {
                closingEnd = nextStart
                break
            }
            index = nextStart
        }
        let fmBytes = closingEnd ?? bytes.count
        let within = bytes.count < AgentAutopilotSkillBudgetCheck.maximumTotalBytes
            && fmBytes < AgentAutopilotSkillBudgetCheck.maximumFrontmatterBytes
            && closingEnd != nil
        return AgentAutopilotSkillBudgetCheck(
            totalBytes: bytes.count,
            frontmatterBytes: fmBytes,
            isWithinBudget: within
        )
    }

    public func inspectAllTargets(bundledSkillDirectory: URL) -> [AgentAutopilotSkillTargetStatus] {
        AgentAutopilotSkillTargetKind.allCases.map { target in
            inspectTarget(target, bundledSkillDirectory: bundledSkillDirectory)
        }
    }

    public func inspectTarget(
        _ target: AgentAutopilotSkillTargetKind,
        bundledSkillDirectory: URL
    ) -> AgentAutopilotSkillTargetStatus {
        let installURL = target.installURL(homeDirectory: homeDirectory).standardizedFileURL
        let normalizedSource = bundledSkillDirectory.standardizedFileURL.path
        let fm = FileManager.default
        let parentDetected = fm.fileExists(atPath: installURL.deletingLastPathComponent().path)

        var st = stat()
        guard installURL.path.withCString({ lstat($0, &st) }) == 0 else {
            return AgentAutopilotSkillTargetStatus(
                target: target,
                displayPath: target.relativeDirectoryDisplayPath,
                state: .notInstalled(symlinkPath: installURL.path, parentDetected: parentDetected)
            )
        }

        guard (st.st_mode & S_IFMT) == S_IFLNK else {
            return AgentAutopilotSkillTargetStatus(
                target: target,
                displayPath: target.relativeDirectoryDisplayPath,
                state: .conflictNonCleanNest(
                    symlinkPath: installURL.path,
                    detail: "目标位置已存在非软链文件或目录，按 fail-closed 原则拒绝覆盖。"
                )
            )
        }

        guard let destination = try? fm.destinationOfSymbolicLink(atPath: installURL.path) else {
            return AgentAutopilotSkillTargetStatus(
                target: target,
                displayPath: target.relativeDirectoryDisplayPath,
                state: .conflictNonCleanNest(
                    symlinkPath: installURL.path,
                    detail: "无法解析既有软链目标，拒绝覆盖。"
                )
            )
        }
        let resolvedDestination: String
        if destination.hasPrefix("/") {
            resolvedDestination = URL(fileURLWithPath: destination).standardizedFileURL.path
        } else {
            resolvedDestination = installURL.deletingLastPathComponent()
                .appendingPathComponent(destination)
                .standardizedFileURL.path
        }

        if resolvedDestination == normalizedSource {
            return AgentAutopilotSkillTargetStatus(
                target: target,
                displayPath: target.relativeDirectoryDisplayPath,
                state: .linkedToCurrentApp(symlinkPath: installURL.path, targetPath: resolvedDestination)
            )
        }
        if resolvedDestination.hasSuffix("/AgentSkills/cleannest-autopilot") {
            return AgentAutopilotSkillTargetStatus(
                target: target,
                displayPath: target.relativeDirectoryDisplayPath,
                state: .linkedToOtherCleanNest(symlinkPath: installURL.path, targetPath: resolvedDestination)
            )
        }
        return AgentAutopilotSkillTargetStatus(
            target: target,
            displayPath: target.relativeDirectoryDisplayPath,
            state: .conflictNonCleanNest(
                symlinkPath: installURL.path,
                detail: CoreText.format("既有软链指向外部目录（%@），拒绝覆盖。", resolvedDestination)
            )
        )
    }
}

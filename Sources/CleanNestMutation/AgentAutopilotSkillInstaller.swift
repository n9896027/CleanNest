import CleanNestCore
import Foundation

public enum AgentAutopilotSkillInstallError: LocalizedError, Equatable, Sendable {
    case missingBundledSkill(String)
    case budgetExceeded(totalBytes: Int, frontmatterBytes: Int)
    case conflictingTarget(String)

    public var errorDescription: String? {
        switch self {
        case .missingBundledSkill(let path):
            return "未找到内置官方技能文件：\(path)"
        case .budgetExceeded(let total, let fm):
            return "官方微技能超过字节预算（全文 \(total) B / frontmatter \(fm) B）。"
        case .conflictingTarget(let detail):
            return detail
        }
    }
}

public struct AgentAutopilotSkillInstallOutcome: Equatable, Sendable {
    public let target: AgentAutopilotSkillTargetKind
    public let symlinkPath: String
    public let sourcePath: String
    public let summary: String

    public init(target: AgentAutopilotSkillTargetKind, symlinkPath: String, sourcePath: String, summary: String) {
        self.target = target
        self.symlinkPath = symlinkPath
        self.sourcePath = sourcePath
        self.summary = summary
    }
}

/// Fail-closed symlink installer for the single-source-of-truth `cleannest-autopilot` micro-skill.
/// Never overwrites regular files, directories, or foreign symlinks.
public struct AgentAutopilotSkillInstaller: Sendable {
    public let inspector: AgentAutopilotSkillInspector

    public init(inspector: AgentAutopilotSkillInspector = AgentAutopilotSkillInspector()) {
        self.inspector = inspector
    }

    public func installSymlink(
        for target: AgentAutopilotSkillTargetKind,
        bundledSkillDirectory: URL
    ) throws -> AgentAutopilotSkillInstallOutcome {
        let sourceDir = bundledSkillDirectory.standardizedFileURL
        let skillFile = sourceDir.appendingPathComponent("SKILL.md", isDirectory: false)
        let fm = FileManager.default
        guard fm.fileExists(atPath: skillFile.path) else {
            throw AgentAutopilotSkillInstallError.missingBundledSkill(skillFile.path)
        }
        let budget = try AgentAutopilotSkillInspector.verifySkillBudget(at: skillFile)
        guard budget.isWithinBudget else {
            throw AgentAutopilotSkillInstallError.budgetExceeded(
                totalBytes: budget.totalBytes,
                frontmatterBytes: budget.frontmatterBytes
            )
        }

        let current = inspector.inspectTarget(target, bundledSkillDirectory: sourceDir)
        if case .conflictNonCleanNest(_, let detail) = current.state {
            throw AgentAutopilotSkillInstallError.conflictingTarget(detail)
        }

        let destination = target.installURL(homeDirectory: inspector.homeDirectory).standardizedFileURL
        let parentDir = destination.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let staging = parentDir.appendingPathComponent(".cleannest-skill-\(UUID().uuidString)", isDirectory: false)
        defer { try? fm.removeItem(at: staging) }
        try fm.createSymbolicLink(atPath: staging.path, withDestinationPath: sourceDir.path)

        if (try? fm.attributesOfItem(atPath: destination.path)) != nil {
            try fm.removeItem(at: destination)
        }
        try fm.moveItem(at: staging, to: destination)

        return AgentAutopilotSkillInstallOutcome(
            target: target,
            symlinkPath: destination.path,
            sourcePath: sourceDir.path,
            summary: "已为 \(target.displayName) 建立指向 CleanNest 官方微技能的软链。"
        )
    }

    public func uninstallSymlink(
        for target: AgentAutopilotSkillTargetKind,
        bundledSkillDirectory: URL
    ) throws -> AgentAutopilotSkillInstallOutcome {
        let sourceDir = bundledSkillDirectory.standardizedFileURL
        let current = inspector.inspectTarget(target, bundledSkillDirectory: sourceDir)
        switch current.state {
        case .conflictNonCleanNest(_, let detail):
            throw AgentAutopilotSkillInstallError.conflictingTarget(detail)
        case .notInstalled(let path, _):
            return AgentAutopilotSkillInstallOutcome(
                target: target,
                symlinkPath: path,
                sourcePath: sourceDir.path,
                summary: "\(target.displayName) 尚未安装 CleanNest 微技能软链。"
            )
        case .linkedToCurrentApp(let path, _), .linkedToOtherCleanNest(let path, _):
            try FileManager.default.removeItem(atPath: path)
            return AgentAutopilotSkillInstallOutcome(
                target: target,
                symlinkPath: path,
                sourcePath: sourceDir.path,
                summary: "已移除 \(target.displayName) 的 CleanNest 微技能软链。"
            )
        }
    }
}

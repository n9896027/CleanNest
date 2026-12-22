import AppKit
import Foundation
import CleanNestCore

enum ADEInsightPhase: Equatable {
    case idle
    case scanning(startedAt: Date)
    case ready
    case failed(ADEInsightFailure)

    var isScanning: Bool {
        if case .scanning = self { return true }
        return false
    }
}

enum ADEInsightFailure: Error, Equatable, Sendable {
    case homeUnreadable
    case internalError
}

/// Exhaustive enum-to-localized-sentence mapping for v0.15.1 Core reason codes.
/// Core never emits UI prose; every code maps to a complete localized sentence
/// with zero phrase concatenation and zero "configured"/"fixed" wording.
enum ADELocalizedCopy {
    static func harnessDisplayName(_ harness: ADEHarness) -> String {
        switch harness {
        case .claudeCode:
            return "Claude Code"
        case .codex:
            return "Codex"
        case .gemini:
            return "Gemini"
        case .pi:
            return "Pi"
        case .orcaBot:
            return "Orca Bot"
        }
    }

    static func promptRoleDisplayName(_ role: ADEPromptRole) -> String {
        switch role {
        case .globalInstructions:
            return CNL10n.string("全局指令")
        case .botSoul:
            return CNL10n.string("Bot 设定（SOUL）")
        case .botMemory:
            return CNL10n.string("Bot 记忆（MEMORY.md）")
        }
    }

    static func adeFindingReason(_ reason: ADEFindingReason) -> String {
        switch reason {
        case .exceedsReadLimit:
            return CNL10n.string("文件超过 1 MiB 读取上限，仅记录已知元数据，未继续读取内容。")
        case .unreadable:
            return CNL10n.string("受系统权限限制无法读取该文件，不是文件不存在，不猜测大小。")
        case .notRegularFile:
            return CNL10n.string("该路径不是常规文件，已跳过估算。")
        case .deniedByPrivacyPolicy:
            return CNL10n.string("命中隐私排除规则，已跳过读取。")
        case .unterminatedFrontmatter:
            return CNL10n.string("SKILL.md 的 frontmatter 缺少结束分隔符，结果需要你确认。")
        case .memoryOverByteBudget:
            return CNL10n.string("MEMORY.md 超过 6 KB 常驻预算，会拉高每轮上下文开销。")
        case .memoryOverEntryBudget:
            return CNL10n.string("MEMORY.md 条目数超过 25 条建议上限，建议人工归档旧条目。")
        case .frontmatterOverBudget:
            return CNL10n.string("SKILL.md 的 frontmatter 超过 1 KB 预算，每轮都会常驻载入。")
        case .brokenLink:
            return CNL10n.string("符号链接目标失效，无法核验对应技能文件。")
        case .linkOutOfScope:
            return CNL10n.string("符号链接指向用户主目录之外，已按边界策略跳过。")
        }
    }

    static func skillInstallForm(_ form: ADESkillInstallForm) -> String {
        switch form {
        case .symlink:
            return CNL10n.string("符号链接")
        case .hardCopy:
            return CNL10n.string("独立副本")
        }
    }

    static func skillSyncState(_ state: ADESkillSyncState) -> String {
        switch state {
        case .single:
            return CNL10n.string("单处安装")
        case .linkedInSync:
            return CNL10n.string("软链同步")
        case .duplicateHardCopyInSync:
            return CNL10n.string("多份副本内容一致")
        case .driftedHardCopy:
            return CNL10n.string("硬拷贝已漂移")
        case .divergentCopies:
            return CNL10n.string("多份副本内容分叉")
        case .brokenOrOutOfScopeLink:
            return CNL10n.string("软链失效或越界")
        }
    }

    static func automationStateLabel(_ state: AutomationPrecheckState) -> String {
        switch state {
        case .gated:
            return CNL10n.string("含预检门禁")
        case .missingPrecheck:
            return CNL10n.string("缺少 --precheck")
        case .notApplicable:
            return CNL10n.string("低频任务")
        case .uncertain:
            return CNL10n.string("需要你确认")
        }
    }

    static func automationReason(_ reason: AutomationPrecheckReason) -> String {
        switch reason {
        case .unrecognizedSchedule:
            return CNL10n.string("未能解析该任务的定时表达式，无法判断触发频率。")
        }
    }

    static func automationIntervalText(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else {
            return CNL10n.string("周期未知")
        }
        if seconds < 60 {
            return CNL10n.format("每 %@ 秒", String(describing: seconds))
        }
        if seconds < 3_600 {
            return CNL10n.format("每 %@ 分钟", String(describing: seconds / 60))
        }
        if seconds < 86_400 {
            return CNL10n.format("每 %@ 小时", String(describing: seconds / 3_600))
        }
        return CNL10n.format("每 %@ 天", String(describing: seconds / 86_400))
    }

    static func ciFindingDescription(_ kind: CIWorkflowFindingKind) -> String {
        switch kind {
        case .missingPathFilter:
            return CNL10n.string("缺少变更路径判定，仅改文档也会触发完整工作流。")
        case .missingConcurrencyCancel:
            return CNL10n.string("缺少 concurrency 取消策略，连续推送时会重复排队运行。")
        }
    }

    static func ciCostClassLabel(_ costClass: CIWorkflowCostClass) -> String {
        switch costClass {
        case .macOSRunner:
            return CNL10n.string("macOS 运行器")
        case .standardRunner:
            return CNL10n.string("标准运行器")
        case .unknown:
            return CNL10n.string("运行器未知")
        }
    }

    static func deepAuditReason(_ reason: LaunchAgentDeepReason) -> String {
        switch reason {
        case .exit127WithMissingTarget:
            return CNL10n.string("最近退出码为 127，且配置指向的可执行目标已不存在。")
        case .exit127TargetPresent:
            return CNL10n.string("最近退出码为 127，但目标文件仍在，可能是依赖命令或 PATH 缺失。")
        case .plistNotFoundInScannedDirectories:
            return CNL10n.string("在已扫描的 LaunchAgents 目录中未找到对应 plist，需要你确认来源。")
        case .programMissing:
            return CNL10n.string("定时任务指向的主程序路径已不存在。")
        case .scriptMissing:
            return CNL10n.string("定时任务参数中指向的脚本文件已不存在。")
        case .pathNotAbsolute:
            return CNL10n.string("任务目标不是绝对路径，无法在不执行的情况下核实是否存在。")
        case .pathOnDetachableVolume:
            return CNL10n.string("目标位于外接卷上，可能只是磁盘未挂载，需要你确认。")
        case .parentUnreadable:
            return CNL10n.string("上级目录受权限限制无法读取，不能断言目标缺失。")
        case .backupSuffix:
            return CNL10n.string("LaunchAgents 目录中留有备份后缀文件（如 .bak / .disabled）。")
        case .soakNamedNotLoaded:
            return CNL10n.string("发现未加载的测试/浸泡命名文件，可先在访达核对用途。")
        case .symlinkNotFollowed:
            return CNL10n.string("该条目为符号链接，按只读边界未继续跟随，需要你确认。")
        case .argumentPathUnderModelRoot:
            return CNL10n.string("该停用守护进程参数直接指向本地模型目录，关联独占模型权重。")
        case .platformOnlyMatch:
            return CNL10n.string("仅按模型平台间接匹配到权重目录，未找到精确参数路径，需要你确认。")
        case .weightsLocked:
            return CNL10n.string("关联模型权重目前处于占用或锁定状态，仅作只读展示。")
        case .supervisorStillLoaded:
            return CNL10n.string("该守护进程仍处于加载状态，不判定为停用冷权重。")
        }
    }

    static func projectArtifactTierLabel(_ tier: ProjectArtifactActivityTier?) -> String {
        switch tier {
        case .hot:
            return CNL10n.string("热编译缓存 · 建议保留")
        case .dormant:
            return CNL10n.string("可重建冷缓存")
        case .unknown, nil:
            return CNL10n.string("活跃度未知 · 仅供查看")
        }
    }

    static func projectArtifactTierReason(_ reason: ProjectArtifactTierReason) -> String {
        switch reason {
        case .recentCommit:
            return CNL10n.string("所属 Git 仓库近期有提交记录，判定为活跃项目。")
        case .recentSourceChange:
            return CNL10n.string("项目源码或配置文件近期有修改，判定为活跃项目。")
        case .gitDirty:
            return CNL10n.string("所属 Git 仓库存在未提交或未跟踪更改，已自动保护。")
        case .commitOlderThanThreshold:
            return CNL10n.string("所属 Git 仓库所有分支最近一次提交均早于休眠阈值。")
        case .sourceOlderThanThreshold:
            return CNL10n.string("项目源码与配置文件修改时间均早于休眠阈值。")
        case .gitClean:
            return CNL10n.string("所属 Git 仓库当前工作区干净，无未提交改动。")
        case .notGitRepository:
            return CNL10n.string("未检测到所属 Git 仓库，无法确认活跃度，仅供查看。")
        case .gitUnavailable:
            return CNL10n.string("未能读取 Git 活跃度信息，按安全策略保持只读。")
        case .noCommits:
            return CNL10n.string("所属 Git 仓库尚无提交记录，按安全策略保持只读。")
        }
    }

    static func evidenceBadgeText(_ level: AuditEvidenceLevel) -> String {
        switch level {
        case .verified:
            return CNL10n.string("已确认")
        case .uncertain:
            return CNL10n.string("需要你确认")
        }
    }
}

@MainActor
extension AppStore {
    var hasAnyADEInsightReport: Bool {
        adeContextTaxReport != nil
            || automationPrecheckReport != nil
            || ciWorkflowAuditReport != nil
    }

    var latestADEInsightCapturedAt: Date? {
        [
            adeContextTaxReport?.capturedAt,
            automationPrecheckReport?.capturedAt,
            ciWorkflowAuditReport?.capturedAt
        ]
        .compactMap { $0 }
        .max()
    }

    var isADEInsightStale: Bool {
        guard let capturedAt = latestADEInsightCapturedAt else { return false }
        return Date().timeIntervalSince(capturedAt) > 24 * 3_600
    }

    func refreshADEInsights() async {
        guard !demoMode else { return }

        let scanID = UUID()
        adeInsightScanID = scanID
        activeADEInsightTask?.cancel()
        adeInsightCancelNotice = nil
        adeInsightPhase = .scanning(startedAt: Date())

        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        await workspaceValidationTask?.value
        guard !Task.isCancelled, adeInsightScanID == scanID else { return }
        let workspaceRoots = optedInWorkspaceRoots

        let task = Task<Void, Never> { [weak self] in
            let detachedTask = Task.detached(priority: .utility) { () -> Result<
                (ADEContextTaxReport, AutomationPrecheckReport, CIWorkflowAuditReport),
                ADEInsightFailure
            > in
                guard FileManager.default.isReadableFile(atPath: home.path) else {
                    return .failure(.homeUnreadable)
                }
                if Task.isCancelled {
                    return .failure(.internalError)
                }
                async let taxReport = ADEContextTaxScanner(homeDirectory: home).scan()
                async let autoReport = AutomationPrecheckAdvisor().audit()
                async let ciReport = CIWorkflowAuditor(workspaceRoots: workspaceRoots).audit()
                let resolved = await (taxReport, autoReport, ciReport)
                if Task.isCancelled {
                    return .failure(.internalError)
                }
                return .success(resolved)
            }

            let outcome = await withTaskCancellationHandler {
                await detachedTask.value
            } onCancel: {
                detachedTask.cancel()
            }

            await MainActor.run {
                guard let self, self.adeInsightScanID == scanID else { return }
                self.activeADEInsightTask = nil

                if Task.isCancelled {
                    self.adeInsightPhase = self.hasAnyADEInsightReport ? .ready : .idle
                    if self.hasAnyADEInsightReport {
                        self.adeInsightCancelNotice = CNL10n.string("已取消，显示的是上一次结果")
                    }
                    return
                }

                switch outcome {
                case .success(let (tax, auto, ci)):
                    self.adeContextTaxReport = tax
                    self.automationPrecheckReport = auto
                    self.ciWorkflowAuditReport = ci
                    self.adeInsightPhase = .ready
                case .failure(let failure):
                    self.adeInsightPhase = .failed(failure)
                }
            }
        }

        activeADEInsightTask = task
        await task.value
    }

    func cancelADEInsightsScan() {
        adeInsightScanID = UUID()
        activeADEInsightTask?.cancel()
        activeADEInsightTask = nil
        if hasAnyADEInsightReport {
            adeInsightPhase = .ready
            adeInsightCancelNotice = CNL10n.string("已取消，显示的是上一次结果")
        } else {
            adeInsightPhase = .idle
            adeInsightCancelNotice = nil
        }
    }

    func copyPlainTextToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func launchctlBootoutCommand(for finding: LaunchAgentDeepFinding) -> String? {
        guard finding.kind == .runtimeGhostExit127,
              finding.evidence == .verified,
              let label = finding.label,
              LocalModelSupervisorControlPolicy.isSafeLabel(label) else {
            return nil
        }
        return "launchctl bootout gui/$(id -u)/\(label)"
    }

    func openColdProjectArtifactCaches() {
        cleanupFilterColdCachesOnly = true
        selection = .cleanup
        if !cleanupHasScanned, !isWorking, !demoMode {
            Task { await scanCleanup() }
        }
    }
}

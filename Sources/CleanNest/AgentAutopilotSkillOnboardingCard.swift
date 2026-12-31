import CleanNestCore
import SwiftUI

/// Settings -> Advanced card for managing the bundled `< 900B` `cleannest-autopilot`
/// micro-skill symlinks across detected AI coding assistant skill directories.
struct AgentAutopilotSkillOnboardingCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin

    private var linkedCount: Int {
        store.agentAutopilotSkillStatuses.filter { $0.state.isLinkedToCurrentApp }.count
    }

    private var totalCount: Int {
        store.agentAutopilotSkillStatuses.count
    }

    var body: some View {
        let accentTint = CNTheme.accent(for: visualSkin)
        let successTint = CNTheme.success(for: visualSkin)

        return SurfaceCard(
            title: "官方 cleannest-autopilot 微技能（< 1 KB 零上下文税软链）",
            symbol: "sparkles.rectangle.stack",
            tint: accentTint
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(CNL10n.string("让任意已接入 AI 助手理解令牌化安全边界与延迟清理流程"))
                            .font(.subheadline.weight(.semibold))
                        Text(CNL10n.string("以单一真相源符号链接挂载 App 内置微技能，随应用升级自动同步、零漂移硬拷贝，全文低于 900 Bytes 不挤占上下文窗口。"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    StatusPill(
                        text: totalCount > 0
                            ? CNL10n.format("已就绪 %d / %d", linkedCount, totalCount)
                            : CNL10n.string("未检测到内置技能"),
                        symbol: linkedCount > 0 ? "checkmark.circle" : "link",
                        style: linkedCount > 0 ? .success : .neutral,
                        showDot: false
                    )
                }

                // Guided prompt example callout
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(accentTint)
                    Text(CNL10n.string("接入后，直接对你的 AI 说：「全自动帮我操作 CleanNest」"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    CNTelemetryTag(text: "< 900 B · Symlink")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .cnOpticalInnerBlock(cornerRadius: 9, tint: accentTint)

                if let msg = store.agentAutopilotMessage, !msg.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: store.agentAutopilotMessageIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(store.agentAutopilotMessageIsWarning ? CNTheme.warning : successTint)
                        Text(verbatim: msg)
                            .font(.caption)
                            .foregroundStyle(store.agentAutopilotMessageIsWarning ? CNTheme.warning : .primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        Button {
                            store.clearAgentAutopilotMessage()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(CNL10n.string("关闭微技能提示"))
                    }
                    .padding(10)
                    .background(
                        (store.agentAutopilotMessageIsWarning ? CNTheme.warning : successTint).opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 9)
                    )
                }

                if store.agentAutopilotSkillStatuses.isEmpty {
                    Text(CNL10n.string("当前运行环境未包含内置 AgentSkills 目录（打包后的 CleanNest.app 自动内置）。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 6) {
                        ForEach(store.agentAutopilotSkillStatuses) { status in
                            skillTargetRow(status)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button(CNL10n.string("一键创建 / 同步全部软链")) {
                        store.installAutopilotSkillSymlinks()
                    }
                    .cnPrimaryAuroraButton(size: .small)
                    .disabled(store.agentAutopilotSkillStatuses.isEmpty)

                    Button(CNL10n.string("移除全部软链")) {
                        store.uninstallAutopilotSkillSymlinks()
                    }
                    .cnDestructiveGlassButton(size: .small)
                    .disabled(linkedCount == 0 && !hasAnyOtherLinked)

                    Spacer(minLength: 8)

                    Button(CNL10n.string("刷新状态")) {
                        store.refreshAgentAutopilotState()
                    }
                    .cnSecondaryGlassButton(size: .small)
                }
            }
        }
    }

    private var hasAnyOtherLinked: Bool {
        store.agentAutopilotSkillStatuses.contains {
            if case .linkedToOtherCleanNest = $0.state { return true }
            return false
        }
    }

    private func skillTargetRow(_ status: AgentAutopilotSkillTargetStatus) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(CNL10n.string(status.target.displayName))
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(verbatim: status.displayPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(skillDetailText(status.state))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            skillStateBadge(status.state)
            skillRowActions(status)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8.5)
        .background(CNTheme.surfaceSubtle.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder
    private func skillStateBadge(_ state: AgentAutopilotSkillInstallState) -> some View {
        switch state {
        case .linkedToCurrentApp:
            StatusPill(text: CNL10n.string("已就绪"), symbol: "checkmark.circle", style: .success, showDot: false)
        case .linkedToOtherCleanNest:
            StatusPill(text: CNL10n.string("待同步路径"), symbol: "arrow.triangle.2.circlepath", style: .warning, showDot: false)
        case .conflictNonCleanNest:
            StatusPill(text: CNL10n.string("冲突保护"), symbol: "exclamationmark.shield", style: .warning, showDot: false)
        case .notInstalled(_, let parentDetected):
            StatusPill(
                text: parentDetected ? CNL10n.string("未软链") : CNL10n.string("目录未探测"),
                symbol: parentDetected ? "plus.circle" : "circle.dashed",
                style: .neutral,
                showDot: false
            )
        }
    }

    @ViewBuilder
    private func skillRowActions(_ status: AgentAutopilotSkillTargetStatus) -> some View {
        switch status.state {
        case .linkedToCurrentApp:
            Button(CNL10n.string("移除软链")) {
                store.uninstallAutopilotSkillSymlinks(targets: [status.target])
            }
            .cnDestructiveGlassButton(size: .mini)
        case .linkedToOtherCleanNest:
            HStack(spacing: 6) {
                Button(CNL10n.string("更新软链")) {
                    store.installAutopilotSkillSymlinks(targets: [status.target])
                }
                .cnPrimaryAuroraButton(size: .mini)
                Button(CNL10n.string("移除")) {
                    store.uninstallAutopilotSkillSymlinks(targets: [status.target])
                }
                .cnDestructiveGlassButton(size: .mini)
            }
        case .notInstalled:
            Button(CNL10n.string("创建软链")) {
                store.installAutopilotSkillSymlinks(targets: [status.target])
            }
            .cnPrimaryAuroraButton(size: .mini)
        case .conflictNonCleanNest:
            EmptyView()
        }
    }

    private func skillDetailText(_ state: AgentAutopilotSkillInstallState) -> String {
        switch state {
        case .linkedToCurrentApp:
            return CNL10n.string("已软链至当前 CleanNest.app 内置官方微技能，升级时自动保持最新。")
        case .linkedToOtherCleanNest(_, let targetPath):
            return CNL10n.format("当前指向另一份 CleanNest 副本：%@", targetPath)
        case .conflictNonCleanNest(_, let detail):
            return CNL10n.string(detail)
        case .notInstalled(_, let parentDetected):
            return parentDetected
                ? CNL10n.string("已检测到该客户端技能目录，点击即可创建零漂移软链。")
                : CNL10n.string("尚未检测到父级技能目录；创建软链时将按需自动建立目录。")
        }
    }
}

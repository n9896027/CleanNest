import CleanNestCore
import SwiftUI

/// Agent-Native Pro collaborative control plane integrated into Pro Cockpit -> Autopilot & Policy:
/// 1. Local UDS + Developer ID Broker status & pending Tier 1 plan trigger
/// 2. Tier 0 silent safe-domain pre-authorization matrix (off by default, explicit opt-in)
/// 3. Exit-triggered deferred cleanup queue with per-item countdown & cancel
/// 4. Cross-AI shared protection shield ledger (monotonic on MCP, removable here in GUI)
struct AgentAutopilotControlPanelView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AgentAutopilotBrokerCard()
                .id("agent-autopilot-panel")
            AgentTier0AuthorizationMatrixCard()
                .id("agent-tier0-matrix")
            AgentDeferredCleanupQueueCard()
                .id("agent-deferred-queue")
            AgentProtectionShieldLedgerCard()
                .id("agent-shield-ledger")
        }
    }
}

// MARK: - 1. Local IPC Broker Connection & Pending Tier 1 Status

private struct AgentAutopilotBrokerCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin

    var body: some View {
        let accentTint = CNTheme.accent(for: visualSkin)
        let successTint = CNTheme.success(for: visualSkin)
        let pendingPlans = store.actionablePendingAgentPlans

        return SurfaceCard(
            title: "Agent-Native 本地协同控制面",
            symbol: "cpu.fill",
            prominence: .prominent,
            tint: store.agentAutopilotBrokerRunning ? successTint : accentTint
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            StatusPill(
                                text: store.agentAutopilotBrokerRunning
                                    ? CNL10n.string("Broker 已就绪")
                                    : CNL10n.string("Broker 未启动"),
                                symbol: store.agentAutopilotBrokerRunning
                                    ? "checkmark.shield.fill"
                                    : "pause.circle",
                                style: store.agentAutopilotBrokerRunning ? .success : .neutral,
                                showDot: false
                            )
                            CNTelemetryTag(text: "UDS 0600 · TN3127")
                        }

                        Text(CNL10n.string("通过 Unix Domain Socket 与 Developer ID 内核签名校验接收个人 AI 的令牌化方案，100% 本地零联网，严禁原始路径与 PID 参数。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 10)

                    VStack(alignment: .trailing, spacing: 8) {
                        if let firstPlan = pendingPlans.first {
                            Button {
                                store.openAgentApprovalSheet(planID: firstPlan.id)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "checkmark.shield")
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text(CNL10n.format("审批待审方案（%d）", pendingPlans.count))
                                        .lineLimit(1)
                                }
                            }
                            .cnPrimaryAuroraButton(size: .small)
                            .fixedSize(horizontal: true, vertical: false)
                        }

                        Button(CNL10n.string("配置 10 款 AI 客户端与微技能")) {
                            store.openSettings(.advanced)
                        }
                        .cnSecondaryGlassButton(size: .small)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }

                if let firstPlan = pendingPlans.first {
                    pendingPlanPreviewStrip(plan: firstPlan, count: pendingPlans.count)
                }

                if let message = store.agentAutopilotMessage, !message.isEmpty {
                    agentFeedbackStrip(message: message, isWarning: store.agentAutopilotMessageIsWarning)
                }
            }
        }
    }

    private func pendingPlanPreviewStrip(plan: PendingAgentOptimizationPlan, count: Int) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 13))
                .foregroundStyle(CNTheme.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(count > 1
                    ? CNL10n.format("当前有 %d 份 Tier 1 优化方案等待人工审批", count)
                    : CNL10n.string("当前有 1 份 Tier 1 优化方案等待人工审批"))
                    .font(.system(size: 12.5, weight: .semibold))
                Text(verbatim: "\(plan.goalSummary) · \(CleanNestFormatting.bytes(plan.totalEstimatedBytes))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(CNL10n.string("展开审批卡")) {
                store.openAgentApprovalSheet(planID: plan.id)
            }
            .cnPrimaryAuroraButton(size: .mini)
        }
        .padding(10)
        .cnOpticalInnerBlock(cornerRadius: CNSurfaceTokens.innerBlockRadius, tint: CNTheme.warning)
    }

    private func agentFeedbackStrip(message: String, isWarning: Bool) -> some View {
        let tint = isWarning ? CNTheme.warning : CNTheme.success(for: visualSkin)
        return HStack(spacing: 8) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(tint)
            Text(verbatim: message)
                .font(.system(size: 12))
                .foregroundStyle(isWarning ? CNTheme.warning : .primary)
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
            .accessibilityLabel(CNL10n.string("关闭提示"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .cnOpticalInnerBlock(cornerRadius: 8, tint: tint)
    }
}

// MARK: - 2. Tier 0 Silent Safe-Domain Pre-Authorization Matrix

private struct AgentTier0AuthorizationMatrixCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin

    private var tier0Domains: [ProAutopilotDomain] {
        ProAutopilotDomain.allCases.filter(\.isTier0Eligible)
    }

    private var enabledCount: Int {
        tier0Domains.filter { store.proPreferenceLedger.isTier0DomainAuthorized($0) }.count
    }

    var body: some View {
        let accentTint = CNTheme.accent(for: visualSkin)
        return SurfaceCard(
            title: "Tier 0 静默安全域预授权矩阵",
            symbol: "switch.2",
            prominence: .standard,
            tint: accentTint
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Text(CNL10n.string("全部子域默认关闭，需逐项显式开启。仅移入系统废纸篓并记入可回滚事务账本，遇占锁自动转延迟队列（孤儿进程仅发送温和 SIGTERM）。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    StatusPill(
                        text: CNL10n.format("已开启 %d / %d", enabledCount, tier0Domains.count),
                        symbol: nil,
                        style: enabledCount > 0 ? .success : .neutral,
                        showDot: false
                    )
                }

                VStack(spacing: 8) {
                    ForEach(tier0Domains) { domain in
                        tier0DomainRow(domain)
                    }
                }
            }
        }
    }

    private func tier0DomainRow(_ domain: ProAutopilotDomain) -> some View {
        let isAuthorized = store.proPreferenceLedger.isTier0DomainAuthorized(domain)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(CNL10n.string(domain.displayName))
                        .font(.system(size: 13, weight: .semibold))
                    CNTelemetryTag(text: domain.rawValue)
                }
                Text(tier0DomainDescription(domain))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)

            Toggle(
                CNL10n.string(domain.displayName),
                isOn: Binding(
                    get: { isAuthorized },
                    set: { store.setTier0DomainAuthorized(domain, enabled: $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
            .accessibilityLabel(CNL10n.format("Tier 0 预授权：%@", CNL10n.string(domain.displayName)))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .cnOpticalInnerBlock(cornerRadius: 9)
    }

    private func tier0DomainDescription(_ domain: ProAutopilotDomain) -> String {
        switch domain {
        case .regenerableCache:
            return CNL10n.string("可再生的系统、构建工具与 AI 助手缓存，移入废纸篓且可原位还原。")
        case .deadMLXKVCache:
            return CNL10n.string("静置超 24 小时、无活跃模型引用且无进程占锁的 MLX KV 缓存。")
        case .orphanModelBlob:
            return CNL10n.string("已脱链的 Hugging Face 孤儿分片与中断的 Ollama 半截下载块。")
        case .packageStoreOrphan:
            return CNL10n.string("无项目硬链引用的 pnpm 孤立 CAS 块、uv 归档与 Homebrew 已装安装包。")
        case .codeSignClone:
            return CNL10n.string("无活跃句柄占用的系统代码签名临时克隆副本；占锁时自动转延迟队列。")
        case .orphanProcessTree:
            return CNL10n.string("失去宿主终端的 PPID=1 孤儿无头浏览器树与僵尸 MCP，仅发温和 SIGTERM。")
        default:
            return CNL10n.string("需要人工把关的优化域。")
        }
    }
}

// MARK: - 3. Exit-Triggered Deferred Cleanup Queue

private struct AgentDeferredCleanupQueueCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin

    private var queuedCount: Int {
        store.deferredCleanupQueueItems.filter { $0.status == .queued }.count
    }

    var body: some View {
        let accentTint = CNTheme.accentSecondary(for: visualSkin)
        return SurfaceCard(
            title: "退出触发式延迟清理队列",
            symbol: "clock.arrow.circlepath",
            prominence: .standard,
            tint: accentTint
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Text(CNL10n.string("零轮询监听应用与进程退出事件：目标退出 1.5 秒后复检 inode 与占用锁，安全移入废纸篓并归入原事务账本。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    StatusPill(
                        text: CNL10n.format("排队中 %d 项", queuedCount),
                        symbol: nil,
                        style: queuedCount > 0 ? .warning : .neutral,
                        showDot: false
                    )
                }

                if store.deferredCleanupQueueItems.isEmpty {
                    emptyQueuePlaceholder
                } else {
                    VStack(spacing: 8) {
                        ForEach(store.deferredCleanupQueueItems) { item in
                            deferredQueueRow(item)
                        }
                    }
                }
            }
        }
    }

    private var emptyQueuePlaceholder: some View {
        HStack(spacing: 10) {
            Image(systemName: "tray")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
            Text(CNL10n.string("当前没有等待退出的延迟清理项。当 AI 提交的目标正被浏览器或 IDE 占用时，会自动挂入此处并在目标退出后安全移入废纸篓。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .cnOpticalInnerBlock(cornerRadius: 9)
    }

    private func deferredQueueRow(_ item: DeferredCleanupQueueItem) -> some View {
        let accentTint = CNTheme.accent(for: visualSkin)
        let statusMeta = deferredStatusMeta(item.status)
        let blockerLabel: String = {
            if let proc = item.blockingProcessName, !proc.isEmpty {
                if let bundle = item.blockingBundleIdentifier, !bundle.isEmpty {
                    return "\(proc) (\(bundle))"
                }
                return proc
            }
            if let bundle = item.blockingBundleIdentifier, !bundle.isEmpty {
                return bundle
            }
            return CNL10n.string("等待占用进程释放")
        }()

        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: item.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    StatusPill(text: statusMeta.label, symbol: statusMeta.symbol, style: statusMeta.style, showDot: false)
                    CNTelemetryTag(text: CNL10n.string(item.domain.displayName))
                }

                HStack(spacing: 10) {
                    Text(CNL10n.format("等待退出：%@", blockerLabel))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if item.status == .queued {
                        Text(remainingCountdownText(until: item.expiresAt))
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            Spacer(minLength: 10)

            VStack(alignment: .trailing, spacing: 6) {
                Text(verbatim: CleanNestFormatting.bytes(item.allocatedBytes))
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(accentTint)
                    .monospacedDigit()

                if item.status == .queued {
                    Button(CNL10n.string("取消排队")) {
                        store.cancelDeferredCleanupItem(id: item.id)
                    }
                    .cnDestructiveGlassButton(size: .mini)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .cnOpticalInnerBlock(cornerRadius: 9)
    }

    private func deferredStatusMeta(_ status: DeferredCleanupItemStatus) -> (label: String, symbol: String, style: StatusPill.Style) {
        switch status {
        case .queued:
            return (CNL10n.string("等待退出"), "clock", .warning)
        case .completed:
            return (CNL10n.string("已移入废纸篓"), "checkmark.circle", .success)
        case .expired:
            return (CNL10n.string("已过期作废"), "hourglass.bottomhalf.filled", .neutral)
        case .staleIdentity:
            return (CNL10n.string("文件已变化 · 跳过"), "exclamationmark.shield", .warning)
        case .cancelled:
            return (CNL10n.string("已取消"), "xmark.circle", .neutral)
        case .failed:
            return (CNL10n.string("执行失败"), "exclamationmark.triangle", .danger)
        }
    }

    private func remainingCountdownText(until expiresAt: Date) -> String {
        let remaining = Int(expiresAt.timeIntervalSinceNow)
        if remaining <= 0 {
            return CNL10n.string("即将过期")
        }
        let days = remaining / 86_400
        let hours = (remaining % 86_400) / 3_600
        if days > 0 {
            return CNL10n.format("剩余 %d 天 %d 小时过期", days, hours)
        }
        let minutes = max(1, (remaining % 3_600) / 60)
        if hours > 0 {
            return CNL10n.format("剩余 %d 小时 %d 分钟过期", hours, minutes)
        }
        return CNL10n.format("剩余 %d 分钟过期", minutes)
    }
}

// MARK: - 4. Cross-AI Shared Protection Shield Ledger

private struct AgentProtectionShieldLedgerCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin

    private var allPathShields: [String] {
        Array(Set(store.proPreferenceLedger.protectedPathPrefixes + store.proPreferenceLedger.protectedGitRepoRoots)).sorted()
    }

    private var modelShields: [String] {
        store.proPreferenceLedger.protectedModelFamilies
    }

    private var totalShieldCount: Int {
        allPathShields.count + modelShields.count
    }

    var body: some View {
        let successTint = CNTheme.success(for: visualSkin)
        return SurfaceCard(
            title: "跨 AI 共享保护白名单账本",
            symbol: "lock.shield.fill",
            prominence: .standard,
            tint: successTint
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Text(CNL10n.string("本地 0600 零上云存储，跨全部 10 款 AI 客户端生效。MCP 侧严守只增不减防提示词注入，仅可在此 GUI 界面移除保护。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    StatusPill(
                        text: CNL10n.format("%d 条保护盾", totalShieldCount),
                        symbol: "shield.fill",
                        style: totalShieldCount > 0 ? .success : .neutral,
                        showDot: false
                    )
                }

                if totalShieldCount == 0 {
                    emptyShieldPlaceholder
                } else {
                    if !allPathShields.isEmpty {
                        shieldGroup(
                            title: CNL10n.string("路径与仓库保护盾"),
                            symbol: "folder.badge.minus",
                            entries: allPathShields,
                            isMonospaced: true
                        ) { entry in
                            store.removeProtectedPathShield(entry)
                        }
                    }

                    if !modelShields.isEmpty {
                        shieldGroup(
                            title: CNL10n.string("本地模型家族保护盾（family_key）"),
                            symbol: "cpu",
                            entries: modelShields,
                            isMonospaced: true
                        ) { entry in
                            store.removeProtectedModelFamilyShield(entry)
                        }
                    }
                }
            }
        }
    }

    private var emptyShieldPlaceholder: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
            Text(CNL10n.string("尚未添加自定义保护盾。在 Tier 1 审批卡点击「保留并永久记住」，或由个人 AI 通过 MCP 收紧保护后，将自动汇总于此。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .cnOpticalInnerBlock(cornerRadius: 9)
    }

    private func shieldGroup(
        title: String,
        symbol: String,
        entries: [String],
        isMonospaced: Bool,
        onRemove: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(verbatim: title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 6) {
                ForEach(entries, id: \.self) { entry in
                    HStack(alignment: .center, spacing: 10) {
                        Text(verbatim: displayShieldPath(entry))
                            .font(isMonospaced ? .system(size: 12, design: .monospaced) : .system(size: 12.5))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(CNL10n.string("移除保护")) {
                            onRemove(entry)
                        }
                        .cnDestructiveGlassButton(size: .mini)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .cnOpticalInnerBlock(cornerRadius: 8)
                }
            }
        }
    }

    private func displayShieldPath(_ raw: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if raw == home { return "~" }
        if raw.hasPrefix(home + "/") {
            return "~/" + raw.dropFirst(home.count + 1)
        }
        if raw.hasPrefix("/Users/demo/") {
            return "~/" + raw.dropFirst("/Users/demo/".count)
        }
        return raw
    }
}

import CleanNestCore
import SwiftUI

// MARK: - Persistent Non-Modal Pending Plan Banner

/// Top-of-stage banner surfaced whenever an AI client submits a Tier 1 optimization plan
/// awaiting explicit user confirmation. Adapts across Classic, Aurora, and Cosmic Sovereign skins.
struct AgentPendingPlanBanner: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let plans = store.actionablePendingAgentPlans
        if let primary = plans.first {
            bannerBody(primary: primary, totalCount: plans.count)
        }
    }

    private func bannerBody(primary: PendingAgentOptimizationPlan, totalCount: Int) -> some View {
        let isCosmic = visualSkin == .cosmic
        let isDark = colorScheme == .dark || isCosmic
        let accentTint = CNTheme.accent(for: visualSkin)
        let bgColor: Color = {
            if isCosmic {
                return CNSurfaceTokens.cosmicObsidianGlass.opacity(0.94)
            }
            return isDark
                ? Color(red: 0.075, green: 0.098, blue: 0.135)
                : Color(red: 0.949, green: 0.957, blue: 0.969)
        }()
        let borderColor: Color = isCosmic
            ? CNSurfaceTokens.cosmicAmberGold.opacity(0.45)
            : accentTint.opacity(isDark ? 0.36 : 0.28)
        let totalItems = store.actionablePendingAgentPlans.reduce(0) { $0 + $1.items.count }
        let totalBytes = store.actionablePendingAgentPlans.reduce(Int64(0)) { $0 + $1.totalEstimatedBytes }
        let summaryText: String = totalCount > 1
            ? CNL10n.format(
                "%d 份 AI 优化方案待审批 · 共 %d 项 · 约 %@",
                totalCount,
                totalItems,
                CleanNestFormatting.bytes(totalBytes)
            )
            : CNL10n.format(
                "AI 优化方案待审批 · %d 项候选 · 约 %@",
                primary.items.count,
                CleanNestFormatting.bytes(primary.totalEstimatedBytes)
            )

        return HStack(spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isCosmic ? CNSurfaceTokens.cosmicAmberGold : accentTint)

            Text(verbatim: summaryText)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isCosmic ? CNSurfaceTokens.cosmicPrimaryInk : CNSurfaceTokens.primaryInk(for: colorScheme))
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 8)

            Button(CNL10n.string("查看并审批")) {
                store.openAgentApprovalSheet(planID: primary.id)
            }
            .cnPrimaryAuroraButton(size: .mini)

            Button(CNL10n.string("协同台")) {
                store.openProCockpit(section: .autopilotGuard)
            }
            .cnSecondaryGlassButton(size: .mini)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(bgColor)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(borderColor)
                .frame(height: 0.9)
        }
    }
}

// MARK: - Native Tier 1 Optimization Approval Sheet

struct AgentOptimizationApprovalSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme

    let plan: PendingAgentOptimizationPlan

    @State private var excludedItemIDs: Set<String> = []

    private var currentPlan: PendingAgentOptimizationPlan {
        store.actionablePendingAgentPlans.first { $0.id == plan.id } ?? plan
    }

    private var restorableItems: [PendingAgentOptimizationItem] {
        currentPlan.items.filter { $0.consequence.isAutomaticallyRestorable }
    }

    private var nonRestorableItems: [PendingAgentOptimizationItem] {
        currentPlan.items.filter { !$0.consequence.isAutomaticallyRestorable }
    }

    private var selectedItems: [PendingAgentOptimizationItem] {
        currentPlan.items.filter { !excludedItemIDs.contains($0.id) }
    }

    private var selectedTotalBytes: Int64 {
        selectedItems.reduce(0) { partial, item in
            partial + (item.consequence.countsTowardReclaimedDiskSpace ? item.estimatedBytes : 0)
        }
    }

    private var hasMixedCommitmentsInSelection: Bool {
        let restorableSelected = selectedItems.contains { $0.consequence.isAutomaticallyRestorable }
        let nonRestorableSelected = selectedItems.contains { !$0.consequence.isAutomaticallyRestorable }
        return restorableSelected && nonRestorableSelected
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            sheetHeader
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 14)

            Rectangle()
                .fill(CNTheme.divider)
                .frame(height: 0.75)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !restorableItems.isEmpty && !nonRestorableItems.isEmpty {
                        mixedCommitmentNotice
                    }

                    if !restorableItems.isEmpty {
                        commitmentSection(
                            title: CNL10n.string("可原位还原项（移入废纸篓）"),
                            subtitle: CNL10n.string("执行后移入系统废纸篓并写入事务账本，可随时一键原位恢复（永久免许可证锁）。"),
                            symbol: "arrow.uturn.backward.circle.fill",
                            tint: CNTheme.success(for: visualSkin),
                            items: restorableItems
                        )
                    }

                    if !nonRestorableItems.isEmpty {
                        commitmentSection(
                            title: CNL10n.string("不可自动还原项（需重下或中断会话）"),
                            subtitle: CNL10n.string("此类操作不会进入废纸篓，请单独核对影响范围；若暂不执行，可取消勾选或点击「保留并永久记住」。"),
                            symbol: "exclamationmark.triangle.fill",
                            tint: CNTheme.warning,
                            items: nonRestorableItems
                        )
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
            }

            Rectangle()
                .fill(CNTheme.divider)
                .frame(height: 0.75)

            sheetFooter
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
        }
        .frame(width: 720, height: 640)
        .background(CNTheme.stage)
        .monospacedDigit()
        .onChange(of: currentPlan.items.map(\.id)) { _, validIDs in
            let validSet = Set(validIDs)
            excludedItemIDs = excludedItemIDs.intersection(validSet)
        }
    }

    private var sheetHeader: some View {
        let accentTint = CNTheme.accent(for: visualSkin)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                CNIconTile(symbol: "checkmark.shield.fill", tint: accentTint, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(CNL10n.string("AI 优化方案审批"))
                            .font(.system(size: 18, weight: .semibold))
                        StatusPill(
                            text: CNL10n.string("Tier 1 人工把关"),
                            symbol: "hand.raised.fill",
                            style: .warning,
                            showDot: false
                        )
                    }
                    Text(verbatim: currentPlan.goalSummary)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(verbatim: CleanNestFormatting.bytes(currentPlan.totalEstimatedBytes))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(accentTint)
                    Text(CNL10n.format("共 %d 项候选", currentPlan.items.count))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                CNTelemetryTag(text: CNL10n.format("方案 %@", currentPlan.id))
                CNTelemetryTag(text: CNL10n.format("快照 %@", currentPlan.snapshotID))
                Spacer(minLength: 0)
                Text(CNL10n.string("执行前将实时复检文件 inode 与活跃占用锁，确保零误删。"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var mixedCommitmentNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "square.split.2x1.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(CNTheme.warning)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(CNL10n.string("单一恢复承诺隔离提示"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(CNL10n.string("本方案同时包含「废纸篓可原位还原项」与「不可自动还原项」，已为您清晰分区标注；可先取消勾选其中一类分步确认。"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if hasMixedCommitmentsInSelection {
                Button(CNL10n.string("仅选废纸篓可还原项")) {
                    excludedItemIDs = Set(nonRestorableItems.map(\.id))
                }
                .cnSecondaryGlassButton(size: .mini)
            }
        }
        .padding(11)
        .cnOpticalInnerBlock(cornerRadius: CNSurfaceTokens.innerBlockRadius, tint: CNTheme.warning)
    }

    private func commitmentSection(
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        items: [PendingAgentOptimizationItem]
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                Text(verbatim: title)
                    .font(.system(size: 13.5, weight: .semibold))
                StatusPill(
                    text: CNL10n.format("%d 项", items.count),
                    symbol: nil,
                    style: tint == CNTheme.warning ? .warning : .success,
                    showDot: false
                )
                Spacer(minLength: 0)
            }
            Text(verbatim: subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                ForEach(items) { item in
                    AgentApprovalItemRow(
                        item: item,
                        isIncluded: Binding(
                            get: { !excludedItemIDs.contains(item.id) },
                            set: { included in
                                if included {
                                    excludedItemIDs.remove(item.id)
                                } else {
                                    excludedItemIDs.insert(item.id)
                                }
                            }
                        ),
                        disabled: store.agentAutopilotActionInFlight,
                        onProtectForever: {
                            store.rejectAndProtectOptimizationItem(planID: currentPlan.id, itemID: item.id)
                        }
                    )
                }
            }
        }
    }

    private var sheetFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = store.agentAutopilotMessage, !message.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: store.agentAutopilotMessageIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(store.agentAutopilotMessageIsWarning ? CNTheme.warning : CNTheme.success(for: visualSkin))
                    Text(verbatim: message)
                        .font(.system(size: 12))
                        .foregroundStyle(store.agentAutopilotMessageIsWarning ? CNTheme.warning : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .cnOpticalInnerBlock(
                    cornerRadius: 8,
                    tint: store.agentAutopilotMessageIsWarning ? CNTheme.warning : CNTheme.success(for: visualSkin)
                )
            }

            HStack(spacing: 10) {
                Button(CNL10n.string("拒绝方案")) {
                    store.rejectPendingOptimizationPlan(planID: currentPlan.id)
                }
                .cnDestructiveGlassButton(size: .regular)
                .disabled(store.agentAutopilotActionInFlight)

                Button(CNL10n.string("稍后处理")) {
                    store.deferAgentApprovalSheet(planID: currentPlan.id)
                }
                .cnSecondaryGlassButton(size: .regular)
                .disabled(store.agentAutopilotActionInFlight)

                Spacer(minLength: 8)

                if store.agentAutopilotActionInFlight {
                    StaticBusyIndicator()
                        .controlSize(.small)
                }

                Button {
                    Task {
                        await store.approvePendingOptimizationPlan(
                            planID: currentPlan.id,
                            excludedItemIDs: excludedItemIDs
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text(approveButtonTitle)
                            .lineLimit(1)
                    }
                }
                .cnPrimaryAuroraButton(size: .regular)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(selectedItems.isEmpty || store.agentAutopilotActionInFlight)
            }
        }
    }

    private var approveButtonTitle: String {
        if selectedItems.isEmpty {
            return CNL10n.string("一键批准所选")
        }
        if selectedTotalBytes > 0 {
            return CNL10n.format(
                "一键批准所选（%d 项 · %@）",
                selectedItems.count,
                CleanNestFormatting.bytes(selectedTotalBytes)
            )
        }
        return CNL10n.format("一键批准所选（%d 项）", selectedItems.count)
    }
}

// MARK: - Single Candidate Row Inside Tier 1 Approval Sheet

private struct AgentApprovalItemRow: View {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme

    let item: PendingAgentOptimizationItem
    @Binding var isIncluded: Bool
    let disabled: Bool
    let onProtectForever: () -> Void

    private var commitmentBadge: (text: String, symbol: String, style: StatusPill.Style) {
        switch item.consequence {
        case .moveToTrash:
            return (CNL10n.string("废纸篓可原位还原"), "arrow.uturn.backward.circle", .success)
        case .recoveryPointArchive:
            return (CNL10n.string("恢复点可还原"), "archivebox", .success)
        case .reDownloadRequired:
            return (CNL10n.string("不可逆 · 需重新下载"), "arrow.down.circle", .warning)
        case .irreversibleNativeCommand:
            return (CNL10n.string("不可逆外部命令"), "exclamationmark.triangle", .danger)
        case .sessionInterruption:
            return (CNL10n.string("将中断当前会话"), "bolt.slash", .warning)
        case .localConfigurationChange:
            return (CNL10n.string("本地配置变更"), "gearshape", .neutral)
        }
    }

    private var lockSummaryText: String? {
        if !item.activeLocks.isEmpty {
            let names = item.activeLocks.map { lock in
                lock.openHandleCount > 1
                    ? "\(lock.processName) (\(lock.openHandleCount))"
                    : lock.processName
            }.joined(separator: "、")
            if item.executionMode == .deferUntilUnlocked {
                return CNL10n.format("检测到占用锁（%@）· 批准后将挂入退出后自动清理队列", names)
            }
            return CNL10n.format("检测到占用锁（%@）· 若执行时仍占用将安全跳过", names)
        }
        if item.executionMode == .deferUntilUnlocked {
            return CNL10n.string("已标记为进程退出后自动清理模式")
        }
        return nil
    }

    var body: some View {
        let badge = commitmentBadge
        let accentTint = CNTheme.accent(for: visualSkin)

        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                Toggle(isOn: $isIncluded) {
                    Text(CNL10n.format("纳入本次执行：%@", item.displayName))
                }
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(disabled)
                .accessibilityLabel(CNL10n.format("纳入本次执行：%@", item.displayName))
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: item.displayName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(isIncluded ? .primary : .secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 8)

                        if item.estimatedBytes > 0 {
                            Text(verbatim: CleanNestFormatting.bytes(item.estimatedBytes))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(isIncluded ? accentTint : .secondary)
                                .monospacedDigit()
                        }
                    }

                    HStack(spacing: 6) {
                        StatusPill(text: badge.text, symbol: badge.symbol, style: badge.style, showDot: false)
                        CNTelemetryTag(text: CNL10n.string(item.domain.displayName))
                        if item.executionMode == .deferUntilUnlocked {
                            StatusPill(
                                text: CNL10n.string("退出后自动清理"),
                                symbol: "clock.arrow.circlepath",
                                style: .neutral,
                                showDot: false
                            )
                        }
                    }

                    // Full personal AI rationale (never truncated)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(CNL10n.string("AI 决策理由"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(verbatim: item.rationale)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.65 : 0.85),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )

                    if let lockSummary = lockSummaryText {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(CNTheme.warning)
                            Text(verbatim: lockSummary)
                                .font(.system(size: 11.5))
                                .foregroundStyle(CNTheme.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(alignment: .center, spacing: 10) {
                        Text(verbatim: item.displayLocation)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button {
                            onProtectForever()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "shield.lefthalf.filled")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(CNL10n.string("保留并永久记住"))
                                    .lineLimit(1)
                            }
                        }
                        .cnSecondaryGlassButton(size: .mini)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(disabled)
                    }
                }
            }
        }
        .padding(12)
        .cnOpticalInnerBlock(
            cornerRadius: CNSurfaceTokens.innerBlockRadius,
            tint: isIncluded ? nil : CNTheme.divider
        )
        .opacity(isIncluded ? 1.0 : 0.72)
    }
}

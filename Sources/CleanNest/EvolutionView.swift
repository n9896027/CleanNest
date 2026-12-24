import SwiftUI
import CleanNestCore

struct EvolutionView: View {
    @EnvironmentObject private var store: AppStore
    @State private var confirmingReset = false
    @State private var visibleRuleLimit = 100
    @State private var visibleModelLimit = 50

    private var hasMemory: Bool {
        !store.evolutionMemory.events.isEmpty
            || !store.evolutionMemory.ruleProposals.isEmpty
            || store.evolutionMemory.learnedCleanupCount > 0
            || store.evolutionMemory.successfulCleanupCount > 0
            || store.evolutionMemory.modelFeedbackCount > 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(
                    title: "清理习惯",
                    subtitle: "记住你想保留什么，下次少做重复判断。"
                ) {
                    StatusPill(text: "仅存本机", symbol: "lock.shield", style: .success)
                }

                if hasMemory {
                    learnedWorkspace
                    ruleReview
                    memoryDetails
                } else {
                    firstLearningWorkspace
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 14)
            .padding(.bottom, 136)
            .accessibilityElement(children: .contain)
        }
        .cnFloatingNavScrollMask()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("清理习惯")
        .alert("清空所有清理习惯？", isPresented: $confirmingReset) {
            Button("取消", role: .cancel) { }
            Button("清空记录", role: .destructive) {
                store.resetEvolutionMemory()
            }
        } message: {
            Text("清理偏好和模型评价会被清空；文件、扫描结果与本机模型不会受到影响。")
        }
    }

    private var firstLearningWorkspace: some View {
        VStack(alignment: .leading, spacing: 24) {
            firstLearningNarrative

            CNDetailSection(
                title: "它会怎样影响下一次扫描",
                summary: "只调整排序，需要你明确启用",
                symbol: "arrow.up.arrow.down"
            ) {
                learningFlow
            }

            HStack(spacing: 7) {
                Image(systemName: "lock.shield")
                Text("只保存项目类型、哈希身份、你的选择和模型评价；不保存文件内容或完整路径。")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .cnHeroPanel()
    }

    private var firstLearningNarrative: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("它还不了解你的取舍")
                .font(.system(size: 24, weight: .semibold))
                .tracking(-0.45)
            Text("在清理列表里对某类项目点“以后优先清理”或“以后优先保留”，这里就会攒出一条习惯。你启用后，下次扫描时这类文件自动排前或排后——只改顺序，不会替你勾选，更不会删文件。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 500, alignment: .leading)

            HStack(spacing: 10) {
                Button {
                    store.selection = .cleanup
                    Task { if !store.cleanupHasScanned { await store.scanCleanup() } }
                } label: {
                    Label("先去扫描一次", systemImage: "sparkle.magnifyingglass")
                }
                .cnPrimaryAuroraButton(size: .regular)
                .disabled(store.isWorking)

                Button("设置本机模型") {
                    store.openSettings(.localAI)
                }
                .cnSecondaryGlassButton(size: .regular)
            }
        }
    }

    private var learnedWorkspace: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("先处理待确认的习惯")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.4)
                Text("你可以启用、先试 7 天、暂停或撤销。所有习惯只改变下次清理列表的排序，不会替你勾选或删除文件。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            statStrip
        }
        .cnHeroPanel()
    }

    private var statStrip: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                stat("待确认", CNL10n.format("%d 条", store.evolutionMemory.pendingRuleCount), "尚未影响任何排序")
                statDivider
                stat("已启用", CNL10n.format("%d 条", store.evolutionMemory.enabledRuleCount), "可随时暂停或撤销")
                statDivider
                stat("试用中", CNL10n.format("%d 条", store.evolutionMemory.trialRuleCount), "到期自动暂停")
                statDivider
                stat("模型评价", CNL10n.format("%d 条", store.evolutionMemory.modelFeedbackCount), "用于比较本机模型")
            }
            VStack(spacing: 12) {
                stat("待确认", CNL10n.format("%d 条", store.evolutionMemory.pendingRuleCount), "尚未影响任何排序")
                Divider()
                stat("已启用", CNL10n.format("%d 条", store.evolutionMemory.enabledRuleCount), "可随时暂停或撤销")
                Divider()
                stat("试用中", CNL10n.format("%d 条", store.evolutionMemory.trialRuleCount), "到期自动暂停")
                Divider()
                stat("模型评价", CNL10n.format("%d 条", store.evolutionMemory.modelFeedbackCount), "用于比较本机模型")
            }
        }
        .cnInsetPanel()
    }

    private var statDivider: some View {
        Divider().frame(height: 42).padding(.horizontal, 18)
    }

    private func stat(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(CNL10n.string(title)).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.25)
                .monospacedMetric()
            Text(CNL10n.string(detail))
                .font(.caption2)
                .foregroundStyle(Color.secondary.opacity(0.78))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var learningFlow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                flowStep("1", "你标记", "清理页里点优先清理/保留")
                flowArrow
                flowStep("2", "它总结", "同类选择攒成一条习惯")
                flowArrow
                flowStep("3", "你确认", "启用、先试 7 天或撤销")
                flowArrow
                flowStep("4", "下次扫描", "这类文件自动排前或排后")
            }
            VStack(alignment: .leading, spacing: 14) {
                flowStep("1", "你标记", "清理页里点优先清理/保留")
                flowStep("2", "它总结", "同类选择攒成一条习惯")
                flowStep("3", "你确认", "启用、先试 7 天或撤销")
                flowStep("4", "下次扫描", "这类文件自动排前或排后")
            }
        }
    }

    private var flowArrow: some View {
        Image(systemName: "arrow.right")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 14)
    }

    private func flowStep(_ number: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 10) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(CNTheme.accent)
                .frame(width: 28, height: 28)
                .background(CNTheme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.string(title)).font(.subheadline.weight(.semibold))
                Text(CNL10n.string(detail)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var memoryDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            CNDetailSection(
                title: "正在生效的习惯",
                summary: CNL10n.format("%@ 条启用 · %@ 条试用", String(describing: store.evolutionMemory.enabledRuleCount), String(describing: store.evolutionMemory.trialRuleCount)),
                symbol: "checkmark.circle"
            ) {
                cleanupMemory
            }

            CNDetailSection(
                title: "模型表现",
                summary: store.evolutionMemory.modelFeedbackCount == 0
                    ? "还没有评价"
                    : CNL10n.format("%@ 条本机评价", String(describing: store.evolutionMemory.modelFeedbackCount)),
                symbol: "brain.head.profile"
            ) {
                modelMemory
            }

            CNDetailSection(
                title: "最近变更记录",
                summary: store.evolutionMemory.events.isEmpty ? "还没有记录" : CNL10n.format("最近 %@ 条", String(describing: min(10, store.evolutionMemory.events.count))),
                symbol: "clock.arrow.circlepath"
            ) {
                recentLearning
            }

            CNDetailSection(
                title: "管理学习记录",
                summary: "清空不会影响文件、扫描结果或本机模型",
                symbol: "slider.horizontal.3"
            ) {
                resetControl
            }
        }
    }

    private var ruleReview: some View {
        let clusters = store.evolutionMemory.ruleClusters()
        let visibleClusters = Array(clusters.prefix(visibleRuleLimit))
        let impact = store.cleanupLearningSortingImpact
        let expiredCount = store.evolutionMemory.expiredRuleCount()
        return SurfaceCard(
            title: "待你确认的习惯",
            symbol: "checklist",
            prominence: .prominent,
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 12) {
                InlineBanner(
                    title: "一条习惯就是一类文件的排序倾向",
                    detail: "按文件类型、位置、风险和新旧归组。启用后只改变下次清理列表的先后顺序：不会替你勾选，不会删文件，不会动其他东西。",
                    kind: .success
                )

                sortingImpactPanel(impact)

                if expiredCount > 0 {
                    InlineBanner(
                        title: CNL10n.format("有 %@ 条习惯的试用期到了", String(describing: expiredCount)),
                        detail: "它们已自动暂停，不再影响排序；可以一次清理这些过期记录。",
                        kind: .warning,
                        actionTitle: "清掉到期习惯"
                    ) {
                        store.removeExpiredCleanupRules()
                    }
                }

                if store.evolutionMemory.pendingRuleCount > 40 {
                    InlineBanner(
                        title: CNL10n.format("有 %d 条历史待确认记录可折叠整理", store.evolutionMemory.pendingRuleCount),
                        detail: "每个分组只保留最近 20 个代表样本，并保留累计选择次数，不影响已启用习惯。",
                        kind: .info,
                        actionTitle: "整理待确认记录"
                    ) {
                        store.pruneExcessPendingCleanupRules(maxPerCluster: 20)
                    }
                }

                if clusters.isEmpty {
                    compactEmpty(
                        symbol: "doc.badge.plus",
                        title: "还没有攒出习惯",
                        detail: "在清理列表中选择“提议：以后优先清理/保留”，或完成一次安全清理。"
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(visibleClusters.enumerated()), id: \.element.id) { index, cluster in
                            ruleClusterRow(cluster)
                            if index < visibleClusters.count - 1 {
                                Divider().padding(.leading, 43)
                            }
                        }
                    }
                    if visibleClusters.count < clusters.count {
                        Button(CNL10n.format("再显示 %d 组", min(100, clusters.count - visibleClusters.count))) {
                            visibleRuleLimit += 100
                        }
                        .cnGhostPillButton(size: .small)
                        .frame(maxWidth: .infinity)
                        .accessibilityHint("只加载更多习惯，不会启用或修改")
                    }
                }
            }
        }
    }

    private func sortingImpactPanel(_ impact: CleanupRuleSortingImpact) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CNIconTile(symbol: "arrow.up.arrow.down", tint: CNTheme.cyan, size: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text("对当前清理列表的真实影响")
                    .font(.subheadline.weight(.semibold))
                if store.cleanupCandidates.isEmpty {
                    Text("当前没有保留扫描结果；下次扫描后会显示具体有多少项目被前移或后移。")
                } else if impact.matchedCount == 0 {
                    Text("当前扫描结果里没有命中已启用习惯的项目，顺序不变。")
                } else {
                    Text(CNL10n.format("命中 %d 项，其中 %d 项位置发生变化：%d 项前移复核，%d 项后移保留。", impact.matchedCount, impact.movedCount, impact.preferCleanupCount, impact.preferKeepCount))
                }
                Text("习惯从不替你勾选：已选数量始终是 0 项被自动改变。")
                    .foregroundStyle(CNTheme.mint)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
        }
        .cnOpticalInnerBlock(padding: 12, tint: CNTheme.cyan)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(CNL10n.format("习惯排序影响，命中 %d 项，移动 %d 项，没有自动改变选择", impact.matchedCount, impact.movedCount))
    }

    private func ruleClusterRow(_ cluster: CleanupRuleCluster) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ruleClusterDescription(cluster)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            ruleClusterActions(cluster)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 11)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CNL10n.format("%@，%@，%@，%@，共 %d 条习惯", CNL10n.string(cluster.kind.displayName), CNL10n.string(cluster.locationLevel.displayName), CNL10n.string(cluster.riskLevel.displayName), CNL10n.string(cluster.ageBand.displayName), cluster.proposalCount))
    }

    private func ruleClusterDescription(_ cluster: CleanupRuleCluster) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CNIconTile(
                symbol: cluster.suggestedPreference == .preferKeep ? "hand.raised.fill" : cluster.kind.symbolName,
                tint: cluster.suggestedPreference == .preferKeep ? CNTheme.warning : CNTheme.success,
                size: 34
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(CNL10n.format("%@ · %@", CNL10n.string(cluster.kind.displayName), CNL10n.string(cluster.locationLevel.displayName)))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    StatusPill(
                        text: cluster.riskLevel.displayName,
                        symbol: cluster.riskLevel == .high ? "exclamationmark.triangle" : nil,
                        style: cluster.riskLevel == .high ? .warning : .neutral
                    )
                    StatusPill(
                        text: cluster.suggestedPreference == .preferKeep ? "优先保留" : "优先复核",
                        symbol: nil,
                        style: cluster.suggestedPreference == .preferKeep ? .warning : .success
                    )
                }
                Text(CNL10n.format("%@ · %d 个文件 · 你选择过 %d 次", CNL10n.string(cluster.ageBand.displayName), cluster.proposalCount, cluster.evidenceCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ruleClusterStateText(cluster))
                    .font(.caption2)
                    .foregroundStyle(cluster.expiredCount > 0 ? CNTheme.warning : Color.secondary.opacity(0.72))
                if !cluster.exampleNames.isEmpty {
                    let examplesText = CNL10n.format("示例：%@", cluster.exampleNames.joined(separator: "、"))
                    Text(examplesText)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(examplesText)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func ruleClusterActions(_ cluster: CleanupRuleCluster) -> some View {
        let clusterTitle = CNL10n.format(
            "%@ · %@ · %@",
            CNL10n.string(cluster.kind.displayName),
            CNL10n.string(cluster.locationLevel.displayName),
            CNL10n.string(cluster.ageBand.displayName)
        )
        HStack(spacing: 8) {
            if cluster.pendingCount > 0 || cluster.pausedCount > 0 {
                Button("启用") { store.enableCleanupRuleCluster(cluster) }
                    .cnPrimaryAuroraButton(size: .small)
                    .accessibilityLabel(CNL10n.format("启用 %@ 习惯", clusterTitle))
                Button("先试 7 天") { store.trialCleanupRuleCluster(cluster) }
                    .cnSecondaryGlassButton(size: .small)
                    .accessibilityLabel(CNL10n.format("先试 7 天 %@ 习惯", clusterTitle))
            }
            if cluster.enabledCount > 0 {
                Button("暂停") { store.pauseCleanupRuleCluster(cluster) }
                    .cnSecondaryGlassButton(size: .small)
                    .accessibilityLabel(CNL10n.format("暂停 %@ 习惯", clusterTitle))
            }
            Button("撤销", role: .destructive) { store.removeCleanupRuleCluster(cluster) }
                .cnDestructiveGlassButton(size: .small)
                .accessibilityLabel(CNL10n.format("撤销 %@ 习惯", clusterTitle))
        }
    }

    private func ruleClusterStateText(_ cluster: CleanupRuleCluster) -> String {
        var parts: [String] = []
        if cluster.pendingCount > 0 { parts.append(CNL10n.format("待确认 %@", String(describing: cluster.pendingCount))) }
        if cluster.enabledCount > 0 { parts.append(CNL10n.format("已启用 %@", String(describing: cluster.enabledCount))) }
        if cluster.trialCount > 0 { parts.append(CNL10n.format("试用中 %@", String(describing: cluster.trialCount))) }
        if cluster.pausedCount > 0 { parts.append(CNL10n.format("已暂停 %@", String(describing: cluster.pausedCount))) }
        if cluster.expiredCount > 0 { parts.append(CNL10n.format("已到期 %@", String(describing: cluster.expiredCount))) }
        return parts.joined(separator: " · ")
    }

    private var cleanupMemory: some View {
        let topSignals = Array(store.evolutionMemory.sortedCleanupSignals.prefix(8))
        return SurfaceCard(title: "已启用的习惯", symbol: "arrow.up.arrow.down") {
            if topSignals.isEmpty {
                compactEmpty(symbol: "cursorarrow.click.2", title: "还没有启用的习惯", detail: "在上方启用一条习惯后，它会显示在这里。")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(topSignals.enumerated()), id: \.element.id) { index, signal in
                        HStack(spacing: 10) {
                            Image(systemName: signal.effectivePreference == .preferKeep ? "hand.raised" : "sparkles")
                                .foregroundStyle(signal.effectivePreference == .preferKeep ? CNTheme.warning : CNTheme.success)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(signal.displayName).font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(CNL10n.string(signal.kind.displayName)).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StatusPill(
                                text: signal.effectivePreference == .preferKeep ? "优先保留" : "优先清理",
                                symbol: nil,
                                style: signal.effectivePreference == .preferKeep ? .warning : .success
                            )
                        }
                        .padding(.vertical, 9)
                        if index < topSignals.count - 1 {
                            Divider().padding(.leading, 36)
                        }
                    }
                }
            }
        }
    }

    private var modelMemory: some View {
        let signals = store.evolutionMemory.sortedModelSignals
        let visibleSignals = Array(signals.prefix(visibleModelLimit))
        return SurfaceCard(title: "模型表现", symbol: "brain.head.profile") {
            if signals.isEmpty {
                compactEmpty(symbol: "hand.thumbsup", title: "还没有模型评价", detail: "完成一次 AI 分析后，评价建议是否有帮助。")
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(visibleSignals.enumerated()), id: \.element.id) { index, signal in
                        HStack(spacing: 10) {
                            Image(systemName: "cpu").foregroundStyle(CNTheme.accent).frame(width: 26)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(signal.displayName).font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(CNL10n.format("有帮助 %d · 不准确 %d", signal.helpfulCount, signal.unhelpfulCount))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let ratio = signal.helpfulRatio {
                                Text("\(Int((ratio * 100).rounded()))%")
                                    .font(.title3.weight(.semibold))
                                    .monospacedMetric()
                                    .foregroundStyle(ratio >= 0.6 ? CNTheme.success : CNTheme.warning)
                            }
                        }
                        .padding(.vertical, 9)
                        if index < visibleSignals.count - 1 {
                            Divider().padding(.leading, 36)
                        }
                    }
                }
                if visibleSignals.count < signals.count {
                    Button(CNL10n.format("再显示 %d 个模型", min(50, signals.count - visibleSignals.count))) {
                        visibleModelLimit += 50
                    }
                    .cnGhostPillButton(size: .small)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var recentLearning: some View {
        SurfaceCard(title: "最近学到什么", symbol: "clock.arrow.circlepath") {
            VStack(spacing: 0) {
                ForEach(Array(store.evolutionMemory.events.prefix(10).enumerated()), id: \.element.id) { index, event in
                    HStack(alignment: .top, spacing: 11) {
                        Image(systemName: eventSymbol(event.kind))
                            .foregroundStyle(eventTint(event.kind))
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(CNL10n.string(event.title)).font(.subheadline.weight(.medium))
                            Text(CNL10n.string(event.detail)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(CleanNestFormatting.relativePastTime(from: event.date))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 9)
                    if index < min(10, store.evolutionMemory.events.count) - 1 {
                        Divider().padding(.leading, 37)
                    }
                }
            }
        }
    }

    private var resetControl: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("你始终拥有最终控制权").font(.subheadline.weight(.semibold))
                Text("清空学习记录不会删除扫描结果、文件或本机模型。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("全部清空", role: .destructive) {
                confirmingReset = true
            }
            .cnDestructiveGlassButton(size: .small)
        }
    }

    private func compactEmpty(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol).foregroundStyle(CNTheme.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(CNL10n.string(title)).font(.subheadline.weight(.medium))
                Text(CNL10n.string(detail)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 7)
    }

    private func eventSymbol(_ kind: EvolutionEvent.Kind) -> String {
        switch kind {
        case .cleanupPreference: return "cursorarrow.click.2"
        case .successfulCleanup: return "checkmark.circle"
        case .modelFeedback: return "brain.head.profile"
        case .ruleProposal: return "doc.badge.plus"
        case .ruleState: return "checklist"
        }
    }

    private func eventTint(_ kind: EvolutionEvent.Kind) -> Color {
        switch kind {
        case .cleanupPreference: return CNTheme.accent
        case .successfulCleanup: return CNTheme.success
        case .modelFeedback: return CNTheme.warning
        case .ruleProposal: return CNTheme.mint
        case .ruleState: return CNTheme.cyan
        }
    }
}

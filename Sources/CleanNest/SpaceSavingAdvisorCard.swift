import SwiftUI
import CleanNestCore

struct SpaceSavingAdvisorPageView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                SpaceSavingAdvisorCard()
                    .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
                    .padding(CNTheme.pagePadding)
            }
            .onAppear {
                if let target = store.requestedSnapshotScrollTarget {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
        }
    }
}

struct SpaceSavingAdvisorCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showPerAgentFootprint = false

    private var report: SpaceSavingAdvisorReport? {
        store.spaceAdvisorReport
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerBar

            if store.spaceAdvisorIsRunning {
                scanningProgressStrip
            }

            if store.spaceAdvisorIsExecutingAction {
                executingProgressStrip
            }

            if let feedback = store.spaceAdvisorFeedbackMessage {
                InlineBanner(
                    title: store.spaceAdvisorFeedbackIsWarning ? "部分项目需留意" : "清理已完成",
                    detail: feedback,
                    kind: store.spaceAdvisorFeedbackIsWarning ? .warning : .info
                )
            }

            if let report {
                if report.trashEvidence.shouldHighlightReminder {
                    trashPendingBanner(report.trashEvidence)
                }

                if let storage = report.storageSlimming {
                    StorageReviewCards(report: storage, includeAdvice: true)
                }

                safeOneClickHero(report)

                if let dormantRecommendation = report.recommendations.first(where: { $0.id == "project-artifacts-dormant" }) {
                    dormantProjectCachesRecommendationRow(dormantRecommendation)
                        .id("space-advisor-cold-cache-row")
                }

                if !report.safeTrapHighlights.isEmpty {
                    safeTrapHighlightsSection(report.safeTrapHighlights)
                }

                if let hotSummary = report.protectedHotArtifactsSummary, hotSummary.artifactCount > 0 {
                    protectedHotArtifactsNoticeSection(hotSummary)
                        .id("space-advisor-hot-cache-notice")
                }

                if let agentSlimming = report.agentSlimming {
                    agentSlimmingSection(agentSlimming)
                }

                if !report.heavyDecisions.isEmpty {
                    heavyDecisionsSection(report.heavyDecisions)
                }

                bottomFootnoteBar(report)
            } else if !store.spaceAdvisorIsRunning {
                initialEmptyGuide
            }
        }
        .onAppear {
            if store.demoMode, store.spaceAdvisorReport == nil {
                store.recomputeSpaceSavingAdvisorReport()
            } else if !store.demoMode,
                      store.spaceAdvisorReport == nil,
                      (store.cleanupHasScanned
                        || store.hiddenSpaceTrapSnapshot != nil
                        || store.containerSimulatorSnapshot != nil
                        || !store.localModelStorageLedger.entries.isEmpty
                        || store.agentWorkspaceSnapshot != nil
                        || store.applicationsHaveScanned
                        || store.diskHasScanned) {
                store.recomputeSpaceSavingAdvisorReport()
            }
        }
        .sheet(item: $store.spaceAdvisorPendingConfirmation) { confirmation in
            SpaceAdvisorConfirmationSheet(
                confirmation: confirmation,
                onCancel: { store.dismissSpaceAdvisorConfirmation() },
                onConfirm: {
                    Task { await store.confirmSpaceAdvisorAction(confirmation) }
                }
            )
            .cnModalAppearance(store.appearancePreference)
        }
    }

    // MARK: - Header & Progress

    private var headerBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) {
                headerTitleColumn
                Spacer(minLength: 8)
                headerActionButtons
            }
            VStack(alignment: .leading, spacing: 10) {
                headerTitleColumn
                headerActionButtons
            }
        }
    }

    private var headerTitleColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                Text("省空间一键诊断与清理")
                    .font(.system(size: 16.5, weight: .semibold))
                    .tracking(-0.25)
            }
            Text("用大白话讲清以前 AI、开发工具或大型软件留下的大文件是干啥的；安全项一键清，不确定的点一下就能移入废纸篓（清空前随时能放回）。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var headerActionButtons: some View {
        HStack(spacing: 9) {
            if store.spaceAdvisorIsRunning {
                Button("取消扫描", role: .cancel) {
                    store.cancelSpaceSavingAdvisorScan()
                }
                .cnGlassButton()
            } else {
                Button {
                    store.navigateToSpaceSavingDestination(.diskAnalyzerHome)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5, weight: .medium))
                        Text("浏览主目录大文件")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7.5)
                    .cnLiquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(store.spaceAdvisorIsExecutingAction)

                CNCeramicActionButton(
                    title: report == nil ? "开始全盘省空间诊断" : "重新扫描",
                    symbol: "arrow.clockwise",
                    disabled: store.isWorking || store.spaceAdvisorIsExecutingAction
                ) {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
            }
        }
    }

    private var scanningProgressStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                StaticBusyIndicator().controlSize(.small)
                Text(store.spaceAdvisorStageText.isEmpty
                     ? CNL10n.string("正在盘点本机空间占用…")
                     : store.spaceAdvisorStageText)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(store.spaceAdvisorCompletedSteps) / \(store.spaceAdvisorTotalSteps)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(
                value: Double(store.spaceAdvisorCompletedSteps),
                total: Double(max(1, store.spaceAdvisorTotalSteps))
            )
            .tint(CNTheme.accent)
        }
        .padding(12)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
        )
    }

    private var executingProgressStrip: some View {
        HStack(spacing: 10) {
            StaticBusyIndicator().controlSize(.small)
            Text(store.spaceAdvisorExecutionStageText.isEmpty
                 ? CNL10n.string("正在安全执行清理…")
                 : store.spaceAdvisorExecutionStageText)
                .font(.subheadline.weight(.medium))
            Spacer()
        }
        .padding(12)
        .background(CNTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(CNTheme.accent.opacity(0.25), lineWidth: 0.7)
        )
    }

    private var initialEmptyGuide: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                CNAkoyaPearlOrb(
                    diameter: 42,
                    symbol: "internaldrive.trianglebadge.exclamationmark",
                    symbolSize: 18,
                    isEnergized: true
                )
                VStack(alignment: .leading, spacing: 5) {
                    Text("以前装过不少 AI 助手、跑过项目或玩过游戏，不知道几百 GB 空间去哪了？")
                        .font(.system(size: 14.5, weight: .semibold))
                    Text("点右上角「开始全盘省空间诊断」，自动揪出项目隐藏编译缓存（如 .turbo）、浏览器临时克隆副本、已卸载游戏残留包、容器虚拟硬盘与隐藏大模型，并用大白话告诉你能不能删。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                CNPrismActionButton(
                    title: "开始全盘省空间诊断",
                    badgeSymbol: "sparkles",
                    disabled: store.isWorking || store.spaceAdvisorIsExecutingAction
                ) {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    CNAkoyaPearlOrb(
                        diameter: 38,
                        symbol: "internaldrive.trianglebadge.exclamationmark",
                        symbolSize: 16,
                        isEnergized: true
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        Text("以前装过不少 AI 助手、跑过项目或玩过游戏，不知道几百 GB 空间去哪了？")
                            .font(.system(size: 14, weight: .semibold))
                        Text("点右上角「开始全盘省空间诊断」，自动揪出项目隐藏编译缓存（如 .turbo）、浏览器临时克隆副本、已卸载游戏残留包、容器虚拟硬盘与隐藏大模型，并用大白话告诉你能不能删。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                CNPrismActionButton(
                    title: "开始全盘省空间诊断",
                    badgeSymbol: "sparkles",
                    disabled: store.isWorking || store.spaceAdvisorIsExecutingAction
                ) {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
            }
        }
        .cnHeroPanel()
    }

    // MARK: - Trash Pending Space Reminder

    private func trashPendingBanner(_ trash: TrashPendingSpaceEvidence) -> some View {
        let isDark = (colorScheme == .dark)
        return HStack(alignment: .center, spacing: 13) {
            Image(systemName: "trash.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(CNTheme.warning)

            VStack(alignment: .leading, spacing: 3) {
                if let measured = trash.measuredTrashBytes {
                    Text(CNL10n.format(
                        "废纸篓里正躺着 %@ 待清倒（清倒后可用空间才会真正增加）",
                        CleanNestFormatting.bytes(measured)
                    ))
                    .font(.system(size: 13, weight: .semibold))
                } else {
                    Text(CNL10n.format(
                        "你近期已将约 %@ 大文件安全移入废纸篓（清倒废纸篓后空间才会真正释放）",
                        CleanNestFormatting.bytes(trash.effectivePendingBytes)
                    ))
                    .font(.system(size: 13, weight: .semibold))
                }

                Text("为给你留足“后悔药”，被移入废纸篓的大文件在清倒前仍算在系统已占空间里。确认软件与项目一切正常后，打开废纸篓点“清倒”即可立刻腾出这部分硬盘容量。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button {
                store.openSystemTrashInFinder()
            } label: {
                HStack(spacing: 5) {
                    Text("打开废纸篓查看")
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background {
            let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
            if isDark {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.086, green: 0.071, blue: 0.055),
                            Color(red: 0.051, green: 0.047, blue: 0.047)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            } else {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white,
                            Color(red: 0.996, green: 0.976, blue: 0.941)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .shadow(.inner(color: .white, radius: 1.0, x: 0, y: 1.8))
                )
                .shadow(color: Color(red: 0.35, green: 0.28, blue: 0.18).opacity(0.06), radius: 8, y: 3)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(CNTheme.warning.opacity(isDark ? 0.32 : 0.38), lineWidth: 0.85)
        )
    }

    // MARK: - Section 1: One-Click Safe Cleanup Hero (04 Focal Rim Card / Dehua Nacre Vessel)

    private func safeOneClickHero(_ report: SpaceSavingAdvisorReport) -> some View {
        let plan = report.safeCleanupPlan
        let isDark = (colorScheme == .dark)
        let candidateSpanBytes = max(plan.totalSafeBytes, report.totalActionableBytes)
        let usedPercentBefore: Double? = report.volumeTotalBytes > 0
            ? min(100, max(0, Double(report.volumeUsedBytes) / Double(report.volumeTotalBytes) * 100))
            : nil
        let usedPercentAfter: Double? = report.volumeTotalBytes > 0
            ? min(100, max(0, Double(max(0, report.volumeUsedBytes - candidateSpanBytes)) / Double(report.volumeTotalBytes) * 100))
            : nil

        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 18) {
                    safeHeroHeadlineColumn(report: report, plan: plan, isDark: isDark)
                    Spacer(minLength: 12)
                    safeHeroPrimaryAction(plan: plan)
                }
                VStack(alignment: .leading, spacing: 12) {
                    safeHeroHeadlineColumn(report: report, plan: plan, isDark: isDark)
                    safeHeroPrimaryAction(plan: plan)
                }
            }

            if report.volumeTotalBytes > 0 {
                Rectangle()
                    .fill(CNTheme.divider)
                    .frame(height: 0.75)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 10) {
                        if let before = usedPercentBefore, let after = usedPercentAfter, candidateSpanBytes > 0 {
                            Text(CNL10n.format(
                                "空间光谱 · 当前已占 %@ → 治理后预计回落至 %@",
                                CleanNestFormatting.percent(before),
                                CleanNestFormatting.percent(after)
                            ))
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                        } else if let before = usedPercentBefore {
                            Text(CNL10n.format("空间光谱 · 当前已占 %@", CleanNestFormatting.percent(before)))
                                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        CNTelemetryTag(text: "\(CleanNestFormatting.bytes(report.volumeTotalBytes)) NVMe")
                    }

                    CNSpectrumAllocationBar(
                        totalBytes: report.volumeTotalBytes,
                        freeBytes: report.volumeAvailableBytes,
                        candidateBytes: candidateSpanBytes,
                        showBoundaryOrb: true
                    )
                }
            }

            if plan.hasExecutableWork {
                safePlanChipsRow(plan)
            }
        }
        .cnHeroPanel()
    }

    private func safeHeroHeadlineColumn(
        report: SpaceSavingAdvisorReport,
        plan: SpaceSavingSafeCleanupPlan,
        isDark: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isDark
                                ? [CNTheme.haloCoral, CNTheme.haloAmber, CNTheme.haloCyan, CNTheme.haloCyan]
                                : [
                                    Color(red: 0.988, green: 0.776, blue: 0.831),
                                    Color.white,
                                    Color(red: 0.796, green: 0.824, blue: 0.98),
                                    Color(red: 0.682, green: 0.898, blue: 0.961)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 14, height: 14)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(Color.white.opacity(isDark ? 0.35 : 0.95), lineWidth: 0.75)
                    )
                    .shadow(
                        color: (isDark ? CNTheme.haloCyan : Color(red: 0.88, green: 0.67, blue: 0.77)).opacity(0.35),
                        radius: 4
                    )

                Text("无损安全清理")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)

                if report.volumeAvailableBytes > 0, plan.hasReversibleTrashWork {
                    let projected = report.volumeTotalBytes > 0
                        ? min(report.volumeTotalBytes, report.volumeAvailableBytes + plan.reversibleTrashSafeBytes)
                        : (report.volumeAvailableBytes + plan.reversibleTrashSafeBytes)
                    Text(CNL10n.format(
                        "当前可用 %@ → 清倒废纸篓后预计可用 %@",
                        CleanNestFormatting.bytes(report.volumeAvailableBytes),
                        CleanNestFormatting.bytes(projected)
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }

            Text(plan.hasReversibleTrashWork
                 ? CleanNestFormatting.bytes(plan.reversibleTrashSafeBytes)
                 : (plan.hasIrreversibleDeveloperToolWork
                    ? CNL10n.string("需在开发工具页单独确认")
                    : CNL10n.string("当前已很干净")))
                .font(.system(size: 42, weight: .light))
                .tracking(-1.5)
                .monospacedDigit()
                .foregroundStyle(.primary)

            Text(plan.hasReversibleTrashWork
                 ? CNL10n.string("100% 保留全部账号登录态、聊天记录、记忆配置、数据库与项目源码；仅把可自动重建的缓存、死副本与旧日志安全移入废纸篓。")
                 : (plan.hasIrreversibleDeveloperToolWork
                    ? CNL10n.string("当前无可移入废纸篓的普通缓存；容器构建缓存、失效模拟器或原生包管理命令属于不可逆回收，请前往对应工具页单独确认。")
                    : CNL10n.string("100% 保留全部账号登录态、聊天记录、记忆配置、数据库与项目源码；仅把可自动重建的缓存、死副本与旧日志安全移入废纸篓。")))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func safeHeroPrimaryAction(plan: SpaceSavingSafeCleanupPlan) -> some View {
        if plan.hasReversibleTrashWork {
            CNPrismActionButton(
                title: CNL10n.format("一键安全释放 %@", CleanNestFormatting.bytes(plan.reversibleTrashSafeBytes)),
                badgeSymbol: "sparkles",
                disabled: store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning,
                isVerbatim: true
            ) {
                store.requestSafeAllInOneCleanup()
            }
        } else if plan.hasIrreversibleDeveloperToolWork {
            CNPrismActionButton(
                title: plan.irreversibleDeveloperToolBytes > 0
                    ? CNL10n.string("前往容器与模拟器确认")
                    : CNL10n.string("前往开发工具单独清理"),
                badgeSymbol: "wrench.and.screwdriver",
                disabled: store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning,
                isVerbatim: true
            ) {
                store.navigateToSpaceSavingDestination(
                    plan.irreversibleDeveloperToolBytes > 0
                        ? .containersAndSimulators
                        : .developerNativeTools
                )
            }
        } else {
            StatusPill(
                text: "无需清理",
                symbol: "checkmark.circle.fill",
                style: .success
            )
        }
    }

    private func safePlanChipsRow(_ plan: SpaceSavingSafeCleanupPlan) -> some View {
        var chips: [String] = []
        if plan.projectBuildCacheBytes > 0 {
            chips.append(CNL10n.format("项目编译缓存 %@", CleanNestFormatting.bytes(plan.projectBuildCacheBytes)))
        }
        if plan.codeSignCloneBytes > 0 {
            chips.append(CNL10n.format("临时克隆死副本 %@", CleanNestFormatting.bytes(plan.codeSignCloneBytes)))
        }
        if plan.recommendedCleanupBytes > 0 {
            chips.append(CNL10n.format("系统与开发缓存 %@", CleanNestFormatting.bytes(plan.recommendedCleanupBytes)))
        }
        if plan.agentSafeCacheBytes > 0 {
            chips.append(CNL10n.format("AI 助手无损缓存 %@", CleanNestFormatting.bytes(plan.agentSafeCacheBytes)))
        }
        if plan.simulatorTrashableCacheBytes > 0 {
            chips.append(CNL10n.format("模拟器废纸篓缓存 %@", CleanNestFormatting.bytes(plan.simulatorTrashableCacheBytes)))
        }
        if plan.orphanModelBlobBytes > 0 {
            chips.append(CNL10n.format("没下完的大模型碎片 %@", CleanNestFormatting.bytes(plan.orphanModelBlobBytes)))
        }
        if plan.irreversibleDeveloperToolBytes > 0 {
            chips.append(CNL10n.format("独立确认：容器与失效模拟器 %@", CleanNestFormatting.bytes(plan.irreversibleDeveloperToolBytes)))
        }
        if !plan.readyNativeTools.isEmpty {
            let names = plan.readyNativeTools.map(\.displayName).joined(separator: "/")
            chips.append(CNL10n.format("独立确认：开发工具缓存（%@）", names))
        }

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(chips, id: \.self) { chip in
                    Text(verbatim: chip)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(CNTheme.surfaceSubtle, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    colorScheme == .dark ? CNTheme.hairline : Color.white.opacity(0.85),
                                    lineWidth: 0.65
                                )
                        )
                }
            }
        }
    }

    // MARK: - Section 1a & 1c: Rebuildable Cold Caches & Protected Hot Caches

    private func dormantProjectCachesRecommendationRow(_ rec: SpaceSavingRecommendation) -> some View {
        let conclusionLine = CNL10n.format(
            "%1$@ 个长期未动过的项目占着 %2$@ 可重建缓存",
            String(describing: rec.itemCount),
            CleanNestFormatting.bytes(rec.estimatedBytes)
        )
        let noteText: String = {
            if let context = rec.contextLabel, !context.isEmpty {
                return CNL10n.format("%1$@ · %2$@", conclusionLine, context)
            }
            return conclusionLine
        }()

        return CNOpenPaperSection("项目冷缓存复核") {
            Text("默认未勾选 · 先放废纸篓可恢复")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        } content: {
            CNOpenPaperRow(
                indicator: .active,
                title: CNL10n.string("可重建冷缓存"),
                badge: CNL10n.format("%@ 项", String(describing: rec.itemCount)),
                note: noteText,
                trailingText: CleanNestFormatting.bytes(rec.estimatedBytes),
                showsDivider: false
            ) {
                store.openColdProjectArtifactCaches()
            }
            .accessibilityLabel(CNL10n.format(
                "可重建冷缓存，%@，点击前往清理页筛选查看",
                noteText
            ))
        }
    }

    private func protectedHotArtifactsNoticeSection(_ summary: ProtectedHotArtifactsSummary) -> some View {
        CNOpenPaperSection("热缓存已保护") {
            HStack(spacing: 5) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(CNTheme.success)
                Text(CNL10n.format(
                    "%1$@ 个活跃项目 · %2$@",
                    String(describing: summary.artifactCount),
                    CleanNestFormatting.bytes(summary.totalAllocatedBytes)
                ))
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 12.5))
                        .foregroundStyle(CNTheme.success)
                    Text("下方「热缓存已保护」仅排除活跃仓库的主构建产物目录（如 DerivedData / .build / target / node_modules，无删除入口）；上方若列出工具级纯编译子缓存（如 .turbo / .next），均不含项目源码且可随时安全清除。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                CNDetailSection(
                    title: "查看已保护的活跃构建缓存",
                    summary: CNL10n.format(
                        "共 %1$@ 项，合计 %2$@",
                        String(describing: summary.artifactCount),
                        CleanNestFormatting.bytes(summary.totalAllocatedBytes)
                    ),
                    symbol: "lock.doc"
                ) {
                    VStack(spacing: 0) {
                        ForEach(summary.notices) { notice in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(verbatim: "\(notice.projectName) · \(notice.artifactDirectoryName)")
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        StatusPill(
                                            text: ADELocalizedCopy.projectArtifactTierLabel(.hot),
                                            symbol: "lock.fill",
                                            style: .success
                                        )
                                    }
                                    if let firstReason = notice.reasons.first {
                                        Text(ADELocalizedCopy.projectArtifactTierReason(firstReason))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(CleanNestFormatting.bytes(notice.allocatedBytes))
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.vertical, 6)
                            if notice.id != summary.notices.last?.id {
                                Rectangle()
                                    .fill(CNTheme.divider)
                                    .frame(height: 0.65)
                            }
                        }
                    }
                }
            }
            .padding(10)
            .cnInsetPanel()
            .padding(.top, 8)
        }
    }

    // MARK: - Section 1b: Safe Hidden Trap Highlights (Project Build Caches & Code-Sign Clones)

    private func safeTrapHighlightsSection(_ highlights: [SpaceSavingSafeTrapHighlight]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "magnifyingglass.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                Text("刚揪出的隐身无损废料（已包含在上方一键清理内，也可单独移入废纸篓）")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 340), spacing: 12, alignment: .top)],
                spacing: 12
            ) {
                ForEach(highlights) { item in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: item.title)
                                .font(.system(size: 13, weight: .semibold))
                            Text(verbatim: item.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !store.demoMode {
                                Button {
                                    store.revealArbitraryPathInFinder(item.revealPath)
                                } label: {
                                    Label("在访达查看位置", systemImage: "folder")
                                        .font(.caption2)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                            }
                        }

                        Spacer(minLength: 8)

                        VStack(alignment: .trailing, spacing: 7) {
                            Text(CleanNestFormatting.bytes(item.allocatedBytes))
                                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                            Button {
                                store.requestSafeTrapHighlightTrash(item)
                            } label: {
                                Text("单独移入废纸篓")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5.5)
                                    .cnLiquidGlassCapsule(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .disabled(store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .cnHoverHaloCard(cornerRadius: 15)
                }
            }
        }
    }

    // MARK: - Section 2: Occasional Multi-Agent User Lossless Slimming

    private func agentSlimmingSection(_ slimming: SpaceSavingAgentSlimmingOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "cpu")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CNTheme.cyan)
                Text(CNL10n.format(
                    "用过很多 AI 助手 · 偶尔还会用（检出 %d 款，共占 %@）",
                    slimming.detectedAgentCount,
                    CleanNestFormatting.bytes(slimming.totalAllocatedBytes)
                ))
                .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Button("打开 AI 工作区") {
                    store.navigateToSpaceSavingDestination(.agentWorkspace)
                }
                .font(.caption)
                .buttonStyle(.plain)
                .foregroundStyle(CNTheme.accent)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            StatusPill(text: "只清缓存 · 账号与对话保留", symbol: "lock.shield", style: .success)
                            Text(CNL10n.format(
                                "已为你保护约 %@ 的登录态、历史对话、记忆与运行插件",
                                CleanNestFormatting.bytes(slimming.preservedCoreBytes)
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        if slimming.safeCacheBytes > 0 {
                            let topCleanable = slimming.providers
                                .filter { $0.safeCacheBytes > 0 }
                                .prefix(4)
                                .map { "\($0.displayName) \(CleanNestFormatting.bytes($0.safeCacheBytes))" }
                                .joined(separator: " · ")
                            Text(CNL10n.format("可无损清理的运行缓存与旧日志：%@", topCleanable))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.top, 2)
                        } else {
                            Text("各款 AI 助手的静置缓存与旧日志当前已很干净；下次打开任意 AI 都能直接接着用。")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                        }
                    }

                    Spacer(minLength: 8)

                    if slimming.safeCacheBytes > 0 {
                        Button {
                            store.requestAgentSafeCacheCleanup()
                        } label: {
                            Text(CNL10n.format("一键清 AI 缓存（省 %@）", CleanNestFormatting.bytes(slimming.safeCacheBytes)))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .controlSize(.small)
                        .cnGlassButton()
                        .disabled(store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning)
                    }
                }

                if !slimming.optionalItems.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("可选深度瘦身：AI 留下的独立沙盒虚拟机与早期备份（移入废纸篓不影响登录与日常对话）")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        ForEach(slimming.optionalItems) { opt in
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(verbatim: opt.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        if let days = opt.idleDays, days > 0 {
                                            Text(CNL10n.format("已静置 %d 天", days))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 5.5)
                                                .padding(.vertical, 1.5)
                                                .background(CNTheme.surface, in: Capsule())
                                        }
                                    }
                                    Text(verbatim: opt.whatIsIt)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(verbatim: opt.deletionImpact)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                VStack(alignment: .trailing, spacing: 5) {
                                    Text(CleanNestFormatting.bytes(opt.allocatedBytes))
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    if opt.isLockedByActivity {
                                        StatusPill(text: "正在使用中", symbol: "lock.fill", style: .warning)
                                    } else {
                                        Button("移入废纸篓") {
                                            store.requestAgentOptionalItemTrash(opt)
                                        }
                                        .controlSize(.small)
                                        .cnGlassButton()
                                        .disabled(store.spaceAdvisorIsExecutingAction)
                                    }
                                }
                            }
                            .padding(9)
                            .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                DisclosureGroup(isExpanded: $showPerAgentFootprint) {
                    VStack(spacing: 5) {
                        ForEach(slimming.providers.sorted(by: { $0.totalAllocatedBytes > $1.totalAllocatedBytes }).prefix(8)) { p in
                            HStack(spacing: 8) {
                                Text(verbatim: p.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                if p.hasActiveFiles {
                                    Text("运行中")
                                        .font(.caption2)
                                        .foregroundStyle(CNTheme.accent)
                                }
                                Spacer()
                                if p.safeCacheBytes > 0 {
                                    Text(CNL10n.format("可清缓存 %@", CleanNestFormatting.bytes(p.safeCacheBytes)))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(CNTheme.accent)
                                }
                                Text(CNL10n.format("总占 %@", CleanNestFormatting.bytes(p.totalAllocatedBytes)))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 88, alignment: .trailing)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text("查看各款 AI 助手占用明细")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .cnCard(prominence: .standard, tint: CNTheme.cyan)
        }
    }

    // MARK: - Section 3: Heavy AI / Dev / Uninstalled Leftovers with Memory-Joggers & Direct Actions

    private func heavyDecisionsSection(_ items: [SpaceSavingHeavyDecisionItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "questionmark.folder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                Text("大体积历史残留 · 帮你回忆以前是干啥的，不再需要可一键移入废纸篓")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 360), spacing: 12, alignment: .top)],
                spacing: 12
            ) {
                ForEach(items) { item in
                    heavyDecisionCard(item)
                }
            }
        }
    }

    private func revealablePath(for kind: SpaceSavingHeavyDecisionKind) -> String? {
        switch kind {
        case let .containerVirtualDisk(_, path, _):
            return path
        case let .orphanedAppSupport(item):
            return item.directoryPath
        case let .individualLocalModel(_, _, path, _):
            return path
        default:
            return nil
        }
    }

    private func heavyDecisionCard(_ item: SpaceSavingHeavyDecisionItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: item.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)

                StatusPill(
                    text: item.statusTag,
                    symbol: item.isActiveOrLocked ? "bolt.horizontal.circle" : "clock",
                    style: item.isActiveOrLocked ? .warning : .neutral
                )

                Spacer(minLength: 8)

                Text(CleanNestFormatting.bytes(item.allocatedBytes))
                    .font(.system(size: 18, weight: .light).monospacedDigit())
                    .tracking(-0.5)
                    .foregroundStyle(.primary)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    Text("什么时候留下的：")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(verbatim: item.memoryClue)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: 4) {
                    Text("当初是干啥用的：")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: item.whatIsIt)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: 4) {
                    Text("现在能不能删：")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: item.deletionImpact)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 2)

            HStack(spacing: 8) {
                if let path = revealablePath(for: item.kind), !store.demoMode {
                    Button {
                        store.revealArbitraryPathInFinder(path)
                    } label: {
                        Label("在访达查看位置", systemImage: "folder")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if let secondaryTitle = item.secondaryActionTitle {
                    Button {
                        store.triggerHeavyDecisionSecondaryAction(item)
                    } label: {
                        Text(verbatim: secondaryTitle)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .cnLiquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning)
                }

                Button {
                    store.triggerHeavyDecisionPrimaryAction(item)
                } label: {
                    Text(verbatim: item.primaryActionTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .cnLiquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning)
            }
            .padding(.top, 2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cnHoverHaloCard(cornerRadius: 16)
    }

    // MARK: - Bottom Subtle Footnote

    private func bottomFootnoteBar(_ report: SpaceSavingAdvisorReport) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            if report.apfsPurgeableBytes >= 1_000_000_000 {
                Text(CNL10n.format(
                    "说明：macOS 另预留约 %@ 本地快照与系统临时空间，当写入大文件空间不足时系统会自动腾出，无需手动清理。",
                    CleanNestFormatting.bytes(report.apfsPurgeableBytes)
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("提示：移入废纸篓的文件在清空前随时可放回原位；确认软件与项目一切正常后，右键清倒废纸篓即可真正腾出磁盘空间。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Confirmation Sheet

struct SpaceAdvisorConfirmationSheet: View {
    let confirmation: SpaceAdvisorPendingConfirmation
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: headerSymbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.string(headerTitle))
                        .font(.system(size: 15, weight: .semibold))
                    Text(verbatim: headerSubtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(bulletLines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(CNTheme.accent)
                            .padding(.top, 2)
                        Text(verbatim: line)
                            .font(.system(size: 12.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text(verbatim: safetyPromise)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Spacer()
                Button(CNL10n.string("取消"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                CNPrismActionButton(
                    title: confirmButtonTitle,
                    badgeSymbol: "play.fill",
                    action: onConfirm
                )
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(CNTheme.stage)
    }

    private var headerSymbol: String {
        switch confirmation {
        case .safeAllInOne, .safeTrapHighlight: return "sparkles"
        case .agentSafeCaches, .agentOptionalItem: return "cpu"
        case .trashVirtualDisk: return "shippingbox"
        case .removeSimulatorRuntime, .shutdownBootedSimulators: return "iphone"
        case .trashOrphanedAppSupport: return "gamecontroller"
        case .trashIndividualLocalModel: return "cube.transparent"
        }
    }

    private var headerTitle: String {
        switch confirmation {
        case .safeAllInOne:
            return "确认一键安全释放空间"
        case .safeTrapHighlight:
            return "确认将无损废料移入废纸篓"
        case .agentSafeCaches:
            return "确认清理 AI 助手无损缓存"
        case .agentOptionalItem:
            return "确认移入 macOS 废纸篓"
        case .trashVirtualDisk:
            return "确认将容器虚拟硬盘移入废纸篓"
        case .removeSimulatorRuntime:
            return "确认移除 Xcode 虚拟手机系统镜像"
        case .shutdownBootedSimulators:
            return "确认关闭后台运行的虚拟手机"
        case .trashOrphanedAppSupport:
            return "确认将卸载残留数据包移入废纸篓"
        case .trashIndividualLocalModel:
            return "确认将本地离线大模型移入废纸篓"
        }
    }

    private var headerSubtitle: String {
        switch confirmation {
        case .safeAllInOne(let plan):
            return CNL10n.format("预计移入废纸篓约 %@", CleanNestFormatting.bytes(plan.reversibleTrashSafeBytes))
        case .safeTrapHighlight(let item):
            return "\(item.title) · \(CleanNestFormatting.bytes(item.allocatedBytes))"
        case let .agentSafeCaches(bytes, _):
            return CNL10n.format("预计将约 %@ 缓存与旧日志移入废纸篓", CleanNestFormatting.bytes(bytes))
        case .agentOptionalItem(let item):
            return "\(item.title) · \(CleanNestFormatting.bytes(item.allocatedBytes))"
        case let .trashVirtualDisk(engine, bytes, _):
            return "\(engine.displayName) · \(CleanNestFormatting.bytes(bytes))"
        case let .removeSimulatorRuntime(_, displayName, bytes, _):
            return "\(displayName) · \(CleanNestFormatting.bytes(bytes))"
        case .shutdownBootedSimulators(let names):
            return names.joined(separator: "、")
        case .trashOrphanedAppSupport(let item):
            return "\(item.displayName) · \(CleanNestFormatting.bytes(item.allocatedBytes))"
        case let .trashIndividualLocalModel(_, displayName, _, bytes):
            return "\(displayName) · \(CleanNestFormatting.bytes(bytes))"
        }
    }

    private var bulletLines: [String] {
        switch confirmation {
        case .safeAllInOne(let plan):
            var lines: [String] = []
            if plan.projectBuildCacheBytes > 0 {
                let names = plan.projectBuildCacheProjectNames.prefix(3).joined(separator: "、")
                lines.append(CNL10n.format(
                    "项目内纯编译临时缓存（%@，约 %@）→ 移入废纸篓（不碰一行源码与 Git）",
                    names,
                    CleanNestFormatting.bytes(plan.projectBuildCacheBytes)
                ))
            }
            if plan.codeSignCloneBytes > 0 {
                let names = plan.codeSignCloneAppNames.prefix(3).joined(separator: "、")
                lines.append(CNL10n.format(
                    "系统深处卡死的应用临时克隆副本（%@，%d 份，约 %@）→ 移入废纸篓（不影响原软件与登录态）",
                    names,
                    plan.codeSignCloneCount,
                    CleanNestFormatting.bytes(plan.codeSignCloneBytes)
                ))
            }
            if plan.recommendedCleanupBytes > 0 {
                lines.append(CNL10n.format(
                    "系统与开发推荐缓存（%d 项，约 %@）→ 移入废纸篓",
                    plan.recommendedCleanupCount,
                    CleanNestFormatting.bytes(plan.recommendedCleanupBytes)
                ))
            }
            if plan.agentSafeCacheBytes > 0 {
                let names = plan.agentSafeCacheProviderNames.prefix(4).joined(separator: "、")
                lines.append(CNL10n.format(
                    "AI 助手静置缓存与旧日志（%@，约 %@）→ 移入废纸篓",
                    names,
                    CleanNestFormatting.bytes(plan.agentSafeCacheBytes)
                ))
            }
            if plan.simulatorTrashableCacheBytes > 0 {
                lines.append(CNL10n.format(
                    "Xcode 模拟器共享缓存（约 %@）→ 移入废纸篓",
                    CleanNestFormatting.bytes(plan.simulatorTrashableCacheBytes)
                ))
            }
            if plan.orphanModelBlobBytes > 0 {
                lines.append(CNL10n.format(
                    "无引用的残缺大模型分片（%d 项，%@）→ 移入废纸篓",
                    plan.orphanModelBlobCount,
                    CleanNestFormatting.bytes(plan.orphanModelBlobBytes)
                ))
            }
            if plan.hasIrreversibleDeveloperToolWork {
                lines.append(CNL10n.string(
                    "注：容器构建层、不可用模拟器与原生包管理命令不可移入废纸篓，不在本次一键范围内，可按需前往对应页面单独确认。"
                ))
            }
            return lines

        case .safeTrapHighlight(let item):
            return [
                item.subtitle,
                CNL10n.string("执行前会自动核对当前没有程序正在读写该目录，正在使用的文件自动跳过保护。"),
                CNL10n.string("移入废纸篓后，确认一切正常再右键清倒废纸篓即可真正释放空间。")
            ]

        case let .agentSafeCaches(_, names):
            return [
                CNL10n.format("清理范围：%@ 里超过 15 分钟没在用的运行缓存、临时文件与旧日志。", names.joined(separator: "、")),
                CNL10n.string("放心保留：账号不用重新登录，聊天记录、提示词记忆与 AI 技能配置 100% 不动。"),
                CNL10n.string("你当前正在打开聊天的 AI 窗口会自动跳过，不会打断手头工作。")
            ]

        case .agentOptionalItem(let item):
            return [
                CNL10n.format("当初用途：%@", item.whatIsIt),
                CNL10n.string("安全方式：放进系统废纸篓，不会直接永久抹掉。"),
                item.deletionImpact
            ]

        case let .trashVirtualDisk(engine, _, clue):
            return [
                CNL10n.format("本机线索：%@", clue),
                CNL10n.format("执行前会再次确认 %@ 没在后台运行，避免误伤正在跑的服务。", engine.displayName),
                CNL10n.string("放进废纸篓后，在清空废纸篓前随时都能原样放回；彻底确认不需要了再清空废纸篓就能腾出空间。")
            ]

        case let .removeSimulatorRuntime(_, displayName, bytes, bootedNames):
            var lines: [String] = []
            if !bootedNames.isEmpty {
                lines.append(CNL10n.format(
                    "后台正在运行虚拟手机「%@」，确认后会先帮它正常关机，再卸载这套手机系统包。",
                    bootedNames.joined(separator: "、")
                ))
            }
            lines.append(CNL10n.format(
                "通过 Xcode 自带方式卸载 %@ 虚拟手机系统包（约 %@）。",
                displayName,
                CleanNestFormatting.bytes(bytes)
            ))
            lines.append(CNL10n.string("绝不会动你任何一行项目代码；以后哪天又要在电脑上预览 iOS App，打开 Xcode 会自动重下。"))
            return lines

        case .shutdownBootedSimulators(let names):
            let joined = names.joined(separator: "、")
            return [
                CNL10n.format("把后台偷偷占内存的虚拟手机「%@」正常关掉。", joined),
                CNL10n.format("不删「%@」里面的测试数据，也不卸载手机系统包，下次随时能再点开。", joined)
            ]

        case .trashOrphanedAppSupport(let item):
            return [
                CNL10n.format("目录位置：~/Library/Application Support/%@", item.folderName),
                item.isConfirmedUninstalled
                    ? CNL10n.string("已核对你的应用程序目录中已不存在该软件本体，这属于卸载后遗留的大体积资源包。")
                    : CNL10n.string("该软件本体仍在电脑上，移入废纸篓前会先核对它当前没有在后台运行。"),
                CNL10n.string("放进废纸篓后在清倒前随时可放回原位；确认不需要后清倒废纸篓即可彻底释放空间。")
            ]

        case let .trashIndividualLocalModel(_, displayName, path, _):
            return [
                CNL10n.format("模型目录：%@", CleanNestDisplayPath.abbreviatingCurrentHome(path)),
                CNL10n.format("执行前会自动核对没有推理服务正在使用「%@」。", displayName),
                CNL10n.string("仅移除这套本地离线模型文件，你平时用的 Claude / Cursor / Codex / ChatGPT 等云端 AI 100% 不受影响。")
            ]
        }
    }

    private var safetyPromise: String {
        switch confirmation {
        case .removeSimulatorRuntime:
            return "提示：虚拟手机系统包卸载后会直接腾出电脑空间（不进废纸篓），你的项目代码和 Xcode 软件本身完全保留。"
        case .shutdownBootedSimulators:
            return "随时可在 Xcode 或模拟器里重新打开这部虚拟手机。"
        default:
            return "后悔药兜底：文件会先放进系统废纸篓，绝不直接永久抹掉；确认一切正常后，右键清倒废纸篓即可真正腾出磁盘空间。"
        }
    }

    private var confirmButtonTitle: String {
        switch confirmation {
        case .safeAllInOne: return "立即一键清理"
        case .safeTrapHighlight: return "移入废纸篓"
        case .agentSafeCaches: return "移入废纸篓"
        case .agentOptionalItem: return "移入废纸篓"
        case .trashVirtualDisk: return "移入废纸篓"
        case .removeSimulatorRuntime: return "确认移除系统镜像"
        case .shutdownBootedSimulators: return "确认关闭虚拟手机"
        case .trashOrphanedAppSupport: return "移入废纸篓"
        case .trashIndividualLocalModel: return "移入废纸篓"
        }
    }
}

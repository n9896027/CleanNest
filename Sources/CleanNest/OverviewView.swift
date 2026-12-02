import SwiftUI
import CleanNestCore

struct OverviewView: View {
    private struct RealtimeMemoryDigest: Equatable {
        var pressureLevel: MemoryPressureLevel?
        var roundedUsedPercent: Int?

        init(sample: NativeMonitorSample? = nil) {
            pressureLevel = sample?.memoryPressureLevel
            roundedUsedPercent = sample?.memoryUsedPercent.map { Int($0.rounded()) }
        }
    }

    @EnvironmentObject private var store: AppStore
    @State private var realtimeMemory = RealtimeMemoryDigest()

    private enum FocusAction {
        case scanCleanup
        case openCleanup
        case openSystemStatus
        case openSettings(CleanNestSettingsSection)
        case openActivity(UUID)
    }

    private struct FocusState {
        let title: String
        let detail: String
        let actionTitle: String
        let action: FocusAction
        let symbol: String
        let tint: Color
        let pillText: String
        let pillStyle: StatusPill.Style
    }

    private struct PriorityTask: Identifiable {
        let id: String
        let title: String
        let detail: String
        let actionTitle: String
        let action: FocusAction
        let symbol: String
        let tint: Color
        let pillText: String
        let pillStyle: StatusPill.Style
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(
                    title: "总览",
                    subtitle: "你的 Mac，今天怎么样？",
                    eyebrow: "驾驶舱"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            store.setDesktopWidgetsEnabled(!store.desktopWidgetsEnabled)
                        } label: {
                            Label(
                                CNL10n.string(store.desktopWidgetsEnabled ? "桌面轻卡片已开" : "桌面轻卡片"),
                                systemImage: store.desktopWidgetsEnabled ? "rectangle.3.group.fill" : "rectangle.3.group"
                            )
                            .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(store.desktopWidgetsEnabled ? CNTheme.accent : nil)
                        .help(CNL10n.string("切换零权限桌面轻卡片 HUD（点击卡片可直达对应工作台）"))
                        .accessibilityLabel(CNL10n.string(store.desktopWidgetsEnabled ? "关闭桌面轻卡片 HUD" : "开启桌面轻卡片 HUD"))

                        StatusPill(
                            text: store.demoMode ? "演示数据" : "本地运行",
                            symbol: store.demoMode ? "sparkles" : "lock.shield",
                            style: store.demoMode ? .warning : .success
                        )
                    }
                }

                priorityCommandLedger
                cockpitTelemetryRibbon
                UnifiedMemorySandboxCard()
                CockpitIncidentStrip()
                commonTasks
                CNDetailSection(title: "最近操作与累计成果", summary: "查看处理结果、统计与恢复入口", symbol: "clock.arrow.circlepath") {
                    recentResults
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
        }
        .onReceive(store.nativeMonitorSamplePublisher) { sample in
            let next = RealtimeMemoryDigest(sample: sample)
            if next != realtimeMemory {
                realtimeMemory = next
            }
        }
    }

    private var usedBytes: Int64 {
        max(0, store.diskTotalBytes - store.diskFreeBytes)
    }

    private var diskUsedFraction: Double? {
        guard store.diskTotalBytes > 0 else { return nil }
        return min(1, max(0, Double(usedBytes) / Double(store.diskTotalBytes)))
    }

    private var focusState: FocusState {
        if realtimeMemory.pressureLevel == .critical {
            return FocusState(
                title: "内存压力较高",
                detail: "macOS 已报告严重内存压力。先查看占用进程，再决定是否退出。",
                actionTitle: "查看内存进程",
                action: .openSystemStatus,
                symbol: "memorychip.fill",
                tint: CNTheme.danger,
                pillText: "需要处理",
                pillStyle: .danger
            )
        }

        if let diskUsedFraction, diskUsedFraction >= 0.90 {
            return FocusState(
                title: "可用空间偏低",
                detail: CNL10n.format(
                    "启动磁盘只剩 %@（%@ 已使用）。建议先扫描，再逐项确认。",
                    CleanNestFormatting.bytes(store.diskFreeBytes),
                    CleanNestFormatting.percent(diskUsedFraction * 100)
                ),
                actionTitle: store.cleanupHasScanned ? "查看清理清单" : "扫描可清理内容",
                action: store.cleanupHasScanned ? .openCleanup : .scanCleanup,
                symbol: "internaldrive.fill",
                tint: CNTheme.warning,
                pillText: "需要处理",
                pillStyle: .warning
            )
        }

        if realtimeMemory.pressureLevel == .warning {
            return FocusState(
                title: "内存压力正在升高",
                detail: "macOS 已报告内存压力警告。查看连续采样和占用进程，再决定是否退出。",
                actionTitle: "查看内存进程",
                action: .openSystemStatus,
                symbol: "memorychip",
                tint: CNTheme.warning,
                pillText: "建议查看",
                pillStyle: .warning
            )
        }

        if store.cleanupHasScanned, !store.cleanupCandidates.isEmpty {
            return FocusState(
                title: "扫描结果等待确认",
                detail: CNL10n.format(
                    "发现 %d 项内容，合计 %@；其中 %d 项已按低风险规则预选。",
                    store.cleanupCandidates.count,
                    CleanNestFormatting.bytes(store.cleanupPotentialBytes),
                    store.selectedCleanupCount
                ),
                actionTitle: "查看清理清单",
                action: .openCleanup,
                symbol: "checklist",
                tint: CNTheme.accent,
                pillText: "等待你决定",
                pillStyle: .neutral
            )
        }

        if !store.cleanupHasScanned {
            return FocusState(
                title: "还没有清理清单",
                detail: "先扫描缓存、下载中的安装包与归档，以及按设置启用的媒体与重复文件。",
                actionTitle: "扫描可清理内容",
                action: .scanCleanup,
                symbol: "sparkle.magnifyingglass",
                tint: CNTheme.accent,
                pillText: "未扫描",
                pillStyle: .neutral
            )
        }

        return FocusState(
            title: "当前没有需要立即处理的项目",
            detail: "磁盘余量和内存压力正常，本轮清理扫描也没有发现候选项。",
            actionTitle: "查看系统状态",
            action: .openSystemStatus,
            symbol: "checkmark.shield.fill",
            tint: CNTheme.success,
            pillText: "状态正常",
            pillStyle: .success
        )
    }

    private var priorityTasks: [PriorityTask] {
        let focus = focusState
        var tasks = [PriorityTask(
            id: "primary",
            title: focus.title,
            detail: focus.detail,
            actionTitle: focus.actionTitle,
            action: focus.action,
            symbol: focus.symbol,
            tint: focus.tint,
            pillText: focus.pillText,
            pillStyle: focus.pillStyle
        )]

        if let failed = store.activities.first(where: { $0.outcome == .failed }) {
            tasks.append(PriorityTask(
                id: "activity:\(failed.id.uuidString)",
                title: "查看最近未完成的操作",
                detail: failed.title + "：" + failed.displayDetail,
                actionTitle: "查看记录详情",
                action: .openActivity(failed.id),
                symbol: "exclamationmark.bubble",
                tint: CNTheme.warning,
                pillText: "待复核",
                pillStyle: .warning
            ))
        }

        if store.fullDiskAccessProbeResult != .accessible {
            tasks.append(PriorityTask(
                id: "privacy",
                title: store.fullDiskAccessProbeResult == .permissionDenied
                    ? "受保护目录访问未通过"
                    : "确认受保护目录访问",
                detail: store.fullDiskAccessProbeResult == .permissionDenied
                    ? "需要受保护目录的任务会在扫描前停止；普通目录仍可使用。"
                    : "CleanNest 本次还没有实测受保护目录；进入隐私设置后只检测一次。",
                actionTitle: "打开扫描与隐私",
                action: .openSettings(.scanAndPrivacy),
                symbol: "lock.shield",
                tint: CNTheme.warning,
                pillText: store.fullDiskAccessProbeResult == .permissionDenied ? "未通过" : "待确认",
                pillStyle: .warning
            ))
        }

        var seen = Set<String>()
        return tasks.filter { seen.insert($0.id).inserted }.prefix(3).map { $0 }
    }

    /// Unified Bento command ledger combining primary focus action and secondary follow-ups
    /// inside a single hairline-divided instrument container.
    private var priorityCommandLedger: some View {
        let tasks = priorityTasks
        let hero = tasks.first
        let rest = Array(tasks.dropFirst())
        let heroTint = hero?.tint ?? CNTheme.accent

        return VStack(spacing: 0) {
            if let hero {
                heroTaskRow(hero)
            }
            ForEach(rest) { task in
                Rectangle()
                    .fill(CNTheme.divider)
                    .frame(height: 0.75)
                compactTaskRow(task)
            }
        }
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    (heroTint == CNTheme.warning || heroTint == CNTheme.danger)
                        ? heroTint.opacity(0.30)
                        : CNTheme.hairline,
                    lineWidth: 0.75
                )
        )
    }

    private func heroTaskRow(_ task: PriorityTask) -> some View {
        Button { perform(task.action) } label: {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    heroTaskContent(task)
                    Spacer(minLength: 14)
                    heroTaskAction(task)
                }
                VStack(alignment: .leading, spacing: 10) {
                    heroTaskContent(task)
                    heroTaskAction(task)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            CNL10n.format(
                "%@。%@。下一步：%@",
                CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(task.title)),
                CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(task.detail)),
                CNL10n.string(task.actionTitle)
            )
        )
        .accessibilityHint("打开对应栏目；不会直接执行清理或修改设置")
    }

    private func heroTaskContent(_ task: PriorityTask) -> some View {
        HStack(alignment: .center, spacing: 12) {
            CNIconTile(symbol: task.symbol, tint: task.tint, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(CNL10n.string(task.title))
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(.primary)
                    StatusPill(text: task.pillText, symbol: nil, style: task.pillStyle)
                }
                Text(CNL10n.string(task.detail))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func heroTaskAction(_ task: PriorityTask) -> some View {
        HStack(spacing: 6) {
            Text(CNL10n.string(task.actionTitle))
                .font(.system(size: 12.5, weight: .semibold))
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            task.tint == CNTheme.accent ? CNTheme.accentStrong : task.tint,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private func compactTaskRow(_ task: PriorityTask) -> some View {
        Button { perform(task.action) } label: {
            HStack(spacing: 10) {
                Image(systemName: task.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(task.tint == CNTheme.warning ? CNTheme.warning : .secondary)
                    .frame(width: 20)
                Text(CNL10n.string(task.title))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                StatusPill(text: task.pillText, symbol: nil, style: task.pillStyle)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            CNL10n.format(
                "%@。下一步：%@",
                CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(task.title)),
                CNL10n.string(task.actionTitle)
            )
        )
        .accessibilityHint("打开对应栏目；不会直接执行清理或修改设置")
    }

    /// 4-cell precision instrument ribbon replacing bloated status cards.
    private var cockpitTelemetryRibbon: some View {
        let diskWarn = (diskUsedFraction ?? 0) >= 0.90
        let orphans = store.effectiveOrphanMCPCount
        let ports = store.effectiveListeningPortCount
        return CNTelemetryRibbon(cells: [
            CNTelemetryCellData(
                id: "disk",
                label: "可用空间",
                value: store.diskTotalBytes > 0 ? CleanNestFormatting.bytes(store.diskFreeBytes) : CNL10n.string("等待读取"),
                detail: diskUsedFraction.map { CNL10n.format("已使用 %@", CleanNestFormatting.percent($0 * 100)) } ?? CNL10n.string("启动磁盘"),
                statusDot: diskWarn ? CNTheme.warning : CNTheme.mint,
                valueTint: diskWarn ? CNTheme.warning : nil,
                action: { store.selection = .analyze }
            ),
            CNTelemetryCellData(
                id: "cleanup",
                label: "清理扫描",
                value: store.cleanupHasScanned
                    ? CNL10n.format("%d 项待查看", store.cleanupCandidates.count)
                    : CNL10n.string("尚未扫描"),
                detail: store.cleanupHasScanned
                    ? CNL10n.format("候选内容合计 %@", CleanNestFormatting.bytes(store.cleanupPotentialBytes))
                    : CNL10n.string("扫描不会删除文件"),
                symbol: "checklist",
                action: { store.selection = .cleanup }
            ),
            CNTelemetryCellData(
                id: "ports",
                label: "监听端口",
                value: "\(ports)",
                detail: CNL10n.format("孤儿 MCP %d", orphans),
                statusDot: orphans > 0 ? CNTheme.warning : CNTheme.success,
                valueTint: orphans > 0 ? CNTheme.warning : nil,
                action: { store.selection = orphans > 0 ? .runtimeProcesses : .portRadar }
            ),
            CNTelemetryCellData(
                id: "pressure",
                label: "内存压力",
                value: memoryPressureLabel,
                detail: memoryUsageDetail,
                statusDot: memoryPressureTint,
                valueTint: (realtimeMemory.pressureLevel == .warning || realtimeMemory.pressureLevel == .critical) ? memoryPressureTint : nil,
                action: { store.selection = .status }
            )
        ])
    }

    private var commonTasks: some View {
        VStack(alignment: .leading, spacing: 9) {
            ContentSectionHeader(
                "常用任务",
                symbol: "square.grid.2x2"
            )

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { taskTiles }
                VStack(spacing: 8) { taskTiles }
            }
        }
    }

    @ViewBuilder
    private var taskTiles: some View {
        actionTile(
            title: "清理文件",
            detail: "扫描缓存、安装包、归档、媒体与重复文件",
            symbol: "sparkles",
            tint: CNTheme.mint
        ) {
            if store.cleanupHasScanned {
                store.selection = .cleanup
            } else {
                perform(.scanCleanup)
            }
        }
        actionTile(
            title: "卸载 App",
            detail: "预览 App 本体与精确匹配的相关文件",
            symbol: "app.dashed",
            tint: CNTheme.violet
        ) {
            store.selection = .applications
            Task { if !store.applicationsHaveScanned { await store.scanApplications() } }
        }
        actionTile(
            title: "浏览磁盘",
            detail: "按文件夹大小定位空间占用",
            symbol: "chart.pie",
            tint: CNTheme.cyan
        ) {
            store.selection = .analyze
            Task { if !store.diskHasScanned { await store.analyze() } }
        }
    }

    private func actionTile(
        title: String,
        detail: String,
        symbol: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        OverviewActionTile(title: title, detail: detail, symbol: symbol, tint: tint, action: action)
    }

    private var recentResults: some View {
        let totals = store.activityLifetimeTotals
        return SurfaceCard(title: "最近结果", symbol: "clock.arrow.circlepath", prominence: .quiet, tint: CNTheme.mint) {
            if store.activities.isEmpty, totals.productiveOperations == 0 {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "clock")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("还没有操作记录").font(.system(size: 12.5, weight: .medium))
                        Text("完成一次清理或维护后，这里会显示结果和恢复方式。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        resultStatistics(totals)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Rectangle().fill(CNTheme.divider).frame(width: 0.75, height: 68)
                        recentActivity
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        resultStatistics(totals)
                        Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                        recentActivity
                    }
                }

                Label("累计成果独立保存；清空明细不会归零。移到废纸篓也不等于磁盘已释放。", systemImage: "info.circle")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Button {
                    store.selection = .activity
                } label: {
                    Label("查看全部记录", systemImage: "arrow.right")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func resultStatistics(_ totals: ActivityLifetimeTotals) -> some View {
        HStack(spacing: 18) {
            resultStatistic(
                label: "累计处理空间",
                value: CleanNestFormatting.bytes(totals.processedBytes),
                detail: "独立累计"
            )
            resultStatistic(
                label: "清理项目",
                value: totals.cleanedItems.formatted(),
                detail: "已移到废纸篓"
            )
            resultStatistic(
                label: "卸载 App",
                value: totals.uninstalledApplications.formatted(),
                detail: "App 本体已移到废纸篓"
            )
        }
    }

    private func resultStatistic(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(label))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .tracking(-0.35)
                .monospacedMetric()
            Text(CNL10n.string(detail))
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CNL10n.format("%@：%@。%@", label, value, detail))
    }

    @ViewBuilder
    private var recentActivity: some View {
        if let recent = store.activities.first {
            let localizedDetail = CNL10n.string(recent.displayDetail)
            let cleanedDetail = CleanNestFormatting.strippingTrailingSentencePunctuation(localizedDetail)
            let relativeTime = CleanNestFormatting.relativePastTime(from: recent.date)
            Button { store.openActivityDetail(recent.id) } label: {
                HStack(alignment: .top, spacing: 10) {
                    CNIconTile(symbol: recent.outcome.symbol, tint: Color.outcome(recent.outcome), size: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(CNL10n.string(recent.title)).font(.system(size: 12.5, weight: .medium))
                        Text(localizedDetail).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2)
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Text(CleanNestFormatting.relativePastTime(from: recent.date, relativeTo: context.date))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                CNL10n.format(
                    "%@。%@。%@。%@",
                    CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(recent.title)),
                    cleanedDetail,
                    CNL10n.string(recent.outcome.rawValue),
                    relativeTime
                )
            )
            .accessibilityHint("打开这条活动记录的完整详情")
        } else {
            Text("活动明细已清空；累计成果仍保留。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var memoryPressureLabel: String {
        switch realtimeMemory.pressureLevel {
        case .normal: return CNL10n.string("正常")
        case .warning: return CNL10n.string("警告")
        case .critical: return CNL10n.string("严重")
        case .unknown: return CNL10n.string("未知")
        case nil: return CNL10n.string("等待采样")
        }
    }

    private var memoryUsageDetail: String {
        guard let rounded = realtimeMemory.roundedUsedPercent else {
            return CNL10n.string("原生实时采样")
        }
        return CNL10n.format("内存已用 %@", "\(rounded)%")
    }

    private var memoryPressureTint: Color {
        switch realtimeMemory.pressureLevel {
        case .normal: return CNTheme.success
        case .warning: return CNTheme.warning
        case .critical: return CNTheme.danger
        case .unknown, nil: return CNTheme.violet
        }
    }

    private func perform(_ action: FocusAction) {
        switch action {
        case .scanCleanup:
            store.selection = .cleanup
            Task {
                await store.scanCleanup()
            }
        case .openCleanup:
            store.selection = .cleanup
        case .openSystemStatus:
            store.selection = .status
        case .openSettings(let section):
            store.openSettings(section)
        case .openActivity(let id):
            store.openActivityDetail(id)
        }
    }
}

private struct OverviewActionTile: View {
    @State private var isHovered = false

    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 11) {
                CNIconTile(symbol: symbol, tint: tint, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.string(title))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(CNL10n.string(detail))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isHovered ? CNTheme.accent : Color(nsColor: .tertiaryLabelColor))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .contentShape(RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(
            isHovered ? CNTheme.surfaceElevated : CNTheme.surface,
            in: RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .strokeBorder(isHovered ? CNTheme.accent.opacity(0.32) : CNTheme.hairline, lineWidth: 0.75)
        )
        .onHover { isHovered = $0 }
        .accessibilityLabel(
            CNL10n.format(
                "%@。%@",
                CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(title)),
                CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(detail))
            )
        )
        .accessibilityHint("打开对应功能；不会直接执行删除")
    }
}

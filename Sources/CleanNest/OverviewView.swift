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
        let eyebrow: String
        let headlineStat: String
        let headlineSub: String
        let detail: String
        let actionTitle: String
        let action: FocusAction
        let tint: Color
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                stageTopHeader

                sculpturalFocalPair

                openTwoColumnLedger
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, 38)
            .padding(.vertical, 30)
        }
        .onReceive(store.nativeMonitorSamplePublisher) { sample in
            let next = RealtimeMemoryDigest(sample: sample)
            if next != realtimeMemory {
                realtimeMemory = next
            }
        }
    }

    // MARK: - Top Header

    private var stageTopHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("总览")
                .font(.system(size: 25, weight: .semibold))
                .tracking(-0.5)

            Spacer(minLength: 12)

            Button {
                store.setDesktopWidgetsEnabled(!store.desktopWidgetsEnabled)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: store.desktopWidgetsEnabled ? "rectangle.3.group.fill" : "rectangle.3.group")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(store.desktopWidgetsEnabled ? CNTheme.accent : .secondary)
                    Text(CNL10n.string(store.desktopWidgetsEnabled ? "桌面轻卡片已开" : "桌面轻卡片"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .help(CNL10n.string("切换零权限桌面轻卡片 HUD（点击卡片可直达对应工作台）"))
            .accessibilityLabel(CNL10n.string(store.desktopWidgetsEnabled ? "关闭桌面轻卡片 HUD" : "开启桌面轻卡片 HUD"))

            HStack(spacing: 6.5) {
                Circle()
                    .fill(store.demoMode ? CNTheme.warning : memoryPressureTint)
                    .frame(width: 6.5, height: 6.5)
                Text(headerPulseText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(CNTheme.surfaceSubtle, in: Capsule())
        }
    }

    private var headerPulseText: String {
        if store.demoMode {
            return CNL10n.string("演示数据")
        }
        return "\(store.builtInEngineStatusText) · \(memoryPressureSentence)"
    }

    private var memoryPressureSentence: String {
        switch realtimeMemory.pressureLevel {
        case .warning: return CNL10n.string("内存压力警告")
        case .critical: return CNL10n.string("内存压力严重")
        default: return CNL10n.string("内存压力正常")
        }
    }

    // MARK: - 7 : 5 Asymmetric Sculptural Focal Pair (Scheme C)

    private var sculpturalFocalPair: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 18) {
                ceramicSpaceHero
                    .frame(minWidth: 420, maxWidth: .infinity)
                    .layoutPriority(1.25)

                UnifiedMemorySandboxCard()
                    .frame(minWidth: 340, maxWidth: 440)
            }

            VStack(spacing: 16) {
                ceramicSpaceHero
                UnifiedMemorySandboxCard()
            }
        }
    }

    private var ceramicSpaceHero: some View {
        let focus = focusState
        return VStack(alignment: .leading, spacing: 0) {
            Text(CNL10n.string(focus.eyebrow))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(CNTheme.isAlert(focus.tint) ? focus.tint : CNTheme.accentStrong)
                .padding(.bottom, 10)

            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(focus.headlineStat)
                    .font(.system(size: 40, weight: .semibold))
                    .tracking(-1.3)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(focus.headlineSub)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(CNL10n.string(focus.detail))
                .font(.system(size: 13.5))
                .lineSpacing(3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 9)

            Spacer(minLength: 18)

            HStack(spacing: 16) {
                CNCeramicActionButton(title: focus.actionTitle) {
                    perform(focus.action)
                }

                Button {
                    store.selection = .analyze
                    Task { if !store.diskHasScanned { await store.analyze() } }
                } label: {
                    HStack(spacing: 4) {
                        Text("浏览磁盘")
                            .font(.system(size: 13, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(CNTheme.accentStrong)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 222, alignment: .topLeading)
        .cnCard(prominence: .prominent, tint: focus.tint)
    }

    // MARK: - Open Two-Column Paper Ledger (Zero Outer Card Borders)

    private var openTwoColumnLedger: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 42) {
                attentionPaperColumn
                    .frame(minWidth: 380, maxWidth: .infinity)
                    .layoutPriority(1.2)

                pulseAndShortcutsColumn
                    .frame(minWidth: 300, maxWidth: 420)
            }

            VStack(spacing: 26) {
                attentionPaperColumn
                pulseAndShortcutsColumn
            }
        }
    }

    private var attentionPaperColumn: some View {
        let lanCount = store.effectiveLANExposedPortCount
        let totalPorts = store.effectiveListeningPortCount
        return CNOpenPaperSection("待你过目") {
            if let failed = store.activities.first(where: { $0.outcome == .failed }) {
                CNOpenPaperRow(
                    indicator: .warning,
                    title: CNL10n.string("查看最近未完成的操作"),
                    note: failed.title,
                    trailingText: CNL10n.string("待复核")
                ) {
                    store.openActivityDetail(failed.id)
                }
            }

            if store.fullDiskAccessProbeResult != .accessible {
                CNOpenPaperRow(
                    indicator: .warning,
                    title: CNL10n.string(
                        store.fullDiskAccessProbeResult == .permissionDenied
                            ? "受保护目录访问未通过"
                            : "确认受保护目录访问"
                    ),
                    note: CNL10n.string("扫描与隐私"),
                    trailingText: CNL10n.string(
                        store.fullDiskAccessProbeResult == .permissionDenied ? "未通过" : "待确认"
                    )
                ) {
                    store.openSettings(.scanAndPrivacy)
                }
            }

            CNOpenPaperRow(
                indicator: lanCount > 0 ? .warning : .calm,
                title: lanCount > 0
                    ? CNL10n.format("发现 %d 个非回环监听端点", lanCount)
                    : CNL10n.string("端口与 Worktree"),
                note: CNL10n.format("共 %d 条监听端点", totalPorts),
                trailingText: lanCount > 0 ? CNL10n.string("局域网暴露") : CNL10n.string("仅本机回环")
            ) {
                if lanCount > 0 {
                    store.localPortRadarFilter = .lanExposed
                }
                store.selection = .portRadar
            }

            CockpitIncidentStrip()
        }
    }

    private var pulseAndShortcutsColumn: some View {
        let orphans = store.effectiveOrphanMCPCount
        let totals = store.activityLifetimeTotals

        return CNOpenPaperSection("本机脉搏与快捷入口") {
            CNOpenPaperRow(
                indicator: orphans > 0 ? .warning : .calm,
                title: CNL10n.string("孤儿与进程树"),
                note: nil,
                trailingText: CNL10n.format("孤儿 MCP %d", orphans)
            ) {
                store.selection = .runtimeProcesses
            }

            CNOpenPaperRow(
                indicator: .calm,
                title: CNL10n.string("卸载 App"),
                note: nil,
                trailingText: CNL10n.string("应用卸载")
            ) {
                store.selection = .applications
                Task { if !store.applicationsHaveScanned { await store.scanApplications() } }
            }

            CNOpenPaperRow(
                indicator: .calm,
                title: CNL10n.string("新机与开发体检"),
                note: nil,
                trailingText: doctorSummaryText
            ) {
                store.selection = .devDoctor
            }

            CNOpenPaperRow(
                indicator: .calm,
                title: CNL10n.string("最近操作与累计成果"),
                note: nil,
                trailingText: totals.processedBytes > 0
                    ? CleanNestFormatting.bytes(totals.processedBytes)
                    : CNL10n.string("活动记录"),
                showsDivider: false
            ) {
                store.selection = .activity
            }
        }
    }

    private var doctorSummaryText: String {
        if let report = store.macDevDoctorReport {
            return "\(report.healthScore) / 100"
        }
        return CNL10n.string("重新体检")
    }

    // MARK: - Focus State

    private var usedBytes: Int64 {
        max(0, store.diskTotalBytes - store.diskFreeBytes)
    }

    private var diskUsedFraction: Double? {
        guard store.diskTotalBytes > 0 else { return nil }
        return min(1, max(0, Double(usedBytes) / Double(store.diskTotalBytes)))
    }

    private var freeSpaceHeadline: String {
        store.diskTotalBytes > 0 ? CleanNestFormatting.bytes(store.diskFreeBytes) : CNL10n.string("等待读取")
    }

    private var freeSpaceSubheadline: String {
        if let frac = diskUsedFraction {
            return CNL10n.format("可用空间（已使用 %@）", CleanNestFormatting.percent(frac * 100))
        }
        return CNL10n.string("可用空间")
    }

    private var focusState: FocusState {
        if realtimeMemory.pressureLevel == .critical {
            return FocusState(
                eyebrow: "内存压力较高",
                headlineStat: memoryPressureLabel,
                headlineSub: memoryUsageDetail,
                detail: "macOS 已报告严重内存压力。先查看占用进程，再决定是否退出。",
                actionTitle: "查看内存进程",
                action: .openSystemStatus,
                tint: CNTheme.danger
            )
        }

        if let diskUsedFraction, diskUsedFraction >= 0.90 {
            return FocusState(
                eyebrow: "可用空间偏低",
                headlineStat: freeSpaceHeadline,
                headlineSub: freeSpaceSubheadline,
                detail: CNL10n.format(
                    "启动磁盘只剩 %@（%@ 已使用）。建议先扫描，再逐项确认。",
                    CleanNestFormatting.bytes(store.diskFreeBytes),
                    CleanNestFormatting.percent(diskUsedFraction * 100)
                ),
                actionTitle: store.cleanupHasScanned ? "查看清理清单" : "扫描可清理内容",
                action: store.cleanupHasScanned ? .openCleanup : .scanCleanup,
                tint: CNTheme.warning
            )
        }

        if store.cleanupHasScanned, !store.cleanupCandidates.isEmpty {
            return FocusState(
                eyebrow: "扫描结果等待确认",
                headlineStat: CleanNestFormatting.bytes(store.cleanupPotentialBytes),
                headlineSub: CNL10n.format("%d 项待查看", store.cleanupCandidates.count),
                detail: CNL10n.format(
                    "发现 %d 项内容，合计 %@；其中 %d 项已按低风险规则预选。",
                    store.cleanupCandidates.count,
                    CleanNestFormatting.bytes(store.cleanupPotentialBytes),
                    store.selectedCleanupCount
                ),
                actionTitle: "查看清理清单",
                action: .openCleanup,
                tint: CNTheme.accent
            )
        }

        if !store.cleanupHasScanned {
            return FocusState(
                eyebrow: "清理空间",
                headlineStat: freeSpaceHeadline,
                headlineSub: freeSpaceSubheadline,
                detail: "先扫描缓存、下载中的安装包与归档，以及按设置启用的媒体与重复文件。",
                actionTitle: "扫描可清理内容",
                action: .scanCleanup,
                tint: CNTheme.accent
            )
        }

        return FocusState(
            eyebrow: "当前没有需要立即处理的项目",
            headlineStat: freeSpaceHeadline,
            headlineSub: freeSpaceSubheadline,
            detail: "磁盘余量和内存压力正常，本轮清理扫描也没有发现候选项。",
            actionTitle: "查看系统状态",
            action: .openSystemStatus,
            tint: CNTheme.success
        )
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

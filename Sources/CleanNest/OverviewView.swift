import Darwin
import SwiftUI
import CleanNestCore

struct OverviewMotionSummary: Equatable {
    let request: String?
    let visible: [String]
    let urgent: Bool

    func shouldAnimate(from old: Self) -> Bool {
        !urgent && !old.urgent && request != nil && request != old.request && visible != old.visible
    }
}

struct OverviewView: View {
    private struct RealtimeHardwareDigest: Equatable {
        var pressureLevel: MemoryPressureLevel?
        var roundedUsedPercent: Int?
        var roundedCPUPercent: Int?
        var roundedTempCelsius: Double?

        init(sample: NativeMonitorSample? = nil) {
            pressureLevel = sample?.memoryPressureLevel
            roundedUsedPercent = sample?.memoryUsedPercent.map { Int($0.rounded()) }
            roundedCPUPercent = sample?.cpuUsage.map { Int($0.rounded()) }
            roundedTempCelsius = sample?.temperatureCelsius.map { ($0 * 10).rounded() / 10 }
        }
    }

    private enum HostHardwareIdentity {
        static let summary: String = {
            let brand = sysctlString("machdep.cpu.brand_string")
                .replacingOccurrences(of: "(R)", with: "")
                .replacingOccurrences(of: "(TM)", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let model = sysctlString("hw.model")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = [brand.uppercased(), model].filter { !$0.isEmpty }
            return parts.joined(separator: " · ")
        }()

        private static func sysctlString(_ name: String) -> String {
            var size: Int = 0
            guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
            var buffer = [CChar](repeating: 0, count: size)
            guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
            return String(cString: buffer)
        }
    }

    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var realtimeHardware = RealtimeHardwareDigest()

    private enum FocusAction: Equatable {
        case scanCleanup
        case openCleanup
        case openSystemStatus
        case openSpaceAdvisor
        case openSettings(CleanNestSettingsSection)
        case openActivity(UUID)
    }

    private struct FocusState {
        let eyebrow: String
        let headlineStat: String
        let headlineSub: String
        let actionTitle: String
        let action: FocusAction
        let tint: Color
    }

    private struct UrgentPriorityEvent: Equatable {
        let id: String
        let title: String
        let detail: String
        let detectedAt: Date
        let actionTitle: String
        let tint: Color
        let action: FocusAction
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                stageTopHeader

                if let urgentEvent = activeUrgentPriorityEvent {
                    urgentPriorityTopBanner(urgentEvent)
                }

                StorageWaferStage()

                sculpturalFocalPair
                    .motionMark(.overview, value: motionSummary) { old, new in
                        new.shouldAnimate(from: old)
                    }

                openTwoColumnLedger
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, 38)
            .padding(.vertical, 20)
        }
        .onReceive(store.nativeMonitorSamplePublisher) { sample in
            let next = RealtimeHardwareDigest(sample: sample)
            if next != realtimeHardware {
                realtimeHardware = next
            }
        }
        .onChange(of: currentUrgentPriorityEvent?.id) { _, newEventID in
            if newEventID == nil || newEventID != store.dismissedOverviewUrgentEventID {
                if newEventID == nil {
                    store.dismissedOverviewUrgentEventID = nil
                }
            }
        }
    }

    /// Computes the single highest-priority actionable alert when system pressure or risk changes.
    /// Returns nil in normal healthy state so the home view remains calm with zero persistent promotions.
    private var currentUrgentPriorityEvent: UrgentPriorityEvent? {
        if realtimeHardware.pressureLevel == .critical {
            let detected = store.nativeMonitorSample?.sampledAt ?? Date()
            return UrgentPriorityEvent(
                id: "memory-pressure-critical",
                title: CNL10n.string("内存压力严重，建议立即排查高占用进程"),
                detail: memoryUsageDetail,
                detectedAt: detected,
                actionTitle: CNL10n.string("查看内存进程"),
                tint: CNTheme.danger,
                action: .openSystemStatus
            )
        }
        if let activeAlert = store.systemAlertEvents.first(where: \.isActive) {
            return UrgentPriorityEvent(
                id: "system-alert-\(activeAlert.id.uuidString)",
                title: CNL10n.format("%@ 异常（%@）", CNL10n.string(activeAlert.metric.displayName), activeAlert.peakDescription),
                detail: CNL10n.string(activeAlert.reason),
                detectedAt: activeAlert.lastObservedAt,
                actionTitle: CNL10n.string("查看对应告警"),
                tint: activeAlert.level == .critical ? CNTheme.danger : CNTheme.warning,
                action: .openSystemStatus
            )
        }
        if let diskUsedFraction, diskUsedFraction >= 0.90 {
            return UrgentPriorityEvent(
                id: "disk-low-space",
                title: CNL10n.format("启动盘可用空间偏低（仅剩 %@）", freeSpaceHeadline),
                detail: CNL10n.string("建议先查看可安全移入废纸篓的清理建议。"),
                detectedAt: store.cleanupScanCompletedAt ?? Date(),
                actionTitle: CNL10n.string("查看清理建议"),
                tint: CNTheme.warning,
                action: .openSpaceAdvisor
            )
        }
        if realtimeHardware.pressureLevel == .warning {
            let detected = store.nativeMonitorSample?.sampledAt ?? Date()
            return UrgentPriorityEvent(
                id: "memory-pressure-warning",
                title: CNL10n.string("内存压力升高，可检查后台残留或占用排行"),
                detail: memoryUsageDetail,
                detectedAt: detected,
                actionTitle: CNL10n.string("查看系统状态"),
                tint: CNTheme.warning,
                action: .openSystemStatus
            )
        }
        return nil
    }

    private var activeUrgentPriorityEvent: UrgentPriorityEvent? {
        guard let event = currentUrgentPriorityEvent else { return nil }
        guard store.dismissedOverviewUrgentEventID != event.id else { return nil }
        return event
    }

    private func urgentPriorityTopBanner(_ event: UrgentPriorityEvent) -> some View {
        SurfaceCard(prominence: .prominent, tint: event.tint) {
            HStack(alignment: .center, spacing: 14) {
                CNIconTile(symbol: "exclamationmark.triangle.fill", tint: event.tint, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(event.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(CNL10n.format("检测于 %@", event.detectedAt.formatted(date: .omitted, time: .standard)))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text(event.detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 10)
                Button(event.actionTitle) {
                    if event.id.hasPrefix("system-alert-") {
                        let rawUUID = String(event.id.dropFirst("system-alert-".count))
                        store.requestedIncidentEventID = UUID(uuidString: rawUUID)
                        store.openSystemStatusTrends()
                    } else {
                        perform(event.action)
                    }
                }
                .cnGlassButton(prominent: true)
                .controlSize(.small)

                Button {
                    store.dismissedOverviewUrgentEventID = event.id
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .help(CNL10n.string("本次事件不再置顶提醒"))
                .accessibilityLabel(CNL10n.string("关闭置顶提醒"))
            }
        }
    }

    // MARK: - Top Header

    private var stageTopHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                stageTitleBlock
                Spacer(minLength: 12)
                stageHeaderCapsules
            }
            VStack(alignment: .leading, spacing: 10) {
                stageTitleBlock
                stageHeaderCapsules
            }
        }
    }

    private var stageTitleBlock: some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Text("总览")
                .font(.system(size: 24, weight: .semibold))
                .tracking(-0.5)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            let hardwareLabel = store.demoMode ? "APPLE SILICON · UNIFIED MEMORY" : HostHardwareIdentity.summary
            if !hardwareLabel.isEmpty {
                Text(verbatim: hardwareLabel)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var stageHeaderCapsules: some View {
        HStack(spacing: 8) {
            Button {
                store.selection = .status
            } label: {
                Text(verbatim: liveTelemetryReadout)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(CNL10n.string("查看实时系统状态与传感器曲线"))

            HStack(spacing: 7) {
                Circle()
                    .fill(store.demoMode ? CNTheme.warning : memoryPressureTint)
                    .frame(width: 6.5, height: 6.5)
                    .shadow(
                        color: (store.demoMode ? CNTheme.warning : memoryPressureTint).opacity(0.6),
                        radius: 4
                    )
                Text(headerPulseText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .cnLiquidGlassCapsule()
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var liveTelemetryReadout: String {
        var parts: [String] = []
        if let cpu = realtimeHardware.roundedCPUPercent {
            parts.append("CPU \(cpu)%")
        }
        if let temp = realtimeHardware.roundedTempCelsius {
            parts.append(String(format: "%.1f°C", temp))
        }
        parts.append(CNL10n.format("%d 端口", store.effectiveListeningPortCount))
        return parts.joined(separator: " · ")
    }

    private var headerPulseText: String {
        if store.demoMode {
            return CNL10n.string("演示数据")
        }
        return "\(store.builtInEngineStatusText) · \(memoryPressureSentence)"
    }

    private var memoryPressureSentence: String {
        switch realtimeHardware.pressureLevel {
        case .warning: return CNL10n.string("内存压力警告")
        case .critical: return CNL10n.string("内存压力严重")
        default: return CNL10n.string("内存压力正常")
        }
    }

    // MARK: - 7 : 5 Precision Hardware Focal Pair

    private var sculpturalFocalPair: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 18) {
                titaniumSpaceHero
                    .frame(minWidth: 430, maxWidth: .infinity)
                    .layoutPriority(1.25)

                UnifiedMemorySandboxCard()
                    .frame(minWidth: 340, maxWidth: 440)
            }

            VStack(spacing: 16) {
                titaniumSpaceHero
                UnifiedMemorySandboxCard()
            }
        }
    }

    private var titaniumSpaceHero: some View {
        let focus = focusState
        let candidateBytes = store.cleanupHasScanned ? store.cleanupPotentialBytes : 0
        let coreUsedBytes = max(0, usedBytes - candidateBytes)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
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
                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.35 : 0.95), lineWidth: 0.75)
                    )
                    .shadow(
                        color: (colorScheme == .dark ? CNTheme.haloCyan : Color(red: 0.82, green: 0.63, blue: 0.40)).opacity(0.35),
                        radius: 4
                    )

                Text(CNL10n.string(focus.eyebrow))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CNTheme.isAlert(focus.tint) ? focus.tint : CNTheme.accent)
                Spacer(minLength: 8)
                if store.diskTotalBytes > 0 {
                    CNTelemetryTag(text: "\(CleanNestFormatting.bytes(store.diskTotalBytes)) NVMe")
                }
            }
            .padding(.bottom, 8)

            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(focus.headlineStat)
                    .font(.system(size: 44, weight: .light))
                    .tracking(-1.6)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(focus.headlineSub)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 7) {
                CNVernierAllocationBar(
                    totalBytes: store.diskTotalBytes,
                    freeBytes: store.diskFreeBytes,
                    candidateBytes: candidateBytes
                )

                HStack(spacing: 12) {
                    Text(CNL10n.format("已占 %@", CleanNestFormatting.bytes(coreUsedBytes)))
                        .foregroundStyle(.secondary)
                    if candidateBytes > 0 {
                        Text(CNL10n.format("候选 %@", CleanNestFormatting.bytes(candidateBytes)))
                            .foregroundStyle(CNTheme.accent)
                            .fontWeight(.semibold)
                    } else {
                        Text("只读扫描不改磁盘")
                            .foregroundStyle(CNTheme.accent)
                    }
                    Spacer(minLength: 4)
                    Text(CNL10n.format("可用 %@", CleanNestFormatting.bytes(store.diskFreeBytes)))
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .lineLimit(1)
            }
            .padding(.top, 14)
            .padding(.bottom, 16)

            Spacer(minLength: 4)

            HStack(spacing: 12) {
                CNPrismActionButton(title: focus.actionTitle, badgeSymbol: "sparkles") {
                    perform(focus.action)
                }

                Button {
                    store.selection = .analyze
                    Task { if !store.diskHasScanned { await store.analyze() } }
                } label: {
                    HStack(spacing: 4) {
                        Text("浏览磁盘")
                            .font(.system(size: 12.5, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .cnLiquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 226, alignment: .topLeading)
        .cnCard(prominence: .prominent, tint: focus.tint)
    }

    // MARK: - Open Two-Column Matrix Ledger

    private var openTwoColumnLedger: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 38) {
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
        return CNOpenPaperSection("待你过目", trailing: {
            Text(verbatim: "PRIORITY")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.tertiary)
        }) {
            if let failed = store.activities.first(where: { $0.outcome == .failed }) {
                CNOpenPaperRow(
                    indicator: .warning,
                    title: CNL10n.string("查看最近未完成的操作"),
                    badge: "待重试",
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
                            ? "部分系统隐藏文件夹尚未开启访问（不影响日常清理）"
                            : "查看隐私文件夹扫描范围"
                    ),
                    badge: "可选",
                    note: CNL10n.string("只有想扫描系统深层隐藏目录时才需开启"),
                    trailingText: CNL10n.string("去了解")
                ) {
                    store.openSettings(.scanAndPrivacy)
                }
            }

            CNOpenPaperRow(
                indicator: lanCount > 0 ? .warning : .active,
                title: lanCount > 0
                    ? CNL10n.format("有 %d 个本地测试网页/服务正对同一 Wi-Fi 开放", lanCount)
                    : CNL10n.string("本地预览端口运行正常"),
                badge: lanCount > 0 ? "Wi-Fi可见" : "仅本机",
                note: CNL10n.format("当前共有 %d 个本地预览或服务端口运行中", totalPorts),
                trailingText: lanCount > 0 ? CNL10n.string("去查看") : CNL10n.string("安全")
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

        return CNOpenPaperSection("常用工具与电脑脉搏", trailing: {
            Text(verbatim: "LIVE")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(CNTheme.accent)
        }) {
            CNOpenPaperRow(
                indicator: orphans > 0 ? .warning : .active,
                title: CNL10n.string("AI 关掉后忘退出的后台程序"),
                badge: "内存",
                note: nil,
                trailingText: orphans > 0
                    ? CNL10n.format("%d 个未退出", orphans)
                    : CNL10n.string("很干净")
            ) {
                store.selection = .runtimeProcesses
            }

            CNOpenPaperRow(
                indicator: (diskUsedFraction ?? 0) >= 0.80 ? .warning : .active,
                title: CNL10n.string("省空间一键诊断"),
                badge: "推荐",
                note: nil,
                trailingText: spaceAdvisorTrailingText
            ) {
                perform(.openSpaceAdvisor)
            }

            CNOpenPaperRow(
                indicator: .calm,
                title: CNL10n.string("彻底卸载不用软件"),
                badge: "连残留清",
                note: nil,
                trailingText: CNL10n.string("去挑选")
            ) {
                store.selection = .applications
                Task { if !store.applicationsHaveScanned { await store.scanApplications() } }
            }

            CNOpenPaperRow(
                indicator: .calm,
                title: CNL10n.string("电脑与环境健康体检"),
                badge: "体检",
                note: nil,
                trailingText: doctorSummaryText
            ) {
                store.selection = .devDoctor
            }

            CNOpenPaperRow(
                indicator: .calm,
                title: CNL10n.string("历史清理记录与找回"),
                note: nil,
                trailingText: totals.processedBytes > 0
                    ? CleanNestFormatting.bytes(totals.processedBytes)
                    : CNL10n.string("查看记录"),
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

    private var spaceAdvisorTrailingText: String {
        if let report = store.spaceAdvisorReport, report.totalActionableBytes > 0 {
            return CleanNestFormatting.bytes(report.totalActionableBytes)
        }
        return CNL10n.string("7 维扫描")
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

    private var motionSummary: OverviewMotionSummary {
        let focus = focusState
        return OverviewMotionSummary(request: store.cleanupScanSession?.requestID,
            visible: [focus.eyebrow, focus.headlineStat, focus.headlineSub, focus.actionTitle],
            urgent: activeUrgentPriorityEvent != nil || realtimeHardware.pressureLevel == .critical)
    }

    private var focusState: FocusState {
        if realtimeHardware.pressureLevel == .critical {
            return FocusState(
                eyebrow: "内存压力较高",
                headlineStat: memoryPressureLabel,
                headlineSub: memoryUsageDetail,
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
                actionTitle: store.cleanupHasScanned ? "查看清理清单" : "扫描可清理内容",
                action: store.cleanupHasScanned ? .openCleanup : .scanCleanup,
                tint: CNTheme.warning
            )
        }

        let recommendedCleanupBytes = store.cleanupCandidates
            .filter(\.isRecommended)
            .reduce(Int64(0)) { $0 + $1.allocatedBytes }

        if let diskUsedFraction, diskUsedFraction >= 0.75,
           store.cleanupHasScanned,
           recommendedCleanupBytes < 500_000_000 {
            return FocusState(
                eyebrow: "磁盘占用较高 · 可深度减负",
                headlineStat: freeSpaceHeadline,
                headlineSub: freeSpaceSubheadline,
                actionTitle: "查看清理建议",
                action: .openSpaceAdvisor,
                tint: diskUsedFraction >= 0.85 ? CNTheme.warning : CNTheme.accent
            )
        }

        if store.cleanupHasScanned, !store.cleanupCandidates.isEmpty {
            return FocusState(
                eyebrow: "扫描结果等待确认",
                headlineStat: CleanNestFormatting.bytes(store.cleanupPotentialBytes),
                headlineSub: CNL10n.format("%d 项待查看", store.cleanupCandidates.count),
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
                actionTitle: "扫描可清理内容",
                action: .scanCleanup,
                tint: CNTheme.accent
            )
        }

        return FocusState(
            eyebrow: "当前没有需要立即处理的项目",
            headlineStat: freeSpaceHeadline,
            headlineSub: freeSpaceSubheadline,
            actionTitle: "查看系统状态",
            action: .openSystemStatus,
            tint: CNTheme.success
        )
    }

    private var memoryPressureLabel: String {
        switch realtimeHardware.pressureLevel {
        case .normal: return CNL10n.string("正常")
        case .warning: return CNL10n.string("警告")
        case .critical: return CNL10n.string("严重")
        case .unknown: return CNL10n.string("未知")
        case nil: return CNL10n.string("等待采样")
        }
    }

    private var memoryUsageDetail: String {
        guard let rounded = realtimeHardware.roundedUsedPercent else {
            return CNL10n.string("原生实时采样")
        }
        return CNL10n.format("内存已用 %@", "\(rounded)%")
    }

    private var memoryPressureTint: Color {
        switch realtimeHardware.pressureLevel {
        case .normal: return CNTheme.success
        case .warning: return CNTheme.warning
        case .critical: return CNTheme.danger
        case .unknown, nil: return CNTheme.mint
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
        case .openSpaceAdvisor:
            store.selection = .spaceAdvisor
            if store.spaceAdvisorReport == nil, !store.spaceAdvisorIsRunning, !store.isWorking {
                Task { await store.runSpaceSavingAdvisorScan() }
            }
        case .openSettings(let section):
            store.openSettings(section)
        case .openActivity(let id):
            store.openActivityDetail(id)
        }
    }
}

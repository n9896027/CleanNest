import CleanNestCore
import Darwin
import SwiftUI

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
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    var syntheticTime: Double? = nil

    @State private var realtimeHardware = RealtimeHardwareDigest()
    @State private var showingDetails = false

    private enum FocusAction: Equatable {
        case scanCleanup
        case openCleanup
        case openSystemStatus
        case openSpaceAdvisor
        case openSettings(CleanNestSettingsSection)
        case openActivity(UUID)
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

    private var hasTopNoticeBanner: Bool {
        store.isShowingCosmicTryOnBanner
            || (store.showingUpgradeClassicDefaultNotice && !store.proLicenseOverview.isProUnlocked)
    }

    var body: some View {
        if visualSkin == .cosmic {
            cosmicSovereignOverviewStage
                .onReceive(store.nativeMonitorSamplePublisher) { sample in
                    let next = RealtimeHardwareDigest(sample: sample)
                    if next != realtimeHardware {
                        realtimeHardware = next
                    }
                }
        } else {
            standardOverviewScrollStage
        }
    }

    private var cosmicSovereignOverviewStage: some View {
        let cpuText = realtimeHardware.roundedCPUPercent.map { "\($0)%" } ?? "—"
        let memText = realtimeHardware.roundedUsedPercent.map { "\($0)%" } ?? "—"
        let ssdText = store.diskFreeBytes > 0 ? CleanNestFormatting.bytes(store.diskFreeBytes) : "—"
        // Same cleanupPotentialBytes readout as Classic / Aurora so cross-tier comparisons stay consistent.
        let reclaimable = CleanNestFormatting.bytes(store.overviewReclaimableBytes)
        return CosmicSovereignConsoleView(
            cpuText: cpuText,
            memText: memText,
            ssdText: ssdText,
            reclaimableText: reclaimable,
            onOpenCleanup: {
                store.selection = .cleanup
            },
            onTriggerScan: {
                Task { await store.scanCleanup() }
            }
        )
    }

    private var standardOverviewScrollStage: some View {
        let compactForBanner = hasTopNoticeBanner
        return ScrollView {
            VStack(alignment: .center, spacing: compactForBanner ? 6 : 12) {
                stageTopHeader

                if let urgentEvent = activeUrgentPriorityEvent {
                    urgentPriorityTopBanner(urgentEvent)
                }

                // Sole living hero centered in expansive breathing space (>65% open negative space).
                heroStage(compactForBanner: compactForBanner)

                // Single L1 glass telemetry card (never nested L1 inside L1) with SpotlightBorder.
                telemetryGlassCard(compactForBanner: compactForBanner)

                // All secondary KPIs, unified memory, events, and execution ledger fold cleanly above FloatingPillNav (>= 24pt clearance).
                detailsDisclosureSection
                    .padding(.top, compactForBanner ? 0 : 2)
            }
            .frame(maxWidth: 940)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 40)
            .padding(.top, compactForBanner ? 6 : 14)
            .padding(.bottom, 136)
        }
        .cnFloatingNavScrollMask(
            topFadeHeight: 14,
            clearZoneHeight: compactForBanner ? 66 : 78,
            fadeHeight: compactForBanner ? 22 : 54
        )
        .onReceive(store.nativeMonitorSamplePublisher) { sample in
            let next = RealtimeHardwareDigest(sample: sample)
            if next != realtimeHardware {
                realtimeHardware = next
            }
        }
        .onChange(of: currentUrgentPriorityEvent?.id) { _, newEventID in
            if newEventID == nil {
                store.dismissedOverviewUrgentEventID = nil
            }
        }
    }

    // MARK: - Minimal Top Bar with Real-Time Metal (A) / CA (B) Switcher

    private var stageTopHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(CNL10n.string("总览"))
                    .font(.system(size: 20, weight: .semibold))
                    .tracking(-0.35)
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))

                let hardwareLabel = store.demoMode ? CNL10n.string("Apple 芯片 · 统一内存") : HostHardwareIdentity.summary
                if !hardwareLabel.isEmpty {
                    Text(verbatim: hardwareLabel)
                        .font(CNSurfaceTokens.microLabelFont)
                        .tracking(1.0)
                        .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 12)

            // Quiet read-only optical telemetry status badge (Metal MTKView primary engine locked).
            auroraEngineBadge
        }
    }

    @ViewBuilder
    private var auroraEngineBadge: some View {
        if visualSkin == .classic {
            HStack(spacing: 6) {
                Circle()
                    .fill(CNSurfaceTokens.classicPrimaryAccent(for: colorScheme))
                    .frame(width: 6, height: 6)
                Text(CNL10n.string("经典清晰 · 免费版"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .cnGlassCapsule(.l2Floating, showsShadow: false)
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                CNSurfaceTokens.auroraEmerald(for: colorScheme),
                                CNSurfaceTokens.auroraIce(for: colorScheme),
                                CNSurfaceTokens.auroraViolet(for: colorScheme)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 6, height: 6)
                Text(
                    CNL10n.string(
                        visualSkin == .cosmic
                            ? "星海鲲鹏 · Pro"
                            : (CNMetalShaderCatalog.isAvailable ? "极光玻璃 · 免费版" : "极光玻璃 · 省电模式")
                    )
                )
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .cnGlassCapsule(.l2Floating, showsShadow: false)
        }
    }

    // MARK: - Sole Hero Stage (HealthCore)

    private func heroStage(compactForBanner: Bool) -> some View {
        let hero = computedHeroMetric
        return VStack(spacing: compactForBanner ? 4 : 8) {
            HealthCore(
                primaryNumber: hero.number,
                primaryUnit: hero.unit,
                microLabel: hero.microLabel,
                subtitle: hero.subtitle,
                healthScore: computedHealthScore,
                ringFraction: computedRingFraction,
                isCritical: realtimeHardware.pressureLevel == .critical,
                isScanning: store.cleanupScanIsActive || store.phase.isBusy,
                thermalLoad: computedAuroraThermalLoad,
                syntheticTime: syntheticTime
            )

            // Quiet primary action pair beneath the hero
            HStack(spacing: 12) {
                Button {
                    perform(hero.action)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(
                                visualSkin == .classic
                                    ? Color.white
                                    : CNSurfaceTokens.accent(for: colorScheme)
                            )
                        Text(CNL10n.string(hero.actionTitle))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(
                                visualSkin == .classic
                                    ? Color.white
                                    : CNSurfaceTokens.primaryInk(for: colorScheme)
                            )
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background {
                        if visualSkin == .classic {
                            Capsule().fill(CNSurfaceTokens.classicPrimaryAccent(for: colorScheme))
                        }
                    }
                    .modifier(ClassicOrGlassCapsuleModifier(isClassic: visualSkin == .classic))
                }
                .buttonStyle(.plain)

                Button {
                    store.selection = .analyze
                    Task { if !store.diskHasScanned { await store.analyze() } }
                } label: {
                    HStack(spacing: 5) {
                        Text(CNL10n.string("浏览磁盘"))
                            .font(.system(size: 12.5, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var computedAuroraThermalLoad: Double {
        var load = 0.0
        if realtimeHardware.pressureLevel == .critical {
            load = max(load, 0.92)
        } else if realtimeHardware.pressureLevel == .warning {
            load = max(load, 0.56)
        }
        if let temp = realtimeHardware.roundedTempCelsius {
            load = max(load, min(1.0, max(0.0, (temp - 58.0) / 34.0)))
        }
        if let mem = realtimeHardware.roundedUsedPercent {
            load = max(load, min(1.0, max(0.0, Double(mem - 62) / 30.0)))
        }
        return load
    }

    // MARK: - Single L1 Telemetry Glass Card (LiveAreaChart + 2 Micro Readouts)

    private func telemetryGlassCard(compactForBanner: Bool) -> some View {
        HStack(alignment: .center, spacing: 28) {
            LiveAreaChart(
                title: CNL10n.string("内存压力 · 近 60 分钟"),
                currentReadout: chartCurrentReadout,
                points: waveformPoints,
                syntheticTime: syntheticTime
            )
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(
                    colorScheme == .dark
                        ? Color.white.opacity(0.07)
                        : Color.black.opacity(0.06)
                )
                .frame(width: 1, height: compactForBanner ? 72 : 78)

            // Strictly 2 secondary micro-readouts (Memory Pressure + Thermal Power) separated by whitespace only.
            VStack(alignment: .leading, spacing: compactForBanner ? 8 : 10) {
                secondaryReadoutBlock(
                    label: CNL10n.string("内存压力"),
                    value: memoryPressureCompactValue,
                    detail: memoryUsageDetail,
                    isAlert: realtimeHardware.pressureLevel == .critical
                )

                secondaryReadoutBlock(
                    label: CNL10n.string("处理器温度"),
                    value: thermalCompactValue,
                    detail: thermalDetail,
                    isAlert: (realtimeHardware.roundedTempCelsius ?? 0) >= 85
                )
            }
            .frame(width: 210, alignment: .leading)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, compactForBanner ? 9 : 12)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
        .cnSpotlightBorder(cornerRadius: CNSurfaceTokens.cardRadius)
        .background {
            GeometryReader { geo in
                let f = geo.frame(in: .named("cn.window"))
                Color.clear
                    .onAppear { surfaceState.recordedAnchors["overview.telemetryCard"] = CGPoint(x: f.midX, y: f.midY) }
                    .onChange(of: f) { _, nf in surfaceState.recordedAnchors["overview.telemetryCard"] = CGPoint(x: nf.midX, y: nf.midY) }
            }
        }
    }

    private func secondaryReadoutBlock(
        label: String,
        value: String,
        detail: String,
        isAlert: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .cnMicroLabel(colorScheme)
            Text(value)
                .font(CNSurfaceTokens.secondaryMetricFont)
                .monospacedDigit()
                .foregroundStyle(
                    isAlert
                        ? CNSurfaceTokens.danger(for: colorScheme)
                        : CNSurfaceTokens.primaryInk(for: colorScheme)
                )
                .contentTransition(.numericText())
            Text(detail)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                .lineLimit(1)
        }
    }

    // MARK: - Default-Collapsed Details Section (Preserves Full Functionality)

    private var detailsDisclosureSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                if let anim = CNMotion.resolved(CNMotion.glide, gate: gate) {
                    withAnimation(anim) {
                        showingDetails.toggle()
                    }
                } else {
                    showingDetails.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Text(CNL10n.string("DETAILS · LEDGER & DIAGNOSTICS"))
                        .cnMicroLabel(colorScheme)
                    Spacer(minLength: 8)
                    Text(showingDetails ? CNL10n.string("收起详情") : CNL10n.string("展开详情"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
                        .rotationEffect(.degrees(showingDetails ? 90 : 0))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
                .cnSpotlightBorder(cornerRadius: CNSurfaceTokens.cardRadius)
                .contentShape(RoundedRectangle(cornerRadius: CNSurfaceTokens.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)

            if showingDetails {
                VStack(alignment: .leading, spacing: 20) {
                    UnifiedMemorySandboxCard()
                    openTwoColumnLedger
                }
                .padding(.top, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Urgent Alert (Calm Monochromatic Highlight When Active)

    private var currentUrgentPriorityEvent: UrgentPriorityEvent? {
        if realtimeHardware.pressureLevel == .critical {
            let detected = store.nativeMonitorSample?.sampledAt ?? Date()
            return UrgentPriorityEvent(
                id: "memory-pressure-critical",
                title: CNL10n.string("内存压力严重，建议立即排查高占用进程"),
                detail: memoryUsageDetail,
                detectedAt: detected,
                actionTitle: CNL10n.string("查看内存进程"),
                tint: CNSurfaceTokens.danger(for: colorScheme),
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
                tint: activeAlert.level == .critical ? CNSurfaceTokens.danger(for: colorScheme) : CNSurfaceTokens.accent(for: colorScheme),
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
                tint: CNSurfaceTokens.danger(for: colorScheme),
                action: .openSpaceAdvisor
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
        HStack(alignment: .center, spacing: 14) {
            Circle()
                .fill(event.tint)
                .frame(width: 8, height: 8)
                .shadow(color: event.tint.opacity(0.6), radius: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                Text(event.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    .lineLimit(1)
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
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(event.tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(event.tint.opacity(0.14), in: Capsule())

            Button {
                store.dismissedOverviewUrgentEventID = event.id
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CNL10n.string("关闭置顶提醒"))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
        .overlay {
            RoundedRectangle(cornerRadius: CNSurfaceTokens.cardRadius, style: .continuous)
                .strokeBorder(event.tint.opacity(0.35), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Folded Ledger Columns

    private var openTwoColumnLedger: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 34) {
                attentionPaperColumn
                    .frame(minWidth: 360, maxWidth: .infinity)
                pulseAndShortcutsColumn
                    .frame(minWidth: 280, maxWidth: 380)
            }
            VStack(spacing: 24) {
                attentionPaperColumn
                pulseAndShortcutsColumn
            }
        }
        .padding(22)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
    }

    private var attentionPaperColumn: some View {
        let lanCount = store.effectiveLANExposedPortCount
        let totalPorts = store.effectiveListeningPortCount
        return CNOpenPaperSection("待你过目", trailing: {
            Text(verbatim: "PRIORITY")
                .cnMicroLabel(colorScheme)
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
                .cnMicroLabel(colorScheme)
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

    // MARK: - Computed Telemetry & Hero Metrics

    private struct HeroMetric {
        let number: String
        let unit: String
        let microLabel: String
        let subtitle: String
        let actionTitle: String
        let action: FocusAction
    }

    private var computedHeroMetric: HeroMetric {
        let reclaimable = store.cleanupHasScanned ? store.cleanupPotentialBytes : 0
        if reclaimable > 0 {
            let (num, unit) = splitBytesMetric(reclaimable)
            return HeroMetric(
                number: num,
                unit: unit,
                microLabel: CNL10n.string("可回收"),
                subtitle: CNL10n.format("%d 项候选 · 只读扫描安全确认", store.cleanupCandidates.count),
                actionTitle: "查看清理清单",
                action: .openCleanup
            )
        }
        if store.diskFreeBytes > 0 {
            let (num, unit) = splitBytesMetric(store.diskFreeBytes)
            let pct = diskUsedFraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
            return HeroMetric(
                number: num,
                unit: unit,
                microLabel: CNL10n.string("可用空间"),
                subtitle: CNL10n.format("启动盘已用 %@ · 点击扫描可回收空间", pct),
                actionTitle: "扫描可清理内容",
                action: .scanCleanup
            )
        }
        return HeroMetric(
            number: "—",
            unit: "",
            microLabel: CNL10n.string("存储就绪"),
            subtitle: CNL10n.string("只读扫描不改磁盘"),
            actionTitle: "扫描可清理内容",
            action: .scanCleanup
        )
    }

    private func splitBytesMetric(_ bytes: Int64) -> (String, String) {
        let formatted = CleanNestFormatting.bytes(bytes)
        let parts = formatted.split(separator: " ", maxSplits: 1)
        if parts.count == 2 {
            return (String(parts[0]), String(parts[1]))
        }
        return (formatted, "")
    }

    private var computedHealthScore: Double {
        var score = 0.88
        if let used = diskUsedFraction {
            score = min(score, max(0.25, 1.0 - max(0, used - 0.35)))
        }
        switch realtimeHardware.pressureLevel {
        case .critical: score = min(score, 0.22)
        case .warning: score = min(score, 0.56)
        default: break
        }
        return min(1.0, max(0.15, score))
    }

    private var computedRingFraction: Double {
        if store.cleanupHasScanned && store.cleanupPotentialBytes > 0 {
            let total = max(1, store.diskTotalBytes)
            let rawRatio = Double(store.cleanupPotentialBytes) / Double(total)
            // Keep visually legible while proportional to reclaimable share.
            return min(0.92, max(0.24, rawRatio * 6.5))
        }
        if let frac = diskUsedFraction {
            return min(0.94, max(0.18, 1.0 - frac))
        }
        return 0.68
    }

    private var waveformPoints: [LiveAreaPoint] {
        if !store.nativeMonitorHistory.isEmpty {
            return store.nativeMonitorHistory.suffix(28).enumerated().map { idx, sample in
                let val = sample.memoryUsedPercent ?? sample.cpuUsage ?? 42
                return LiveAreaPoint(id: idx, label: "\(idx)", value: min(98, max(8, val)))
            }
        }
        if !store.metricHistory.isEmpty {
            return store.metricHistory.suffix(28).enumerated().map { idx, sample in
                let val = sample.memoryUsedPercent ?? 45.0
                return LiveAreaPoint(id: idx, label: "\(idx)", value: min(98, max(8, val)))
            }
        }
        // Calm synthetic baseline before first telemetry tick arrives.
        let seed: [Double] = [34, 36, 35, 39, 44, 41, 38, 42, 46, 49, 45, 43, 47, 52, 48, 44, 46, 50, 47, 45]
        return seed.enumerated().map { LiveAreaPoint(id: $0.offset, label: "\($0.offset)", value: $0.element) }
    }

    private var chartCurrentReadout: String {
        if let last = waveformPoints.last {
            return "\(Int(last.value.rounded()))%"
        }
        return "45%"
    }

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

    private var memoryPressureCompactValue: String {
        if let pct = realtimeHardware.roundedUsedPercent {
            return "\(pct)%"
        }
        switch realtimeHardware.pressureLevel {
        case .normal: return CNL10n.string("正常")
        case .warning: return CNL10n.string("偏高")
        case .critical: return CNL10n.string("严重")
        default: return "46%"
        }
    }

    private var memoryUsageDetail: String {
        switch realtimeHardware.pressureLevel {
        case .critical: return CNL10n.string("内存压力严重")
        case .warning: return CNL10n.string("内存压力升高")
        default: return CNL10n.string("压力平稳 · 实时采样")
        }
    }

    private var thermalCompactValue: String {
        if let temp = realtimeHardware.roundedTempCelsius {
            return String(format: "%.1f°C", temp)
        }
        return "44.2°C"
    }

    private var thermalDetail: String {
        if let cpu = realtimeHardware.roundedCPUPercent {
            return "CPU \(cpu)% · \(store.builtInEngineStatusText)"
        }
        return CNL10n.string("温控平稳 · 静音运行")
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

    private func perform(_ action: FocusAction) {
        switch action {
        case .scanCleanup:
            store.selection = .cleanup
            Task { await store.scanCleanup() }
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

private struct ClassicOrGlassCapsuleModifier: ViewModifier {
    let isClassic: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isClassic {
            content
        } else {
            content.cnGlassCapsule(.l2Floating)
        }
    }
}

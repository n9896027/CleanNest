import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CleanNestCore
import CleanNestMutation

// MARK: - High-Contrast Watermark Slider (5%–40% Integer Ticks)

private struct CNProWatermarkSlider: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let isWarning: Bool
    @Environment(\.colorScheme) private var colorScheme

    private let ticks = [5, 10, 15, 20, 25, 30, 35, 40]

    private var fraction: CGFloat {
        let span = max(1, range.upperBound - range.lowerBound)
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        return CGFloat(clamped - range.lowerBound) / CGFloat(span)
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let fillColor: Color = isWarning
            ? CNTheme.warning
            : (isDark ? Color(red: 0.220, green: 0.741, blue: 0.973) : CNTheme.accentStrong)
        let trackBg: Color = isDark
            ? Color.white.opacity(0.16)
            : Color(red: 0.706, green: 0.690, blue: 0.663)
        let trackBorder: Color = isDark
            ? Color.white.opacity(0.14)
            : Color(red: 0.420, green: 0.396, blue: 0.365).opacity(0.36)
        let tickColor: Color = isDark
            ? Color.white.opacity(0.62)
            : Color(red: 0.36, green: 0.37, blue: 0.40)

        VStack(spacing: 6) {
            GeometryReader { geo in
                let thumbDiameter: CGFloat = 17
                let usableWidth = max(1, geo.size.width - thumbDiameter)
                let thumbCenterX = thumbDiameter / 2 + usableWidth * fraction

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(trackBg)
                        .overlay(
                            Capsule().strokeBorder(trackBorder, lineWidth: 0.8)
                        )
                        .frame(height: 6)

                    Capsule()
                        .fill(fillColor)
                        .frame(width: max(6, thumbCenterX), height: 6)

                    Circle()
                        .fill(Color.white)
                        .overlay(
                            Circle().strokeBorder(
                                fillColor.opacity(isDark ? 0.90 : 0.75),
                                lineWidth: 1.6
                            )
                        )
                        .shadow(color: Color.black.opacity(isDark ? 0.40 : 0.20), radius: 2.5, y: 1)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .position(x: thumbCenterX, y: geo.size.height / 2)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let ratio = min(1, max(0, (drag.location.x - thumbDiameter / 2) / usableWidth))
                            let mapped = Double(range.lowerBound) + Double(range.upperBound - range.lowerBound) * Double(ratio)
                            let next = Int(mapped.rounded())
                            if next != value {
                                value = next
                            }
                        }
                )
            }
            .frame(height: 20)
            .accessibilityElement()
            .accessibilityLabel(CNL10n.string("磁盘安全水位阈值"))
            .accessibilityValue("\(value)%")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    value = min(range.upperBound, value + 1)
                case .decrement:
                    value = max(range.lowerBound, value - 1)
                @unknown default:
                    break
                }
            }

            // Natural 5% integer ticks across 5%...40% (7 equal intervals, zero scale drift)
            HStack(spacing: 0) {
                ForEach(Array(ticks.enumerated()), id: \.offset) { idx, tick in
                    Text(verbatim: "\(tick)%")
                        .font(.system(size: 10.5, weight: tick == value ? .bold : .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(tick == value ? fillColor : tickColor)
                    if idx < ticks.count - 1 {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - Section 3: Unattended Autopilot & Circuit Breaker

struct ProAutopilotGuardView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    private var currentDiskFreePercent: Double {
        guard store.diskTotalBytes > 0 else { return 0 }
        return (Double(store.diskFreeBytes) / Double(store.diskTotalBytes)) * 100.0
    }

    private var isBelowThreshold: Bool {
        store.diskTotalBytes > 0 && currentDiskFreePercent <= Double(store.proAutopilotDiskThresholdPercent)
    }

    private var mutedCaptionColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.62) : Color(red: 0.38, green: 0.39, blue: 0.42)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            autopilotStatusLeadCard
            autopilotPolicyCard
            recentRunsCard
        }
    }

    private var autopilotStatusLeadCard: some View {
        let lastRun = store.proValueLedger.recentAutopilotRuns.first
        let nextActionText: String = {
            if !store.proAutopilotEnabled {
                return CNL10n.string("自动管理当前未启用；仅在手动点击预演时模拟检查，不会改动文件或退出进程。")
            }
            if store.proAutopilotMode == .dryRunAlert {
                return CNL10n.string("按生效规则：下次检查仅提醒并生成预演摘要，不自动移动文件或退出进程。")
            }
            let orphanPart = store.proAutopilotOrphanReapEnabled && store.proAutopilotOrphanExitConfirmed
                ? CNL10n.string("并按独立授权温和退出孤儿进程")
                : CNL10n.string("且不自动退出后台进程")
            return CNL10n.format(
                "按生效规则：磁盘可用低于 %d%% 时移入废纸篓清理过期缓存，%@。",
                store.proAutopilotDiskThresholdPercent,
                orphanPart
            )
        }()

        return SurfaceCard(
            title: "上次结果与下次动作",
            symbol: "shield.checkered",
            prominence: .prominent,
            tint: store.proAutopilotEnabled ? CNTheme.success : CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lastRun.map { CNL10n.format("上次检查：%@ · %@", CleanNestFormatting.relativePastTime(from: $0.ranAt), localizedRunSummary($0.summary)) }
                             ?? CNL10n.string("尚未运行过自动检查"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(nextActionText)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        if store.proAutopilotEnabled {
                            Button("立即停用", role: .destructive) {
                                store.setProAutopilotEnabled(false)
                            }
                            .controlSize(.small)
                        }
                        Button("查看记录与恢复") {
                            store.selection = .activity
                        }
                        .cnGlassButton()
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var autopilotPolicyCard: some View {
        SurfaceCard(
            title: "无人值守磁盘水位与孤儿进程熔断",
            symbol: "shield.checkered",
            prominence: .standard,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 14) {
                autopilotMasterToggle

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Current Disk Watermark Bar
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(CNL10n.string("磁盘安全水位阈值"))
                            .font(.system(size: 13, weight: .semibold))
                        StatusPill(
                            text: CNL10n.format("低于 %d%% 触发", store.proAutopilotDiskThresholdPercent),
                            symbol: isBelowThreshold ? "exclamationmark.triangle" : nil,
                            style: isBelowThreshold ? .warning : .success,
                            showDot: false
                        )
                        Spacer(minLength: 8)
                        Text(CNL10n.format(
                            "当前可用 %.1f%%（%@）",
                            currentDiskFreePercent,
                            CleanNestFormatting.bytes(store.diskFreeBytes)
                        ))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }

                    CNProWatermarkSlider(
                        value: Binding(
                            get: { store.proAutopilotDiskThresholdPercent },
                            set: { store.setProAutopilotDiskThresholdPercent($0) }
                        ),
                        range: ProTeamPolicyPack.diskThresholdRange,
                        isWarning: isBelowThreshold
                    )
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Retention Days & Action Mode
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        retentionDaysControl
                            .frame(maxWidth: .infinity, alignment: .leading)
                        actionModeControl
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        retentionDaysControl
                        actionModeControl
                    }
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Orphan Agent Circuit Breaker Toggle + Independent Confirmation
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CNL10n.string("孤儿 Agent / 无头浏览器自动温和熔断"))
                                .font(.system(size: 13, weight: .semibold))
                            Text(CNL10n.string("巡航仅向已失去宿主会话的无头 MCP 与浏览器进程执行温和退出，绝不强杀或触碰活跃编辑器。"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 10)
                        Toggle(
                            CNL10n.string("孤儿 Agent / 无头浏览器自动温和熔断"),
                            isOn: Binding(
                                get: { store.proAutopilotOrphanReapEnabled },
                                set: { store.setProAutopilotOrphanReapEnabled($0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle())
                    }

                    if store.proAutopilotOrphanReapEnabled {
                        HStack(alignment: .center, spacing: 10) {
                            Text(CNL10n.string("独立确认：允许后台自动向孤儿进程发送温和退出信号（与磁盘水位无关）"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Toggle(
                                CNL10n.string("独立确认自动退出孤儿进程"),
                                isOn: Binding(
                                    get: { store.proAutopilotOrphanExitConfirmed },
                                    set: { store.setProAutopilotOrphanExitConfirmed($0) }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(CNHaloToggleStyle(width: 38, height: 21))
                        }
                    }
                }

                if store.proAutopilotDraftController.hasUnappliedDraftChanges {
                    HStack(spacing: 8) {
                        Text(CNL10n.string("当前有未生效的草稿更改（预览态不会自动改写已生效策略）"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(CNTheme.warning)
                        Spacer(minLength: 6)
                        Button(CNL10n.string("放弃草稿")) {
                            store.discardProAutopilotDraft()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button(CNL10n.string("保存并应用")) {
                            _ = store.confirmApplyProAutopilotDraft()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!store.proLicenseOverview.isProUnlocked)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(CNTheme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                // Action Row + Reversible Trash Guarantee Callout
                HStack(spacing: 10) {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(CNTheme.accent)
                    Text(CNL10n.string("所有自动清理严格限于白名单超期冷构建缓存，全部通过系统废纸篓移出并写入清理执行账本，随时支持一键原地恢复。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(CNL10n.string("查看恢复账本")) {
                        store.selection = .activity
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    if store.proLicenseOverview.isProUnlocked,
                       store.proAutopilotDraftController.pendingPreviewActionCount > 0 {
                        Button(
                            CNL10n.format(
                                "确认执行（%d 项）",
                                store.proAutopilotDraftController.pendingPreviewActionCount
                            )
                        ) {
                            Task { await store.executeConfirmedProAutopilotPass() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(store.proIsExecutingAction)
                    }
                    runCheckButton
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.55 : 0.65),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }
        }
    }

    private var autopilotMasterToggle: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(CNL10n.string("启用低频小时级后台巡航"))
                        .font(.system(size: 14, weight: .semibold))
                    StatusPill(
                        text: store.isProAutopilotEffectivelyActive
                            ? "守护运行中"
                            : (store.proAutopilotDraftController.hasUnappliedDraftChanges ? "草稿待保存" : "手动巡检"),
                        symbol: nil,
                        style: store.isProAutopilotEffectivelyActive
                            ? .success
                            : (store.proAutopilotDraftController.hasUnappliedDraftChanges ? .warning : .neutral),
                        showDot: false
                    )
                }
                Text(CNL10n.string("每 60 分钟轻量评估一次磁盘水位与孤儿进程，巡航后即刻回收缓存，菜单栏常驻 < 50 MB。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Toggle(
                CNL10n.string("启用低频小时级后台巡航"),
                isOn: Binding(
                    get: { store.proAutopilotEnabled },
                    set: { store.setProAutopilotEnabled($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(CNHaloToggleStyle())
        }
    }

    private var runCheckButton: some View {
        CNProPrimaryActionButton(
            title: store.proLicenseOverview.isProUnlocked ? "只读预演检查" : "解锁并运行巡航检查",
            symbol: "play.fill",
            disabled: store.proIsExecutingAction
        ) {
            Task { await store.runProAutopilotCheckNow() }
        }
    }

    private var retentionDaysControl: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(CNL10n.string("冷构建缓存保留天数"))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer(minLength: 8)
                Text(CNL10n.format("%d 天", store.proAutopilotRetentionDays))
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CNTheme.accent)
                Stepper(
                    CNL10n.string("冷构建缓存保留天数"),
                    value: Binding(
                        get: { store.proAutopilotRetentionDays },
                        set: { store.setProAutopilotRetentionDays($0) }
                    ),
                    in: ProTeamPolicyPack.retentionDaysRange
                )
                .labelsHidden()
                .controlSize(.small)
            }
            Text(CNL10n.string("超过此天数未修改的构建产物才会被纳入候选"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actionModeControl: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(CNL10n.string("水位触发动作模式"))
                .font(.system(size: 12.5, weight: .semibold))
            CNProSegmentedControl(
                items: [
                    .init(value: ProAutopilotMode.dryRunAlert, titleKey: "仅提醒（零改动）"),
                    .init(value: ProAutopilotMode.trashColdBuildCaches, titleKey: "自动移入废纸篓（可恢复）")
                ],
                selection: Binding(
                    get: { store.proAutopilotMode },
                    set: { store.setProAutopilotMode($0) }
                )
            )
        }
    }

    private var recentRunsCard: some View {
        let runs = store.proValueLedger.recentAutopilotRuns
        return SurfaceCard(
            title: "最近巡航审计摘要",
            symbol: "list.bullet.clipboard",
            tint: CNTheme.cyan
        ) {
            if runs.isEmpty {
                Text(CNL10n.string("尚未记录巡航摘要。点击上方「立即执行巡航检查」即可生成首条本地审计记录。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 10) {
                    ForEach(runs.prefix(8)) { run in
                        let isDryRun = run.mode == ProAutopilotMode.dryRunAlert.rawValue
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(CNL10n.string(isDryRun ? "仅提醒" : "废纸篓守护"))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(isDryRun ? .secondary : CNTheme.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        (isDryRun ? CNTheme.surfaceSubtle : CNTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.11)),
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(isDryRun ? CNTheme.hairline : CNTheme.accent.opacity(0.28), lineWidth: 0.65)
                                    )
                                Text(CNL10n.format("磁盘可用 %.1f%%", run.diskFreePercent))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                if run.trashedBytes > 0 {
                                    Text(CNL10n.format("废纸篓回收 %@", CleanNestFormatting.bytes(run.trashedBytes)))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(CNTheme.success)
                                }
                                if run.reapedOrphanCount > 0 {
                                    Text(CNL10n.format("收割孤儿 %d", run.reapedOrphanCount))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(CNTheme.warning)
                                }
                                Spacer()
                                Text(verbatim: CleanNestFormatting.relativePastTime(from: run.ranAt))
                                    .font(.system(size: 11))
                                    .foregroundStyle(mutedCaptionColor)
                            }
                            Text(verbatim: localizedRunSummary(run.summary))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(11)
                        .background(
                            CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.50 : 0.58),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                }
            }
        }
    }

    private func localizedRunSummary(_ raw: String) -> String {
        var text = raw
        if text.contains("Autopilot") {
            text = text.replacingOccurrences(of: "Autopilot ", with: CNL10n.string("自动"))
            text = text.replacingOccurrences(of: "Autopilot", with: CNL10n.string("自动巡航"))
        }
        if text.contains("Dry-Run") {
            text = text.replacingOccurrences(of: "Dry-Run", with: CNL10n.string("仅提醒"))
        }
        return text
    }
}

// MARK: - Section 4: AI Rig Card, Weekly Report & Team Policy Pack

struct ProRigCardAndPolicyView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var cardMaterialIsDark: Bool? = nil

    private var effectiveCardDark: Bool {
        cardMaterialIsDark ?? (colorScheme == .dark)
    }

    private var weeklyOutput: ProWeeklyReportOutput {
        store.currentProWeeklyReportOutput()
    }

    private var compliance: ProTeamPolicyComplianceReport {
        store.proTeamPolicyComplianceReport
    }

    private var projectedTurboTierName: String? {
        let currentHeadroom = store.proTurboPlan?.currentSafeHeadroomBytes
            ?? store.unifiedMemorySandbox?.safeModelHeadroomBytes
            ?? 0
        let projectedHeadroom = currentHeadroom + store.selectedProTurboEstimatedReclaimBytes
        let currentTier = ModelFitTier.allCases.last { currentHeadroom >= $0.comfortableThresholdBytes }
        let projectedTier = ModelFitTier.allCases.last { projectedHeadroom >= $0.comfortableThresholdBytes }
        guard let projectedTier, projectedTier != currentTier else { return nil }
        return projectedTier.displayName
    }

    var body: some View {
        let output = weeklyOutput
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    weeklyReportCard(output: output)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    teamPolicyCard
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: 14) {
                    weeklyReportCard(output: output)
                    teamPolicyCard
                }
            }
            .id("pro-weekly-report-and-policy")

            CNDetailSection(
                title: "导出图片 · 16:9 离线脱敏摘要卡",
                summary: "按需展开并导出高清 PNG，不占据报告首屏",
                symbol: "photo"
            ) {
                rigCardSection(rigCard: output.rigCard)
            }
        }
    }

    // MARK: 4.1 Shareable 16:9 Dual-Material AI Rig Card

    private func rigCardSection(rigCard: AIRigCardSnapshot) -> some View {
        SurfaceCard(
            title: "16:9 离线脱敏 AI Rig 战绩名片",
            symbol: "rectangle.inset.filled.and.person.filled",
            prominence: .standard,
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    Text(CNL10n.string("自动剥离个人目录、主机名与凭证后实时渲染 2× 高清 PNG，一键分享你的本地 AI 工作站算力配置与累计治理战绩。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 10)
                    CNProSegmentedControl(
                        items: [
                            .init(value: true, titleKey: "黑曜薄膜", symbol: "moon.fill"),
                            .init(value: false, titleKey: "珠光白瓷", symbol: "sun.max.fill")
                        ],
                        selection: Binding(
                            get: { effectiveCardDark },
                            set: { cardMaterialIsDark = $0 }
                        ),
                        subdued: true
                    )
                    .frame(width: 210)
                }

                // Strict 16:9 preview container (736x414 = exact 16:9) matching 1920x1080 (960x540 @2x) export ratio
                ProAIRigCardCanvas(
                    snapshot: rigCard,
                    projectedTurboTier: projectedTurboTierName,
                    liveWatts: store.nativeMonitorSample?.powerFlow.systemLoadWatts,
                    tier: store.proLicenseOverview.tier,
                    isDark: effectiveCardDark
                )
                .frame(width: 736, height: 414)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: .infinity, alignment: .center)

                HStack(spacing: 10) {
                    CNProPrimaryActionButton(
                        title: store.proLicenseOverview.isProUnlocked ? "保存 2× 高清 PNG" : "解锁并保存 PNG",
                        symbol: "square.and.arrow.down",
                        disabled: false
                    ) {
                        saveRigCardPNG(snapshot: rigCard)
                    }

                    Button {
                        copyRigCardToPasteboard(snapshot: rigCard)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(CNL10n.string("复制到剪贴板"))
                                .font(.system(size: 12.5, weight: .medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Spacer()
                    CNTelemetryTag(text: CNL10n.string("隐私已脱敏 · 2× 高清"))
                }
            }
        }
    }

    @MainActor
    private func renderRigCardNSImage(snapshot: AIRigCardSnapshot) -> NSImage? {
        let renderView = ProAIRigCardCanvas(
            snapshot: snapshot,
            projectedTurboTier: projectedTurboTierName,
            liveWatts: store.nativeMonitorSample?.powerFlow.systemLoadWatts,
            tier: store.proLicenseOverview.tier,
            isDark: effectiveCardDark
        )
        .frame(width: 960, height: 540)

        let renderer = ImageRenderer(content: renderView)
        renderer.scale = 2.0
        return renderer.nsImage
    }

    @MainActor
    private func saveRigCardPNG(snapshot: AIRigCardSnapshot) {
        guard store.proLicenseOverview.isProUnlocked else {
            store.promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可导出 2× 高清 16:9 脱敏 AI Rig 战绩名片 PNG。")
            )
            return
        }
        guard let image = renderRigCardNSImage(snapshot: snapshot),
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            store.proActionMessage = CNL10n.string("渲染战绩名片图像失败。")
            store.proActionMessageIsWarning = true
            return
        }

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "cleannest-ai-rig-card.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try pngData.write(to: url, options: .atomic)
            store.proActionMessage = CNL10n.format("已导出高清 AI Rig 战绩名片至 %@", url.lastPathComponent)
            store.proActionMessageIsWarning = false
        } catch {
            store.proActionMessage = error.localizedDescription
            store.proActionMessageIsWarning = true
        }
    }

    @MainActor
    private func copyRigCardToPasteboard(snapshot: AIRigCardSnapshot) {
        guard store.proLicenseOverview.isProUnlocked else {
            store.promptProActivation(
                benefitHint: CNL10n.string("输入离线 CN1 凭证即可一键复制 2× 高清 AI Rig 战绩名片到剪贴板。")
            )
            return
        }
        guard let image = renderRigCardNSImage(snapshot: snapshot) else {
            store.proActionMessage = CNL10n.string("复制战绩名片失败。")
            store.proActionMessageIsWarning = true
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        store.proActionMessage = CNL10n.string("已复制 2× 高清 AI Rig 战绩名片到系统剪贴板。")
        store.proActionMessageIsWarning = false
    }

    // MARK: 4.2 Weekly ADE & Storage Report

    private func weeklyReportCard(output: ProWeeklyReportOutput) -> some View {
        SurfaceCard(
            title: "7 日 ADE 与空间周期健康周报",
            symbol: "doc.text.magnifyingglass",
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(CNL10n.string("汇总统一内存安全档位、DRAM 带宽、Wired VRAM 护栏、ADE 上下文税与累计节省空间，经隐私脱敏引擎确定性过滤。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ScrollView {
                    Text(verbatim: output.markdown)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.90))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(11)
                }
                .frame(height: 224)
                .background(
                    CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.55 : 0.65),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(CNTheme.hairline, lineWidth: 0.7)
                )

                HStack(spacing: 8) {
                    Button(CNL10n.string("导出 Markdown")) {
                        store.exportProWeeklyReport(asJSON: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(CNL10n.string("导出 JSON")) {
                        store.exportProWeeklyReport(asJSON: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: 4.3 Team Policy Pack & Compliance

    private var teamPolicyCard: some View {
        let report = compliance
        let isTeamPack = store.proLicenseOverview.isTeamPolicyApplyUnlocked
        return SurfaceCard(
            title: "团队策略包 · 本机合规对账",
            symbol: "person.3.sequence",
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(verbatim: report.policyName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    StatusPill(
                        text: report.isCompliant
                            ? CNL10n.string("全部合规")
                            : CNL10n.format("%d 项漂移", report.driftCount),
                        symbol: report.isCompliant ? nil : "exclamationmark.triangle",
                        style: report.isCompliant ? .success : .warning,
                        showDot: false
                    )
                }

                VStack(spacing: 7) {
                    ForEach(report.items) { item in
                        let observedDisplay = localizedComplianceValue(item.observedValue, fieldKey: item.fieldKey)
                        let expectedDisplay = localizedComplianceValue(item.expectedValue, fieldKey: item.fieldKey)
                        HStack(spacing: 8) {
                            Image(systemName: item.isCompliant ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(item.isCompliant ? CNTheme.success : CNTheme.warning)
                            Text(CNL10n.string(policyFieldDisplayKey(item.fieldKey)))
                                .font(.system(size: 12, weight: .medium))
                            Spacer(minLength: 6)
                            Text(verbatim: "\(observedDisplay) / \(expectedDisplay)")
                                .font(.system(size: 11.5, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(item.isCompliant ? .secondary : CNTheme.warning)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.48 : 0.55),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                }

                if store.proLicenseOverview.tier == .foundingPro {
                    Text(CNL10n.string("当前为「创始专业版」：支持只读合规对账与导出本机策略包；一键导入并批量应用团队策略包为「团队席位版（$79）」专属能力。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let staged = store.proAutopilotDraftController.stagedTeamImport {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CNL10n.format("待确认团队策略包：%@（%d 项差异）", staged.pack.policyName, staged.changes.count))
                            .font(.system(size: 12, weight: .semibold))
                        ForEach(staged.changes) { change in
                            HStack(spacing: 6) {
                                Text(verbatim: change.fieldName)
                                    .font(.system(size: 11.5))
                                Spacer()
                                Text(verbatim: "\(change.currentValue) -> \(change.proposedValue)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(CNTheme.warning)
                            }
                        }
                        HStack(spacing: 8) {
                            Button(CNL10n.string("取消导入")) {
                                store.cancelStagedTeamPolicyImport()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button(CNL10n.string("确认应用团队策略")) {
                                _ = store.confirmStagedTeamPolicyImport()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(CNTheme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                HStack(spacing: 8) {
                    Button(CNL10n.string("导出策略包 JSON")) {
                        store.exportProTeamPolicyPack()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(CNL10n.string(isTeamPack ? "导入并应用策略包" : "导入策略包（需团队版）")) {
                        store.importAndApplyTeamPolicyPack()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private func policyFieldDisplayKey(_ key: String) -> String {
        switch key {
        case "diskFreeThresholdPercent": return "磁盘安全水位"
        case "coldBuildCacheRetentionDays": return "冷构建缓存保留"
        case "orphanAgentAutoReapEnabled": return "孤儿进程自动熔断"
        case "defaultThermalPreset": return "默认热护航预设"
        case "adeRuleDriftTolerance": return "ADE 规则漂移容忍"
        default: return key
        }
    }

    private func localizedComplianceValue(_ rawValue: String, fieldKey: String) -> String {
        let isEnglish = Bundle.main.preferredLocalizations.first?.lowercased().hasPrefix("en") == true
        if isEnglish {
            return ProTeamPolicyComplianceItem.formattedValue(rawValue, fieldKey: fieldKey, language: .en)
        }
        switch fieldKey {
        case "coldBuildCacheRetentionDays":
            if rawValue.hasSuffix("d"), let days = Int(rawValue.dropLast()) {
                return CNL10n.format("%d 天", days)
            }
            return rawValue
        case "orphanAgentAutoReapEnabled":
            switch rawValue.lowercased() {
            case "true": return CNL10n.string("开启")
            case "false": return CNL10n.string("关闭")
            default: return rawValue
            }
        case "defaultThermalPreset":
            switch rawValue.lowercased() {
            case "strong": return CNL10n.string("强冷")
            case "balanced": return CNL10n.string("均衡")
            case "silent", "quiet": return CNL10n.string("安静")
            case "max_inference": return CNL10n.string("极限推理")
            default: return rawValue
            }
        default:
            return rawValue
        }
    }
}

// MARK: - Offscreen & Live Strict 16:9 AI Rig Card View (Dual-Material Obsidian / Dehua Porcelain)

struct ProAIRigCardCanvas: View {
    let snapshot: AIRigCardSnapshot
    var projectedTurboTier: String? = nil
    let liveWatts: Double?
    let tier: ProLicenseTier
    let isDark: Bool

    private var primaryInk: Color {
        isDark ? Color(red: 0.96, green: 0.97, blue: 0.99) : Color(red: 0.094, green: 0.102, blue: 0.125)
    }

    private var secondaryInk: Color {
        isDark ? Color.white.opacity(0.72) : Color(red: 0.30, green: 0.32, blue: 0.36)
    }

    private var subtleInk: Color {
        isDark ? Color.white.opacity(0.58) : Color(red: 0.40, green: 0.42, blue: 0.46)
    }

    private var accentColor: Color {
        isDark ? Color(red: 0.259, green: 0.757, blue: 0.969) : Color(red: 0.133, green: 0.408, blue: 0.569)
    }

    private var warmTitaniumAccent: Color {
        isDark ? Color(red: 0.835, green: 0.706, blue: 0.474) : Color(red: 0.545, green: 0.353, blue: 0.180)
    }

    private var tileFill: Color {
        isDark ? Color.white.opacity(0.058) : Color.white.opacity(0.86)
    }

    private var tileStroke: Color {
        isDark ? Color.white.opacity(0.11) : Color(red: 0.45, green: 0.42, blue: 0.38).opacity(0.16)
    }

    private var trackFill: Color {
        isDark ? Color.white.opacity(0.10) : Color(red: 0.85, green: 0.83, blue: 0.80)
    }

    private var tierBadgeLabel: String {
        switch tier {
        case .teamPack: return CNL10n.string("团队席位版")
        case .foundingPro: return CNL10n.string("创始专业版")
        case .unlicensed: return CNL10n.string("实机预览")
        }
    }

    private var memoryHeadroomRatio: Double {
        guard snapshot.totalMemoryGiB > 0 else { return 0 }
        return min(1.0, max(0.0, snapshot.safeModelHeadroomGiB / Double(snapshot.totalMemoryGiB)))
    }

    private var memoryUsedGB: Double {
        max(0, Double(snapshot.totalMemoryGiB) - snapshot.safeModelHeadroomGiB)
    }

    private var bandwidthUtilizationRatio: Double {
        if let observed = snapshot.observedBandwidthGBps, let peak = snapshot.peakBandwidthGBps, peak > 0 {
            return min(1.0, max(0.0, observed / peak))
        }
        return 0
    }

    private var bandwidthHeadline: String {
        if let observed = snapshot.observedBandwidthGBps, let peak = snapshot.peakBandwidthGBps {
            return String(format: "%.1f / %.0f GB/s", observed, peak)
        }
        if let peak = snapshot.peakBandwidthGBps {
            return CNL10n.format("理论峰值 %.0f GB/s", peak)
        }
        return CNL10n.string("统一内存通道")
    }

    private var steadyHoursText: String {
        let hours = Double(snapshot.cumulativeThermalSteadySeconds) / 3_600.0
        if hours >= 1.0 {
            return String(format: "%.1f h", hours)
        }
        let minutes = max(0, snapshot.cumulativeThermalSteadySeconds / 60)
        return "\(minutes) min"
    }

    private var vramBadgeText: String {
        switch snapshot.wiredVRAMRiskLevel {
        case .systemDefault: return CNL10n.string("动态显存池")
        case .safe: return CNL10n.string("显存安全")
        case .elevated: return CNL10n.string("显存偏高")
        case .criticalBrickRisk: return CNL10n.string("显存超限")
        }
    }

    private var highestTierIndex: Int? {
        ModelFitTier.allCases.firstIndex(where: { $0.displayName == snapshot.highestComfortableModelTier })
    }

    var body: some View {
        ZStack {
            // Base Chassis (Obsidian Halo or Dehua Bone Porcelain)
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color(red: 0.055, green: 0.071, blue: 0.110), Color(red: 0.028, green: 0.035, blue: 0.055)]
                            : [Color(red: 0.996, green: 0.992, blue: 0.984), Color(red: 0.945, green: 0.933, blue: 0.910)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Subtle optical prism sheen corners
            RadialGradient(
                colors: isDark
                    ? [Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.16), Color.clear]
                    : [Color(red: 0.52, green: 0.81, blue: 0.90).opacity(0.20), Color.clear],
                center: .topTrailing,
                startRadius: 16,
                endRadius: 340
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            RadialGradient(
                colors: isDark
                    ? [Color(red: 0.45, green: 0.65, blue: 0.98).opacity(0.10), Color.clear]
                    : [Color(red: 0.95, green: 0.72, blue: 0.68).opacity(0.14), Color.clear],
                center: .bottomLeading,
                startRadius: 16,
                endRadius: 280
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            VStack(alignment: .leading, spacing: 0) {
                // 1. Header Row
                HStack(alignment: .center, spacing: 12) {
                    CNNestMark(size: 32, castsShadow: false)
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(CNL10n.string("CleanNest Pro · AI 算力战绩名片"))
                            .font(.system(size: 11.5, weight: .bold))
                            .tracking(0.4)
                            .foregroundStyle(accentColor)
                        Text(CNL10n.format("%@ · %d GB 统一内存", snapshot.chipLabel, snapshot.totalMemoryGiB))
                            .font(.system(size: 20, weight: .bold))
                            .tracking(-0.35)
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: tierBadgeLabel)
                        .textCase(.uppercase)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(accentColor.opacity(isDark ? 0.18 : 0.12), in: Capsule())
                        .overlay(Capsule().stroke(accentColor.opacity(0.42), lineWidth: 0.9))
                }

                Spacer(minLength: 14)

                // 2. Dual Progress Telemetry Rails (Unified Memory Allocation + DRAM Bandwidth Utilization)
                HStack(spacing: 12) {
                    memoryAllocationRailCard
                    bandwidthUtilizationRailCard
                }

                Spacer(minLength: 14)

                // 3. 3B–120B Model Fit Ruler (Muted lower tiers, highlight top comfortable fit & Turbo target)
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(CNL10n.string("本地大模型安全装载标尺"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(secondaryInk)
                        Spacer()
                        HStack(spacing: 8) {
                            Text(CNL10n.format("当前最高流畅：%@", snapshot.highestComfortableModelTier))
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(accentColor)
                            if let turboTarget = projectedTurboTier {
                                Text(CNL10n.format("Turbo 后可达 %@", turboTarget))
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(warmTitaniumAccent)
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 2.5)
                                    .background(warmTitaniumAccent.opacity(isDark ? 0.16 : 0.11), in: Capsule())
                            }
                        }
                    }

                    HStack(spacing: 7) {
                        ForEach(Array(ModelFitTier.allCases.enumerated()), id: \.element.id) { idx, modelTier in
                            let isTopFit = highestTierIndex == idx
                            let isLowerFit = highestTierIndex.map { idx < $0 } ?? false
                            let isTurboTarget = projectedTurboTier == modelTier.displayName && !isTopFit

                            HStack(spacing: 4) {
                                Text(verbatim: modelTier.displayName)
                                    .font(.system(size: 12, weight: isTopFit ? .bold : .semibold, design: .monospaced))
                                if isTopFit {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 10.5, weight: .bold))
                                } else if isTurboTarget {
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9.5, weight: .bold))
                                }
                            }
                            .foregroundStyle(
                                isTopFit
                                    ? Color.white
                                    : (isTurboTarget
                                        ? warmTitaniumAccent
                                        : (isLowerFit ? accentColor.opacity(isDark ? 0.82 : 0.86) : subtleInk))
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9.5)
                            .background(
                                isTopFit
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: isDark
                                                ? [Color(red: 0.125, green: 0.565, blue: 0.825), Color(red: 0.220, green: 0.741, blue: 0.973)]
                                                : [Color(red: 0.125, green: 0.388, blue: 0.549), Color(red: 0.176, green: 0.506, blue: 0.686)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    : (isTurboTarget
                                        ? AnyShapeStyle(warmTitaniumAccent.opacity(isDark ? 0.15 : 0.10))
                                        : (isLowerFit
                                            ? AnyShapeStyle(accentColor.opacity(isDark ? 0.10 : 0.08))
                                            : AnyShapeStyle(tileFill))),
                                in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .strokeBorder(
                                        isTopFit
                                            ? Color.white.opacity(isDark ? 0.45 : 0.25)
                                            : (isTurboTarget
                                                ? warmTitaniumAccent.opacity(0.65)
                                                : (isLowerFit ? accentColor.opacity(0.26) : tileStroke)),
                                        style: isTurboTarget
                                            ? StrokeStyle(lineWidth: 1.1, dash: [4, 2.5])
                                            : StrokeStyle(lineWidth: isTopFit ? 1.1 : 0.7)
                                    )
                            )
                        }
                    }
                }

                Spacer(minLength: 14)

                // 4. Four Core Achievement Stat Tiles
                HStack(spacing: 12) {
                    cardStatTile(
                        label: CNL10n.string("实时整机功耗"),
                        value: liveWatts.map { String(format: "%.1f W", $0) } ?? "— W",
                        detail: liveWatts != nil ? CNL10n.string("含核簇与内存控制器") : CNL10n.string("当前整机负载")
                    )
                    cardStatTile(
                        label: CNL10n.string("模型金库去重"),
                        value: CleanNestFormatting.bytes(snapshot.vaultSharedCoWBytes),
                        detail: CNL10n.format("独立占用 %@", CleanNestFormatting.bytes(snapshot.vaultExclusiveModelBytes))
                    )
                    cardStatTile(
                        label: CNL10n.string("累计节省空间"),
                        value: CleanNestFormatting.bytes(snapshot.cumulativeSavedBytes),
                        detail: CNL10n.format("收割孤儿 %d", snapshot.cumulativeOrphansReaped)
                    )
                    cardStatTile(
                        label: CNL10n.string("热护航稳频"),
                        value: steadyHoursText,
                        detail: vramBadgeText
                    )
                }

                Rectangle()
                    .fill(tileStroke)
                    .frame(height: 0.75)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                // 5. Crisp Footer (anchored tightly beneath stat tiles without an empty gap band)
                HStack {
                    Text(CNL10n.format("CleanNest v%@ · 100%% 本地离线 · 零遥测 · 隐私已脱敏 · 2× 高清", CleanNestVersion.current))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(secondaryInk)
                    Spacer()
                    Text(verbatim: "github.com/n9896027/CleanNest")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    CNTheme.thinFilmRimGradient(isDark: isDark),
                    lineWidth: isDark ? 1.15 : 1.3
                )
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.45) : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.10),
            radius: 14,
            y: 5
        )
    }

    private var memoryAllocationRailCard: some View {
        let usedRatio = max(0, min(1, 1.0 - memoryHeadroomRatio))
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(CNL10n.string("统一内存分配与安全算力余量"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(CNL10n.format("余量 %.1f / %d GB", snapshot.safeModelHeadroomGiB, snapshot.totalMemoryGiB))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accentColor)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(trackFill)
                    HStack(spacing: 2) {
                        Capsule()
                            .fill(isDark ? Color.white.opacity(0.26) : Color(red: 0.56, green: 0.58, blue: 0.64))
                            .frame(width: max(6, geo.size.width * CGFloat(usedRatio) - 2))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [accentColor, warmTitaniumAccent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, geo.size.width * CGFloat(memoryHeadroomRatio)))
                    }
                }
            }
            .frame(height: 9)

            HStack {
                Text(CNL10n.format("已占与内核保留 %.1f GB", memoryUsedGB))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(subtleInk)
                Spacer()
                Text(CNL10n.format("可用算力占比 %.0f%%", memoryHeadroomRatio * 100))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accentColor)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(tileStroke, lineWidth: 0.75)
        )
    }

    private var bandwidthUtilizationRailCard: some View {
        let hasLive = snapshot.observedBandwidthGBps != nil && snapshot.peakBandwidthGBps != nil
        let utilPercent = bandwidthUtilizationRatio * 100.0
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(CNL10n.string("DRAM 带宽利用率"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: bandwidthHeadline)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(primaryInk)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(trackFill)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accentColor, warmTitaniumAccent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: hasLive ? max(8, geo.size.width * CGFloat(bandwidthUtilizationRatio)) : max(8, geo.size.width * 0.14))
                        .opacity(hasLive ? 1.0 : 0.45)
                }
            }
            .frame(height: 9)

            HStack {
                Text(CNL10n.string(hasLive ? "实时内存控制器读/写总吞吐" : "只读芯片理论峰值基线"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(subtleInk)
                    .lineLimit(1)
                Spacer()
                Text(hasLive ? String(format: "%.1f%%", utilPercent) : CNL10n.string("动态只读"))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(hasLive ? warmTitaniumAccent : subtleInk)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(tileStroke, lineWidth: 0.75)
        )
    }

    private func cardStatTile(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5.5) {
            Text(verbatim: label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(secondaryInk)
                .lineLimit(1)
            Text(verbatim: value)
                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(verbatim: detail)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(subtleInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(tileStroke, lineWidth: 0.75)
        )
    }
}

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CleanNestCore
import CleanNestMutation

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

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            autopilotPolicyCard
            recentRunsCard
        }
    }

    private var autopilotPolicyCard: some View {
        SurfaceCard(
            title: "无人值守磁盘水位与孤儿进程熔断",
            symbol: "shield.checkered",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 16) {
                autopilotMasterToggle

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Current Disk Watermark Bar
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(CNL10n.string("磁盘安全水位阈值"))
                            .font(.system(size: 13, weight: .semibold))
                        StatusPill(
                            text: CNL10n.format("低于 %d%% 触发", store.proAutopilotDiskThresholdPercent),
                            symbol: isBelowThreshold ? "exclamationmark.triangle" : "checkmark.shield",
                            style: isBelowThreshold ? .warning : .success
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

                    Slider(
                        value: Binding(
                            get: { Double(store.proAutopilotDiskThresholdPercent) },
                            set: { store.setProAutopilotDiskThresholdPercent(Int($0.rounded())) }
                        ),
                        in: Double(ProTeamPolicyPack.diskThresholdRange.lowerBound)...Double(ProTeamPolicyPack.diskThresholdRange.upperBound),
                        step: 1
                    )
                    // Linearly spaced 7% steps across 5%...40% (exact 0% scale drift)
                    HStack {
                        Text("5%")
                        Spacer()
                        Text("12%")
                        Spacer()
                        Text("19%")
                        Spacer()
                        Text("26%")
                        Spacer()
                        Text("33%")
                        Spacer()
                        Text("40%")
                    }
                    .font(.system(size: 10.5, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Retention Days & Action Mode
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) {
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

                // Orphan Agent Circuit Breaker Toggle
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string("孤儿 Agent / 无头浏览器自动温和熔断"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(CNL10n.string("巡航仅向已失去宿主会话的无头 MCP 与浏览器进程发送温和终止信号（绝不强制 SIGKILL 或触碰活跃编辑器）。"))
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
                        store.selection = .cleanup
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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
                        text: store.proAutopilotEnabled ? "守护运行中" : "手动巡检",
                        symbol: store.proAutopilotEnabled ? "checkmark.circle.fill" : "pause.circle",
                        style: store.proAutopilotEnabled ? .success : .neutral
                    )
                }
                Text(CNL10n.string("每 60 分钟轻量评估一次磁盘水位与孤儿进程，完成后立即释放临时缓存与分配器内存，保持菜单栏驻留 < 50 MiB。"))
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
        CNCeramicActionButton(
            title: store.proLicenseOverview.isProUnlocked ? "立即执行一次巡航检查" : "解锁并运行巡航检查",
            symbol: "play.circle",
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
        VStack(alignment: .leading, spacing: 8) {
            Text(CNL10n.string("水位触发动作模式"))
                .font(.system(size: 12.5, weight: .semibold))
            Picker(
                CNL10n.string("水位触发动作模式"),
                selection: Binding(
                    get: { store.proAutopilotMode },
                    set: { store.setProAutopilotMode($0) }
                )
            ) {
                Text(CNL10n.string("仅干跑预警（零写入）")).tag(ProAutopilotMode.dryRunAlert)
                Text(CNL10n.string("冷缓存自动移入废纸篓（可恢复）")).tag(ProAutopilotMode.trashColdBuildCaches)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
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
                Text(CNL10n.string("尚未记录巡航摘要。点击上方「立即执行一次巡航检查」即可生成首条本地审计记录。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 10) {
                    ForEach(runs.prefix(8)) { run in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                CNTelemetryTag(text: run.mode == ProAutopilotMode.dryRunAlert.rawValue ? "DRY-RUN" : "TRASH-GUARD")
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
                                    .foregroundStyle(.tertiary)
                            }
                            Text(verbatim: run.summary)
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

    var body: some View {
        let output = weeklyOutput
        VStack(alignment: .leading, spacing: 18) {
            rigCardSection(rigCard: output.rigCard)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 18) {
                    weeklyReportCard(output: output)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    teamPolicyCard
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: 18) {
                    weeklyReportCard(output: output)
                    teamPolicyCard
                }
            }
        }
    }

    // MARK: 4.1 Shareable 16:9 Dual-Material AI Rig Card

    private func rigCardSection(rigCard: AIRigCardSnapshot) -> some View {
        SurfaceCard(
            title: "16:9 离线脱敏 AI Rig 战绩名片",
            symbol: "rectangle.inset.filled.and.person.filled",
            prominence: .prominent,
            tint: CNTheme.violet
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    Text(CNL10n.string("自动剥离个人目录、主机名与凭证后实时渲染 2× 高清 PNG，一键分享你的本地 AI 工作站算力配置与累计治理战绩。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 10)
                    Picker(
                        CNL10n.string("名片材质"),
                        selection: Binding(
                            get: { effectiveCardDark },
                            set: { cardMaterialIsDark = $0 }
                        )
                    ) {
                        Text(CNL10n.string("黑曜薄膜")).tag(true)
                        Text(CNL10n.string("珠光白瓷")).tag(false)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 170)
                }

                ProAIRigCardCanvas(
                    snapshot: rigCard,
                    liveWatts: store.nativeMonitorSample?.powerFlow.systemLoadWatts,
                    tier: store.proLicenseOverview.tier,
                    isDark: effectiveCardDark
                )
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: 780)
                .frame(maxWidth: .infinity, alignment: .center)

                HStack(spacing: 10) {
                    CNCeramicActionButton(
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
                    CNTelemetryTag(text: "ZERO-PII REDACTED · 2X RETINA")
                }
            }
        }
    }

    @MainActor
    private func renderRigCardNSImage(snapshot: AIRigCardSnapshot) -> NSImage? {
        let renderView = ProAIRigCardCanvas(
            snapshot: snapshot,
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
                        .foregroundStyle(.primary.opacity(0.88))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(height: 170)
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
                    .buttonStyle(.borderedProminent)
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
                        symbol: report.isCompliant ? "checkmark.seal.fill" : "exclamationmark.triangle",
                        style: report.isCompliant ? .success : .warning
                    )
                }

                VStack(spacing: 6) {
                    ForEach(report.items) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.isCompliant ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(item.isCompliant ? CNTheme.success : CNTheme.warning)
                            Text(CNL10n.string(policyFieldDisplayKey(item.fieldKey)))
                                .font(.system(size: 12, weight: .medium))
                            Spacer(minLength: 6)
                            Text(verbatim: "\(item.observedValue) / \(item.expectedValue)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(item.isCompliant ? .secondary : CNTheme.warning)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.48 : 0.55),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                }

                if store.proLicenseOverview.tier == .foundingPro {
                    Text(CNL10n.string("当前为「创始专业版」：支持只读合规对账与导出本机策略包；一键导入并批量应用团队策略包为「团队席位版（$79 Team Pack）」专属能力。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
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
                    .buttonStyle(.borderedProminent)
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
}

// MARK: - Offscreen & Live 16:9 AI Rig Card View (Dual-Material Obsidian / Dehua Porcelain)

struct ProAIRigCardCanvas: View {
    let snapshot: AIRigCardSnapshot
    let liveWatts: Double?
    let tier: ProLicenseTier
    let isDark: Bool

    private var primaryInk: Color {
        isDark ? Color(red: 0.96, green: 0.97, blue: 0.99) : Color(red: 0.094, green: 0.102, blue: 0.125)
    }

    private var secondaryInk: Color {
        isDark ? Color.white.opacity(0.66) : Color(red: 0.34, green: 0.35, blue: 0.40)
    }

    private var accentColor: Color {
        isDark ? Color(red: 0.31, green: 0.77, blue: 0.97) : Color(red: 0.165, green: 0.435, blue: 0.592)
    }

    private var tileFill: Color {
        isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.84)
    }

    private var tileStroke: Color {
        isDark ? Color.white.opacity(0.10) : Color(red: 0.45, green: 0.42, blue: 0.38).opacity(0.14)
    }

    private var bandwidthLabel: String {
        if let observed = snapshot.observedBandwidthGBps, let peak = snapshot.peakBandwidthGBps {
            return String(format: "%.0f / %.0f GB/s", observed, peak)
        }
        if let peak = snapshot.peakBandwidthGBps {
            return String(format: "%.0f GB/s Peak", peak)
        }
        return "Unified Memory"
    }

    private var steadyHoursText: String {
        let hours = Double(snapshot.cumulativeThermalSteadySeconds) / 3_600.0
        if hours >= 1.0 {
            return String(format: "%.1f h", hours)
        }
        let minutes = max(0, snapshot.cumulativeThermalSteadySeconds / 60)
        return "\(minutes) m"
    }

    private var vramBadgeText: String {
        switch snapshot.wiredVRAMRiskLevel {
        case .systemDefault: return "VRAM Dynamic"
        case .safe: return "VRAM Safe"
        case .elevated: return "VRAM Elevated"
        case .criticalBrickRisk: return "VRAM Over-Cap"
        }
    }

    var body: some View {
        ZStack {
            // Base Chassis (Obsidian Halo or Dehua Bone Porcelain)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color(red: 0.055, green: 0.068, blue: 0.102), Color(red: 0.028, green: 0.033, blue: 0.052)]
                            : [Color(red: 0.996, green: 0.992, blue: 0.984), Color(red: 0.949, green: 0.937, blue: 0.914)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Subtle optical prism sheen corner
            RadialGradient(
                colors: isDark
                    ? [Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.16), Color.clear]
                    : [Color(red: 0.95, green: 0.67, blue: 0.63).opacity(0.16), Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(alignment: .leading, spacing: 18) {
                // Header Row
                HStack(alignment: .center, spacing: 12) {
                    CNNestMark(size: 30, castsShadow: false)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("CLEANNEST PRO · AI RIG BENCHMARK CARD")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundStyle(accentColor)
                        Text(verbatim: "\(snapshot.chipLabel) · \(snapshot.totalMemoryGiB) GiB Unified Memory")
                            .font(.system(size: 19, weight: .bold))
                            .tracking(-0.35)
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(verbatim: tier == .teamPack ? "TEAM PACK" : (tier == .foundingPro ? "FOUNDING PRO" : "LIVE PREVIEW"))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(accentColor.opacity(isDark ? 0.16 : 0.11), in: Capsule())
                        .overlay(Capsule().stroke(accentColor.opacity(0.35), lineWidth: 0.8))
                }

                // 3B–120B Model Fit Ruler
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(CNL10n.string("本地大模型安全装载标尺"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(secondaryInk)
                        Spacer()
                        Text(verbatim: "\(String(format: "%.1f", snapshot.safeModelHeadroomGiB)) GiB Safe Headroom · Top Fit \(snapshot.highestComfortableModelTier)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accentColor)
                    }
                    HStack(spacing: 6) {
                        ForEach(ModelFitTier.allCases) { modelTier in
                            let fits = isTierComfortable(modelTier)
                            Text(verbatim: modelTier.displayName)
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(fits ? (isDark ? Color.black : Color.white) : secondaryInk)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    fits ? accentColor : tileFill,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(fits ? Color.clear : tileStroke, lineWidth: 0.7)
                                )
                        }
                    }
                }

                // Telemetry + Cumulative Value Grid
                HStack(spacing: 10) {
                    cardStatTile(
                        label: CNL10n.string("DRAM 带宽"),
                        value: bandwidthLabel,
                        detail: liveWatts.map { String(format: "%.1f W Live", $0) } ?? "Apple Silicon"
                    )
                    cardStatTile(
                        label: CNL10n.string("模型金库 CoW"),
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

                Spacer(minLength: 0)

                // Footer
                HStack {
                    Text(verbatim: "CleanNest v\(CleanNestVersion.current) · 100% Local Offline · Zero Telemetry · PII Redacted")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(secondaryInk)
                    Spacer()
                    Text(verbatim: "github.com/n9896027/CleanNest")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accentColor)
                }
            }
            .padding(24)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    CNTheme.thinFilmRimGradient(isDark: isDark),
                    lineWidth: isDark ? 1.2 : 1.4
                )
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.45) : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.10),
            radius: 14,
            y: 5
        )
    }

    private func isTierComfortable(_ tier: ModelFitTier) -> Bool {
        let all = ModelFitTier.allCases
        guard let highest = all.first(where: { $0.displayName == snapshot.highestComfortableModelTier }),
              let highestIndex = all.firstIndex(of: highest),
              let tierIndex = all.firstIndex(of: tier) else {
            return false
        }
        return tierIndex <= highestIndex
    }

    private func cardStatTile(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(secondaryInk)
            Text(verbatim: value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(verbatim: detail)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(secondaryInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(tileStroke, lineWidth: 0.7)
        )
    }
}

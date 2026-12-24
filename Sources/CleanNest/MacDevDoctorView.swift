import SwiftUI
import CleanNestCore

struct HardwareLongevityCard: View {
    let snapshot: HardwareLongevitySnapshot?
    let isRefreshing: Bool
    let onRefresh: () -> Void

    var body: some View {
        SurfaceCard(
            title: "电池与内置硬盘健康寿命",
            symbol: "battery.100percent.bolt",
            tint: CNTheme.mint
        ) {
            if let snapshot {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        batteryColumn(snapshot.battery)
                        Rectangle()
                            .fill(CNTheme.divider)
                            .frame(width: 0.75)
                        storageColumn(snapshot.storage)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        batteryColumn(snapshot.battery)
                        Rectangle()
                            .fill(CNTheme.divider)
                            .frame(height: 0.75)
                        storageColumn(snapshot.storage)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    if isRefreshing {
                        StaticBusyIndicator().controlSize(.small)
                        Text("正在读取电池循环次数、健康度与内置硬盘寿命状态…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("点右侧按钮一键查看电池循环健康度与内置硬盘磨损程度。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("查看健康寿命", action: onRefresh)
                            .cnSecondaryGlassButton(size: .small)
                    }
                }
            }
        }
    }

    private func batteryColumn(_ battery: BatteryLongevitySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    "电池健康",
                    systemImage: battery.availability == .noInternalBattery ? "desktopcomputer" : "battery.75percent"
                )
                .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                StatusPill(
                    text: batteryAvailabilityLabel(battery.availability),
                    symbol: battery.availability == .present ? "checkmark.circle" : "info.circle",
                    style: battery.availability == .unreadable ? .warning : .success
                )
            }

            if battery.availability == .noInternalBattery {
                Text("当前为无内置电池设备（台式 Mac），不伪造电池循环或健康度数值。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if battery.availability == .unreadable {
                Text(battery.sourceDetail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    specLedgerRow(
                        label: "最大容量健康度",
                        value: battery.healthPercent.map { String(format: "%.1f%%", $0) } ?? "—",
                        highlight: battery.healthPercent.map { $0 < 80 ? CNTheme.warning : nil } ?? nil
                    )
                    specDivider
                    specLedgerRow(
                        label: "循环计数",
                        value: battery.cycleCount.map { CNL10n.format("%d 次", $0) } ?? "—"
                    )
                    specDivider
                    specLedgerRow(
                        label: "实测 / 设计容量",
                        value: capacityRatioText(maxMAh: battery.maxCapacityMAh, designMAh: battery.designCapacityMAh)
                    )
                    specDivider
                    specLedgerRow(
                        label: battery.isCharging == true ? "实时充电功率" : "实时充放电功率",
                        value: battery.powerWatts.map { String(format: "%.2f W", $0) } ?? "—"
                    )
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
                )

                if let temp = battery.temperatureCelsius {
                    Text(CNL10n.format("电池温度：%@ · %@", String(format: "%.1f°C", temp), battery.sourceDetail))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                } else {
                    Text(battery.sourceDetail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func storageColumn(_ storage: StorageLongevitySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("内置硬盘寿命", systemImage: "internaldrive")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                StatusPill(
                    text: smartStatusLabel(storage.status),
                    symbol: storage.status == .failing ? "exclamationmark.triangle.fill" : "checkmark.shield",
                    style: smartStatusStyle(storage.status)
                )
            }

            VStack(spacing: 0) {
                specLedgerRow(
                    label: "硬盘寿命已消耗比例",
                    value: storage.percentageUsed.map { "\($0)%" } ?? CNL10n.string("未公开")
                )
                specDivider
                specLedgerRow(
                    label: "存储介质",
                    value: storage.mediaName ?? "—"
                )
                specDivider
                specLedgerRow(
                    label: "累计读取量",
                    value: storage.dataReadBytes.map(CleanNestFormatting.bytes) ?? "—"
                )
                specDivider
                specLedgerRow(
                    label: "累计写入量",
                    value: storage.dataWrittenBytes.map(CleanNestFormatting.bytes) ?? "—"
                )
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
                )

            Text(storage.sourceDetail)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var specDivider: some View {
        Rectangle()
            .fill(CNTheme.divider)
            .frame(height: 0.65)
    }

    private func specLedgerRow(label: String, value: String, highlight: Color? = nil) -> some View {
        HStack(spacing: 8) {
            Text(CNL10n.string(label))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(highlight ?? .primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.vertical, 6)
    }

    private func capacityRatioText(maxMAh: Int?, designMAh: Int?) -> String {
        guard let maxMAh, let designMAh else { return "—" }
        return "\(maxMAh) / \(designMAh) mAh"
    }

    private func batteryAvailabilityLabel(_ availability: BatteryAvailability) -> String {
        switch availability {
        case .present: return "内置电池"
        case .noInternalBattery: return "台式供电"
        case .unreadable: return "读取受限"
        }
    }

    private func smartStatusLabel(_ status: NVMeSmartStatus) -> String {
        switch status {
        case .verified: return "硬盘状态健康"
        case .failing: return "硬盘预警"
        case .unsupported: return "暂不支持检测"
        case .unknown: return "状态未知"
        }
    }

    private func smartStatusStyle(_ status: NVMeSmartStatus) -> StatusPill.Style {
        switch status {
        case .verified: return .success
        case .failing: return .danger
        case .unsupported, .unknown: return .neutral
        }
    }
}

struct MacDevDoctorView: View {
    private enum LaunchAgentFilter: String, CaseIterable, Identifiable {
        case all = "全部启动项"
        case brokenUser = "失效用户项"
        case systemOnly = "系统项只读"

        var id: String { rawValue }
    }

    @EnvironmentObject private var store: AppStore
    @State private var launchAgentFilter: LaunchAgentFilter = .all
    @State private var showingTrashConfirmation = false
    @State private var showingBrokenSymlinkTrashConfirmation = false
    @State private var showAllBrokenSymlinks = false

    private var report: MacDevDoctorReport? {
        store.macDevDoctorReport
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                PageHeader(
                    title: "电脑与环境健康体检",
                    subtitle: "看看电脑里有没有拖慢速度的老旧 Intel 版软件、软件卸载后忘删的开机自启项以及命令行环境冲突。",
                    eyebrow: "系统 · 体检与修复"
                ) {
                    HStack(spacing: 8) {
                        if store.macDevDoctorIsScanning {
                            StaticBusyIndicator().controlSize(.small)
                        }
                        CNCeramicActionButton(
                            title: "重新体检",
                            symbol: "arrow.clockwise",
                            disabled: store.macDevDoctorIsScanning || store.trashingBrokenLaunchAgents || store.trashingBrokenSymlinks
                        ) {
                            Task { await store.refreshMacDevDoctor(force: true) }
                        }
                    }
                }

                if let message = store.launchAgentCleanupMessage {
                    InlineBanner(
                        title: store.launchAgentCleanupMessageIsWarning ? "启动项清理提示" : "已安全移入废纸篓",
                        detail: message,
                        kind: store.launchAgentCleanupMessageIsWarning ? .warning : .success,
                        actionTitle: store.lastLaunchAgentCleanupExecutionID == nil ? nil : "查看恢复账本"
                    ) {
                        if let recordID = store.lastLaunchAgentCleanupExecutionID {
                            store.openCleanupExecutionLedger(recordID: recordID)
                        }
                    }
                }

                if let symlinkMessage = store.brokenSymlinkCleanupMessage {
                    InlineBanner(
                        title: store.brokenSymlinkCleanupMessageIsWarning ? "快捷方式清理提示" : "已安全移入废纸篓",
                        detail: symlinkMessage,
                        kind: store.brokenSymlinkCleanupMessageIsWarning ? .warning : .success,
                        actionTitle: store.lastBrokenSymlinkCleanupExecutionID == nil ? nil : "查看恢复账本"
                    ) {
                        if let recordID = store.lastBrokenSymlinkCleanupExecutionID {
                            store.openCleanupExecutionLedger(recordID: recordID)
                        }
                    }
                }

                if let report {
                    healthScoreHeroCard(report)
                    hardwareLongevitySummaryCard(report.hardwareLongevity)
                    architectureAuditCard(report.architectureAudit)
                    launchAgentsAuditCard(report)
                    toolchainDoctorCard(report.toolchainHealth)
                } else if store.macDevDoctorIsScanning {
                    SurfaceCard(prominence: .quiet) {
                        HStack(spacing: 12) {
                            StaticBusyIndicator()
                            VStack(alignment: .leading, spacing: 3) {
                                Text("正在给电脑做健康体检…")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("正在检查老旧软件兼容状态、开机自启项、AI 命令行环境与电池硬盘寿命。")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 10)
                    }
                } else {
                    EmptyPanel(
                        symbol: "stethoscope",
                        title: "还没运行过电脑体检",
                        detail: "一键检查有没有耗电卡顿的老旧版本软件、卸载残留的失效开机启动项，以及电池与硬盘寿命。",
                        actionTitle: "开始体检"
                    ) {
                        Task { await store.refreshMacDevDoctor(force: true) }
                    }
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 14)
            .padding(.bottom, 136)
        }
        .cnFloatingNavScrollMask()
        .onAppear {
            if !showAllBrokenSymlinks, let links = report?.toolchainHealth.brokenSymlinks {
                store.retainBrokenSymlinkSelections(in: Array(links.prefix(20)))
            }
        }
        .confirmationDialog(
            "将选中的失效用户 LaunchAgent 移入废纸篓？",
            isPresented: $showingTrashConfirmation,
            titleVisibility: .visible
        ) {
            Button("移入废纸篓", role: .destructive) {
                Task { await store.trashSelectedBrokenLaunchAgents() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(CNL10n.format(
                "仅移动 ~/Library/LaunchAgents 下经复核目标已不存在的 %d 个 .plist 文件，不触碰 /Library/LaunchAgents。移入后可通过「清理执行账本」按身份复核一键恢复。",
                store.selectedBrokenLaunchAgents.count
            ))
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

    private func healthScoreHeroCard(_ report: MacDevDoctorReport) -> some View {
        let tint: Color = report.healthScore >= 85
            ? CNTheme.success
            : (report.healthScore >= 65 ? CNTheme.warning : CNTheme.danger)
        let fraction = min(1, max(0, Double(report.healthScore) / 100.0))

        return SurfaceCard(
            title: "环境体检总评",
            symbol: "checkmark.seal",
            prominence: .prominent,
            tint: tint
        ) {
            HStack(alignment: .center, spacing: 18) {
                HStack(spacing: 13) {
                    ZStack {
                        Circle()
                            .stroke(CNTheme.surfaceSubtle, lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(report.healthScore)")
                            .font(.system(size: 19, weight: .bold))
                            .tracking(-0.4)
                            .foregroundStyle(tint)
                            .monospacedMetric()
                    }
                    .frame(width: 54, height: 54)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("综合健康分（满分 100）")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(report.recommendations.count)")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            + Text(" ")
                            + Text(CNL10n.string(report.recommendations.isEmpty ? "正常" : "需要处理"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                }

                Rectangle()
                    .fill(CNTheme.divider)
                    .frame(width: 0.75, height: 54)

                VStack(alignment: .leading, spacing: 5) {
                    if report.recommendations.isEmpty {
                        Label("未发现需要处理的开发环境或硬件异常项。", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(CNTheme.success)
                    } else {
                        ForEach(Array(report.recommendations.prefix(4).enumerated()), id: \.offset) { _, tip in
                            HStack(alignment: .top, spacing: 7) {
                                Circle()
                                    .fill(tint)
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 5)
                                Text(tip)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func hardwareLongevitySummaryCard(_ snapshot: HardwareLongevitySnapshot?) -> some View {
        let batteryWarning: String? = {
            guard let b = snapshot?.battery else { return nil }
            if b.availability == .present, let pct = b.healthPercent, pct < 80 {
                return CNL10n.format("电池最大容量 %.1f%%（低于 80%%）", pct)
            }
            return nil
        }()
        let storageWarning: String? = {
            guard let s = snapshot?.storage else { return nil }
            if s.status == .failing {
                return CNL10n.string("内置硬盘 S.M.A.R.T. 状态异常")
            }
            return nil
        }()
        let unreadableHint: String? = {
            guard let snapshot else { return CNL10n.string("尚未读取硬件寿命传感器，无法读取不会拉低健康评分。") }
            if snapshot.battery.availability == .unreadable || snapshot.storage.status == .unknown {
                return CNL10n.string("部分硬件传感器当前无法读取；仅展示可核验读数，不据此拉低评分。")
            }
            return nil
        }()
        let hasWarning = batteryWarning != nil || storageWarning != nil

        return SurfaceCard(
            title: "硬件寿命摘要",
            symbol: "battery.100percent.bolt",
            prominence: .standard,
            tint: hasWarning ? CNTheme.warning : CNTheme.mint
        ) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if let warning = batteryWarning ?? storageWarning {
                        Text(warning)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CNTheme.warning)
                    } else if let unreadableHint {
                        Text(unreadableHint)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    } else if let snapshot {
                        let batteryText = snapshot.battery.healthPercent.map {
                            CNL10n.format("电池健康度 %.1f%%", $0)
                        } ?? (snapshot.battery.availability == .noInternalBattery ? CNL10n.string("台式机无内置电池") : CNL10n.string("电池无法读取"))
                        let storageText = CNL10n.string(snapshot.storage.status.displayName)
                        Text(CNL10n.format("%@ · 硬盘：%@", batteryText, storageText))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text("完整电池循环、充放电功率与 NVMe 硬盘磨损明细已收纳至「系统状态 › 设备信息」。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    store.openSystemStatusDeviceInfo()
                } label: {
                    Label("查看设备信息", systemImage: "laptopcomputer")
                }
                .cnGlassButton()
                .controlSize(.small)
            }
        }
    }

    private func architectureAuditCard(_ audit: ArchitectureAuditSummary) -> some View {
        SurfaceCard(
            title: "有没有拖慢苹果芯片的老旧软件",
            symbol: "cpu",
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    StatusPill(
                        text: audit.hostIsAppleSilicon ? "苹果自研芯片 Mac" : "Intel 芯片 Mac",
                        symbol: "cpu",
                        style: .neutral
                    )
                    Text(CNL10n.format(
                        "已检查 %d 款软件与 %d 个命令行工具：原生流畅 %d · 双芯片通用 %d · 老旧 Intel 版 %d",
                        audit.scannedApplicationCount,
                        audit.scannedCLIBinaryCount,
                        audit.appleSiliconNativeCount,
                        audit.universal2Count,
                        audit.intelOnlyApps.count + audit.intelOnlyCLIBinaries.count
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }

                let thirdPartyRosetta = audit.thirdPartyRosettaProcesses
                if !thirdPartyRosetta.isEmpty {
                    InlineBanner(
                        title: CNL10n.format("当前有 %d 个程序正靠兼容转译运行（比原生版更耗电占内存）", thirdPartyRosetta.count),
                        detail: thirdPartyRosetta.prefix(5).map { "\($0.name) (PID \($0.pid))" }.joined(separator: " · "),
                        kind: .warning
                    )
                }

                if audit.intelOnlyApps.isEmpty && audit.intelOnlyCLIBinaries.isEmpty {
                    InlineBanner(
                        title: "很棒，全部软件都已原生适配苹果芯片",
                        detail: "没有发现需要转译运行的老旧 Intel 版软件。",
                        kind: .success
                    )
                } else {
                    if !audit.intelOnlyApps.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(CNL10n.format("仅 Intel 架构的应用（%d）", audit.intelOnlyApps.count))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(audit.intelOnlyApps.prefix(12)) { finding in
                                binaryFindingRow(finding)
                            }
                        }
                    }
                    if !audit.intelOnlyCLIBinaries.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(CNL10n.format("仅 Intel 架构的 CLI 工具（%d）", audit.intelOnlyCLIBinaries.count))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(audit.intelOnlyCLIBinaries.prefix(12)) { finding in
                                binaryFindingRow(finding)
                            }
                        }
                    }
                }

                if audit.cliBinaryScanTruncated {
                    Text("说明：CLI 二进制扫描单次上限为 500 项，以保证亚秒级零卡顿体验。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func binaryFindingRow(_ finding: BinaryArchitectureFinding) -> some View {
        HStack(spacing: 10) {
            Image(systemName: finding.source == .applicationBundle ? "app.dashed" : "terminal")
                .font(.system(size: 12))
                .foregroundStyle(CNTheme.warning)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(finding.name)
                    .font(.system(size: 12, weight: .semibold))
                Text(CleanNestDisplayPath.abbreviatingCurrentHome(finding.path))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            StatusPill(text: "老款 Intel 版", symbol: nil, style: .warning)
            Button("Finder") {
                store.revealInFinder(URL(fileURLWithPath: finding.path))
            }
            .cnSecondaryGlassButton(size: .mini)
        }
        .padding(.vertical, 3)
    }

    private func launchAgentsAuditCard(_ report: MacDevDoctorReport) -> some View {
        let sysCount = report.launchAgents.filter { $0.scope == .systemAgent }.count
        let filtered: [LaunchAgentAuditEntry] = {
            switch launchAgentFilter {
            case .all: return report.launchAgents
            case .brokenUser: return report.orphanedUserLaunchAgents
            case .systemOnly: return report.launchAgents.filter { $0.scope == .systemAgent }
            }
        }()

        return SurfaceCard(
            title: "开机自启后台项检查（清理卸载残留）",
            symbol: "gearshape.2",
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    CNSegmentedFilterBar(
                        items: [
                            CNSegmentedFilterItem(id: LaunchAgentFilter.all, title: CNL10n.string("全部自启项"), badgeCount: report.launchAgents.count),
                            CNSegmentedFilterItem(id: LaunchAgentFilter.brokenUser, title: CNL10n.string("软件已删的残留项"), badgeCount: report.orphanedUserLaunchAgents.count, isAlert: !report.orphanedUserLaunchAgents.isEmpty),
                            CNSegmentedFilterItem(id: LaunchAgentFilter.systemOnly, title: CNL10n.string("系统级自启项"), badgeCount: sysCount)
                        ],
                        selection: $launchAgentFilter
                    )
                    Spacer()
                    if !store.selectedBrokenLaunchAgents.isEmpty {
                        Button {
                            showingTrashConfirmation = true
                        } label: {
                            Label(
                                CNL10n.format("移入废纸篓（%d）", store.selectedBrokenLaunchAgents.count),
                                systemImage: "trash"
                            )
                        }
                        .cnDestructiveGlassButton(size: .small)
                        .disabled(store.trashingBrokenLaunchAgents)
                    }
                }

                Text("说明：有些软件卸载后忘了删掉自己的开机自启配置文件。这里只允许你手动勾选“对应软件其实早就删了”的残留项放进废纸篓（清空前随时能恢复），正常软件和系统自启项不会乱动。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if filtered.isEmpty {
                    Text("当前筛选条件下没有 LaunchAgents 项目。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.prefix(40).enumerated()), id: \.element.id) { index, entry in
                            launchAgentRow(entry)
                            if index < min(filtered.count, 40) - 1 {
                                Rectangle()
                                    .fill(CNTheme.divider)
                                    .frame(height: 0.75)
                                    .padding(.leading, 30)
                            }
                        }
                    }
                }

                if let deepAudit = report.launchAgentDeepAudit {
                    Rectangle()
                        .fill(CNTheme.divider)
                        .frame(height: 0.75)
                        .padding(.vertical, 4)

                    LaunchAgentDeepAuditSection(report: deepAudit)
                        .id("launchagent-deep-audit-section")
                }
            }
        }
    }

    private func launchAgentRow(_ entry: LaunchAgentAuditEntry) -> some View {
        let isSelected = store.selectedBrokenLaunchAgentIDs.contains(entry.id)
        return HStack(alignment: .center, spacing: 10) {
            if entry.canSafelyMoveToTrash {
                Button {
                    store.toggleBrokenLaunchAgentSelection(entry)
                } label: {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 15))
                        .foregroundStyle(isSelected ? CNTheme.warning : .secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CNL10n.format("选择失效启动项 %@", entry.label))
                .accessibilityValue(CNL10n.string(isSelected ? "已选中" : "未选中"))
            } else {
                Image(systemName: entry.scope == .systemAgent ? "lock.fill" : "checkmark.circle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(entry.status == .healthy ? CNTheme.success : .secondary)
                    .frame(width: 20, height: 20)
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(entry.label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    StatusPill(
                        text: entry.scope == .systemAgent ? "系统级 · 只读" : "用户级",
                        symbol: entry.scope == .systemAgent ? "lock.shield" : nil,
                        style: .neutral
                    )
                    StatusPill(
                        text: launchAgentStatusLabel(entry.status),
                        symbol: nil,
                        style: launchAgentStatusStyle(entry.status)
                    )
                    if let team = entry.signingTeamID {
                        Text(team)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(entry.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(CleanNestDisplayPath.abbreviatingCurrentHome(entry.plistPath))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button("Finder") {
                store.revealInFinder(URL(fileURLWithPath: entry.plistPath))
            }
            .controlSize(.small)
        }
        .padding(.vertical, 7)
    }

    private func launchAgentStatusLabel(_ status: LaunchAgentAuditStatus) -> String {
        switch status {
        case .healthy: return "正常"
        case .orphanedBrokenPlist: return "目标已失效"
        case .invalidPlist: return "配置无法解析"
        }
    }

    private func launchAgentStatusStyle(_ status: LaunchAgentAuditStatus) -> StatusPill.Style {
        switch status {
        case .healthy: return .success
        case .orphanedBrokenPlist: return .warning
        case .invalidPlist: return .danger
        }
    }

    private func toolchainDoctorCard(_ toolchain: ToolchainHealthCheck) -> some View {
        SurfaceCard(
            title: "AI 写代码用的命令行环境检查",
            symbol: "wrench.and.screwdriver",
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    StatusPill(
                        text: toolchain.isXcodeCLTInstalled ? "苹果基础开发组件已装好" : "未装苹果基础开发组件",
                        symbol: toolchain.isXcodeCLTInstalled ? "checkmark" : "exclamationmark.triangle",
                        style: toolchain.isXcodeCLTInstalled ? .success : .warning
                    )
                    if let cltPath = toolchain.xcodeCLTPath {
                        Text(cltPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                }

                if toolchain.hasAppleSiliconPathOrderConflict, let detail = toolchain.pathOrderDetail {
                    InlineBanner(
                        title: "发现老版本路径排在了苹果芯片路径前面（可能拖慢终端命令）",
                        detail: detail,
                        kind: .warning
                    )
                }

                if !toolchain.commandShadows.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CNL10n.format("电脑里装了多个版本的工具（%d 项 · 平时AI能正常跑就不用管）", toolchain.commandShadows.count))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(toolchain.commandShadows) { shadow in
                            HStack(alignment: .top, spacing: 10) {
                                Text(shadow.command)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .frame(width: 72, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(CleanNestDisplayPath.abbreviatingCurrentHome(shadow.activePath))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(shadow.isSuspiciousOrder ? CNTheme.warning : .primary)
                                    Text(CNL10n.format(
                                        "未启用的其他版本：%@",
                                        shadow.shadowedPaths.map(CleanNestDisplayPath.abbreviatingCurrentHome).joined(separator: ", ")
                                    ))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)
                                }
                                Spacer()
                                if shadow.isSuspiciousOrder {
                                    StatusPill(text: "旧版优先", symbol: "exclamationmark.triangle", style: .warning)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                if !toolchain.brokenSymlinks.isEmpty {
                    let visibleBrokenSymlinks = showAllBrokenSymlinks
                        ? toolchain.brokenSymlinks
                        : Array(toolchain.brokenSymlinks.prefix(20))
                    let visibleTrashableLinks = visibleBrokenSymlinks.filter(\.canSafelyMoveToTrash)
                    let visibleSelectedCount = visibleTrashableLinks.filter {
                        store.selectedBrokenSymlinkIDs.contains($0.id)
                    }.count
                    let selectedCount = store.selectedBrokenSymlinks.count
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(CNL10n.format("指向已删软件的残留快捷方式（%d 项）", toolchain.brokenSymlinks.count))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            if toolchain.brokenSymlinks.count > 20 && !showAllBrokenSymlinks {
                                Text(CNL10n.format("当前显示前 %d 项", visibleBrokenSymlinks.count))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            if !visibleTrashableLinks.isEmpty {
                                Button(
                                    visibleSelectedCount == visibleTrashableLinks.count
                                        ? CNL10n.string("取消全选")
                                        : CNL10n.format("全选当前可见（%d）", visibleTrashableLinks.count)
                                ) {
                                    if visibleSelectedCount == visibleTrashableLinks.count {
                                        store.clearBrokenSymlinkSelection()
                                    } else {
                                        store.selectBrokenSymlinks(visibleTrashableLinks)
                                    }
                                }
                                .cnGlassButton()
                                .controlSize(.small)
                                .disabled(store.trashingBrokenSymlinks)

                                Button {
                                    showingBrokenSymlinkTrashConfirmation = true
                                } label: {
                                    Label(
                                        selectedCount > 0
                                            ? CNL10n.format("移入废纸篓（%d）", selectedCount)
                                            : CNL10n.string("移入废纸篓"),
                                        systemImage: "trash"
                                    )
                                }
                                .cnGlassButton(prominent: selectedCount > 0)
                                .controlSize(.small)
                                .disabled(selectedCount == 0 || store.trashingBrokenSymlinks || store.isWorking)
                            }
                        }

                        Text("仅允许清理用户可写目录中的失效符号链接；执行前不跟随软链复核身份，移入废纸篓后可在清理执行账本恢复。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)

                        ForEach(visibleBrokenSymlinks) { link in
                            let isSelected = store.selectedBrokenSymlinkIDs.contains(link.id)
                            HStack(spacing: 10) {
                                if link.canSafelyMoveToTrash {
                                    Button {
                                        store.toggleBrokenSymlinkSelection(link)
                                    } label: {
                                        Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(store.trashingBrokenSymlinks)
                                    .accessibilityLabel(CNL10n.format("选择失效快捷方式 %@", URL(fileURLWithPath: link.symlinkPath).lastPathComponent))
                                } else {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 16)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(CleanNestDisplayPath.abbreviatingCurrentHome(link.symlinkPath))
                                        .font(.system(size: 11.5, design: .monospaced))
                                    Text(CNL10n.format("原软件已不在：%@", CleanNestDisplayPath.abbreviatingCurrentHome(link.targetPath)))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if !link.canSafelyMoveToTrash {
                                    StatusPill(text: "只读目录", symbol: "lock", style: .neutral)
                                }
                                Button("Finder") {
                                    store.revealInFinder(URL(fileURLWithPath: link.symlinkPath))
                                }
                                .cnGlassButton()
                                .controlSize(.small)
                            }
                            .padding(.vertical, 3)
                        }

                        if toolchain.brokenSymlinks.count > 20 {
                            Button(
                                showAllBrokenSymlinks
                                    ? CNL10n.string("收起至前 20 项")
                                    : CNL10n.format("展开全部（共 %d 项）", toolchain.brokenSymlinks.count)
                            ) {
                                showAllBrokenSymlinks.toggle()
                                if !showAllBrokenSymlinks {
                                    store.retainBrokenSymlinkSelections(
                                        in: Array(toolchain.brokenSymlinks.prefix(20))
                                    )
                                }
                            }
                            .cnGlassButton()
                            .controlSize(.small)
                            .disabled(store.trashingBrokenSymlinks)
                        }
                    }
                    .alert(
                        Text(CNL10n.format("将 %d 个失效快捷方式移入废纸篓？", store.selectedBrokenSymlinks.count)),
                        isPresented: $showingBrokenSymlinkTrashConfirmation
                    ) {
                        Button("取消", role: .cancel) {}
                        Button("移入废纸篓", role: .destructive) {
                            Task { await store.trashSelectedBrokenSymlinks() }
                        }
                    } message: {
                        Text("仅移动用户可写目录中的失效符号链接本身，不会跟随软链删除其他文件；移入废纸篓后可在清理执行账本中恢复。")
                    }
                } else {
                    Text("常用命令行目录很干净，没有指向已删软件的残留快捷方式。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

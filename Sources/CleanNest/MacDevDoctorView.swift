import SwiftUI
import CleanNestCore

struct HardwareLongevityCard: View {
    let snapshot: HardwareLongevitySnapshot?
    let isRefreshing: Bool
    let onRefresh: () -> Void

    var body: some View {
        SurfaceCard(
            title: "硬件寿命探针（电池与 NVMe SSD）",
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
                        ProgressView().controlSize(.small)
                        Text("正在通过 IOKit 读取电池循环、健康度与 NVMe S.M.A.R.T. 状态…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("尚未读取硬件寿命探针；点击右侧按钮按需采集。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("读取硬件寿命", action: onRefresh)
                            .controlSize(.small)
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
                Label("NVMe SSD 寿命", systemImage: "internaldrive")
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
                    label: "控制器磨损百分比",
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
        case .verified: return "S.M.A.R.T. 已验证"
        case .failing: return "S.M.A.R.T. 故障告警"
        case .unsupported: return "不支持 S.M.A.R.T."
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

    private var report: MacDevDoctorReport? {
        store.macDevDoctorReport
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                PageHeader(
                    title: "新机与开发体检",
                    subtitle: "零子进程 Mach-O 架构筛查、LaunchAgents 审计、PATH 冲突诊断与 IOKit 硬件寿命。",
                    eyebrow: "体检与状态 · 深度只读审计"
                ) {
                    HStack(spacing: 8) {
                        if store.macDevDoctorIsScanning {
                            ProgressView().controlSize(.small)
                        }
                        Button {
                            Task { await store.refreshMacDevDoctor(force: true) }
                        } label: {
                            Label("重新体检", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.macDevDoctorIsScanning || store.trashingBrokenLaunchAgents)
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

                if let report {
                    healthScoreHeroCard(report)
                    HardwareLongevityCard(
                        snapshot: report.hardwareLongevity,
                        isRefreshing: store.hardwareLongevityIsRefreshing
                    ) {
                        Task { await store.refreshHardwareLongevity(force: true) }
                    }
                    architectureAuditCard(report.architectureAudit)
                    launchAgentsAuditCard(report)
                    toolchainDoctorCard(report.toolchainHealth)
                } else if store.macDevDoctorIsScanning {
                    SurfaceCard(prominence: .quiet) {
                        HStack(spacing: 12) {
                            ProgressView()
                            VStack(alignment: .leading, spacing: 3) {
                                Text("正在执行新机与开发环境体检…")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("正在读取应用与 CLI Mach-O 头、LaunchAgents 配置、PATH 链与 IOKit 电池/NVMe 指标。")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 10)
                    }
                } else {
                    EmptyPanel(
                        symbol: "stethoscope",
                        title: "尚未运行开发体检",
                        detail: "检查 Rosetta 2 转译残留、失效 LaunchAgents、PATH 阴影断链及电池与 NVMe SSD 健康度。",
                        actionTitle: "开始体检"
                    ) {
                        Task { await store.refreshMacDevDoctor(force: true) }
                    }
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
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

    private func architectureAuditCard(_ audit: ArchitectureAuditSummary) -> some View {
        SurfaceCard(
            title: "Apple Silicon / Rosetta 2 架构筛查",
            symbol: "cpu",
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    StatusPill(
                        text: audit.hostIsAppleSilicon ? "Apple Silicon 宿主机" : "Intel 宿主机",
                        symbol: "cpu",
                        style: .neutral
                    )
                    Text(CNL10n.format(
                        "已扫描 %d 个应用与 %d 个 CLI：ARM64 原生 %d · Universal 2 %d · 仅 Intel %d",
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

                if !audit.runningRosettaProcesses.isEmpty {
                    InlineBanner(
                        title: CNL10n.format("当前有 %d 个活跃进程正通过 Rosetta 2 转译运行", audit.runningRosettaProcesses.count),
                        detail: audit.runningRosettaProcesses.prefix(5).map { "\($0.name) (PID \($0.pid))" }.joined(separator: " · "),
                        kind: .warning
                    )
                }

                if audit.intelOnlyApps.isEmpty && audit.intelOnlyCLIBinaries.isEmpty {
                    InlineBanner(
                        title: "未发现仅 Intel (x86_64) 二进制残留",
                        detail: "已扫描的应用与命令行工具均包含 ARM64 原生切片或为脚本。",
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
            StatusPill(text: "x86_64", symbol: nil, style: .warning)
            Button("Finder") {
                store.revealInFinder(URL(fileURLWithPath: finding.path))
            }
            .controlSize(.small)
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
            title: "LaunchAgents 启动项审计",
            symbol: "gearshape.2",
            tint: CNTheme.violet
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    CNSegmentedFilterBar(
                        items: [
                            CNSegmentedFilterItem(id: LaunchAgentFilter.all, title: CNL10n.string("全部启动项"), badgeCount: report.launchAgents.count),
                            CNSegmentedFilterItem(id: LaunchAgentFilter.brokenUser, title: CNL10n.string("失效用户项"), badgeCount: report.orphanedUserLaunchAgents.count, isAlert: !report.orphanedUserLaunchAgents.isEmpty),
                            CNSegmentedFilterItem(id: LaunchAgentFilter.systemOnly, title: CNL10n.string("系统项只读"), badgeCount: sysCount)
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
                        .buttonStyle(.borderedProminent)
                        .tint(CNTheme.warning)
                        .controlSize(.small)
                        .disabled(store.trashingBrokenLaunchAgents)
                    }
                }

                Text("安全边界：仅允许手动勾选 ~/Library/LaunchAgents 中已核实目标程序不存在的单个失效 .plist 移入废纸篓（默认全不勾选，支持执行账本恢复）；/Library/LaunchAgents 始终 100% 只读。")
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
            title: "工具链与 PATH 体检（只读诊断）",
            symbol: "wrench.and.screwdriver",
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    StatusPill(
                        text: toolchain.isXcodeCLTInstalled ? "Xcode CLT 已安装" : "Xcode CLT 缺失",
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
                        title: "检测到 Apple Silicon PATH 顺序冲突",
                        detail: detail,
                        kind: .warning
                    )
                }

                if !toolchain.commandShadows.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CNL10n.format("多版本命令遮蔽（%d）", toolchain.commandShadows.count))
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
                                        "被遮蔽：%@",
                                        shadow.shadowedPaths.map(CleanNestDisplayPath.abbreviatingCurrentHome).joined(separator: ", ")
                                    ))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)
                                }
                                Spacer()
                                if shadow.isSuspiciousOrder {
                                    StatusPill(text: "顺序异常", symbol: "exclamationmark.triangle", style: .warning)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                if !toolchain.brokenSymlinks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CNL10n.format("失效软链接（%d，仅只读展示与定位）", toolchain.brokenSymlinks.count))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(toolchain.brokenSymlinks.prefix(20)) { link in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(CleanNestDisplayPath.abbreviatingCurrentHome(link.symlinkPath))
                                        .font(.system(size: 11.5, design: .monospaced))
                                    Text(CNL10n.format("指向缺失目标：%@", CleanNestDisplayPath.abbreviatingCurrentHome(link.targetPath)))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Button("Finder") {
                                    store.revealInFinder(URL(fileURLWithPath: link.symlinkPath))
                                }
                                .controlSize(.small)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                } else {
                    Text("在 /opt/homebrew/bin 与 ~/.local/bin 中未发现失效软链接。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

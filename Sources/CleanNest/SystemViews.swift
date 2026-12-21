import Charts
import SwiftUI
import CleanNestCore

struct SystemStatusView: View {
    private enum TrendChartMode: String, CaseIterable, Identifiable {
        case resources = "资源占用"
        case temperature = "CPU 温度"

        var id: String { rawValue }
    }

    @EnvironmentObject private var store: AppStore
    @State private var showsAllMemoryProcesses = false
    @State private var expandedMemoryGroupIDs = Set<String>()
    @State private var pinnedProcessGroupOrder: [String] = []
    @State private var pinnedProcessOrderByGroup: [String: [String]] = [:]
    @State private var isHoveringProcessList = false
    @State private var processSortMode: ProcessSortMode = .memory
    @State private var highlightedMemoryGroupID: String?
    @State private var pendingMemoryTermination: PendingMemoryTermination?
    @State private var realtimeSample: NativeMonitorSample? = nil
    @State private var selectedSection: String
    @State private var trendChartMode: TrendChartMode = .resources
    @State private var alertMetricFilter: MenuBarMetric? = nil
    @State private var showsAllAlertEvents = false
    @State private var confirmingClearAlerts = false
    @State private var inspectedIncident: IncidentSnapshot? = nil
    @State private var missingIncidentNotice: String? = nil

    init() {
        let envSubtab = ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_SUBTAB"]?.lowercased()
        switch envSubtab {
        case "memory": _selectedSection = State(initialValue: "内存进程")
        case "alerts", "trends": _selectedSection = State(initialValue: "趋势与告警")
        case "device", "hardware": _selectedSection = State(initialValue: "设备信息")
        default: _selectedSection = State(initialValue: "实时监测")
        }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "系统状态",
                    subtitle: "实时用量、占用进程、告警与设备信息。"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            store.selection = .spaceAdvisor
                            if store.spaceAdvisorReport == nil, !store.spaceAdvisorIsRunning, !store.isWorking {
                                Task { await store.runSpaceSavingAdvisorScan() }
                            }
                        } label: {
                            HStack(spacing: 5.5) {
                                Image(systemName: "sparkles.rectangle.stack")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(CNTheme.accent)
                                Text("查看清理建议")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .cnLiquidGlassCapsule(interactive: true)
                        }
                        .buttonStyle(.plain)

                        CNCeramicActionButton(
                            title: "刷新",
                            symbol: "arrow.clockwise",
                            disabled: store.isWorking
                        ) {
                            pinnedProcessGroupOrder = []
                            pinnedProcessOrderByGroup = [:]
                            Task { await store.refreshSystemStatus() }
                        }
                    }
                }

                CNSegmentedFilterBar(
                    items: ["实时监测", "内存进程", "趋势与告警", "设备信息"].map { title in
                        let alertCount = store.systemAlertEvents.filter(\.isActive).count
                        let badge: Int? = (title == "趋势与告警" && alertCount > 0) ? alertCount : nil
                        return CNSegmentedFilterItem(
                            id: title,
                            title: CNL10n.string(title),
                            badgeCount: badge,
                            isAlert: title == "趋势与告警" && alertCount > 0
                        )
                    },
                    selection: $selectedSection
                )

                if selectedSection != "趋势与告警", store.systemAlertEvents.contains(where: \.isActive) {
                    InlineBanner(title: "有持续异常", detail: "查看原因、峰值和持续时间。", kind: .warning,
                                 actionTitle: "查看告警") { selectedSection = "趋势与告警" }
                }

                if selectedSection == "实时监测" {
                    ThermalPowerPanel()
                    nativeRealtimeCard
                    systemDiskQuickAdvisorBanner
                } else if selectedSection == "趋势与告警" {
                    if let missingNotice = missingIncidentNotice {
                        InlineBanner(
                            title: "该告警时刻的异常快照已不存在",
                            detail: missingNotice,
                            kind: .info,
                            actionTitle: "知道了"
                        ) {
                            missingIncidentNotice = nil
                        }
                    }
                    metricHistoryCard
                    systemAlertTimelineCard
                } else if selectedSection == "内存进程",
                          store.systemSnapshot != nil || !store.memoryProcesses.isEmpty {
                    memoryProcessesCard(store.systemSnapshot)
                    if let snapshot = store.systemSnapshot {
                        CNDetailSection(title: "怎么看内存用量？", summary: "内存压力、交换空间和处理建议", symbol: "memorychip") {
                            memoryAnalysisCard(snapshot)
                        }
                    }
                } else if let snapshot = store.systemSnapshot {
                    deviceOverviewCard(snapshot)

                    LazyVGrid(columns: columns, spacing: 14) {
                        ResourceCard(
                            title: "CPU",
                            symbol: "cpu",
                            value: snapshot.cpuUsage,
                            detail: snapshot.logicalCPUCount.map { CNL10n.format("%d 个逻辑核心", $0) } ?? "核心数未知",
                            tint: CNTheme.accent
                        )
                        ResourceCard(
                            title: "内存",
                            symbol: "memorychip",
                            value: snapshot.memoryUsedPercent,
                            detail: memoryDetail(snapshot),
                            tint: memoryTint(snapshot.memoryPressureLevel)
                        )
                        ResourceCard(
                            title: "磁盘",
                            symbol: "internaldrive",
                            value: realtimeSample?.diskUsedPercent ?? snapshot.diskUsedPercent,
                            detail: (realtimeSample?.diskFreeBytes ?? snapshot.diskFreeBytes)
                                .map { CNL10n.format("可用 %@", CleanNestFormatting.bytes($0)) }
                                ?? "可用空间未知",
                            tint: CNTheme.success
                        )
                        BatteryDiagnosticCard(
                            snapshotLevel: snapshot.batteryLevel,
                            snapshotStatus: snapshot.batteryStatus,
                            probe: store.batteryProbeResult
                        )
                    }

                    systemDiskQuickAdvisorBanner

                    HardwareLongevityCard(
                        snapshot: store.hardwareLongevity,
                        isRefreshing: store.hardwareLongevityIsRefreshing
                    ) {
                        Task { await store.refreshHardwareLongevity(force: true) }
                    }
                } else {
                    EmptyPanel(
                        symbol: "waveform.path.ecg",
                        title: "还没有状态采样",
                        detail: "点击刷新读取一次当前状态。",
                        actionTitle: "读取系统状态"
                    ) {
                        Task { await store.refreshSystemStatus() }
                    }
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
        }
        .onAppear {
            realtimeSample = store.nativeMonitorSample
            applyRequestedProcessNavigationIfNeeded()
            applyRequestedIncidentEventIfNeeded()
            syncPinnedProcessOrder(forceRefresh: true)
            store.setSystemStatusProcessTabVisible(selectedSection == "内存进程")
        }
        .onDisappear {
            isHoveringProcessList = false
            store.setSystemStatusProcessTabVisible(false)
        }
        .onChange(of: selectedSection) { _, newValue in
            realtimeSample = store.nativeMonitorSample
            store.setSystemStatusProcessTabVisible(newValue == "内存进程")
            if newValue == "内存进程" {
                syncPinnedProcessOrder(forceRefresh: expandedMemoryGroupIDs.isEmpty)
            }
        }
        .onChange(of: processSortMode) { _, _ in
            syncPinnedProcessOrder(forceRefresh: true)
        }
        .onChange(of: store.memoryProcesses) { _, _ in
            syncPinnedProcessOrder(forceRefresh: false)
        }
        .onChange(of: expandedMemoryGroupIDs) { _, newExpanded in
            if newExpanded.isEmpty && !isHoveringProcessList && pendingMemoryTermination == nil {
                syncPinnedProcessOrder(forceRefresh: true)
            }
        }
        .onChange(of: store.requestedSystemStatusSection) { _, _ in
            applyRequestedProcessNavigationIfNeeded()
        }
        .onChange(of: store.requestedHighlightedProcessGroupID) { _, _ in
            applyRequestedProcessNavigationIfNeeded()
        }
        .onChange(of: store.requestedIncidentEventID) { _, _ in
            applyRequestedIncidentEventIfNeeded()
        }
        .onReceive(store.nativeMonitorSamplePublisher) { sample in
            switch selectedSection {
            case "实时监测":
                realtimeSample = sample
            case "趋势与告警":
                if store.systemAlertEvents.contains(where: \.isActive) {
                    realtimeSample = sample
                }
            case "内存进程":
                break
            default:
                if realtimeSample?.diskUsedPercent != sample?.diskUsedPercent
                    || realtimeSample?.diskFreeBytes != sample?.diskFreeBytes {
                    realtimeSample = sample
                }
            }
        }
        .alert(item: $pendingMemoryTermination) { pending in
            if pending.force {
                return Alert(
                    title: Text(CNL10n.format("强制结束“%@”？", processDisplayName(pending.process))),
                    message: Text(CNL10n.format("该进程没有在正常请求后退出。强制结束不会给它保存状态的机会，未保存的内容可能丢失。\n\n%@", pending.process.terminationImpact)),
                    primaryButton: .destructive(Text("强制结束")) {
                        Task { await store.terminateMemoryProcess(pending.process, force: true) }
                    },
                    secondaryButton: .cancel(Text("继续等待"))
                )
            }

            return Alert(
                title: Text(CNL10n.format("退出“%@”？", processDisplayName(pending.process))),
                message: Text(CNL10n.format("CleanNest 会先发送正常退出请求；是否保存状态由所属 App 决定。\n\n%@\n\n未保存的内容可能丢失。", pending.process.terminationImpact)),
                primaryButton: .default(Text("发送退出请求")) {
                    Task { await store.terminateMemoryProcess(pending.process, force: false) }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .confirmationDialog(
            "清空告警历史记录？",
            isPresented: $confirmingClearAlerts,
            titleVisibility: .visible
        ) {
            Button("清空记录", role: .destructive) {
                store.clearSystemAlerts()
                showsAllAlertEvents = false
                alertMetricFilter = nil
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("只清空本机保存的告警事件列表，不影响实时监测阈值或资源趋势数据。")
        }
        .onAppear {
            scrollThermalPowerPanelIfRequested(proxy)
        }
        .onChange(of: store.requestedSnapshotScrollTarget) { _, _ in
            scrollThermalPowerPanelIfRequested(proxy)
        }
        .onChange(of: store.focusThermalPowerPanel) { _, focused in
            guard focused else { return }
            selectedSection = "实时监测"
            DispatchQueue.main.async {
                proxy.scrollTo("thermal-power-core", anchor: .top)
                store.focusThermalPowerPanel = false
            }
        }
        }
    }

    private func scrollThermalPowerPanelIfRequested(_ proxy: ScrollViewProxy) {
        guard store.requestedSnapshotScrollTarget == "thermal-power-core" else { return }
        selectedSection = "实时监测"
        DispatchQueue.main.async {
            proxy.scrollTo("thermal-power-core", anchor: .top)
        }
    }

    private var systemDiskQuickAdvisorBanner: some View {
        let usedPct = realtimeSample?.diskUsedPercent ?? store.systemSnapshot?.diskUsedPercent ?? 0
        let freeBytes = realtimeSample?.diskFreeBytes ?? store.systemSnapshot?.diskFreeBytes ?? store.diskFreeBytes
        let tint: Color = usedPct >= 85 ? CNTheme.warning : CNTheme.accent

        return SurfaceCard(tint: tint) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)

                VStack(alignment: .leading, spacing: 3) {
                    if let report = store.spaceAdvisorReport {
                        Text(CNL10n.format(
                            "省空间体检完成：有 %@ 垃圾可放心立清，另有 %@ 闲置大件供你决定去留",
                            CleanNestFormatting.bytes(report.safeImmediateBytes),
                            CleanNestFormatting.bytes(report.reviewableAssetBytes)
                        ))
                        .font(.subheadline.weight(.semibold))
                    } else {
                        Text(CNL10n.format(
                            "本机磁盘当前可用 %@（已占用 %@）· 想知道还能从哪里腾出大空间？",
                            CleanNestFormatting.bytes(freeBytes),
                            CleanNestFormatting.percent(usedPct)
                        ))
                        .font(.subheadline.weight(.semibold))
                    }
                    Text("已联合检查系统缓存、容器与模拟器、AI 助手缓存、安装包、大模型与大软件，每项都写清了来历与能不能删。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                CNCeramicActionButton(
                    title: store.spaceAdvisorReport == nil ? "一键扫描省空间方案" : "查看省空间推荐",
                    symbol: "sparkles.rectangle.stack",
                    disabled: store.spaceAdvisorIsRunning
                ) {
                    store.selection = .spaceAdvisor
                    if store.spaceAdvisorReport == nil, !store.spaceAdvisorIsRunning, !store.isWorking {
                        Task { await store.runSpaceSavingAdvisorScan() }
                    }
                }
            }
        }
    }

    private var hardwareLongevityEntryCard: some View {
        SurfaceCard(title: "电池与硬盘寿命", symbol: "heart.text.square", prominence: .quiet, tint: CNTheme.accent) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    if let longevity = store.hardwareLongevity {
                        let batteryText = longevity.battery.healthPercent.map {
                            CNL10n.format("电池健康度 %.0f%%", $0)
                        } ?? CNL10n.string("未检测到内置电池")
                        let storageText = CNL10n.string(longevity.storage.status.displayName)
                        Text(CNL10n.format("%@ · 硬盘状态：%@", batteryText, storageText))
                            .font(.subheadline.weight(.semibold))
                    } else {
                        Text("电池循环寿命与 NVMe 硬盘健康详情已归并到电脑体检页。")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text("在“电脑与环境体检”中查看完整电池循环、充放电功率、SSD S.M.A.R.T. 指标与健康评分。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    store.selection = .devDoctor
                } label: {
                    Label("前往电脑体检", systemImage: "stethoscope")
                }
                .cnGlassButton()
            }
        }
    }

    private var nativeRealtimeCard: some View {
        SurfaceCard(title: "实时仪表", symbol: "menubar.rectangle", tint: CNTheme.cyan) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(CNL10n.string(store.nativeMonitorDiagnostic))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let sampledAt = realtimeSample?.sampledAt {
                            Text(CNL10n.format("最新样本 %@", sampledAt.formatted(date: .omitted, time: .standard)))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer()
                    StatusPill(
                        text: store.demoMode ? "演示模式" : (store.nativeMonitorIsActive ? "原生采样中" : "已停止"),
                        symbol: store.demoMode ? "theatermasks" : (store.nativeMonitorIsActive ? "dot.radiowaves.left.and.right" : "pause"),
                        style: store.demoMode ? .neutral : (store.nativeMonitorIsActive ? .success : .neutral)
                    )
                }

                if let sample = realtimeSample {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 195), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(MenuBarMetric.allCases) { metric in
                            realtimeMetricCell(metric, sample: sample)
                        }
                    }
                } else if store.menuBarConfiguration.isEnabled {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在等待第一个本机样本…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 70)
                } else {
                    InlineBanner(
                        title: "菜单栏监测已关闭",
                        detail: "在设置中重新开启后，这里会恢复原生采样。",
                        kind: .info
                    )
                }
            }
        }
    }

    private func realtimeMetricCell(
        _ metric: MenuBarMetric,
        sample: NativeMonitorSample
    ) -> some View {
        let healthLevel = sample.healthLevel(
            for: metric,
            thresholds: store.menuBarConfiguration.alertThresholds
        )
        let assessment = sample.healthAssessment(
            for: metric,
            thresholds: store.menuBarConfiguration.alertThresholds
        )
        let tint = healthLevel.highlightColor ?? metric.tint

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: metric.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(metric.displayName)
                    .font(.caption.weight(.semibold))
                if let badgeText = healthLevel.badgeText {
                    HStack(spacing: 3) {
                        Image(systemName: healthLevel.badgeSymbol ?? "exclamationmark")
                        Text(CNL10n.string(badgeText))
                    }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                }
                Spacer()
                MiniTrend(
                    values: store.nativeMonitorHistory.compactMap { $0.value(for: metric) },
                    range: metric.normalizedGraphRange,
                    tint: tint
                )
                .frame(width: 50, height: 19)
            }
            NativeMetricReadingView(
                reading: sample.metricReading(
                    metric,
                    temperatureUnit: store.menuBarConfiguration.temperatureUnit
                ),
                font: .system(size: 16, weight: .semibold)
            )
            .foregroundStyle(healthLevel.highlightColor ?? Color.primary)
            Text(realtimeMetricSubtitle(for: metric, sample: sample))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let assessment, assessment.level != .normal {
                Text(CNL10n.string(assessment.reason))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .padding(11)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    tint.opacity(
                        healthLevel == .normal
                            ? (sample.isAvailable(metric) ? 0.16 : 0.05)
                            : 0.48
                    ),
                    lineWidth: healthLevel == .normal ? 0.7 : 1
                )
        )
        .accessibilityElement(children: .combine)
    }

    private func realtimeMetricSubtitle(
        for metric: MenuBarMetric,
        sample: NativeMonitorSample
    ) -> String {
        let raw = sample.sourceDescription(metric)
        if metric == .battery,
           sample.batteryLevel != nil,
           let status = sample.batteryStatus {
            let localizedStatus = CNL10n.batteryStatus(status)
            if raw == localizedStatus {
                return CNL10n.string("IOKit 电源状态")
            }
            if raw.hasPrefix(localizedStatus + " · ") {
                return String(raw.dropFirst(localizedStatus.count + 3))
            }
        }
        return CNL10n.string(raw)
    }

    private var metricHistoryCard: some View {
        let temperatureSamples = store.metricHistory.filter { $0.temperatureCelsius != nil }
        return SurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 10) {
                        metricHistoryHeaderTitle
                        Spacer()
                        metricHistoryControls
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        metricHistoryHeaderTitle
                        metricHistoryControls
                    }
                }

                if store.metricHistory.isEmpty {
                    InlineBanner(
                        title: "等待连续样本",
                        detail: "CleanNest 每 60 秒在本机记录一次 CPU、内存、磁盘与温度样本。首次启动后稍等片刻即可看到趋势。",
                        kind: .info
                    )
                } else if trendChartMode == .temperature {
                    if temperatureSamples.isEmpty {
                        InlineBanner(
                            title: "当前时间范围没有温度样本",
                            detail: "传感器未返回 CPU 温度或历史样本尚未采集到温度值。",
                            kind: .info
                        )
                    } else {
                        let visibleIncidents = incidentsWithinChartRange(samples: temperatureSamples)
                        Chart {
                            ForEach(temperatureSamples) { sample in
                                if let value = sample.temperatureCelsius {
                                    LineMark(
                                        x: .value(CNL10n.string("时间"), sample.sampledAt),
                                        y: .value(CNL10n.string("温度"), value),
                                        series: .value(CNL10n.string("指标"), CNL10n.string("CPU 温度"))
                                    )
                                    .foregroundStyle(CNTheme.warning)
                                    .interpolationMethod(.catmullRom)
                                }
                            }
                            ForEach(visibleIncidents) { incident in
                                RuleMark(x: .value(CNL10n.string("时间"), incident.capturedAt))
                                    .foregroundStyle(CNTheme.danger.opacity(0.65))
                                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                                    .annotation(position: .top, alignment: .center) {
                                        Circle()
                                            .fill(CNTheme.danger)
                                            .frame(width: 7, height: 7)
                                    }
                            }
                        }
                        .chartYScale(domain: 20...105)
                        .chartYAxisLabel("°C")
                        .chartXScale(range: .plotDimension(padding: 24))
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                                AxisGridLine()
                                AxisTick()
                                AxisValueLabel(collisionResolution: .greedy) {
                                    if let date = value.as(Date.self) {
                                        Text(formattedTrendAxisDate(date))
                                            .font(.caption2.monospacedDigit())
                                            .fixedSize()
                                    }
                                }
                            }
                        }
                        .padding(.trailing, 10)
                        .frame(height: 220)
                        .accessibilityLabel(CNL10n.string("CPU 温度历史趋势图"))
                    }
                    incidentMarkersSection
                    Text("数据仅保存在这台 Mac 的 CleanNest 数据目录中，不包含文件内容，也不会上传。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    let visibleIncidents = incidentsWithinChartRange(samples: store.metricHistory)
                    Chart {
                        ForEach(store.metricHistory) { sample in
                            if let value = sample.cpuUsage {
                                LineMark(
                                    x: .value(CNL10n.string("时间"), sample.sampledAt),
                                    y: .value(CNL10n.string("占用"), value),
                                    series: .value(CNL10n.string("指标"), "CPU")
                                )
                                .foregroundStyle(by: .value(CNL10n.string("指标"), "CPU"))
                                .interpolationMethod(.catmullRom)
                            }
                            if let value = sample.memoryUsedPercent {
                                LineMark(
                                    x: .value(CNL10n.string("时间"), sample.sampledAt),
                                    y: .value(CNL10n.string("占用"), value),
                                    series: .value(CNL10n.string("指标"), CNL10n.string("内存"))
                                )
                                .foregroundStyle(by: .value(CNL10n.string("指标"), CNL10n.string("内存")))
                                .interpolationMethod(.catmullRom)
                            }
                            if let value = sample.diskUsedPercent {
                                LineMark(
                                    x: .value(CNL10n.string("时间"), sample.sampledAt),
                                    y: .value(CNL10n.string("占用"), value),
                                    series: .value(CNL10n.string("指标"), CNL10n.string("磁盘"))
                                )
                                .foregroundStyle(by: .value(CNL10n.string("指标"), CNL10n.string("磁盘")))
                                .interpolationMethod(.catmullRom)
                            }
                        }
                        ForEach(visibleIncidents) { incident in
                            RuleMark(x: .value(CNL10n.string("时间"), incident.capturedAt))
                                .foregroundStyle(CNTheme.danger.opacity(0.65))
                                .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                                .annotation(position: .top, alignment: .center) {
                                    Circle()
                                        .fill(CNTheme.danger)
                                        .frame(width: 7, height: 7)
                                }
                        }
                    }
                    .chartYScale(domain: 0...100)
                    .chartYAxisLabel(CNL10n.string("占用 %"))
                    .chartXScale(range: .plotDimension(padding: 24))
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5)) { value in
                            AxisGridLine()
                            AxisTick()
                            AxisValueLabel(collisionResolution: .greedy) {
                                if let date = value.as(Date.self) {
                                    Text(formattedTrendAxisDate(date))
                                        .font(.caption2.monospacedDigit())
                                        .fixedSize()
                                }
                            }
                        }
                    }
                    .chartLegend(position: .top, alignment: .leading, spacing: 14)
                    .padding(.trailing, 10)
                    .frame(height: 220)
                    .accessibilityLabel(CNL10n.string("CPU、内存与磁盘历史趋势图"))

                    incidentMarkersSection
                    Text("数据仅保存在这台 Mac 的 CleanNest 数据目录中，不包含文件内容，也不会上传。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .sheet(item: $inspectedIncident) { snapshot in
            IncidentFlightRecorderDetailSheet(snapshot: snapshot)
        }
    }

    private func applyRequestedIncidentEventIfNeeded() {
        guard let requestedID = store.requestedIncidentEventID else { return }
        store.requestedIncidentEventID = nil
        selectedSection = "趋势与告警"

        guard let alert = store.systemAlertEvents.first(where: { $0.id == requestedID }) else {
            missingIncidentNotice = CNL10n.string("原告警事件已过期或被清空；CleanNest 不会用当前实时进程冒充历史异常快照。")
            return
        }
        // Match the closest captured incident snapshot within ±10 minutes of the alert timestamp.
        let matched = store.incidentSnapshots.min { lhs, rhs in
            abs(lhs.capturedAt.timeIntervalSince(alert.lastObservedAt))
                < abs(rhs.capturedAt.timeIntervalSince(alert.lastObservedAt))
        }
        if let matched, abs(matched.capturedAt.timeIntervalSince(alert.lastObservedAt)) <= 600 {
            missingIncidentNotice = nil
            inspectedIncident = matched
        } else {
            missingIncidentNotice = CNL10n.format(
                "事件发生于 %@，但当时未捕获快照或快照已按保留策略清理；不会使用当前实时进程充当历史现场。",
                alert.lastObservedAt.formatted(date: .abbreviated, time: .standard)
            )
        }
    }

    private func incidentsWithinChartRange(samples: [MetricSample]) -> [IncidentSnapshot] {
        guard let first = samples.map(\.sampledAt).min(),
              let last = samples.map(\.sampledAt).max() else {
            return []
        }
        return store.incidentSnapshots.filter { incident in
            incident.capturedAt >= first && incident.capturedAt <= last
        }
    }

    @ViewBuilder
    private var incidentMarkersSection: some View {
        let recentIncidents = Array(store.incidentSnapshots.suffix(8).reversed())
        if !recentIncidents.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.badge.exclamationmark")
                        .foregroundStyle(CNTheme.danger)
                    Text(CNL10n.format("异常黑匣子锚点（点击回放 · 共 %d 条）", store.incidentSnapshots.count))
                        .font(.caption.weight(.semibold))
                    Spacer()
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recentIncidents) { incident in
                            Button {
                                inspectedIncident = incident
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(CNTheme.danger)
                                        .frame(width: 6, height: 6)
                                    Text(incident.capturedAt.formatted(date: .omitted, time: .shortened))
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                    Text(CNL10n.string(incident.trigger.displayName))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(CNTheme.danger.opacity(0.10), in: Capsule())
                                .overlay(Capsule().stroke(CNTheme.danger.opacity(0.26), lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                            .help(incident.triggerSummary)
                            .accessibilityLabel(CNL10n.format(
                                "回放异常黑匣子：%@，%@",
                                incident.capturedAt.formatted(date: .abbreviated, time: .shortened),
                                incident.triggerSummary
                            ))
                        }
                    }
                }
            }
            .padding(10)
            .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        } else {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(CNTheme.success)
                VStack(alignment: .leading, spacing: 2) {
                    Text("异常时刻黑匣子待命中")
                        .font(.caption.weight(.semibold))
                    Text("仅在内存压力跃升、5 分钟 Swap 净增 ≥ 4 GiB 或高温告警时自动抓拍 Top 6 脱敏快照。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(CNTheme.surfaceSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var metricHistoryHeaderTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Label("资源趋势", systemImage: "chart.xyaxis.line")
                    .font(.headline)
                StatusPill(
                    text: store.metricsSamplingIsActive ? "持续采样" : "等待引擎",
                    symbol: store.metricsSamplingIsActive ? "dot.radiowaves.left.and.right" : "pause",
                    style: store.metricsSamplingIsActive ? .success : .neutral
                )
                .fixedSize()
            }
            Text(CNL10n.metricsDiagnostic(store.metricsDiagnostic))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func formattedTrendAxisDate(_ date: Date) -> String {
        switch store.metricHistoryRange {
        case .hour, .day:
            return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        case .week, .month:
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private var metricHistoryControls: some View {
        HStack(spacing: 10) {
            Picker("图表内容", selection: $trendChartMode) {
                ForEach(TrendChartMode.allCases) { mode in
                    Text(CNL10n.string(mode.rawValue)).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .tint(nil)
            .frame(width: 164)
            Picker("时间范围", selection: Binding(
                get: { store.metricHistoryRange },
                set: { newRange in
                    guard newRange != store.metricHistoryRange else { return }
                    DispatchQueue.main.async {
                        Task { await store.setMetricHistoryRange(newRange) }
                    }
                }
            )) {
                Text("1 小时").tag(MetricHistoryRange.hour)
                Text("24 小时").tag(MetricHistoryRange.day)
                Text("7 天").tag(MetricHistoryRange.week)
                Text("30 天").tag(MetricHistoryRange.month)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .tint(nil)
            .frame(width: 260)
        }
    }

    private var filteredAlertEvents: [SystemAlertEvent] {
        guard let filter = alertMetricFilter else { return store.systemAlertEvents }
        return store.systemAlertEvents.filter { $0.metric == filter }
    }

    private var systemAlertTimelineCard: some View {
        let hasActiveAlert = store.systemAlertEvents.contains(where: \.isActive)
        let filtered = filteredAlertEvents
        let visibleEvents = showsAllAlertEvents ? filtered : Array(filtered.prefix(8))
        let trackedMetrics: [MenuBarMetric] = [.temperature, .memory, .disk, .fan, .battery]
        return SurfaceCard(title: "告警时间线", symbol: "bell.and.waves.left.and.right", tint: CNTheme.warning) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Text("只记录温度、电池、内存压力、磁盘余量和风扇高负载的异常、峰值与恢复；CPU、GPU 和网络繁忙不会被当成故障。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    if !store.systemAlertEvents.isEmpty {
                        Button("清空记录…", role: .destructive) {
                            confirmingClearAlerts = true
                        }
                        .controlSize(.small)
                    }
                    StatusPill(
                        text: hasActiveAlert
                            ? "有持续异常"
                            : "当前无异常",
                        symbol: hasActiveAlert
                            ? "exclamationmark"
                            : "checkmark",
                        style: hasActiveAlert
                            ? .warning
                            : .success
                    )
                }

                if !store.systemAlertEvents.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            alertFilterChip(title: CNL10n.format("全部（%d）", store.systemAlertEvents.count), metric: nil)
                            ForEach(trackedMetrics, id: \.self) { metric in
                                let count = store.systemAlertEvents.reduce(0) { $0 + ($1.metric == metric ? 1 : 0) }
                                if count > 0 {
                                    alertFilterChip(title: CNL10n.format("%@（%d）", metric.displayName, count), metric: metric)
                                }
                            }
                        }
                    }
                }

                if store.systemAlertEvents.isEmpty {
                    InlineBanner(
                        title: "还没有告警记录",
                        detail: "这是正常状态。达到你在设置中保存的阈值后，这里才会开始计时并说明变色原因。",
                        kind: .success
                    )
                } else if visibleEvents.isEmpty {
                    InlineBanner(
                        title: "当前筛选下没有告警记录",
                        detail: "切换回“全部”即可查看其他指标的历史记录。",
                        kind: .info
                    )
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(visibleEvents.enumerated()), id: \.element.id) { index, event in
                            systemAlertRow(event)
                            if index < visibleEvents.count - 1 {
                                Divider().padding(.leading, 45)
                            }
                        }
                    }
                    if filtered.count > 8 {
                        Button(showsAllAlertEvents
                            ? "收起至最近 8 条"
                            : CNL10n.format("显示全部 %d 条告警", filtered.count)) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showsAllAlertEvents.toggle()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(CNTheme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                    }
                }

                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(CNTheme.success)
                    Text("历史只保存在本机，不记录网络地址、访问内容或流量正文；睡眠和退出期间不会虚增持续时间。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func alertFilterChip(title: String, metric: MenuBarMetric?) -> some View {
        let isSelected = alertMetricFilter == metric
        return Button {
            alertMetricFilter = metric
            showsAllAlertEvents = false
        } label: {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isSelected ? CNTheme.accent.opacity(0.14) : CNTheme.surfaceSubtle.opacity(0.65),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private func systemAlertRow(_ event: SystemAlertEvent) -> some View {
        let tint = event.level.highlightColor ?? event.metric.tint
        return HStack(alignment: .top, spacing: 11) {
            CNIconTile(symbol: event.metric.symbol, tint: tint, size: 34)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(event.metric.displayName)
                        .font(.subheadline.weight(.semibold))
                    StatusPill(
                        text: event.isActive ? "持续中" : "已恢复",
                        symbol: event.isActive ? "waveform.path" : "checkmark",
                        style: event.isActive ? event.level.badgeStyle : .success
                    )
                    .controlSize(.mini)
                }
                Text(event.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(CNL10n.format("峰值：%@ · 持续 %@", event.peakDescription, alertDuration(event.duration(at: realtimeSample?.sampledAt ?? Date()))))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 8)
            Text(event.startedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private func alertDuration(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds.rounded()))
        if value >= 3_600 { return CNL10n.format("%@ 小时 %@ 分", String(describing: value / 3_600), String(describing: (value % 3_600) / 60)) }
        if value >= 60 { return CNL10n.format("%@ 分 %@ 秒", String(describing: value / 60), String(describing: value % 60)) }
        return CNL10n.format("%@ 秒", String(describing: value))
    }

    private func memoryAnalysisCard(_ snapshot: SystemSnapshot) -> some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Label("内存解读", systemImage: "memorychip")
                        .font(.headline)
                        .foregroundStyle(CNTheme.accent)
                    Spacer()
                    if let analysis = store.memoryAnalysis {
                        StatusPill(
                            text: analysis.title,
                            symbol: memoryStatusSymbol(analysis.level),
                            style: memoryStatusStyle(analysis.level)
                        )
                    } else {
                        StatusPill(text: "等待解读", symbol: "questionmark", style: .neutral)
                    }
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 132), spacing: 10)],
                    spacing: 10
                ) {
                    memoryMetric("已使用", bytes: snapshot.memoryUsedBytes)
                    memoryMetric("可用", bytes: snapshot.memoryAvailableBytes)
                    memoryMetric("系统缓存", bytes: snapshot.memoryCachedBytes)
                    memoryMetric("已压缩", bytes: snapshot.memoryCompressedBytes)
                    memoryMetric(
                        "交换空间",
                        bytes: snapshot.memorySwapUsedBytes,
                        detail: memoryTotalDetail(snapshot.memorySwapTotalBytes)
                    )
                }

                if let analysis = store.memoryAnalysis {
                    Text(CNL10n.memoryAnalysisText(analysis.detail))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)

                    if !analysis.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(analysis.notes, id: \.self) { note in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "info.circle")
                                        .foregroundStyle(CNTheme.accent)
                                        .padding(.top, 1)
                                    Text(CNL10n.memoryAnalysisText(note))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                } else {
                    Text("已读取内存容量，但还没有足够数据判断当前压力。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    Label("“已使用”较高不等于故障", systemImage: "checkmark.shield")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CNTheme.success)
                    Text("macOS 会主动使用空闲内存做缓存，需要时会自动释放。交换空间已有占用，也不等于此刻仍在频繁换页；应结合内存压力和连续采样判断。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func applyRequestedProcessNavigationIfNeeded() {
        let requestedSection = store.requestedSystemStatusSection
        let requestedSort = store.requestedProcessSortMode
        let groupID = store.requestedHighlightedProcessGroupID
        if let requestedSection {
            selectedSection = requestedSection
        }
        if let requestedSort {
            processSortMode = requestedSort
        }
        if let groupID {
            highlightedMemoryGroupID = groupID
            expandedMemoryGroupIDs.insert(groupID)
            showsAllMemoryProcesses = true
        }
        if requestedSection != nil || requestedSort != nil || groupID != nil {
            DispatchQueue.main.async {
                if store.requestedSystemStatusSection == requestedSection {
                    store.requestedSystemStatusSection = nil
                }
                if store.requestedProcessSortMode == requestedSort {
                    store.requestedProcessSortMode = nil
                }
                if store.requestedHighlightedProcessGroupID == groupID {
                    store.requestedHighlightedProcessGroupID = nil
                }
            }
        }
    }

    private var isProcessOrderFrozen: Bool {
        !expandedMemoryGroupIDs.isEmpty
            || isHoveringProcessList
            || pendingMemoryTermination != nil
            || store.terminatingMemoryProcessID != nil
    }

    private func syncPinnedProcessOrder(forceRefresh: Bool) {
        let liveGroups = MemoryApplicationGrouper.groups(
            store.memoryProcesses,
            sortedBy: processSortMode
        )
        let shouldFreeze = !forceRefresh && isProcessOrderFrozen
        let stabilized = ProcessGroupOrderStabilizer.stabilize(
            liveGroups: liveGroups,
            pinnedGroupOrder: pinnedProcessGroupOrder,
            pinnedProcessOrderByGroup: pinnedProcessOrderByGroup,
            freezeOrder: shouldFreeze
        )
        if pinnedProcessGroupOrder != stabilized.groupOrder {
            pinnedProcessGroupOrder = stabilized.groupOrder
        }
        if pinnedProcessOrderByGroup != stabilized.processOrderByGroup {
            pinnedProcessOrderByGroup = stabilized.processOrderByGroup
        }
    }

    private func memoryProcessesCard(_ snapshot: SystemSnapshot?) -> some View {
        let liveGroups = MemoryApplicationGrouper.groups(
            store.memoryProcesses,
            sortedBy: processSortMode
        )
        let allGroups = ProcessGroupOrderStabilizer.stabilize(
            liveGroups: liveGroups,
            pinnedGroupOrder: pinnedProcessGroupOrder,
            pinnedProcessOrderByGroup: pinnedProcessOrderByGroup,
            freezeOrder: isProcessOrderFrozen
        ).groups
        let groups = showsAllMemoryProcesses
            ? allGroups
            : Array(allGroups.prefix(10))

        return SurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 10) {
                        processCardHeaderTitle
                        Spacer(minLength: 10)
                        processCardHeaderControls(snapshot: snapshot)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        processCardHeaderTitle
                        processCardHeaderControls(snapshot: snapshot)
                    }
                }

                if !expandedMemoryGroupIDs.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(CNTheme.accent)
                        Text("展开期间已锁定列表顺序，数值仍实时更新。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if let message = store.memoryProcessMessage,
                   store.forceTerminationProcessID == nil {
                    InlineBanner(
                        title: store.memoryProcessMessageIsWarning ? "操作没有完成" : "进程状态已更新",
                        detail: message,
                        kind: store.memoryProcessMessageIsWarning ? .warning : .success
                    )
                }

                if groups.isEmpty {
                    InlineBanner(
                        title: "还没有进程数据",
                        detail: "点击页面右上角的“刷新”，重新探测当前 CPU 与内存占用。",
                        kind: .info
                    )
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            memoryApplicationGroupRow(group)
                            if index < groups.count - 1 {
                                Divider().padding(.leading, 48)
                            }
                        }
                    }
                    .onHover { hovering in
                        isHoveringProcessList = hovering
                        if !hovering && expandedMemoryGroupIDs.isEmpty && pendingMemoryTermination == nil {
                            syncPinnedProcessOrder(forceRefresh: true)
                        }
                    }

                    if allGroups.count > 10 {
                        Button(showsAllMemoryProcesses ? "只显示前 10 个 App" : CNL10n.format("显示全部 %@ 个 App", String(describing: allGroups.count))) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showsAllMemoryProcesses.toggle()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(CNTheme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    private var processCardHeaderTitle: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(
                processSortMode == .cpu ? "CPU 占用较高的应用" : "内存占用较高的应用",
                systemImage: processSortMode == .cpu ? "cpu" : "square.stack.3d.up"
            )
            .font(.headline)
            Text("按所属 App 汇总，支持切换内存足迹或实时 CPU% 排序；退出风险仍逐个确认，不提供整组强制结束。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func processCardHeaderControls(snapshot: SystemSnapshot?) -> some View {
        HStack(spacing: 8) {
            Picker("进程排序", selection: $processSortMode) {
                Text("按内存").tag(ProcessSortMode.memory)
                Text("按 CPU").tag(ProcessSortMode.cpu)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .tint(nil)
            .frame(width: 152)

            if let count = snapshot?.processCount {
                StatusPill(
                    text: CNL10n.format("已探测 %d 个进程", count),
                    symbol: "dot.radiowaves.left.and.right",
                    style: .neutral
                )
            }
        }
    }

    private func memoryApplicationGroupRow(_ group: MemoryApplicationGroup) -> some View {
        let isExpanded = expandedMemoryGroupIDs.contains(group.id)
        let isHighlighted = highlightedMemoryGroupID == group.id
        let footprint = group.physicalFootprintBytes > 0
            ? group.physicalFootprintBytes
            : group.residentBytes
        let memoryText = CleanNestFormatting.memoryBytes(footprint)
        let cpuText = group.cpuPercent.map { CNL10n.format("CPU %@", CleanNestFormatting.cpuPercent($0)) }

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if isExpanded {
                        expandedMemoryGroupIDs.remove(group.id)
                    } else {
                        expandedMemoryGroupIDs.insert(group.id)
                    }
                    if isHighlighted {
                        highlightedMemoryGroupID = nil
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    memoryGroupIcon(group)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(CNL10n.format("%d 个进程", group.processes.count)
                             + (group.protectedProcessCount > 0 ? CNL10n.format(" · %@ 个受保护", String(describing: group.protectedProcessCount)) : ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 2) {
                        if processSortMode == .cpu {
                            Text(CleanNestFormatting.cpuPercent(group.cpuPercent))
                                .font(.subheadline.weight(.semibold))
                                .monospacedMetric()
                                .foregroundStyle(CNTheme.accent)
                            Text(memoryText)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Text(memoryText)
                                .font(.subheadline.weight(.semibold))
                                .monospacedMetric()
                                .foregroundStyle(.primary)
                            if let cpuText {
                                Text(cpuText)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, isHighlighted ? 8 : 0)
                .padding(.vertical, isHighlighted ? 6 : 0)
                .background(
                    isHighlighted ? CNTheme.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                cpuText.map {
                    CNL10n.format("%@，%d 个进程，近似内存足迹 %@，%@", group.displayName, group.processes.count, memoryText, $0)
                } ?? CNL10n.format("%@，%d 个进程，近似内存足迹 %@", group.displayName, group.processes.count, memoryText)
            )
            .accessibilityHint(isExpanded ? "收起进程" : "展开进程并逐个查看退出风险")

            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(Array(group.processes.enumerated()), id: \.element.id) { index, process in
                        memoryProcessRow(process)
                            .padding(.leading, 18)
                        if index < group.processes.count - 1 {
                            Divider().padding(.leading, 64)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 8)
    }

    private func memoryProcessRow(_ process: MemoryProcessSnapshot) -> some View {
        let identifier = process.id
        let isTerminating = store.terminatingMemoryProcessID == identifier
        let requiresForce = store.forceTerminationProcessID == identifier

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: process.applicationName == nil ? "gearshape.2.fill" : "app.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(process.canTerminate ? CNTheme.accent : .secondary)
                    .frame(width: 34, height: 34)
                    .background(
                        (process.canTerminate ? CNTheme.accent : Color.secondary).opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 9)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(processDisplayName(process))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(processIdentity(process))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(CNL10n.processPurpose(process.purpose))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                VStack(alignment: .trailing, spacing: 3) {
                    if processSortMode == .cpu {
                        Text(CleanNestFormatting.cpuPercent(process.cpuPercent))
                            .font(.subheadline.weight(.semibold))
                            .monospacedMetric()
                            .foregroundStyle(CNTheme.accent)
                        Text(approximateFootprint(process))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text(approximateFootprint(process))
                            .font(.subheadline.weight(.semibold))
                            .monospacedMetric()
                        if let cpu = process.cpuPercent {
                            Text(CNL10n.format("CPU %@", CleanNestFormatting.cpuPercent(cpu)))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Text(CNL10n.string("近似内存足迹"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minWidth: 96, alignment: .trailing)

                memoryProcessAction(process, isTerminating: isTerminating, requiresForce: requiresForce)
                    .frame(minWidth: 104, alignment: .trailing)
            }

            if requiresForce {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(CNTheme.warning)
                        .padding(.top, 1)
                    Text(store.memoryProcessMessage ?? "进程没有在正常请求后退出。它可能正在保存数据、没有响应，或已被所属 App 重新启动。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.leading, 46)
            }
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func memoryProcessAction(
        _ process: MemoryProcessSnapshot,
        isTerminating: Bool,
        requiresForce: Bool
    ) -> some View {
        if let reason = process.protectionReason ?? (process.canTerminate ? nil : "受保护进程") {
            StatusPill(text: reason, symbol: "lock.fill", style: .neutral)
                .help(CNL10n.string(reason))
        } else if isTerminating {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(requiresForce ? "正在强制结束…" : "正在请求退出…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if requiresForce {
            Button("强制结束…", role: .destructive) {
                pendingMemoryTermination = PendingMemoryTermination(process: process, force: true)
            }
            .controlSize(.small)
            .disabled(store.isWorking || store.terminatingMemoryProcessID != nil)
            .accessibilityLabel(CNL10n.format("强制结束 %@（PID %@）", processDisplayName(process), String(process.pid)))
        } else {
            Button("退出…") {
                pendingMemoryTermination = PendingMemoryTermination(process: process, force: false)
            }
            .controlSize(.small)
            .disabled(store.isWorking || store.terminatingMemoryProcessID != nil)
            .accessibilityLabel(CNL10n.format("退出 %@（PID %@）", processDisplayName(process), String(process.pid)))
        }
    }

    @ViewBuilder
    private func memoryGroupIcon(_ group: MemoryApplicationGroup) -> some View {
        if let appIcon = resolvedAppIcon(for: group) {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            let isSystemLike = group.protectedProcessCount == group.processes.count
                || group.displayName.hasPrefix("com.apple.")
            Image(systemName: isSystemLike ? "gearshape.2.fill" : "terminal.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isSystemLike ? Color.secondary : CNTheme.accent)
                .frame(width: 34, height: 34)
                .background(
                    (isSystemLike ? Color.secondary : CNTheme.accent).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
        }
    }

    private func resolvedAppIcon(for group: MemoryApplicationGroup) -> NSImage? {
        guard let bundlePath = group.applicationBundlePath,
              FileManager.default.fileExists(atPath: bundlePath) else { return nil }
        return ApplicationIconCache.icon(forPath: bundlePath)
    }

    private func memoryMetric(_ title: String, bytes: Int64?, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(CNL10n.string(title))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(bytes.map(CleanNestFormatting.memoryBytes) ?? "—")
                .font(.system(size: 16, weight: .semibold))
                .tracking(-0.2)
                .monospacedMetric()
            Text(CNL10n.string(detail ?? (bytes == nil ? "未能读取" : "当前采样")))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
        .padding(10)
        .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(CNTheme.divider, lineWidth: 0.6))
    }

    private func memoryTotalDetail(_ total: Int64?) -> String {
        total.map { CNL10n.format("总计 %@", CleanNestFormatting.memoryBytes($0)) } ?? "总量未能读取"
    }

    private func processDisplayName(_ process: MemoryProcessSnapshot) -> String {
        guard let applicationName = process.applicationName,
              !applicationName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return process.name
        }
        return applicationName
    }

    private func processIdentity(_ process: MemoryProcessSnapshot) -> String {
        let name = processDisplayName(process)
        if name == process.name {
            return "PID \(process.pid)"
        }
        return "\(process.name) · PID \(process.pid)"
    }

    private func approximateFootprint(_ process: MemoryProcessSnapshot) -> String {
        let bytes = process.physicalFootprintBytes > 0
            ? process.physicalFootprintBytes
            : process.residentBytes
        return CleanNestFormatting.memoryBytes(bytes)
    }

    private func memoryTint(_ level: MemoryPressureLevel) -> Color {
        switch level {
        case .normal: return CNTheme.success
        case .warning: return CNTheme.warning
        case .critical: return CNTheme.danger
        case .unknown: return CNTheme.accent
        }
    }

    private func memoryStatusStyle(_ level: MemoryPressureLevel) -> StatusPill.Style {
        switch level {
        case .normal: return .success
        case .warning: return .warning
        case .critical: return .danger
        case .unknown: return .neutral
        }
    }

    private func memoryStatusSymbol(_ level: MemoryPressureLevel) -> String {
        switch level {
        case .normal: return "checkmark"
        case .warning: return "exclamationmark"
        case .critical: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark"
        }
    }

    private func deviceOverviewCard(_ snapshot: SystemSnapshot) -> some View {
        let hardware = HostHardwareSummary.current
        let thermal = realtimeSample?.thermalState ?? .nominal
        return SurfaceCard(
            title: "本机硬件与运行概况",
            symbol: "laptopcomputer",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 14) {
                    CNIconTile(symbol: "desktopcomputer", tint: CNTheme.accent, size: 46)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(hardware.chipModel)
                            .font(.system(size: 19, weight: .semibold))
                            .tracking(-0.35)
                        Text("\(snapshot.host) · \(hardware.hardwareModel) · \(hardware.osVersion)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 10)
                    StatusPill(
                        text: thermalStatusLabel(thermal),
                        symbol: thermal == .nominal ? "checkmark.shield" : "thermometer.high",
                        style: thermal == .nominal ? .success : (thermal == .fair ? .warning : .danger)
                    )
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 190), spacing: 10)],
                    spacing: 10
                ) {
                    statusSummaryRow(
                        label: "处理器与内存",
                        value: CNL10n.format("%d 核 · %@", snapshot.logicalCPUCount ?? hardware.logicalCPUCount, CleanNestFormatting.memoryBytes(snapshot.memoryTotalBytes ?? hardware.physicalMemoryBytes)),
                        symbol: "cpu"
                    )
                    statusSummaryRow(
                        label: "运行时间",
                        value: snapshot.uptime ?? "—",
                        symbol: "clock"
                    )
                    statusSummaryRow(
                        label: "散热与风扇",
                        value: deviceFanSummary,
                        symbol: "fan"
                    )
                    statusSummaryRow(
                        label: "活跃进程与采样",
                        value: snapshot.processCount.map {
                            CNL10n.format("%d 进程 · %@", $0, snapshot.sampledAt.formatted(date: .omitted, time: .shortened))
                        } ?? snapshot.sampledAt.formatted(date: .omitted, time: .standard),
                        symbol: "dot.radiowaves.left.and.right"
                    )
                }
            }
        }
    }

    private var deviceFanSummary: String {
        guard let sample = realtimeSample else { return CNL10n.string("等待实时采样") }
        if sample.fanCount == 0 { return CNL10n.string("无风扇静音设计") }
        guard let count = sample.fanCount, let rpm = sample.fanRPM else {
            return CNL10n.string("硬件未返回风扇计数")
        }
        if rpm <= 0 {
            return CNL10n.format("%d 个风扇 · 静音停转（0 RPM）", count)
        }
        return CNL10n.format("%d 个风扇 · %d RPM", count, Int(rpm.rounded()))
    }

    private func thermalStatusLabel(_ state: NativeThermalState) -> String {
        switch state {
        case .nominal: return CNL10n.string("热状态正常")
        case .fair: return CNL10n.string("热状态需留意")
        case .serious: return CNL10n.string("热状态严重")
        case .critical: return CNL10n.string("热状态临界")
        case .unknown: return CNL10n.string("只读检查")
        }
    }

    private func statusSummaryRow(label: String, value: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(CNTheme.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.string(label)).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CNTheme.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(CNTheme.divider.opacity(0.7), lineWidth: 0.6))
    }

    private func memoryDetail(_ snapshot: SystemSnapshot) -> String {
        guard let used = snapshot.memoryUsedBytes, let total = snapshot.memoryTotalBytes else { return "容量未知" }
        return "\(CleanNestFormatting.memoryBytes(used)) / \(CleanNestFormatting.memoryBytes(total))"
    }
}

private struct PendingMemoryTermination: Identifiable {
    let id = UUID()
    let process: MemoryProcessSnapshot
    let force: Bool
}

private struct ResourceCard: View {
    let title: String
    let symbol: String
    let value: Double?
    let detail: String
    let tint: Color

    private var fraction: Double {
        min(1, max(0, (value ?? 0) / 100))
    }

    var body: some View {
        SurfaceCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(CNL10n.string(title), systemImage: symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(CleanNestFormatting.percent(value))
                        .font(.system(size: 25, weight: .semibold))
                        .tracking(-0.45)
                        .monospacedMetric()
                    Text(CNL10n.string(detail))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Capsule().fill(tint).frame(width: max(5, proxy.size.width * fraction))
                }
            }
            .frame(height: 7)
        }
    }
}

private struct BatteryDiagnosticCard: View {
    let snapshotLevel: Double?
    let snapshotStatus: String?
    let probe: BatteryProbeResult

    private var level: Double? {
        if probe.availability == .present { return probe.level ?? snapshotLevel }
        if probe.availability == .unreadable { return snapshotLevel }
        return nil
    }

    private var title: String {
        switch probe.availability {
        case .present: return probe.status
        case .noInternalBattery: return "没有内置电池"
        case .unreadable:
            return snapshotStatus.map(CNL10n.batteryStatus) ?? "读取失败"
        }
    }

    private var detail: String {
        if probe.availability == .unreadable, snapshotLevel != nil {
            return "系统电源接口读取失败；当前数值来自内置原生监测器。"
        }
        return probe.detail
    }

    private var tint: Color {
        switch probe.availability {
        case .present: return CNTheme.accent
        case .noInternalBattery: return CNTheme.success
        case .unreadable: return CNTheme.warning
        }
    }

    var body: some View {
        SurfaceCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Label("电池", systemImage: probe.availability == .noInternalBattery ? "desktopcomputer" : "battery.75percent")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(level.map { CleanNestFormatting.percent($0) } ?? "—")
                        .font(.system(size: 25, weight: .semibold))
                        .tracking(-0.45)
                        .monospacedMetric()
                    Text(title)
                        .font(.caption.weight(.medium))
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            if let level {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.12))
                        Capsule().fill(tint).frame(width: max(5, proxy.size.width * min(1, max(0, level / 100))))
                    }
                }
                .frame(height: 7)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(CNL10n.format("电池，%@，%@", title, detail))
    }
}

struct MaintenanceView: View {
    @EnvironmentObject private var store: AppStore
    @State private var pendingAction: MaintenanceAction?
    @State private var selectedAction: MaintenanceAction = .quickLook
    @State private var technicalDetailContent: String?

    private var latestMaintenanceRecord: MaintenanceRunRecord? {
        store.maintenanceHistory.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(
                    title: "系统维护",
                    subtitle: "选择遇到的问题，先诊断，再决定是否修复。"
                ) {
                    HStack(spacing: 8) {
                        CNCeramicActionButton(
                            title: "全部只读诊断",
                            symbol: "stethoscope",
                            disabled: store.isWorking || store.maintenanceIsBusy
                        ) {
                            store.startDiagnoseAllMaintenance()
                        }
                        StatusPill(
                            text: CNL10n.format("%d 项本机任务", MaintenanceAction.allCases.count),
                            symbol: "checkmark.shield",
                            style: .success
                        )
                    }
                }

                if let activeStageText = activeMaintenanceStageText {
                    maintenanceStageBanner(activeStageText)
                }

                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                        ForEach(MaintenanceAction.allCases) { action in
                            let evidence = store.maintenanceEvidence[action]
                            Button { selectedAction = action } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: action.symbolName).foregroundStyle(CNTheme.accent).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(CNL10n.string(action.symptom)).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                        HStack(spacing: 6) {
                                            Text(CNL10n.string(action.displayName)).font(.caption).foregroundStyle(.secondary)
                                            if let evidence {
                                                Text("·")
                                                    .font(.caption2)
                                                    .foregroundStyle(.tertiary)
                                                Text(CNL10n.maintenanceText(evidence.state.title))
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(evidenceColor(evidence.state))
                                            }
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    if selectedAction == action { Image(systemName: "checkmark.circle.fill").foregroundStyle(CNTheme.accent) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 45, alignment: .leading)
                                .padding(12)
                                .background(selectedAction == action ? CNTheme.accent.opacity(0.09) : CNTheme.surface.opacity(0.5),
                                            in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .accessibilityValue(selectedAction == action ? CNL10n.string("已选中") : "")
                        }
                    }
                    SurfaceCard {
                        maintenanceRow(selectedAction)
                    }
                }

                if let latestMaintenanceRecord {
                    latestResult(latestMaintenanceRecord)
                }

                if !store.maintenanceHistory.isEmpty {
                    CNDetailSection(
                        title: "前后 PID 复核账本",
                        summary: CNL10n.format("最近 %d 条维护记录（上限 40 条）", store.maintenanceHistory.count),
                        symbol: "list.bullet.rectangle"
                    ) {
                        maintenanceLedgerList
                    }
                }

                CNDetailSection(title: "维护会做什么？", summary: "不删除个人文件；每次只运行一项", symbol: "info.circle") {
                    scopePanel
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
        }
        .alert(item: $pendingAction) { action in
            Alert(
                title: Text(CNL10n.format("执行“%@”？", CNL10n.string(action.displayName))),
                message: Text(confirmationMessage(action)),
                primaryButton: .default(Text("确认运行")) {
                    store.startRunMaintenance(action)
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .sheet(
            isPresented: Binding(
                get: { technicalDetailContent != nil },
                set: { if !$0 { technicalDetailContent = nil } }
            )
        ) {
            TechnicalDetailSheet(detail: technicalDetailContent ?? store.lastTechnicalDetail)
        }
    }

    private var activeMaintenanceStageText: String? {
        switch store.maintenanceStage {
        case .diagnosing(let action):
            return CNL10n.format("正在只读检查%@…", CNL10n.string(action.displayName))
        case .executing(let action):
            return CNL10n.format("正在%@…", CNL10n.string(action.displayName))
        case .verifying(let action):
            return CNL10n.format("正在复核%@是否恢复…", CNL10n.string(action.displayName))
        case .idle, .ready, .finished:
            return nil
        }
    }

    private func maintenanceStageBanner(_ stageText: String) -> some View {
        SurfaceCard(prominence: .quiet, tint: CNTheme.accent) {
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stageText)
                        .font(.subheadline.weight(.medium))
                    Text("只操作当前用户会话的界面服务，不会删除个人文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") {
                    store.cancelMaintenance()
                }
                .cnGlassButton()
                .controlSize(.small)
            }
        }
    }

    private var scopePanel: some View {
        SurfaceCard(prominence: .prominent, tint: CNTheme.mint) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 18) {
                    CNIconTile(symbol: "wrench.and.screwdriver.fill", tint: CNTheme.mint, size: 46)
                    scopeText
                    Spacer(minLength: 12)
                    scopeFacts
                }
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 13) {
                        CNIconTile(symbol: "wrench.and.screwdriver.fill", tint: CNTheme.mint, size: 42)
                        scopeText
                    }
                    scopeFacts
                }
            }
        }
    }

    private var scopeText: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("这不是加速器")
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.25)
            Text("只重建预览缓存，或重启出现异常的 macOS 界面服务。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var scopeFacts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                scopeFact("不删除文件", symbol: "trash.slash")
                scopeFact("不需要管理员密码", symbol: "person.badge.key")
                scopeFact("每次只运行一项", symbol: "1.circle")
            }
            VStack(alignment: .leading, spacing: 8) {
                scopeFact("不删除文件", symbol: "trash.slash")
                scopeFact("不需要管理员密码", symbol: "person.badge.key")
                scopeFact("每次只运行一项", symbol: "1.circle")
            }
        }
    }

    private func scopeFact(_ text: String, symbol: String) -> some View {
        Label(CNL10n.string(text), systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule())
    }

    private func maintenanceRow(_ action: MaintenanceAction) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 13) {
                maintenanceIcon(action)
                maintenanceDetails(action)
                    .frame(minWidth: 360, maxWidth: .infinity, alignment: .leading)
                maintenanceControls(action)
                    .frame(width: 184, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    maintenanceIcon(action)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(CNL10n.string(action.displayName))
                                .font(.headline)
                            interruptionStatus(action)
                        }
                        Text(CNL10n.string(action.symptom))
                            .font(.subheadline.weight(.medium))
                    }
                }
                maintenanceDetails(action, includesTitle: false)
                maintenanceControls(action, horizontal: true)
            }
        }
        .padding(.vertical, 13)
    }

    private func maintenanceIcon(_ action: MaintenanceAction) -> some View {
        CNIconTile(symbol: action.symbolName, tint: CNTheme.accent, size: 40)
    }

    private func maintenanceDetails(
        _ action: MaintenanceAction,
        includesTitle: Bool = true
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if includesTitle {
                HStack(spacing: 8) {
                    Text(CNL10n.string(action.displayName))
                        .font(.headline)
                    interruptionStatus(action)
                }
                Text(CNL10n.string(action.symptom))
                    .font(.subheadline.weight(.medium))
            }
            maintenanceDetailLine(symbol: "arrow.triangle.2.circlepath", text: action.effect)
            maintenanceDetailLine(symbol: "checkmark.shield", text: action.safetyNote)
            if let evidence = store.maintenanceEvidence[action] {
                evidenceSummary(evidence)
            } else {
                Label("尚未诊断；先做只读检查，不会重启服务。", systemImage: "magnifyingglass")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func evidenceSummary(_ evidence: MaintenanceEvidence) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: evidenceSymbol(evidence.state))
                Text(CNL10n.maintenanceText(evidence.state.title))
                    .fontWeight(.semibold)
                Text(CleanNestFormatting.relativePastTime(from: evidence.checkedAt))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(evidenceColor(evidence.state))
            Text(CNL10n.maintenanceText(evidence.headline))
                .foregroundStyle(.primary)
            Text(CNL10n.maintenanceText(evidence.detail))
                .foregroundStyle(.secondary)
            if let note = evidence.supplementaryNote, !note.isEmpty {
                Text(CNL10n.maintenanceText(note))
                    .foregroundStyle(CNTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(evidenceColor(evidence.state).opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .stroke(evidenceColor(evidence.state).opacity(0.18), lineWidth: 1)
        }
    }

    @ViewBuilder
    private func interruptionStatus(_ action: MaintenanceAction) -> some View {
        switch action {
        case .quickLook:
            StatusPill(
                text: CNL10n.string(action.interruptionSummary),
                symbol: "checkmark.circle",
                style: .success
            )
        case .finder, .dock, .menuBar:
            StatusPill(
                text: CNL10n.string(action.interruptionSummary),
                symbol: "rectangle.2.swap",
                style: .warning
            )
        }
    }

    private func maintenanceDetailLine(symbol: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(CNTheme.accent)
                .frame(width: 14, height: 16)
            Text(CNL10n.string(text))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func maintenanceControls(
        _ action: MaintenanceAction,
        horizontal: Bool = false
    ) -> some View {
        let last = store.maintenanceHistory.first { $0.action == action }
        return Group {
            if horizontal {
                HStack(spacing: 9) {
                    lastStatus(last)
                    Spacer()
                    runButton(action)
                }
            } else {
                VStack(alignment: .trailing, spacing: 8) {
                    lastStatus(last)
                    runButton(action)
                }
            }
        }
    }

    private func lastStatus(_ record: MaintenanceRunRecord?) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            if let record {
                StatusPill(
                    text: record.outcome.title,
                    symbol: record.outcome.isSuccessful ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    style: record.outcome.isSuccessful ? .success : .warning
                )
                Text(CleanNestFormatting.relativePastTime(from: record.finishedAt))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                StatusPill(text: "尚未运行", symbol: "clock", style: .neutral)
            }
        }
    }

    @ViewBuilder
    private func runButton(_ action: MaintenanceAction) -> some View {
        let busy = store.isWorking || store.maintenanceIsBusy
        let localizedTitle = CNL10n.string(action.displayName)
        if store.maintenanceEvidence[action] == nil {
            CNCeramicActionButton(
                title: "先诊断",
                symbol: "stethoscope",
                disabled: busy
            ) {
                store.startDiagnoseMaintenance(action)
            }
            .accessibilityLabel(CNL10n.format("诊断 %@", localizedTitle))
        } else {
            VStack(alignment: .trailing, spacing: 6) {
                CNCeramicActionButton(
                    title: "查看影响并执行…",
                    symbol: "play.fill",
                    disabled: busy
                ) {
                    pendingAction = action
                }
                .accessibilityLabel(CNL10n.format("运行 %@", localizedTitle))

                Button("重新诊断") {
                    store.startDiagnoseMaintenance(action)
                }
                .cnGlassButton()
                .controlSize(.small)
                .disabled(busy)
            }
        }
    }

    private func latestResult(_ record: MaintenanceRunRecord) -> some View {
        let emptyLabel = CNL10n.string("无进程")
        return SurfaceCard(
            title: "最近一次维护",
            symbol: "clock.arrow.circlepath",
            prominence: .quiet,
            tint: record.outcome.isSuccessful ? CNTheme.mint : CNTheme.warning
        ) {
            HStack(alignment: .top, spacing: 12) {
                CNIconTile(
                    symbol: record.outcome.isSuccessful ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    tint: record.outcome.isSuccessful ? CNTheme.mint : CNTheme.warning,
                    size: 34
                )
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(CNL10n.string(record.action.displayName))
                            .font(.subheadline.weight(.semibold))
                        StatusPill(
                            text: record.outcome.title,
                            symbol: nil,
                            style: record.outcome.isSuccessful ? .success : .warning
                        )
                    }
                    Text(CNL10n.format("执行前：%@", CNL10n.maintenanceText(record.before.headline)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(CNL10n.format("执行后：%@", CNL10n.maintenanceText(record.after.headline)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(
                        CNL10n.format(
                            "PID 变化：%@ → %@",
                            record.before.pidSummary(emptyLabel: emptyLabel),
                            record.after.pidSummary(emptyLabel: emptyLabel)
                        )
                    )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    Text(CNL10n.maintenanceText(record.summary))
                        .font(.caption.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "lifepreserver")
                            .font(.caption)
                            .foregroundStyle(record.outcome.isSuccessful ? CNTheme.accent : CNTheme.warning)
                        Text(CNL10n.format("恢复建议：%@", CNL10n.string(record.action.recovery)))
                            .font(.caption)
                            .foregroundStyle(record.outcome.isSuccessful ? .secondary : CNTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(record.finishedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Button("诊断详情") {
                        technicalDetailContent = store.technicalDetailText(for: record)
                    }
                    .cnGlassButton()
                    .controlSize(.small)
                    Button("查看全部记录") {
                        store.selection = .activity
                    }
                    .cnGlassButton()
                    .controlSize(.small)
                }
            }
        }
    }

    private var maintenanceLedgerList: some View {
        let emptyLabel = CNL10n.string("无进程")
        return SurfaceCard(prominence: .quiet) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(store.maintenanceHistory.prefix(MaintenanceHistoryPersistence.maximumRecords).enumerated()), id: \.element.id) { index, record in
                    if index > 0 {
                        Divider().padding(.vertical, 8)
                    }
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 7) {
                                Text(CNL10n.string(record.action.displayName))
                                    .font(.caption.weight(.semibold))
                                StatusPill(
                                    text: record.outcome.title,
                                    symbol: nil,
                                    style: record.outcome.isSuccessful ? .success : .warning
                                )
                                Text(record.finishedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            Text(
                                CNL10n.format(
                                    "PID 变化：%@ → %@",
                                    record.before.pidSummary(emptyLabel: emptyLabel),
                                    record.after.pidSummary(emptyLabel: emptyLabel)
                                )
                            )
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("诊断详情") {
                            technicalDetailContent = store.technicalDetailText(for: record)
                        }
                        .cnGlassButton()
                        .controlSize(.mini)
                    }
                }
            }
        }
    }

    private func confirmationMessage(_ action: MaintenanceAction) -> String {
        let evidence = store.maintenanceEvidence[action]
        let diagnosis = evidence.map {
            CNL10n.format(
                "只读检查：%@\n%@\n%@",
                CNL10n.maintenanceText($0.state.title),
                CNL10n.maintenanceText($0.headline),
                CNL10n.maintenanceText($0.detail)
            )
        } ?? CNL10n.string("只读检查：尚未完成。")
        let noAnomalyWarning = evidence?.state == .noAnomalyDetected
            ? CNL10n.string("\n\n提醒：基础检查没有发现明确异常。反复重启不会让 Mac 更快。")
            : ""
        return CNL10n.format(
            "%@%@\n\n适用于：%@\n\n会发生：%@\n\n安全边界：%@\n\n如果未恢复：%@",
            diagnosis,
            noAnomalyWarning,
            CNL10n.string(action.symptom),
            CNL10n.string(action.effect),
            CNL10n.string(action.safetyNote),
            CNL10n.string(action.recovery)
        )
    }

    private func evidenceSymbol(_ state: MaintenanceEvidenceState) -> String {
        switch state {
        case .noAnomalyDetected: return "checkmark.circle.fill"
        case .anomalyDetected: return "exclamationmark.triangle.fill"
        case .uncertain: return "questionmark.circle.fill"
        }
    }

    private func evidenceColor(_ state: MaintenanceEvidenceState) -> Color {
        switch state {
        case .noAnomalyDetected: return CNTheme.mint
        case .anomalyDetected: return CNTheme.warning
        case .uncertain: return .secondary
        }
    }
}

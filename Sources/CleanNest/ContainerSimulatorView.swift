import AppKit
import SwiftUI
import CleanNestCore

struct ContainerSimulatorView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showSystemRuntimes = true
    @State private var localConfirmation: SpaceAdvisorPendingConfirmation?

    private var snapshot: ContainerSimulatorSnapshot? {
        store.containerSimulatorSnapshot
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "容器与模拟器",
                    subtitle: "看清 Docker 虚拟盘和 Xcode 模拟器到底占了多少真实空间，安全清理残留缓存或久不使用的虚拟盘。",
                    eyebrow: "空间 · 开发工具"
                ) {
                    HStack(spacing: 8) {
                    if store.containerSimulatorIsScanning || store.containerSimulatorRunningAction != nil || store.containerSimulatorIsRunningTargetedAction {
                            StaticBusyIndicator()
                                .controlSize(.small)
                        }
                        CNCeramicActionButton(
                            title: "重新扫描",
                            symbol: "arrow.clockwise",
                            disabled: store.containerSimulatorIsScanning || store.containerSimulatorRunningAction != nil || store.containerSimulatorIsRunningTargetedAction
                        ) {
                            Task { await store.refreshContainerSimulatorGovernance() }
                        }
                    }
                }

                if let message = store.containerSimulatorMessage {
                    InlineBanner(
                        title: store.containerSimulatorMessageIsWarning ? "操作已暂停保护" : "清理已完成",
                        detail: message,
                        kind: store.containerSimulatorMessageIsWarning ? .warning : .info
                    )
                }

                if let snapshot {
                    telemetrySummaryRow(snapshot)
                    scopedGovernanceActionsCard(snapshot)
                    virtualDisksAndDockerSection(snapshot)
                    simulatorGovernanceSection(snapshot.simulator)
                } else if store.containerSimulatorIsScanning {
                    SurfaceCard(title: "正在检查容器虚拟盘与虚拟手机占用", symbol: "shippingbox") {
                        HStack(spacing: 10) {
                            StaticBusyIndicator().controlSize(.small)
                            Text("正在统计真实占掉的硬盘空间、后台运行状态与虚拟手机镜像…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    }
                } else {
                    SurfaceCard(title: "还没扫描过容器与模拟器", symbol: "shippingbox") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("点击按钮一键查清 Docker / OrbStack / 苹果容器占了多少空间，以及有没有旧的虚拟 iPhone 系统包可以删。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            CNCeramicActionButton(title: "开始扫描", symbol: "magnifyingglass") {
                                Task { await store.refreshContainerSimulatorGovernance() }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 14)
            .padding(.bottom, 136)
        }
        .cnFloatingNavScrollMask()
        .sheet(item: Binding(
            get: { store.containerSimulatorPendingAction },
            set: { store.containerSimulatorPendingAction = $0 }
        )) { action in
            ContainerActionConfirmationSheet(
                action: action,
                estimatedBytes: snapshot?.estimatedBytes(for: action) ?? 0,
                previewLines: previewLines(for: action, snapshot: snapshot),
                onCancel: { store.cancelContainerSimulatorAction() },
                onConfirm: {
                    Task { await store.confirmContainerSimulatorAction(action) }
                }
            )
        }
        .sheet(item: $localConfirmation) { confirmation in
            SpaceAdvisorConfirmationSheet(
                confirmation: confirmation,
                onCancel: { localConfirmation = nil },
                onConfirm: {
                    let pending = confirmation
                    localConfirmation = nil
                    Task { await store.confirmSpaceAdvisorAction(pending) }
                }
            )
        }
    }

    private func telemetrySummaryRow(_ snapshot: ContainerSimulatorSnapshot) -> some View {
        let sparseDelta = max(0, snapshot.totalVirtualDiskLogicalBytes - snapshot.totalVirtualDiskAllocatedBytes)
        return LazyVGrid(
            columns: [
                GridItem(.flexible(minimum: 220), spacing: 12),
                GridItem(.flexible(minimum: 220), spacing: 12),
                GridItem(.flexible(minimum: 220), spacing: 12)
            ],
            spacing: 12
        ) {
            SurfaceCard(title: "容器虚拟盘实际占用", symbol: "externaldrive.badge.timemachine", prominence: .standard, tint: CNTheme.accent) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(CleanNestFormatting.bytes(snapshot.totalVirtualDiskAllocatedBytes))
                        .font(.system(size: 23, weight: .semibold))
                        .tracking(-0.45)
                        .monospacedMetric()
                    Text(CNL10n.format(
                        "访达里看着像 %@，其实虚标的 %@ 根本没占你空间",
                        CleanNestFormatting.bytes(snapshot.totalVirtualDiskLogicalBytes),
                        CleanNestFormatting.bytes(sparseDelta)
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }

            SurfaceCard(title: "可无损清理的临时废料", symbol: "sparkles", prominence: .standard, tint: CNTheme.cyan) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(CleanNestFormatting.bytes(snapshot.totalSafeReclaimableBytes))
                        .font(.system(size: 23, weight: .semibold))
                        .tracking(-0.45)
                        .monospacedMetric()
                        .foregroundStyle(snapshot.totalSafeReclaimableBytes > 0 ? CNTheme.accent : .primary)
                    Text("只算打包剩下的临时废料、已打不开的旧虚拟手机和临时加速缓存，不碰你的项目代码。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            SurfaceCard(title: "重要数据自动保护中", symbol: "lock.shield", prominence: .standard, tint: CNTheme.success) {
                VStack(alignment: .leading, spacing: 6) {
                    let database = StatusPill(
                        text: "本地数据库不碰",
                        symbol: "lock.fill",
                        style: .success
                    )
                    let simulators = StatusPill(
                        text: snapshot.simulator.bootedDeviceCount > 0
                            ? CNL10n.format("%d 台虚拟手机运行中", snapshot.simulator.bootedDeviceCount)
                            : "虚拟手机均已关机",
                        symbol: snapshot.simulator.bootedDeviceCount > 0 ? "iphone.radiowaves.left.and.right" : "checkmark.circle",
                        style: snapshot.simulator.bootedDeviceCount > 0 ? .warning : .neutral
                    )
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            database
                            simulators
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            database
                            simulators
                        }
                    }
                    Text(CNL10n.format(
                        "正在运行的容器（%d 个）、正常镜像和在用虚拟手机全都自动锁定保护。",
                        snapshot.dockerDaemon.runningContainerCount
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }
        }
    }

    private func scopedGovernanceActionsCard(_ snapshot: ContainerSimulatorSnapshot) -> some View {
        SurfaceCard(
            title: "放心清：不伤项目与数据库的临时废料",
            symbol: "slider.horizontal.below.square.and.square.filled",
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(ContainerSimulatorActionKind.allCases.enumerated()), id: \.element.id) { idx, action in
                    if idx > 0 {
                        Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                    }
                    actionRow(action, snapshot: snapshot)
                }
            }
        }
    }

    private func actionRow(_ action: ContainerSimulatorActionKind, snapshot: ContainerSimulatorSnapshot) -> some View {
        let eligible = snapshot.isActionEligible(action)
        let bytes = snapshot.estimatedBytes(for: action)
        let isRunningThis = store.containerSimulatorRunningAction == action

        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(CNL10n.string(action.title))
                        .font(.system(size: 13, weight: .semibold))
                    CNTelemetryTag(text: action.commandPreview)
                }
                Text(CNL10n.string(action.safetyBoundaryNote))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)

            VStack(alignment: .trailing, spacing: 6) {
                Text(eligible ? CleanNestFormatting.bytes(bytes) : CNL10n.string("无需处理"))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(eligible ? .primary : .secondary)

                Button {
                    store.requestContainerSimulatorAction(action)
                } label: {
                    HStack(spacing: 5) {
                        if isRunningThis {
                            StaticBusyIndicator().controlSize(.mini)
                        }
                        Text(CNL10n.string(eligible ? "预览并执行…" : "当前不可用"))
                    }
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(!eligible || store.containerSimulatorRunningAction != nil || store.containerSimulatorIsScanning)
            }
        }
        .padding(.vertical, 3)
    }

    private func virtualDisksAndDockerSection(_ snapshot: ContainerSimulatorSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ContentSectionHeader(
                "以前装过的容器虚拟硬盘",
                detail: "就算现在没打开 Docker，也能看清哪块虚拟盘真正占了你的硬盘；不再需要可直接移入废纸篓（清空前随时能放回）",
                symbol: "cylinder.split.1x2"
            )

            SurfaceCard(title: "各款容器工具占了多少真空间", symbol: "internaldrive") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(snapshot.virtualDisks.enumerated()), id: \.element.id) { idx, disk in
                        if idx > 0 {
                            Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                        }
                        virtualDiskRow(disk)
                    }
                }
            }

            SurfaceCard(title: "容器内部明细（打开 Docker / OrbStack 时可见）", symbol: "shippingbox.circle") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        StatusPill(
                            text: dockerStatusTitle(snapshot.dockerDaemon.status),
                            symbol: snapshot.dockerDaemon.status == .running ? "checkmark.circle" : "pause.circle",
                            style: snapshot.dockerDaemon.status == .running ? .success : .neutral
                        )
                        if let exe = snapshot.dockerDaemon.executablePath {
                            CNTelemetryTag(text: exe)
                        }
                        Spacer()
                        if snapshot.dockerDaemon.status == .running {
                            Text(CNL10n.format("悬空 <none> 镜像 %d 个（%@）", snapshot.dockerDaemon.danglingImageCount, CleanNestFormatting.bytes(snapshot.dockerDaemon.danglingImageBytes)))
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(snapshot.dockerDaemon.diagnostic)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    if !snapshot.dockerDaemon.categories.isEmpty {
                        Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                        ForEach(snapshot.dockerDaemon.categories) { cat in
                            HStack(spacing: 10) {
                                Text(cat.kind)
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .frame(width: 128, alignment: .leading)
                                Text(CNL10n.format("总数 %d · 活跃 %d", cat.totalCount, cat.activeCount))
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(cat.sizeText)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                Text(CNL10n.format("可回收 %@", cat.reclaimableText))
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 128, alignment: .trailing)
                                StatusPill(
                                    text: cat.isReadOnlyProtected ? "只读锁" : "受控预演",
                                    symbol: cat.isReadOnlyProtected ? "lock.fill" : "checkmark.shield",
                                    style: cat.isReadOnlyProtected ? .success : .neutral
                                )
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
    }

    private func virtualDiskRow(_ disk: ContainerVirtualDiskFootprint) -> some View {
        let ratio: Double = disk.logicalBytes > 0
            ? min(1.0, max(0.02, Double(disk.allocatedBytes) / Double(disk.logicalBytes)))
            : 0
        let isRunning = disk.isEngineRunning
            || (disk.engine == .dockerDesktop && snapshot?.dockerDaemon.status == .running)
        let idleDays = disk.idleDays()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(disk.engine.displayName)
                    .font(.system(size: 13, weight: .semibold))
                StatusPill(
                    text: !disk.exists
                        ? "未安装"
                        : (isRunning ? "运行中 · 已锁定" : (idleDays.map { CNL10n.format("未运行 · 闲置 %d 天", $0) } ?? "当前未运行")),
                    symbol: !disk.exists ? "minus.circle" : (isRunning ? "lock.fill" : "clock"),
                    style: !disk.exists ? .neutral : (isRunning ? .warning : .success)
                )
                Text(disk.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if disk.exists {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(CNL10n.format("真占空间 %@", CleanNestFormatting.bytes(disk.allocatedBytes)))
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        Text(CNL10n.format("访达上限 %@", CleanNestFormatting.bytes(disk.logicalBytes)))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if !store.demoMode {
                        Button {
                            store.revealContainerOrSimulatorPath(disk.path)
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 11.5))
                        }
                        .cnGhostPillButton(iconOnly: true, size: .mini)
                        .help(CNL10n.string("在访达中定位"))
                        .accessibilityLabel(CNL10n.format("在访达中定位 %@", URL(fileURLWithPath: disk.path).lastPathComponent))
                    }
                    if disk.allocatedBytes > 0 && !isRunning {
                        Button("移入废纸篓") {
                            let clueText = disk.forensicClues.isEmpty
                                ? CNL10n.string(disk.engine.plainPurposeDescription)
                                : disk.forensicClues.joined(separator: " · ")
                            localConfirmation = .trashVirtualDisk(
                                engine: disk.engine,
                                estimatedBytes: disk.allocatedBytes,
                                clue: clueText
                            )
                        }
                        .cnDestructiveGlassButton(size: .small)
                        .disabled(store.containerSimulatorIsRunningTargetedAction || store.containerSimulatorIsScanning)
                    }
                }
            }

            if disk.exists && !disk.forensicClues.isEmpty {
                Text(CNL10n.format("线索：%@", disk.forensicClues.joined(separator: " · ")))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if disk.exists && disk.logicalBytes > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(CNTheme.surfaceSubtle)
                        Capsule()
                            .fill(CNTheme.accent)
                            .frame(width: max(6, geo.size.width * ratio))
                    }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
    }

    private func simulatorGovernanceSection(_ sim: SimulatorDeepAudit) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ContentSectionHeader(
                "Xcode 虚拟手机（iPhone / iPad 模拟器）",
                detail: "以前在电脑屏幕上预览测试手机 App 留下的虚拟设备与手机系统包（删掉绝不影响任何项目代码）",
                symbol: "iphone.gen3"
            )

            SurfaceCard(title: "虚拟手机设备与系统镜像包", symbol: "ipad.and.iphone") {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 8) {
                        StatusPill(
                            text: CNL10n.format("设备 %d 台", sim.totalDeviceCount),
                            symbol: "iphone",
                            style: .neutral
                        )
                        StatusPill(
                            text: CNL10n.format("不可用旧设备 %d 台（%@）", sim.unavailableDeviceCount, CleanNestFormatting.bytes(sim.unavailableBytes)),
                            symbol: sim.unavailableDeviceCount > 0 ? "exclamationmark.triangle" : "checkmark.circle",
                            style: sim.unavailableDeviceCount > 0 ? .warning : .success
                        )
                        StatusPill(
                            text: CNL10n.format("共享缓存 %@", CleanNestFormatting.bytes(sim.coreSimulatorCacheBytes)),
                            symbol: "internaldrive",
                            style: .neutral
                        )
                        Spacer()
                    }

                    Text(sim.diagnostic)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    if !sim.topDevices.isEmpty {
                        Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                        ForEach(sim.topDevices) { dev in
                            HStack(spacing: 10) {
                                Image(systemName: dev.isBooted ? "iphone.radiowaves.left.and.right" : "iphone")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(dev.isBooted ? CNTheme.accent : .secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(dev.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                    Text(dev.runtimeDisplayName)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                StatusPill(
                                    text: dev.isBooted ? "运行中 · 已锁定" : (dev.isAvailable ? "可用 · 只读" : "旧版不可用"),
                                    symbol: dev.isBooted ? "lock.fill" : (dev.isAvailable ? "checkmark.shield" : "archivebox"),
                                    style: dev.isBooted ? .success : (dev.isAvailable ? .neutral : .warning)
                                )
                                Text(CleanNestFormatting.bytes(dev.dataBytes))
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .frame(minWidth: 76, alignment: .trailing)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    if !sim.runtimes.isEmpty {
                        Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                        DisclosureGroup(
                            isExpanded: $showSystemRuntimes,
                            content: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("这些是在电脑上模拟运行虚拟 iPhone / iPad 测手机 App 用的系统镜像包（不是你的项目源码）。可删镜像会调用 Xcode 官方命令（simctl runtime delete）安全卸载，以后需要时打开 Xcode 可重新下载。")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 4)
                                    ForEach(sim.runtimes, id: \.identifier) { rt in
                                        let bootedNames = sim.bootedDevices(for: rt).map(\.name)
                                        let notableNames = sim.notableDeviceNames(for: rt, limit: 2)
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("\(rt.name) (\(rt.build))")
                                                    .font(.system(size: 12.5, weight: .semibold))
                                                if !bootedNames.isEmpty {
                                                    Text(CNL10n.format("关联虚拟手机「%@」正在后台运行", bootedNames.joined(separator: "、")))
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(CNTheme.accent)
                                                } else if !notableNames.isEmpty {
                                                    Text(CNL10n.format("曾用于虚拟手机：%@", notableNames.joined(separator: "、")))
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            Spacer()
                                            CNTelemetryTag(text: rt.state)
                                            Text(CleanNestFormatting.bytes(rt.sizeBytes))
                                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                            if rt.deletable {
                                                if !bootedNames.isEmpty {
                                                    Button("仅关停手机") {
                                                        localConfirmation = .shutdownBootedSimulators(bootedDeviceNames: bootedNames)
                                                    }
                                                    .cnDestructiveGlassButton(size: .small)
                                                    .disabled(store.containerSimulatorIsRunningTargetedAction)
                                                }
                                                Button("一键移除镜像") {
                                                    localConfirmation = .removeSimulatorRuntime(
                                                        id: rt.id,
                                                        displayName: rt.name,
                                                        estimatedBytes: rt.sizeBytes,
                                                        bootedDeviceNames: bootedNames
                                                    )
                                                }
                                                .cnDestructiveGlassButton(size: .small)
                                                .disabled(store.containerSimulatorIsRunningTargetedAction)
                                            } else {
                                                StatusPill(text: "随 Xcode 绑定", symbol: "lock.fill", style: .neutral)
                                            }
                                        }
                                        .padding(.vertical, 3)
                                    }
                                }
                            },
                            label: {
                                HStack {
                                    Text(CNL10n.format("Xcode 虚拟手机系统镜像（%d 个 · 共 %@）", sim.runtimes.count, CleanNestFormatting.bytes(sim.runtimeTotalBytes)))
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Spacer()
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    private func dockerStatusTitle(_ status: DockerDaemonStatus) -> String {
        switch status {
        case .running: return "守护进程在线"
        case .offline: return "守护进程未启动（离线模式）"
        case .cliNotInstalled: return "未安装 Docker CLI"
        case .unreadable: return "响应超时"
        }
    }

    private func previewLines(
        for action: ContainerSimulatorActionKind,
        snapshot: ContainerSimulatorSnapshot?
    ) -> [String] {
        guard let snapshot else { return [] }
        switch action {
        case .deleteUnavailableSimulators:
            return snapshot.simulator.unavailableDevices.map { dev in
                "\(dev.name) · \(dev.runtimeDisplayName) · \(CleanNestFormatting.bytes(dev.dataBytes))"
            }
        case .pruneDockerBuildCache, .pruneDockerDanglingImages, .trashCoreSimulatorCaches:
            return []
        }
    }
}

private struct ContainerActionConfirmationSheet: View {
    let action: ContainerSimulatorActionKind
    let estimatedBytes: Int64
    let previewLines: [String]
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "shield.checkered")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.string("确认执行受控治理动作"))
                        .font(.system(size: 15, weight: .semibold))
                    Text(CNL10n.string(action.title))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(CNL10n.string("将执行的命令 / 动作"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    CNTelemetryTag(text: action.commandPreview)
                }
                HStack {
                    Text(CNL10n.string("预计可回收空间"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(CleanNestFormatting.bytes(estimatedBytes))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                }
            }
            .cnOpticalInnerBlock(padding: 12)

            if !previewLines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(CNL10n.format("预演移除清单（%d 项）", previewLines.count))
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(previewLines.enumerated()), id: \.offset) { _, line in
                                Text(verbatim: line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(9)
                    }
                    .frame(maxHeight: 130)
                    .cnOpticalInnerBlock(cornerRadius: CNSurfaceTokens.innerBlockRadius)
                }
            }

            Text(CNL10n.string(action.safetyBoundaryNote))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Spacer()
                Button(CNL10n.string("取消"), action: onCancel)
                    .cnSecondaryGlassButton(size: .regular)
                    .keyboardShortcut(.cancelAction)
                Button {
                    onConfirm()
                } label: {
                    Label("确认执行", systemImage: "play.fill")
                }
                .cnDestructiveGlassButton(size: .regular)
            }
        }
        .padding(22)
        .frame(width: 460)
        .monospacedDigit()
        .background(CNTheme.stage)
    }
}

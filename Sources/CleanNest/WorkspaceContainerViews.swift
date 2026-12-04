import SwiftUI
import CleanNestCore

struct WorkspaceDetailContainerView: View {
    @EnvironmentObject private var store: AppStore
    let activeItem: SidebarItem

    private var activeWorkspace: PrimaryWorkspace {
        activeItem.workspace
    }

    var body: some View {
        Group {
            switch activeItem {
            case .overview:
                OverviewView()
            case .runtimeProcesses:
                RuntimeProcessTreeView()
            case .portRadar:
                LocalPortRadarView()
            case .cleanup:
                CleanupView()
            case .containersAndSimulators:
                ContainerSimulatorView()
            case .applications:
                ApplicationsView()
            case .analyze:
                DiskAnalyzeView()
            case .devDoctor:
                MacDevDoctorView()
            case .status:
                SystemStatusView()
            case .maintenance:
                MaintenanceView()
            case .agentWorkspace:
                AgentWorkspaceView(presentation: store.agentWorkspaceState)
            case .models:
                LocalModelsView()
            case .evolution:
                EvolutionView()
            case .activity:
                ActivityView()
            case .desktopWidgets:
                DesktopWidgetsSettingsView()
            case .settings:
                SettingsView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            if activeWorkspace.subItems.count > 1 {
                WorkspaceSubTabBar(
                    workspace: activeWorkspace,
                    activeItem: activeItem
                )
            }
        }
    }
}

private struct WorkspaceSubTabBar: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let workspace: PrimaryWorkspace
    let activeItem: SidebarItem

    var body: some View {
        HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(workspace.subItems) { item in
                        subTabButton(for: item)
                    }
                }
                .padding(3.5)
                .background {
                    if colorScheme == .dark {
                        Capsule()
                            .fill(
                                Color(red: 0.043, green: 0.051, blue: 0.075)
                                    .shadow(.inner(color: .black.opacity(0.75), radius: 2, x: 0, y: 1))
                            )
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
                    } else {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.890, green: 0.875, blue: 0.843),
                                        Color(red: 0.933, green: 0.922, blue: 0.898)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .shadow(.inner(color: Color(red: 0.35, green: 0.31, blue: 0.27).opacity(0.15), radius: 2.5, x: 0, y: 1.5))
                                .shadow(.inner(color: .white.opacity(0.92), radius: 0.8, x: 0, y: -1.0))
                            )
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.80), lineWidth: 0.65))
                    }
                }
            }

            Spacer(minLength: 8)

            if workspace == .storage {
                Button {
                    store.requestedShowSystemDataSheet = true
                    store.selection = .analyze
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "internaldrive")
                            .font(.system(size: 11.5, weight: .medium))
                        Text("系统数据")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .cnLiquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .help("打开系统数据占用清单（只读）")
                .accessibilityLabel(CNL10n.string("打开系统数据占用清单"))
            }
        }
        .padding(.horizontal, CNTheme.pagePadding)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private func badgeText(for item: SidebarItem) -> (text: String, tint: Color)? {
        switch item {
        case .runtimeProcesses:
            let count = store.effectiveOrphanMCPCount
            return count > 0 ? ("\(count)", CNTheme.warning) : nil
        case .portRadar:
            let lanCount = store.effectiveLANExposedPortCount
            return lanCount > 0 ? ("\(lanCount)", CNTheme.warning) : nil
        case .devDoctor:
            let broken = store.macDevDoctorReport?.orphanedUserLaunchAgents.count ?? 0
            return broken > 0 ? ("\(broken)", CNTheme.warning) : nil
        case .status:
            return store.systemAlertEvents.contains(where: \.isActive) ? ("!", CNTheme.warning) : nil
        default:
            return nil
        }
    }

    private func subTabButton(for item: SidebarItem) -> some View {
        let isSelected = activeItem == item
        let badge = badgeText(for: item)
        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                store.selection = item
            }
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: item.symbol)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                Text(item.displayName)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                if let badge {
                    Text(badge.text)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(badge.tint.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5.5)
            .background {
                if isSelected {
                    if colorScheme == .dark {
                        Capsule()
                            .fill(CNTheme.glassActiveFill)
                            .shadow(color: Color.black.opacity(0.32), radius: 4, y: 1.5)
                    } else {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white,
                                        Color(red: 0.980, green: 0.973, blue: 0.957)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .shadow(.inner(color: .white, radius: 0.8, x: 0, y: 1.4))
                            )
                            .shadow(color: Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.10), radius: 5, y: 2)
                    }
                }
            }
            .overlay {
                if isSelected {
                    Capsule()
                        .strokeBorder(
                            colorScheme == .dark ? CNTheme.glassRimTop : Color.white,
                            lineWidth: 0.75
                        )
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CNL10n.format("%@ · %@", workspace.displayName, item.displayName))
        .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct DesktopWidgetsSettingsView: View {
    @EnvironmentObject private var store: AppStore

    private var previewSnapshot: CleanNestWidgetSnapshot {
        store.currentWidgetPreviewSnapshot()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "桌面小组件",
                    subtitle: "零权限桌面轻卡片配置与 WidgetKit 脱敏快照源。",
                    eyebrow: "账本与习惯 · 双轨小组件"
                ) {
                    HStack(spacing: 8) {
                        if store.widgetSnapshotIsRefreshing {
                            ProgressView().controlSize(.small)
                        }
                        CNCeramicActionButton(
                            title: "立即刷新快照",
                            symbol: "arrow.clockwise",
                            disabled: store.isWorking || store.widgetSnapshotIsRefreshing
                        ) {
                            Task { await store.refreshWidgetSnapshotNow() }
                        }
                    }
                }

                hudConfigurationCard
                liveCardPreviews
                snapshotAndWidgetKitCard
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
        }
        .onAppear {
            store.loadWidgetSnapshotIfNeeded()
        }
    }

    private var hudConfigurationCard: some View {
        SurfaceCard(
            title: "原生桌面轻卡片（零配置）",
            symbol: "rectangle.3.group",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用桌面轻卡片 HUD")
                            .font(.system(size: 13, weight: .semibold))
                        Text("使用桌面层非抢焦轻面板呈现关键只读状态；无需屏幕录制、辅助功能权限或沙盒配置。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    StatusPill(
                        text: store.desktopWidgetsEnabled ? "配置已启用" : "未启用",
                        symbol: store.desktopWidgetsEnabled ? "checkmark.circle" : "pause.circle",
                        style: store.desktopWidgetsEnabled ? .success : .neutral
                    )
                    Toggle("启用桌面轻卡片 HUD", isOn: Binding(
                        get: { store.desktopWidgetsEnabled },
                        set: { store.setDesktopWidgetsEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle())
                    .accessibilityLabel(CNL10n.string("启用桌面轻卡片 HUD"))
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                VStack(spacing: 9) {
                    widgetToggleRow(
                        title: "AI 内存与模型卡",
                        detail: "显示统一内存五维占比、当前驻留模型与安全可装载档位。",
                        symbol: "memorychip",
                        isOn: Binding(
                            get: { store.desktopWidgetShowMemoryCard },
                            set: { store.setDesktopWidgetCardEnabled(.memoryAndModels, enabled: $0) }
                        )
                    )
                    Rectangle().fill(CNTheme.divider).frame(height: 0.75).padding(.leading, 28)
                    widgetToggleRow(
                        title: "空间与工作区卡",
                        detail: "显示 APFS 可用空间、待复核清理候选与直达空间治理快捷入口。",
                        symbol: "internaldrive",
                        isOn: Binding(
                            get: { store.desktopWidgetShowStorageCard },
                            set: { store.setDesktopWidgetCardEnabled(.spaceAndWorkspace, enabled: $0) }
                        )
                    )
                    Rectangle().fill(CNTheme.divider).frame(height: 0.75).padding(.leading, 28)
                    widgetToggleRow(
                        title: "运行守卫卡",
                        detail: "显示孤儿 MCP 计数、本机监听端口数与最近异常黑匣子状态。",
                        symbol: "shield.lefthalf.filled",
                        isOn: Binding(
                            get: { store.desktopWidgetShowGuardCard },
                            set: { store.setDesktopWidgetCardEnabled(.runtimeGuard, enabled: $0) }
                        )
                    )
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) {
                        behaviorToggles
                        Spacer(minLength: 8)
                        Button("重置卡片位置") {
                            store.resetDesktopWidgetPositions()
                        }
                        .controlSize(.small)
                        .disabled(!store.desktopWidgetsEnabled)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        behaviorToggles
                        Button("重置卡片位置") {
                            store.resetDesktopWidgetPositions()
                        }
                        .controlSize(.small)
                        .disabled(!store.desktopWidgetsEnabled)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var behaviorToggles: some View {
        Toggle("窗口覆盖时自动降透明度", isOn: Binding(
            get: { store.desktopWidgetAutoDimWhenCovered },
            set: { store.setDesktopWidgetAutoDim($0) }
        ))
        .toggleStyle(.switch)
        .controlSize(.small)
        .accessibilityLabel(CNL10n.string("窗口覆盖时自动降透明度"))

        Toggle("锁定卡片桌面位置", isOn: Binding(
            get: { store.desktopWidgetLockPosition },
            set: { store.setDesktopWidgetLockPosition($0) }
        ))
        .toggleStyle(.switch)
        .controlSize(.small)
        .accessibilityLabel(CNL10n.string("锁定卡片桌面位置"))
    }

    private func widgetToggleRow(
        title: String,
        detail: String,
        symbol: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.string(title))
                    .font(.system(size: 12.5, weight: .medium))
                Text(CNL10n.string(detail))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Toggle(CNL10n.string(title), isOn: isOn)
                .labelsHidden()
                .toggleStyle(CNHaloToggleStyle(width: 42, height: 23))
                .accessibilityLabel(CNL10n.string(title))
        }
    }

    private var liveCardPreviews: some View {
        let snapshot = previewSnapshot
        return VStack(alignment: .leading, spacing: 12) {
            ContentSectionHeader(
                "实时脱敏卡片预览",
                detail: "数据直接来自 CleanNestWidgetSnapshot（< 4 KB 严格脱敏，不含路径与凭据）",
                symbol: "sparkles.rectangle.stack"
            )

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 270), spacing: 12)],
                spacing: 12
            ) {
                if store.desktopWidgetShowMemoryCard {
                    memoryWidgetPreview(snapshot)
                }
                if store.desktopWidgetShowStorageCard {
                    storageWidgetPreview(snapshot)
                }
                if store.desktopWidgetShowGuardCard {
                    guardWidgetPreview(snapshot)
                }
            }
        }
    }

    private func memoryWidgetPreview(_ snapshot: CleanNestWidgetSnapshot) -> some View {
        SurfaceCard(title: "AI 内存与模型卡", symbol: "memorychip", prominence: .quiet, tint: CNTheme.cyan) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(CleanNestFormatting.percent(snapshot.memorySandbox.usedPercent))
                        .font(.system(size: 21, weight: .semibold))
                        .tracking(-0.4)
                        .monospacedMetric()
                    Spacer()
                    StatusPill(
                        text: snapshot.memorySandbox.highestComfortableTier?.displayName ?? "余量受限",
                        symbol: "cpu",
                        style: snapshot.memorySandbox.highestComfortableTier != nil ? .success : .warning
                    )
                }
                Text(CNL10n.format(
                    "安全模型余量 %@ · 总内存 %@",
                    CleanNestFormatting.memoryBytes(snapshot.safeModelHeadroomBytes),
                    CleanNestFormatting.memoryBytes(snapshot.memorySandbox.totalPhysicalBytes)
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                if snapshot.activeLocalModelNames.isEmpty {
                    Text("当前未检出驻留本地模型")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(snapshot.activeLocalModelNames.joined(separator: " · "))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }

    private func storageWidgetPreview(_ snapshot: CleanNestWidgetSnapshot) -> some View {
        SurfaceCard(title: "空间与工作区卡", symbol: "internaldrive", prominence: .quiet, tint: CNTheme.mint) {
            VStack(alignment: .leading, spacing: 8) {
                Text(snapshot.apfsAvailableBytes > 0
                     ? CleanNestFormatting.bytes(snapshot.apfsAvailableBytes)
                     : CNL10n.string("等待读取"))
                    .font(.system(size: 21, weight: .semibold))
                    .tracking(-0.4)
                    .monospacedMetric()
                Text(CNL10n.format(
                    "APFS 可用空间 · 待复核清理候选 %@",
                    CleanNestFormatting.bytes(snapshot.reclaimableCandidateBytes)
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                Button("前往空间治理") {
                    store.selectWorkspace(.storage)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5, weight: .medium))
            }
        }
    }

    private func guardWidgetPreview(_ snapshot: CleanNestWidgetSnapshot) -> some View {
        SurfaceCard(title: "运行守卫卡", symbol: "shield.lefthalf.filled", prominence: .quiet, tint: CNTheme.violet) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("孤儿 MCP")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(snapshot.orphanMCPCount)")
                            .font(.system(size: 20, weight: .semibold))
                            .tracking(-0.35)
                            .monospacedMetric()
                            .foregroundStyle(snapshot.orphanMCPCount > 0 ? CNTheme.warning : CNTheme.success)
                    }
                    Rectangle().fill(CNTheme.divider).frame(width: 0.75, height: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("监听端口")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(snapshot.listeningPortCount)")
                            .font(.system(size: 20, weight: .semibold))
                            .tracking(-0.35)
                            .monospacedMetric()
                    }
                    Spacer()
                }
                if let incident = snapshot.latestIncidentSummary {
                    Text(CNL10n.format("最近黑匣子：%@", incident))
                        .font(.system(size: 11))
                        .foregroundStyle(CNTheme.warning)
                        .lineLimit(2)
                } else {
                    Text("最近黑匣子：暂无异常抓拍")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var isWidgetKitExtensionEmbedded: Bool {
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else { return false }
        let appexURL = plugInsURL.appendingPathComponent("CleanNestWidgets.appex", isDirectory: true)
        return FileManager.default.fileExists(atPath: appexURL.path)
    }

    private var embeddedAppGroupID: String? {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "CleanNestWidgetAppGroup") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw, !raw.isEmpty else { return nil }
        return raw
    }

    private var snapshotAndWidgetKitCard: some View {
        let hasAppex = isWidgetKitExtensionEmbedded
        return SurfaceCard(title: "快照账本与官方 WidgetKit 扩展", symbol: "doc.text.magnifyingglass", tint: CNTheme.accent) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("共享脱敏快照（widget-snapshot.json）")
                            .font(.system(size: 12.5, weight: .medium))
                        if let diagnostic = store.widgetSnapshotDiagnostic {
                            Text(diagnostic)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("每隔 60 秒或手动刷新时原子写入本机 Application Support 目录，体积严格小于 4 KB。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 10)
                    StatusPill(text: "只读 · 零路径", symbol: "lock.shield", style: .success)
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("macOS 系统通知中心 WidgetKit 扩展（CleanNestWidgets.appex）")
                            .font(.system(size: 12.5, weight: .medium))
                        if hasAppex {
                            Text(CNL10n.format(
                                "当前应用包已内嵌签名扩展%@，可直接在 macOS 桌面「编辑小组件」中添加 CleanNest。",
                                embeddedAppGroupID.map { "（App Group: \($0)）" } ?? ""
                            ))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        } else {
                            Text("当前安装包运行于零权限桌面轻卡片 HUD 模式（未内嵌 .appex）。构建脚本已接入双端 Developer ID Provisioning Profile 自动发现：将 com.zone.cleannest 与 com.zone.cleannest.widgets 描述文件放入 Xcode Provisioning Profiles 目录后重新打包即可自动启用。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 10)
                    StatusPill(
                        text: hasAppex ? "已内嵌 .appex" : "轻卡片 HUD 模式",
                        symbol: hasAppex ? "checkmark.seal.fill" : "macwindow.on.rectangle",
                        style: hasAppex ? .success : .neutral
                    )
                }
            }
        }
    }
}

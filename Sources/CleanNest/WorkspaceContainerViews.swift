import SwiftUI
import CleanNestCore

struct WorkspaceDetailContainerView: View {
    @EnvironmentObject private var store: AppStore
    let activeItem: SidebarItem

    private var activeWorkspace: PrimaryWorkspace {
        activeItem.workspace
    }

    var body: some View {
        VStack(spacing: 0) {
            if activeWorkspace.subItems.count > 1 {
                WorkspaceSubTabBar(
                    workspace: activeWorkspace,
                    activeItem: activeItem
                )
            }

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
        }
    }
}

private struct WorkspaceSubTabBar: View {
    @EnvironmentObject private var store: AppStore
    let workspace: PrimaryWorkspace
    let activeItem: SidebarItem

    var body: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(workspace.subItems) { item in
                        subTabButton(for: item)
                    }
                }
                .padding(3)
                .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
                )
            }

            Spacer(minLength: 8)

            if workspace == .storage {
                Button {
                    store.requestedShowSystemDataSheet = true
                    store.selection = .analyze
                } label: {
                    Label("系统数据", systemImage: "internaldrive")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("打开系统数据占用清单（只读）")
                .accessibilityLabel(CNL10n.string("打开系统数据占用清单"))
            }
        }
        .padding(.horizontal, CNTheme.pagePadding)
        .padding(.vertical, 8)
        .background(CNTheme.canvas)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CNTheme.divider).frame(height: 0.75)
        }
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
            store.selection = item
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: item.symbol)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                Text(item.displayName)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                if let badge {
                    Text(badge.text)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(badge.tint.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(CNTheme.surfaceElevated)
                        .shadow(color: Color.black.opacity(0.08), radius: 2, y: 1)
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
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
                        Button {
                            Task { await store.refreshWidgetSnapshotNow() }
                        } label: {
                            Label("立即刷新快照", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isWorking || store.widgetSnapshotIsRefreshing)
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
                    .toggleStyle(.switch)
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
                .toggleStyle(.switch)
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

    private var snapshotAndWidgetKitCard: some View {
        SurfaceCard(title: "快照账本与官方 WidgetKit 扩展", symbol: "doc.text.magnifyingglass", tint: CNTheme.accent) {
            VStack(alignment: .leading, spacing: 10) {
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

                InlineBanner(
                    title: "官方 WidgetKit 扩展说明",
                    detail: "系统桌面小组件（WidgetKit .appex）仅在具备 Apple Developer 签名与双端 Provisioning Profile 的正式发行包中启用；默认构建优先提供零权限桌面轻卡片方案，不触碰系统沙盒限制。",
                    kind: .info
                )
            }
        }
    }
}

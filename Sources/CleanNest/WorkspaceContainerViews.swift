import SwiftUI
import CleanNestCore

struct WorkspaceDetailContainerView: View {
    @EnvironmentObject private var store: AppStore
    let activeItem: SidebarItem

    private var activeWorkspace: PrimaryWorkspace {
        activeItem.workspace
    }

    private var canonicalActiveItem: SidebarItem {
        activeItem.canonicalTabItem
    }

    var body: some View {
        VStack(spacing: 0) {
            if activeWorkspace.subItems.count > 1 {
                WorkspaceSubTabBar(
                    workspace: activeWorkspace,
                    activeItem: canonicalActiveItem
                )
            }
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch activeWorkspace {
        case .home:
            homeDetailContent
        case .pro:
            ProCockpitView()
        case .storage:
            storageDetailContent
        case .runtime:
            runtimeDetailContent
        case .system:
            systemDetailContent
        case .settings:
            SettingsView()
        }
    }

    @ViewBuilder
    private var homeDetailContent: some View {
        switch canonicalActiveItem {
        case .activity:
            ActivityView()
        default:
            OverviewView()
        }
    }

    @ViewBuilder
    private var runtimeDetailContent: some View {
        switch canonicalActiveItem {
        case .runtimeProcesses:
            ProcessesAndPortsContainerView()
        case .agentWorkspace:
            AgentWorkspaceView(presentation: store.agentWorkspaceState)
        default:
            LocalModelsView()
        }
    }

    @ViewBuilder
    private var storageDetailContent: some View {
        switch canonicalActiveItem {
        case .cleanup:
            CleanupSpaceContainerView()
        case .containersAndSimulators:
            DeveloperToolsContainerView()
        case .applications:
            ApplicationsView()
        default:
            DiskAnalyzeView()
        }
    }

    @ViewBuilder
    private var systemDetailContent: some View {
        switch canonicalActiveItem {
        case .devDoctor:
            HealthAndRepairContainerView()
        default:
            SystemStatusView()
        }
    }
}

private struct WorkspaceSubTabBar: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?
    let workspace: PrimaryWorkspace
    let activeItem: SidebarItem

    private var increasedContrast: Bool {
        surfaceState?.syntheticIncreaseContrast ?? (envContrast == .increased)
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(workspace.subItems) { item in
                        subTabButton(for: item)
                    }
                }
                .padding(3.5)
                .background {
                    Capsule()
                        .fill(
                            visualSkin == .classic
                                ? CNSurfaceTokens.classicInnerBlockFill(for: colorScheme)
                                : (visualSkin == .cosmic
                                    ? CNSurfaceTokens.cosmicObsidianGlass.opacity(0.76)
                                    : (isDark
                                        ? Color(red: 0.045, green: 0.052, blue: 0.076).opacity(0.90)
                                        : Color(red: 0.916, green: 0.906, blue: 0.886).opacity(0.86)))
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                visualSkin == .classic
                                    ? CNSurfaceTokens.classicInnerBlockBorder(for: colorScheme, increasedContrast: increasedContrast)
                                    : (visualSkin == .cosmic
                                        ? (increasedContrast ? CNSurfaceTokens.cosmicAmberGold.opacity(0.68) : CNSurfaceTokens.cosmicCopperHairline)
                                        : (isDark
                                            ? Color.white.opacity(increasedContrast ? 0.26 : 0.09)
                                            : Color(red: 0.30, green: 0.27, blue: 0.22).opacity(increasedContrast ? 0.28 : 0.11))),
                                lineWidth: increasedContrast ? 1.2 : 0.85
                            )
                        )
                }
            }

            Spacer(minLength: 8)

            if workspace == .storage && activeItem != .analyze {
                Button {
                    store.requestedShowSystemDataSheet = true
                    store.selection = .analyze
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "internaldrive")
                            .font(.system(size: 11.5, weight: .medium))
                        Text("系统数据")
                            .lineLimit(1)
                    }
                }
                .cnSecondaryGlassButton(size: .small)
                .help("打开系统数据占用清单（只读）")
                .accessibilityLabel(CNL10n.string("打开系统数据占用清单"))
            }
        }
        .padding(.horizontal, CNTheme.pagePadding)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func badgeText(for item: SidebarItem) -> (text: String, tint: Color)? {
        switch item {
        case .runtimeProcesses:
            let count = store.effectiveOrphanMCPCount
            return count > 0 ? ("\(count)", CNTheme.warning) : nil
        case .portRadar:
            let lanCount = store.effectiveLANExposedPortCount
            return lanCount > 0 ? ("\(lanCount)", CNTheme.warning) : nil
        case .spaceAdvisor:
            let count = store.spaceAdvisorReport?.recommendations.filter { $0.tier != .accountingDisclosure }.count ?? 0
            return count > 0 ? ("\(count)", CNTheme.accent) : nil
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
            staticUpdate {
                store.selection = item
            }
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: item.symbol)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? (visualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : CNTheme.accent)
                            : (visualSkin == .cosmic ? CNSurfaceTokens.cosmicSecondaryInk : .secondary)
                    )
                Text(item.displayName)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? (visualSkin == .cosmic ? CNSurfaceTokens.cosmicPrimaryInk : .primary)
                            : (visualSkin == .cosmic ? CNSurfaceTokens.cosmicSecondaryInk : .secondary)
                    )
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
            .frame(minHeight: 28)
            .background {
                if isSelected {
                    if visualSkin == .classic {
                        Capsule()
                            .fill(colorScheme == .dark ? Color(red: 0.133, green: 0.153, blue: 0.212).cosmicWarm(Color(red: 0.212, green: 0.166, blue: 0.133)) : Color.white)
                            .shadow(
                                color: colorScheme == .dark ? Color.black.opacity(0.24) : Color.black.opacity(0.06),
                                radius: 3,
                                y: 1
                            )
                    } else if visualSkin == .cosmic {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.cosmicCopperGlow.opacity(0.28),
                                        CNSurfaceTokens.cosmicObsidianGlass.opacity(0.92),
                                        CNSurfaceTokens.cosmicAmberGold.opacity(0.18)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .shadow(color: Color.black.opacity(0.45), radius: 5, y: 2)
                    } else if colorScheme == .dark {
                        ZStack {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 0.102, green: 0.120, blue: 0.172),
                                            Color(red: 0.068, green: 0.080, blue: 0.118)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.12),
                                            CNSurfaceTokens.auroraIce(for: .dark).opacity(0.14),
                                            CNSurfaceTokens.auroraIndigo(for: .dark).opacity(0.10)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                        }
                        .shadow(color: Color.black.opacity(0.36), radius: 5, y: 2)
                    } else {
                        ZStack {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white, Color(red: 0.980, green: 0.976, blue: 0.968)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            CNSurfaceTokens.auroraEmerald(for: .light).opacity(0.06),
                                            CNSurfaceTokens.auroraIce(for: .light).opacity(0.075),
                                            CNSurfaceTokens.auroraIndigo(for: .light).opacity(0.05)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                        }
                        .shadow(color: Color(red: 0.28, green: 0.25, blue: 0.21).opacity(0.10), radius: 5, y: 2)
                    }
                }
            }
            .overlay {
                if isSelected {
                    if visualSkin == .classic {
                        Capsule()
                            .strokeBorder(
                                CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: colorScheme, increasedContrast: increasedContrast),
                                lineWidth: increasedContrast ? 1.35 : 1.0
                            )
                    } else if visualSkin == .cosmic {
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.cosmicChampagne.opacity(0.76),
                                        CNSurfaceTokens.cosmicAmberGold.opacity(0.84),
                                        CNSurfaceTokens.cosmicCopperGlow.opacity(0.62)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: increasedContrast ? 1.35 : 0.9
                            )
                    } else {
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.75),
                                        CNSurfaceTokens.auroraIce(for: colorScheme).opacity(0.82),
                                        CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(0.72)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: increasedContrast ? 1.35 : 1.0
                            )
                    }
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
    var embeddedInSettings: Bool = false

    private var previewSnapshot: CleanNestWidgetSnapshot {
        store.currentWidgetPreviewSnapshot()
    }

    var body: some View {
        if embeddedInSettings {
            VStack(alignment: .leading, spacing: 16) {
                hudConfigurationCard
                liveCardPreviews
                snapshotAndWidgetKitCard.task { await inspectWidgetExtension() }
            }
            .onAppear {
                store.loadWidgetSnapshotIfNeeded()
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeader(
                        title: "桌面卡片与系统小组件",
                        subtitle: "零权限桌面卡片配置与 WidgetKit 脱敏快照源。",
                        eyebrow: "设置 · 菜单栏与桌面"
                    ) {
                        HStack(spacing: 8) {
                            if store.widgetSnapshotIsRefreshing {
                                StaticBusyIndicator().controlSize(.small)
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
                    snapshotAndWidgetKitCard.task { await inspectWidgetExtension() }
                }
                .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.top, 14)
                .padding(.bottom, 136)
            }
            .cnFloatingNavScrollMask()
            .onAppear {
                store.loadWidgetSnapshotIfNeeded()
            }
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
                        text: store.desktopWidgetsEnabled ? "已开启" : "已暂停，保留卡片选择",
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
        HStack(spacing: 8) {
            Toggle("窗口覆盖时自动降透明度", isOn: Binding(
                get: { store.desktopWidgetAutoDimWhenCovered },
                set: { store.setDesktopWidgetAutoDim($0) }
            ))
            .labelsHidden()
            .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
            .accessibilityLabel(CNL10n.string("窗口覆盖时自动降透明度"))
            Text("窗口覆盖时自动降透明度")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }

        HStack(spacing: 8) {
            Toggle("锁定卡片桌面位置", isOn: Binding(
                get: { store.desktopWidgetLockPosition },
                set: { store.setDesktopWidgetLockPosition($0) }
            ))
            .labelsHidden()
            .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
            .accessibilityLabel(CNL10n.string("锁定卡片桌面位置"))
            Text("锁定卡片桌面位置")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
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
                detail: "1:1 预览桌面轻卡片实机外观；数据直接来自 CleanNestWidgetSnapshot（< 4 KB 严格脱敏，不含路径与凭据）",
                symbol: "sparkles.rectangle.stack"
            )

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 316), spacing: 14)],
                alignment: .leading,
                spacing: 14
            ) {
                if store.desktopWidgetShowMemoryCard {
                    hudPreviewTile(.memoryAndModels, snapshot: snapshot)
                }
                if store.desktopWidgetShowStorageCard {
                    hudPreviewTile(.spaceAndWorkspace, snapshot: snapshot)
                }
                if store.desktopWidgetShowGuardCard {
                    hudPreviewTile(.runtimeGuard, snapshot: snapshot)
                }
            }
        }
    }

    private func hudPreviewTile(_ kind: DesktopWidgetCardKind, snapshot: CleanNestWidgetSnapshot) -> some View {
        DesktopWidgetHUDCardSurface(
            kind: kind,
            snapshot: snapshot,
            diskTotalBytes: store.diskTotalBytes,
            isLocked: store.desktopWidgetLockPosition,
            showsLockControl: false,
            onOpenDestination: { destination in
                store.selection = destination
            },
            onOpenSpaceAdvisor: {
                store.selection = .spaceAdvisor
                if store.spaceAdvisorReport == nil, !store.spaceAdvisorIsRunning, !store.isWorking {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
            }
        )
    }

    @State private var widgetExtension: WidgetExtensionSnapshot?

    private struct WidgetExtensionSnapshot: Sendable {
        let embedded: Bool
        let group: String?

        nonisolated static func inspect() -> Self {
            let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("CleanNestWidgets.appex", isDirectory: true)
            let group = (Bundle.main.object(forInfoDictionaryKey: "CleanNestWidgetAppGroup") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Self(embedded: url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false,
                        group: group?.isEmpty == false ? group : nil)
        }
    }

    private func inspectWidgetExtension() async {
        let snapshot = await Task.detached(priority: .utility) { WidgetExtensionSnapshot.inspect() }.value
        if !Task.isCancelled { widgetExtension = snapshot }
    }

    private var snapshotAndWidgetKitCard: some View {
        let hasAppex = widgetExtension?.embedded == true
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
                                widgetExtension?.group.map { "（App Group: \($0)）" } ?? ""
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

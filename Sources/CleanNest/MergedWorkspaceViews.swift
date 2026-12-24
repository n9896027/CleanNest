import SwiftUI
import CleanNestCore

/// Merged "Cleanup Space" page combining Recommended Suggestions, All Cleanup Items,
/// and Cleanup Preferences within one unified destination while preserving manual drafts across mode switches.
struct CleanupSpaceContainerView: View {
    @EnvironmentObject private var store: AppStore

    private var modeBinding: Binding<CleanupSpaceSegment> {
        Binding(
            get: { store.cleanupSpaceMode },
            set: { nextMode in
                guard store.cleanupSpaceMode != nextMode else { return }
                // Switching modes intentionally preserves manual `selectedCleanupIDs` drafts.
                store.cleanupSpaceMode = nextMode
                switch nextMode {
                case .recommended:
                    if store.selection != .spaceAdvisor {
                        store.selection = .spaceAdvisor
                    }
                case .allItems:
                    if store.selection != .cleanup {
                        store.selection = .cleanup
                    }
                case .preferences:
                    if store.selection != .evolution {
                        store.selection = .evolution
                    }
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    cleanupSegments.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 8)
                    draftStatus
                }
                VStack(alignment: .leading, spacing: 6) {
                    cleanupSegments
                    draftStatus
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 8)
            .padding(.bottom, 4)

            switch store.cleanupSpaceMode {
            case .recommended:
                SpaceSavingAdvisorPageView()
            case .allItems:
                CleanupView()
            case .preferences:
                EvolutionView()
            }
        }
    }

    private var cleanupSegments: some View {
        CNSegmentedFilterBar(
            items: [
                CNSegmentedFilterItem(
                    id: CleanupSpaceSegment.recommended,
                    title: CNL10n.string("推荐"),
                    badgeCount: recommendedCount > 0 ? recommendedCount : nil
                ),
                CNSegmentedFilterItem(
                    id: CleanupSpaceSegment.allItems,
                    title: CNL10n.string("全部项目"),
                    badgeCount: store.cleanupCandidates.isEmpty ? nil : store.cleanupCandidates.count
                ),
                CNSegmentedFilterItem(
                    id: CleanupSpaceSegment.preferences,
                    title: CNL10n.string("清理偏好"),
                    badgeCount: store.evolutionMemory.pendingRuleCount > 0 ? store.evolutionMemory.pendingRuleCount : nil
                )
            ],
            selection: modeBinding
        )
    }

    @ViewBuilder
    private var draftStatus: some View {
        if store.selectedCleanupCount > 0 {
            StatusPill(
                text: CNL10n.format("已保留 %d 项手选草稿", store.selectedCleanupCount),
                symbol: "checkmark.circle",
                style: .success
            )
        }
    }

    private var recommendedCount: Int {
        store.spaceAdvisorReport?.recommendations.filter { $0.tier != .accountingDisclosure }.count ?? 0
    }
}

/// Merged "Processes & Ports" page combining Background Processes and Ports & Branches
/// with a shared inspector and preserved selection/filter state across navigation.
struct ProcessesAndPortsContainerView: View {
    @EnvironmentObject private var store: AppStore

    private var modeBinding: Binding<ProcessesAndPortsSegment> {
        Binding(
            get: { store.processesAndPortsMode },
            set: { nextMode in
                guard store.processesAndPortsMode != nextMode else { return }
                store.processesAndPortsMode = nextMode
                let targetItem: SidebarItem = (nextMode == .ports) ? .portRadar : .runtimeProcesses
                if store.selection != targetItem {
                    store.selection = targetItem
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CNSegmentedFilterBar(
                    items: [
                        CNSegmentedFilterItem(
                            id: ProcessesAndPortsSegment.backgroundProcesses,
                            title: CNL10n.string("后台进程"),
                            badgeCount: store.effectiveOrphanMCPCount > 0 ? store.effectiveOrphanMCPCount : nil,
                            isAlert: store.effectiveOrphanMCPCount > 0
                        ),
                        CNSegmentedFilterItem(
                            id: ProcessesAndPortsSegment.ports,
                            title: CNL10n.string("端口与分支"),
                            badgeCount: store.effectiveLANExposedPortCount > 0 ? store.effectiveLANExposedPortCount : nil,
                            isAlert: store.effectiveLANExposedPortCount > 0
                        )
                    ],
                    selection: modeBinding
                )
                Spacer(minLength: 0)
            }
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 8)
            .padding(.bottom, 4)

            switch store.processesAndPortsMode {
            case .backgroundProcesses:
                RuntimeProcessTreeView()
            case .ports:
                LocalPortRadarView()
            }
        }
    }
}

/// Merged "Health & Repair" page combining Mac Health Check and Session Repair,
/// keeping system LaunchAgents strictly read-only and never recommending restarts to inflate scores.
struct HealthAndRepairContainerView: View {
    @EnvironmentObject private var store: AppStore

    private var modeBinding: Binding<HealthAndRepairSegment> {
        Binding(
            get: { store.healthAndRepairMode },
            set: { nextMode in
                guard store.healthAndRepairMode != nextMode else { return }
                store.healthAndRepairMode = nextMode
                let targetItem: SidebarItem = (nextMode == .repair) ? .maintenance : .devDoctor
                if store.selection != targetItem {
                    store.selection = targetItem
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CNSegmentedFilterBar(
                    items: [
                        CNSegmentedFilterItem(
                            id: HealthAndRepairSegment.healthCheck,
                            title: CNL10n.string("电脑体检"),
                            badgeCount: brokenLaunchAgentCount > 0 ? brokenLaunchAgentCount : nil,
                            isAlert: brokenLaunchAgentCount > 0
                        ),
                        CNSegmentedFilterItem(
                            id: HealthAndRepairSegment.repair,
                            title: CNL10n.string("系统修复")
                        )
                    ],
                    selection: modeBinding
                )
                Spacer(minLength: 8)
                if store.healthAndRepairMode == .repair {
                    Text(CNL10n.string("仅针对界面异常，不影响健康评分"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 8)
            .padding(.bottom, 4)

            switch store.healthAndRepairMode {
            case .healthCheck:
                MacDevDoctorView()
            case .repair:
                MaintenanceView()
            }
        }
    }

    private var brokenLaunchAgentCount: Int {
        store.macDevDoctorReport?.orphanedUserLaunchAgents.count ?? 0
    }
}

/// Consolidated "Developer Tools" page unifying Containers & Simulators with Native Tool Caches
/// formerly nested inside AI Assistants, maintaining a single recovery promise per confirmation.
struct DeveloperToolsContainerView: View {
    @EnvironmentObject private var store: AppStore

    private var modeBinding: Binding<DeveloperToolsSegment> {
        Binding(
            get: { store.developerToolsMode },
            set: { nextMode in
                store.developerToolsMode = nextMode
                if nextMode == .toolCaches, store.nativeDeveloperStorageSnapshot == nil {
                    Task { await store.refreshNativeDeveloperStorage() }
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CNSegmentedFilterBar(
                    items: [
                        CNSegmentedFilterItem(
                            id: DeveloperToolsSegment.containers,
                            title: CNL10n.string("容器与模拟器")
                        ),
                        CNSegmentedFilterItem(
                            id: DeveloperToolsSegment.toolCaches,
                            title: CNL10n.string("工具缓存")
                        )
                    ],
                    selection: modeBinding
                )
                Spacer(minLength: 8)
                Text(CNL10n.string("原生命令与移入废纸篓分别确认"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 8)
            .padding(.bottom, 4)

            switch store.developerToolsMode {
            case .toolCaches:
                DeveloperToolCachesStandaloneView()
            case .containers, .simulators:
                ContainerSimulatorView()
            }
        }
    }
}

/// Standalone view hosting native developer tool cache cleanup (Git worktree, uv, pnpm, hf, etc.)
/// moved from AI Assistants into Storage › Developer Tools.
private struct DeveloperToolCachesStandaloneView: View {
    @EnvironmentObject private var store: AppStore
    @State private var pendingToolCleanup: NativeDeveloperStorageEntry?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "开发工具缓存",
                    subtitle: "按官方工具原生接口只读预演并清理包管理器与构建缓存；每类动作独立确认并标明是否需重新下载。",
                    eyebrow: "空间 · 开发工具"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            selectGitRepository()
                        } label: {
                            Label(
                                store.nativeGitRepository.map { CNL10n.format("Git 仓库：%@", $0.lastPathComponent) }
                                    ?? CNL10n.string("选择 Git 仓库或目录"),
                                systemImage: "folder.badge.gearshape"
                            )
                        }
                        .cnGlassButton()
                        .help("选择本机 Git 仓库目录后可预演 git worktree prune")

                        CNCeramicActionButton(
                            title: "刷新工具账本",
                            symbol: "arrow.clockwise",
                            disabled: store.nativeDeveloperStorageIsRefreshing
                        ) {
                            Task { await store.refreshNativeDeveloperStorage() }
                        }
                    }
                }

                if let message = store.nativeDeveloperStorageMessage {
                    InlineBanner(
                        title: store.nativeDeveloperStorageMessageIsWarning ? "工具操作未完成" : "工具账本已更新",
                        detail: message,
                        kind: store.nativeDeveloperStorageMessageIsWarning ? .warning : .success
                    )
                }

                SurfaceCard(
                    title: "包管理器与原生开发缓存",
                    symbol: "terminal.fill",
                    tint: CNTheme.cyan
                ) {
                    if let snapshot = store.nativeDeveloperStorageSnapshot {
                        VStack(spacing: 0) {
                            ForEach(Array(snapshot.entries.enumerated()), id: \.element.id) { index, entry in
                                HStack(alignment: .center, spacing: 12) {
                                    Image(systemName: "terminal")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(CNTheme.accent)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(entry.tool.displayName)
                                                .font(.system(size: 13, weight: .semibold))
                                            StatusPill(
                                                text: entry.supportsNativeCleanup ? "支持原生预演" : "仅只读查看",
                                                symbol: entry.supportsNativeCleanup ? "checkmark.shield" : "eye",
                                                style: entry.supportsNativeCleanup ? .success : .neutral
                                            )
                                        }
                                        Text(entry.summary)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if !entry.detail.isEmpty {
                                            Text(entry.detail)
                                                .font(.system(size: 11))
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(2)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    if entry.tool == .gitWorktree, entry.state == .needsSelection {
                                        Button("选择仓库…") {
                                            selectGitRepository()
                                        }
                                        .cnGlassButton()
                                        .controlSize(.small)
                                    } else if entry.supportsNativeCleanup && entry.state == .ready {
                                        Button("预演并清理…") {
                                            pendingToolCleanup = entry
                                        }
                                        .cnGlassButton()
                                        .controlSize(.small)
                                    }
                                }
                                .padding(.vertical, 10)
                                if index < snapshot.entries.count - 1 {
                                    Divider().padding(.leading, 36)
                                }
                            }
                        }
                    } else if store.nativeDeveloperStorageIsRefreshing {
                        HStack(spacing: 10) {
                            StaticBusyIndicator().controlSize(.small)
                            Text("正在读取 Git、uv、pnpm、Xcode 模拟器与容器原生账本…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    } else {
                        EmptyPanel(
                            symbol: "terminal",
                            title: "尚未扫描开发工具缓存",
                            detail: "点击上方按钮只读检查本机已安装的包管理器与工具缓存。",
                            actionTitle: "开始检查"
                        ) {
                            Task { await store.refreshNativeDeveloperStorage() }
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
        .onAppear {
            if store.nativeDeveloperStorageSnapshot == nil && !store.nativeDeveloperStorageIsRefreshing {
                Task { await store.refreshNativeDeveloperStorage() }
            }
        }
        .alert(
            pendingToolCleanup.map { CNL10n.format("运行 %@ 原生清理？", $0.tool.displayName) } ?? CNL10n.string("运行工具原生清理？"),
            isPresented: Binding(
                get: { pendingToolCleanup != nil },
                set: { if !$0 { pendingToolCleanup = nil } }
            ),
            presenting: pendingToolCleanup
        ) { entry in
            Button("取消", role: .cancel) { pendingToolCleanup = nil }
            Button("确认运行", role: .destructive) {
                pendingToolCleanup = nil
                Task { await store.runNativeDeveloperStorageCleanup(entry.tool) }
            }
        } message: { entry in
            Text(CNL10n.format("将调用 %@ 官方清理命令，不移入废纸篓；后续使用相关包时可能需要重新下载。本次仅处理这一项工具缓存。", entry.tool.displayName))
        }
    }

    private func selectGitRepository() {
        let panel = NSOpenPanel()
        panel.title = CNL10n.string("选择要检查 worktree 的 Git 仓库")
        panel.prompt = CNL10n.string("选择仓库")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.setNativeGitRepository(url) }
    }
}

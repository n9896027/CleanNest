import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CleanNestCore

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    /// Skin-aware accents: `.cosmic` resolves to warm copper / champagne, `.aurora` / `.classic` keep glacial cyan.
    private var settingsSkin: CNVisualSkin { store.effectiveVisualSkin }
    @Environment(\.colorScheme) private var colorScheme
    @State private var localAIEndpointDraft = ""
    @State private var localAIServiceModelIDDraft = ""
    @State private var localAIModelPathDraft = ""
    @State private var inspectedModelPath = ""
    @State private var inspectedDescriptor: LocalModelDescriptor?
    @State private var inspectedPathExists = false
    @State private var omlxAvailable = false
    @State private var localAIExecutablePathDraft = ""
    @State private var showsClearMetricsConfirmation = false
    @State private var showsClearIncidentsConfirmation = false
    @State private var draggedMenuBarMetric: MenuBarMetric? = nil
    @State private var showsResetPreferencesConfirmation = false
    @State private var localAIAdvancedExpanded = false
    @State private var alertThresholdsExpanded = false
    @State private var nativeMonitorSample: NativeMonitorSample? = nil
    @State private var selectedMCPSnippetTarget: MCPClientSnippetTarget = .claudeDesktopAndCursor
    @State private var mcpCopyFeedback: String? = nil
    @State private var cliCopyFeedback: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "设置",
                    subtitle: "管理监测、隐私权限、本机模型与只读接口。"
                )
                HStack(alignment: .top, spacing: 20) {
                    sectionNavigation.frame(width: 206)
                    Divider()
                    ScrollViewReader { proxy in
                        ScrollView {
                            selectedSectionContent
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.bottom, 128)
                        }
                        // Clear zone covers the pill nav plus the gap above it, and a short, steep fade starts right
                        // below a fully visible card: the next card's header never peeks as a half-faded ghost,
                        // while the last line of the card above stays fully opaque (1440x900 first screen).
                        .cnFloatingNavScrollMask(topFadeHeight: 14, clearZoneHeight: 100, fadeHeight: 22)
                        .onAppear {
                            scrollToSettingsTargetIfNeeded(proxy: proxy)
                        }
                        .onChange(of: store.requestedSnapshotScrollTarget) { _, _ in
                            scrollToSettingsTargetIfNeeded(proxy: proxy)
                        }
                        .onChange(of: store.selectedSettingsSection) { _, _ in
                            scrollToSettingsTargetIfNeeded(proxy: proxy)
                        }
                    }
                }
        }
        .padding(.horizontal, CNTheme.pagePadding)
        .padding(.top, 14)
        .padding(.bottom, 0)
        .onAppear {
            syncLocalAIDrafts()
            store.refreshLaunchAtLoginStatus()
            localAIAdvancedExpanded = !store.localAIIsReady
            nativeMonitorSample = store.nativeMonitorSample
        }
        .task(id: store.selectedSettingsSection) {
            if store.selectedSettingsSection == .localAI {
                syncLocalAIDrafts()
            } else if store.selectedSettingsSection == .menuBar {
                nativeMonitorSample = store.nativeMonitorSample
            }
            await store.activateSettingsSection(store.selectedSettingsSection)
        }
        .onChange(of: localAIEndpointDraft) { _, newValue in
            store.localAIDraftEndpoint = newValue
            store.clearLocalAIConfigurationError()
        }
        .onChange(of: localAIServiceModelIDDraft) { _, newValue in
            store.localAIDraftServiceModelID = newValue
            store.clearLocalAIConfigurationError()
        }
        .task(id: localAIModelPathDraft) {
            let path = localAIModelPathDraft
            guard !store.demoMode else { return }
            let info = await PathPresence.inspectModel(path: path, catalog: store.localModelCatalog)
            guard !Task.isCancelled, path == localAIModelPathDraft else { return }
            inspectedPathExists = info.exists
            inspectedDescriptor = info.descriptor
            omlxAvailable = info.omlxAvailable
            inspectedModelPath = path
        }
        .onChange(of: localAIModelPathDraft) { _, newValue in
            store.localAIDraftModelPath = newValue
            store.clearLocalAIConfigurationError()
        }
        .onChange(of: localAIExecutablePathDraft) { _, newValue in
            store.localAIDraftExecutablePath = newValue
            store.clearLocalAIConfigurationError()
        }
        .onReceive(store.nativeMonitorSamplePublisher) { sample in
            guard store.selectedSettingsSection == .menuBar else { return }
            nativeMonitorSample = sample
        }
        .confirmationDialog(
            "清空所有本机历史指标？",
            isPresented: $showsClearMetricsConfirmation,
            titleVisibility: .visible
        ) {
            Button("清空历史记录", role: .destructive) {
                Task { await store.clearMetricHistory() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这只删除 CleanNest 记录的 CPU、内存、磁盘、电池与温度样本；不会删除系统文件。后续采样会重新开始。")
        }
        .confirmationDialog(
            "清空所有异常黑匣子快照？",
            isPresented: $showsClearIncidentsConfirmation,
            titleVisibility: .visible
        ) {
            Button("清空异常快照", role: .destructive) {
                Task { await store.clearIncidentSnapshots() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这只删除 CleanNest 保存在本机的脱敏异常快照（incident-snapshots.json），不会删除历史指标、活动记录或系统文件。")
        }
        .confirmationDialog(
            "恢复安全默认设置？",
            isPresented: $showsResetPreferencesConfirmation,
            titleVisibility: .visible
        ) {
            Button("恢复默认设置", role: .destructive) {
                Task {
                    await store.resetPreferencesToSafeDefaults()
                    syncLocalAIDrafts()
                }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("会关闭由 CleanNest 启动的本机模型并重置模型连接、扫描开关和指标保留期限；不会清除活动、扫描结果、学习规则、历史指标或 macOS 授权。")
        }
        .sheet(item: $store.pendingMCPConfigPreview) { preview in
            MCPConfigPreviewSheet(preview: preview) {
                store.confirmPendingMCPConfigPreview()
            } onCancel: {
                store.pendingMCPConfigPreview = nil
            }
        }
    }

    private var activeTargetSection: CleanNestTargetSettingsSection {
        switch store.selectedSettingsSection {
        case .general, .about, .thermal:
            return .generalAndUpdates
        case .menuBar:
            return .menuBarAndDesktop
        case .scanAndPrivacy:
            return .scanAndPrivacy
        case .localAI:
            return .aiAnalysis
        case .historyAndStorage:
            return .historyData
        case .advanced:
            return .cliAndMCP
        }
    }

    private func targetSectionSymbol(_ section: CleanNestTargetSettingsSection) -> String {
        switch section {
        case .generalAndUpdates: return "gearshape"
        case .menuBarAndDesktop: return "menubar.rectangle"
        case .scanAndPrivacy: return "lock.shield"
        case .aiAnalysis: return "brain.head.profile"
        case .historyData: return "clock"
        case .cliAndMCP: return "terminal"
        }
    }

    private var sectionNavigation: some View {
        let navAccent = store.effectiveVisualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : CNTheme.accent
        return ScrollView {
            VStack(spacing: 3.5) {
                ForEach(CleanNestTargetSettingsSection.allCases) { section in
                    let isSelected = activeTargetSection == section
                    Button {
                        staticUpdate {
                            store.selectedSettingsSection = section.legacySettingsSection
                        }
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: targetSectionSymbol(section))
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? navAccent : .secondary)
                                .frame(width: 20)
                            Text(CNL10n.string(section.displayTitleKey))
                                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9.5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: CNSurfaceTokens.innerBlockRadius, style: .continuous)
                                    .fill(store.effectiveVisualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold.opacity(0.11) : Color.primary.opacity(0.06))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: CNSurfaceTokens.innerBlockRadius, style: .continuous)
                                            .strokeBorder(navAccent.opacity(store.effectiveVisualSkin == .cosmic ? 0.45 : 0.32), lineWidth: 0.8)
                                    )
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
                }
            }
            .padding(8)
            .cnGlassSurface(.l1Stage, cornerRadius: 14, showsShadow: false)
            .padding(.bottom, 132)
        }
        .cnFloatingNavScrollMask(topFadeHeight: 14, clearZoneHeight: 92, fadeHeight: 54)
        .accessibilityLabel("设置分栏")
    }

    @ViewBuilder
    private var selectedSectionContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch activeTargetSection {
            case .generalAndUpdates:
                appearanceCard
                engineCard
                CNDetailSection(title: "连接状态", summary: "引擎、AI 与文件访问", symbol: "checkmark.shield") {
                    readinessDeck
                }
                licenseAndThermalQuickAccessCard
                aboutCard
            case .menuBarAndDesktop:
                menuBarCard
                localModelMenuBarIconCard
                DesktopWidgetsSettingsView(embeddedInSettings: true)
            case .scanAndPrivacy:
                permissionCard
                scanningCard
            case .aiAnalysis:
                localAICard
            case .historyData:
                metricsCard
                incidentFlightRecorderCard
                activityStorageCard
            case .cliAndMCP:
                cliCard
                mcpCard
                    .id("mcp-clients")
                AgentAutopilotSkillOnboardingCard()
                    .id("agent-autopilot-skills")
            }
        }
        .id(activeTargetSection)
    }

    private func scrollToSettingsTargetIfNeeded(proxy: ScrollViewProxy) {
        guard let target = store.requestedSnapshotScrollTarget, !target.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            proxy.scrollTo(target, anchor: .top)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            proxy.scrollTo(target, anchor: .top)
        }
    }

    /// Always-accessible shortcuts for license management, thermal hand-back, and helper removal
    /// without requiring Pro activation or loading heavy Pro telemetry on General settings open.
    private var licenseAndThermalQuickAccessCard: some View {
        SurfaceCard(
            title: "许可、温控交还与助手管理",
            symbol: "fan",
            prominence: .quiet,
            tint: CNTheme.accent
        ) {
            VStack(spacing: 0) {
                settingsRow(
                    symbol: "key.horizontal",
                    title: "管理离线许可与温控方案",
                    detail: "风扇曲线编辑、热护航与离线 CN1 许可已整合至「Pro 工作台 › 性能与温控」。"
                ) {
                    Button("前往性能与温控") {
                        store.openProCockpit(section: .turboAndTelemetry)
                    }
                    .cnSecondaryGlassButton(size: .small)
                }
                CNOpticalDivider().padding(.leading, 43)
                settingsRow(
                    symbol: "arrow.uturn.backward.circle",
                    title: "立即交还系统温控",
                    detail: "无论是否激活许可，随时一键恢复 macOS 默认温控策略。"
                ) {
                    Button("交还系统温控") {
                        _ = store.handBackThermalControl()
                    }
                    .cnSecondaryGlassButton(size: .small)
                }
                CNOpticalDivider().padding(.leading, 43)
                settingsRow(
                    symbol: "trash",
                    title: "移除温控 Helper",
                    detail: "不需要独立风扇调速时可随时卸载本机温控 Helper，不影响只读温度监测。"
                ) {
                    Button("移除 Helper", role: .destructive) {
                        store.removeThermalHelper()
                    }
                    .cnDestructiveGlassButton(size: .small)
                }
            }
        }
    }

    private var localModelMenuBarIconCard: some View {
        SurfaceCard(
            title: "本地模型独立状态栏图标",
            symbol: "rectangle.stack.badge.play",
            prominence: .quiet,
            tint: CNTheme.accent(for: settingsSkin)
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("在菜单栏显示独立本地模型图标")
                            .font(.subheadline.weight(.medium))
                        Text("关闭独立图标仅隐藏菜单栏入口，不会停止任何正在运行的本地模型服务；主监测面板仍保留只读模型状态。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 10)
                    Toggle(
                        "在菜单栏显示独立本地模型图标",
                        isOn: Binding(
                            get: { store.localModelMenuBarEnabled },
                            set: { store.setLocalModelMenuBarEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                }
                HStack {
                    Spacer()
                    Button("打开本地模型") {
                        store.selection = .models
                    }
                    .cnSecondaryGlassButton(size: .small)
                }
            }
        }
    }

    private var readinessDeck: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                readinessItem(
                    title: "本地引擎",
                    status: store.builtInEngineStatusText,
                    detail: store.builtInEngineDetailText,
                    symbol: "gearshape.2",
                    tint: CNTheme.success(for: settingsSkin),
                    section: .general
                )
                readinessItem(
                    title: "本机 AI 分析",
                    status: store.localAIIsReady ? "模型已连接" : "等待设置",
                    detail: store.localAIIsReady ? store.localAIModelDisplayName : "普通扫描仍可继续使用。",
                    symbol: "brain.head.profile",
                    tint: store.localAIIsReady ? CNTheme.accent(for: settingsSkin) : CNTheme.warning,
                    section: .localAI
                )
                readinessItem(
                    title: "文件访问",
                    status: fullDiskAccessStatusText,
                    detail: "由 CleanNest 自身实测",
                    symbol: "lock.shield",
                    tint: store.fullDiskAccessProbeResult == .accessible ? CNTheme.success(for: settingsSkin) : CNTheme.warning,
                    section: .scanAndPrivacy
                )
            }
            VStack(spacing: 10) {
                readinessItem(title: "本地引擎", status: store.builtInEngineStatusText, detail: store.builtInEngineDetailText, symbol: "gearshape.2", tint: CNTheme.success(for: settingsSkin), section: .general)
                readinessItem(title: "本机 AI 分析", status: store.localAIIsReady ? "模型已连接" : "等待设置", detail: store.localAIIsReady ? store.localAIModelDisplayName : "普通扫描仍可继续使用。", symbol: "brain.head.profile", tint: store.localAIIsReady ? CNTheme.accent(for: settingsSkin) : CNTheme.warning, section: .localAI)
                readinessItem(title: "文件访问", status: fullDiskAccessStatusText, detail: "由 CleanNest 自身实测", symbol: "lock.shield", tint: store.fullDiskAccessProbeResult == .accessible ? CNTheme.success(for: settingsSkin) : CNTheme.warning, section: .scanAndPrivacy)
            }
        }
    }

    private func readinessItem(
        title: String,
        status: String,
        detail: String,
        symbol: String,
        tint: Color,
        section: CleanNestSettingsSection
    ) -> some View {
        Button {
            store.selectedSettingsSection = section
        } label: {
            HStack(spacing: 12) {
                CNIconTile(symbol: symbol, tint: tint, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(CNL10n.string(title))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(CNL10n.string(status))
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(CNL10n.string(detail))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
        )
        .accessibilityLabel(CNL10n.format("%@：%@。%@", title, status, detail))
        .accessibilityHint("打开" + section.title + "设置")
    }

    /// One balanced row of the cinematic-background card: icon · title/detail · status capsule (no dead gap).
    private func cosmicPlateRow(symbol: String, title: String, detail: String, status: String, isActive: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isActive ? CNSurfaceTokens.cosmicAmberGold : CNSurfaceTokens.cosmicSecondaryInk)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Text(status)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isActive ? CNSurfaceTokens.cosmicChampagne : CNSurfaceTokens.cosmicSecondaryInk)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(
                    (isActive ? CNSurfaceTokens.cosmicAmberGold.opacity(0.16) : Color.white.opacity(0.05)),
                    in: Capsule()
                )
                .overlay(Capsule().strokeBorder(CNSurfaceTokens.cosmicCopperHairline, lineWidth: 0.5))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func skinTierOptionCard(
        skin: CNVisualSkin,
        badgeKey: String,
        titleKey: String,
        detailKey: String,
        isSelected: Bool,
        isProLocked: Bool
    ) -> some View {
        let isDark = (colorScheme == .dark)
        let accent: Color = {
            switch skin {
            case .classic: return CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
            case .aurora: return CNSurfaceTokens.auroraEmerald(for: colorScheme)
            case .cosmic: return CNSurfaceTokens.cosmicAmberGold
            }
        }()
        return Button {
            store.selectVisualSkin(skin)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(CNL10n.string(badgeKey))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isSelected ? accent : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            accent.opacity(isSelected ? (isDark ? 0.20 : 0.14) : (isDark ? 0.08 : 0.06)),
                            in: Capsule()
                        )
                    Spacer(minLength: 4)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : (isProLocked ? "sparkles" : "circle"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? accent : .secondary)
                }
                Text(CNL10n.string(titleKey))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
                Text(CNL10n.string(detailKey))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(
                (isDark
                    ? Color(red: 0.040, green: 0.052, blue: 0.090).opacity(isSelected ? 0.92 : 0.62)
                    : Color.white.opacity(isSelected ? 0.96 : 0.72)),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? accent.opacity(isDark ? 0.85 : 0.72) : Color.secondary.opacity(0.22),
                        lineWidth: isSelected ? 1.35 : 0.8
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var appearanceCard: some View {
        let isPro = store.proLicenseOverview.isProUnlocked
        let activeSkin = store.effectiveVisualSkin
        let appearanceControl = CNSegmentedFilterBar(
            items: AppAppearancePreference.allCases.map { pref in
                CNSegmentedFilterItem(
                    id: pref,
                    title: CNL10n.string(pref.displayName)
                )
            },
            selection: Binding(
                get: { store.appearancePreference },
                set: { store.setAppearancePreference($0) }
            ),
            scrollsHorizontally: false
        )

        return SurfaceCard(
            title: "界面外观",
            symbol: "sun.max",
            prominence: .prominent,
            tint: activeSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(CNL10n.string("三阶界面皮肤"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(CNL10n.string("经典与极光两款外观永久免费；星海鲲鹏是 Pro 专属的电影级外观，未激活也可随时免费体验，退出后不会保留。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: 10) {
                        skinTierOptionCard(
                            skin: .classic,
                            badgeKey: "免费 · 最省电",
                            titleKey: CNVisualSkin.classic.displayTitleKey,
                            detailKey: "纯平高对比界面，不运行动态背景，最省电。",
                            isSelected: activeSkin == .classic,
                            isProLocked: false
                        )
                        skinTierOptionCard(
                            skin: .aurora,
                            badgeKey: "免费默认",
                            titleKey: CNVisualSkin.aurora.displayTitleKey,
                            detailKey: "原版黑曜夜光与暖白瓷玻璃质感，搭配轻柔的极光动态背景。",
                            isSelected: activeSkin == .aurora,
                            isProLocked: false
                        )
                        skinTierOptionCard(
                            skin: .cosmic,
                            badgeKey: isPro ? "Pro 已解锁" : (store.isShowingCosmicTryOnBanner ? "体验中" : "Pro · 可免费体验"),
                            titleKey: CNVisualSkin.cosmic.displayTitleKey,
                            detailKey: "1600p 高清黑洞星海动态背景，搭配暖铜金色界面。",
                            isSelected: activeSkin == .cosmic,
                            isProLocked: !isPro
                        )
                    }
                }

                if activeSkin == .cosmic {
                    let plateStatus = CosmicPlateCatalog.statusSummary()
                    CNOpticalDivider()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: "film.stack")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CNSurfaceTokens.cosmicAmberGold)
                            Text(CNL10n.string("电影级背景素材"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer(minLength: 8)
                            Text(CNL10n.string(plateStatus.bundled1600pReady ? "已内置 · 离线可用" : "未找到内置素材"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(plateStatus.bundled1600pReady ? CNSurfaceTokens.cosmicChampagne : CNTheme.warning)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(CNSurfaceTokens.cosmicAmberGold.opacity(0.14), in: Capsule())
                        }
                        VStack(spacing: 0) {
                            cosmicPlateRow(
                                symbol: plateStatus.bundled1600pReady ? "checkmark.seal.fill" : "exclamationmark.triangle",
                                title: CNL10n.string("1600p 高清背景"),
                                detail: "2560×1600 · 30 fps · \(plateStatus.formattedBundledSize)",
                                status: CNL10n.string(plateStatus.bundled1600pReady ? "已内置" : "未找到"),
                                isActive: plateStatus.bundled1600pReady
                            )
                            Rectangle()
                                .fill(CNSurfaceTokens.cosmicCopperHairline)
                                .frame(height: 0.5)
                                .padding(.leading, 38)
                            cosmicPlateRow(
                                symbol: plateStatus.onDemand4KReady ? "checkmark.seal.fill" : "square.and.arrow.down",
                                title: CNL10n.string("4K 超清扩展包"),
                                detail: CNL10n.string("预留 4K 超清离线扩展槽位，当前内置 1600p 高清背景已就绪"),
                                status: CNL10n.string(plateStatus.onDemand4KReady ? "已安装" : "预留"),
                                isActive: plateStatus.onDemand4KReady
                            )
                        }
                        .background(
                            CNSurfaceTokens.cosmicAmberGold.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(CNSurfaceTokens.cosmicCopperHairline, lineWidth: 0.7)
                        )
                    }
                }

                CNOpticalDivider()

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("明暗外观")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(CNL10n.string("经典清晰与极光玻璃两套皮肤均完整支持跟随系统、亮色与暗色模式（星海鲲鹏固定为深空暗色）。"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        appearanceControl
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("明暗外观")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(CNL10n.string("经典清晰与极光玻璃两套皮肤均完整支持跟随系统、亮色与暗色模式（星海鲲鹏固定为深空暗色）。"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            Spacer(minLength: 0)
                            appearanceControl
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
        }
    }

    private var engineCard: some View {
        SurfaceCard(title: "内置原生引擎", symbol: "gearshape.2", tint: CNTheme.accent(for: settingsSkin)) {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Circle()
                        .fill(CNTheme.success(for: settingsSkin))
                        .frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.builtInEngineDisplayName)
                            .font(.subheadline.weight(.semibold))
                        Text(store.builtInEngineDetailText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(text: store.builtInEngineStatusText, symbol: "checkmark", style: .success)
                }

                Divider()

                Text("清理、磁盘、系统数据、Agent 与系统状态均由随 App 安装的原生组件完成，不需要下载额外引擎。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var menuBarCard: some View {
        SurfaceCard(
            title: "菜单栏实时监测",
            symbol: "menubar.rectangle",
            prominence: .prominent,
            tint: CNTheme.accent(for: settingsSkin)
        ) {
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("在其他 App 里也能直接看到这台 Mac 的负载")
                            .font(.subheadline.weight(.semibold))
                        Text(store.nativeMonitorDiagnostic)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 10)
                    if store.nativeMonitorIsActive {
                        StatusPill(
                            text: CNL10n.format("%@ 秒刷新", String(describing: store.menuBarConfiguration.refreshInterval.rawValue)),
                            symbol: "dot.radiowaves.left.and.right",
                            style: .success
                        )
                    }
                    Toggle("启用菜单栏实时监测", isOn: Binding(
                        get: { store.menuBarConfiguration.isEnabled },
                        set: { store.setMenuBarMonitoringEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle())
                    .accessibilityLabel(CNL10n.string("启用菜单栏实时监测"))
                }

                Divider()

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(minimum: 220), spacing: 12, alignment: .top),
                        GridItem(.flexible(minimum: 220), spacing: 12, alignment: .top)
                    ],
                    spacing: 12
                ) {
                    menuBarChoice(
                        title: "组合方式",
                        detail: "合并为单一紧凑条，砍掉多项系统间距，远离刘海遮挡。"
                    ) {
                        CNAuroraSegmentedControl(
                            items: [
                                CNAuroraSegmentItem(id: MenuBarGroupingMode.unified, title: "一体紧凑"),
                                CNAuroraSegmentItem(id: MenuBarGroupingMode.individual, title: "独立分项")
                            ],
                            selection: Binding(
                                get: { store.menuBarConfiguration.groupingMode },
                                set: { store.setMenuBarGroupingMode($0) }
                            ),
                            compact: true,
                            fillWidth: true
                        )
                        .accessibilityLabel(CNL10n.string("组合方式"))
                    }

                    menuBarChoice(
                        title: "排版",
                        detail: "将数值与短标签上下叠放，节省刘海屏菜单栏空间。"
                    ) {
                        CNAuroraSegmentedControl(
                            items: [
                                CNAuroraSegmentItem(id: MenuBarPresentationMode.compact, title: "双层紧凑"),
                                CNAuroraSegmentItem(id: MenuBarPresentationMode.separate, title: "展开文字")
                            ],
                            selection: Binding(
                                get: { store.menuBarConfiguration.presentationMode },
                                set: { store.setMenuBarPresentationMode($0) }
                            ),
                            compact: true,
                            fillWidth: true
                        )
                        .accessibilityLabel(CNL10n.string("排版"))
                    }

                    menuBarChoice(
                        title: "磁盘读数",
                        detail: "直接显示启动卷剩余可用空间，底部微条同步展示已用比例。"
                    ) {
                        CNAuroraSegmentedControl(
                            items: [
                                CNAuroraSegmentItem(id: MenuBarDiskDisplayMode.freeSpace, title: "剩余容量"),
                                CNAuroraSegmentItem(id: MenuBarDiskDisplayMode.usedPercent, title: "已用比例")
                            ],
                            selection: Binding(
                                get: { store.menuBarConfiguration.diskDisplayMode },
                                set: { store.setMenuBarDiskDisplayMode($0) }
                            ),
                            compact: true,
                            fillWidth: true
                        )
                        .accessibilityLabel(CNL10n.string("磁盘读数"))
                    }

                    menuBarChoice(title: "刷新频率", detail: "越快越灵敏，也会略增加后台开销。") {
                        CNAuroraSegmentedControl(
                            options: MenuBarRefreshInterval.allCases,
                            selection: Binding(
                                get: { store.menuBarConfiguration.refreshInterval },
                                set: { store.setMenuBarRefreshInterval($0) }
                            ),
                            compact: true,
                            fillWidth: true
                        ) { interval in
                            CNL10n.format("%d 秒", interval.rawValue)
                        }
                        .accessibilityLabel(CNL10n.string("刷新频率"))
                    }

                    menuBarChoice(title: "温度单位", detail: "只改变显示，不改变传感器原始值。") {
                        CNAuroraSegmentedControl(
                            items: [
                                CNAuroraSegmentItem(id: MenuBarTemperatureUnit.celsius, title: "摄氏 °C"),
                                CNAuroraSegmentItem(id: MenuBarTemperatureUnit.fahrenheit, title: "华氏 °F")
                            ],
                            selection: Binding(
                                get: { store.menuBarConfiguration.temperatureUnit },
                                set: { store.setMenuBarTemperatureUnit($0) }
                            ),
                            compact: true,
                            fillWidth: true
                        )
                        .accessibilityLabel(CNL10n.string("温度单位"))
                    }

                    menuBarChoice(title: "网络口径", detail: networkModeDetail) {
                        CNAuroraSegmentedControl(
                            items: [
                                CNAuroraSegmentItem(id: MenuBarNetworkMode.physicalAggregate, title: "物理网卡合计"),
                                CNAuroraSegmentItem(id: MenuBarNetworkMode.automatic, title: "系统主接口"),
                                CNAuroraSegmentItem(id: MenuBarNetworkMode.specific, title: "手动指定")
                            ],
                            selection: Binding(
                                get: { store.menuBarConfiguration.networkMode },
                                set: { store.setMenuBarNetworkMode($0) }
                            ),
                            compact: true,
                            fillWidth: true
                        )
                        .accessibilityLabel(CNL10n.string("网络口径"))
                    }
                }
                .disabled(!store.menuBarConfiguration.isEnabled)

                VStack(spacing: 0) {
                    settingsRow(
                        symbol: "eye.slash",
                        title: "智能隐藏闲置项",
                        detail: "风扇静音停转（0 RPM）或无运行中的本地模型时自动收起，起转或异常时立即浮现。"
                    ) {
                        Toggle("智能隐藏闲置项", isOn: Binding(
                            get: { store.menuBarConfiguration.autoHideIdleMetrics },
                            set: { store.setMenuBarAutoHideIdleMetrics($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                        .accessibilityLabel(CNL10n.string("智能隐藏闲置项"))
                    }
                    Divider().padding(.leading, 43)
                    settingsRow(
                        symbol: "chart.bar.xaxis",
                        title: "显示底部负载微条",
                        detail: "在双层紧凑模式下显示水位微条，内存微条优先反映真实内存压力。"
                    ) {
                        Toggle("显示底部负载微条", isOn: Binding(
                            get: { store.menuBarConfiguration.showLoadMicroBars },
                            set: { store.setMenuBarShowLoadMicroBars($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                        .disabled(store.menuBarConfiguration.presentationMode != .compact)
                        .accessibilityLabel(CNL10n.string("显示底部负载微条"))
                    }
                    Divider().padding(.leading, 43)
                    settingsRow(
                        symbol: "shield.lefthalf.filled",
                        title: "运行风险守卫角标",
                        detail: "平时完全隐身不占宽度；仅在检出孤儿 MCP 进程或 0.0.0.0 局域网暴露端口时浮现提醒。"
                    ) {
                        Toggle("运行风险守卫角标", isOn: Binding(
                            get: { store.menuBarConfiguration.showRuntimeGuardBadge },
                            set: { store.setMenuBarShowRuntimeGuardBadge($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                        .accessibilityLabel(CNL10n.string("运行风险守卫角标"))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 13))
                .disabled(!store.menuBarConfiguration.isEnabled)

                if store.menuBarConfiguration.networkMode == .specific {
                    HStack(spacing: 10) {
                        Label("选择网络接口", systemImage: "network")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Picker("", selection: Binding(
                            get: {
                                store.menuBarConfiguration.selectedNetworkInterface
                                    ?? nativeMonitorSample?.availableNetworkInterfaces.first
                                    ?? ""
                            },
                            set: { store.setMenuBarNetworkInterface($0.isEmpty ? nil : $0) }
                        )) {
                            if nativeMonitorSample?.availableNetworkInterfaces.isEmpty != false {
                                Text("未找到活动接口").tag("")
                            }
                            ForEach(nativeMonitorSample?.availableNetworkInterfaces ?? [], id: \.self) {
                                Text($0).tag($0)
                            }
                        }
                        .labelsHidden()
                        .accessibilityLabel(CNL10n.string("选择网络接口"))
                        .frame(width: 180)
                    }
                    .padding(12)
                    .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 13))
                }

                InlineBanner(
                    title: "菜单栏空间检查",
                    detail: store.menuBarVisibilityDiagnostic,
                    kind: store.menuBarVisibilityDiagnostic.contains("隐藏")
                        || store.menuBarVisibilityDiagnostic.contains("收进")
                        ? .warning
                        : .success
                )

                InlineBanner(
                    title: "异常状态会自动高亮",
                    detail: "橙色与 ! 表示需要留意，红色与 !! 表示严重。判定结合 macOS 热状态、CPU/电池温度、内存压力、磁盘容量、低电量和风扇相对转速；CPU、GPU 或网络繁忙本身不会被当成故障。",
                    kind: .info
                )

                alertThresholdSettings

                menuBarOrderPreviewStrip

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 230), spacing: 10, alignment: .top)],
                    spacing: 10
                ) {
                    ForEach(store.menuBarConfiguration.metrics.map(\.metric)) { metric in
                        menuBarMetricTile(metric)
                    }
                }
                .disabled(!store.menuBarConfiguration.isEnabled)
                .opacity(store.menuBarConfiguration.isEnabled ? 1 : 0.55)

                Divider()

                VStack(spacing: 0) {
                    settingsRow(
                        symbol: "person.badge.clock",
                        title: "登录后常驻菜单栏",
                        detail: store.launchAtLoginDiagnostic
                    ) {
                        HStack(spacing: 8) {
                            if store.launchAtLoginRequiresApproval {
                                Button("在系统设置中允许") { store.openLoginItemsSettings() }
                            }
                            Toggle("登录后常驻菜单栏", isOn: Binding(
                                get: { store.launchAtLoginEnabled },
                                set: { store.setLaunchAtLoginEnabled($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                            .accessibilityLabel(CNL10n.string("登录后常驻菜单栏"))
                        }
                    }
                    Divider().padding(.leading, 43)
                    settingsRow(
                        symbol: "keyboard",
                        title: "全局快捷键",
                        detail: store.globalHotKeyDiagnostic
                    ) {
                        Toggle("启用全局快捷键", isOn: Binding(
                            get: { store.menuBarConfiguration.globalHotKeyEnabled },
                            set: { store.setMenuBarGlobalHotKeyEnabled($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                        .accessibilityLabel(CNL10n.string("启用全局快捷键"))
                    }
                }

                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(CNTheme.success(for: settingsSkin))
                        .padding(.top, 1)
                    Text("指标按你选定的频率在本机读取，不保存网络地址，不上传；退出 CleanNest 后采样立即停止。温度、GPU 和风扇取决于当前硬件是否提供可读计数；菜单栏监测本身不控制风扇，也不要求管理员密码。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("立即刷新") {
                        Task { await store.refreshNativeMonitorNow() }
                    }
                    .disabled(!store.menuBarConfiguration.isEnabled)
                }
            }
        }
    }

    @ViewBuilder
    private func menuBarChoice<Content: View>(
        title: String,
        detail: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold))
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 13))
    }

    private var alertThresholdSettings: some View {
        DisclosureGroup(isExpanded: $alertThresholdsExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 260), spacing: 10, alignment: .top)],
                    spacing: 10
                ) {
                    thresholdPair(
                        title: "CPU 温度",
                        detail: "传感器值；macOS 热状态仍可独立触发。",
                        warning: alertThresholdBinding(\.cpuTemperatureWarningCelsius),
                        critical: alertThresholdBinding(\.cpuTemperatureCriticalCelsius),
                        range: 60...110,
                        suffix: "°C"
                    )
                    thresholdPair(
                        title: "电池温度",
                        detail: "只在硬件返回电池传感器时生效。",
                        warning: alertThresholdBinding(\.batteryTemperatureWarningCelsius),
                        critical: alertThresholdBinding(\.batteryTemperatureCriticalCelsius),
                        range: 30...60,
                        suffix: "°C"
                    )
                    thresholdPair(
                        title: "磁盘剩余",
                        detail: "剩余比例低于阈值时提醒。",
                        warning: alertThresholdBinding(\.diskFreeWarningPercent),
                        critical: alertThresholdBinding(\.diskFreeCriticalPercent),
                        range: 1...30,
                        suffix: "%"
                    )
                    thresholdPair(
                        title: "电池余量",
                        detail: "连接电源或充电时不告警。",
                        warning: alertThresholdBinding(\.batteryLowWarningPercent),
                        critical: alertThresholdBinding(\.batteryLowCriticalPercent),
                        range: 2...40,
                        suffix: "%"
                    )
                    singleThreshold(
                        title: "风扇相对负载",
                        detail: "按该机型报告的最大转速比例，不使用通用 RPM。",
                        value: alertThresholdBinding(\.fanLoadWarningPercent),
                        range: 60...100,
                        suffix: "%"
                    )
                    VStack(alignment: .leading, spacing: 8) {
                        Text("内存压力")
                            .font(.caption.weight(.semibold))
                        Text("macOS 只提供正常、警告、严重等级，不伪造百分比阈值。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Toggle("警告等级就提醒", isOn: Binding(
                            get: { store.menuBarConfiguration.alertThresholds.memoryPressureWarningEnabled },
                            set: { value in
                                store.updateNativeAlertThresholds {
                                    $0.memoryPressureWarningEnabled = value
                                }
                            }
                        ))
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12))
                }

                HStack {
                    Text("菜单栏、弹出面板、系统状态页和告警时间线共用这一份设置。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复保守预设") { store.resetNativeAlertThresholds() }
                        .controlSize(.small)
                }
            }
            .padding(.top, 12)
        } label: {
            HStack(spacing: 10) {
                CNIconTile(symbol: "gauge.with.dots.needle.67percent", tint: CNTheme.warning, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("异常阈值")
                        .font(.subheadline.weight(.semibold))
                    Text("保守预设可调整；每次变色都能回到同一条规则。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(CNTheme.warning.opacity(0.18), lineWidth: 0.7)
        )
    }

    private func alertThresholdBinding(
        _ keyPath: WritableKeyPath<NativeAlertThresholds, Double>
    ) -> Binding<Double> {
        Binding(
            get: { store.menuBarConfiguration.alertThresholds[keyPath: keyPath] },
            set: { value in
                store.updateNativeAlertThresholds { $0[keyPath: keyPath] = value }
            }
        )
    }

    private func thresholdPair(
        title: String,
        detail: String,
        warning: Binding<Double>,
        critical: Binding<Double>,
        range: ClosedRange<Double>,
        suffix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold))
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Stepper(value: warning, in: range, step: 1) {
                    Text(CNL10n.format("提醒 %d%@", Int(warning.wrappedValue.rounded()), suffix))
                        .font(.caption.monospacedDigit())
                }
                Stepper(value: critical, in: range, step: 1) {
                    Text(CNL10n.format("严重 %d%@", Int(critical.wrappedValue.rounded()), suffix))
                        .font(.caption.monospacedDigit())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12))
    }

    private func singleThreshold(
        title: String,
        detail: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        suffix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold))
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Stepper(value: value, in: range, step: 1) {
                Text(CNL10n.format("提醒 %d%@", Int(value.wrappedValue.rounded()), suffix))
                    .font(.caption.monospacedDigit())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12))
    }

    private var networkModeDetail: String {
        switch store.menuBarConfiguration.networkMode {
        case .physicalAggregate:
            return "合计 en 系列物理网卡，避免把 VPN 隧道重复计数。"
        case .automatic:
            return "跟随 macOS 当前主路由，开启 VPN 时可能显示 utun。"
        case .specific:
            return "只计算你指定的一个活动接口。"
        }
    }

    private var menuBarOrderPreviewStrip: some View {
        let enabledMetrics = store.menuBarConfiguration.metrics
            .filter(\.isEnabled)
            .map(\.metric)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.left.and.right.square")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CNTheme.accent(for: settingsSkin))
                Text("菜单栏排布预览（可拖拽调整顺序）")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(store.menuBarConfiguration.groupingMode == .unified ? "一体式紧凑条" : "独立分项")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if enabledMetrics.isEmpty {
                Text("尚未开启任何菜单栏指标，请在下方卡片中打开。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: store.menuBarConfiguration.groupingMode == .unified ? 6 : 10) {
                        ForEach(enabledMetrics) { metric in
                            let sampleValue = nativeMonitorSample?.compactTopValue(
                                metric,
                                temperatureUnit: store.menuBarConfiguration.temperatureUnit,
                                diskDisplayMode: store.menuBarConfiguration.diskDisplayMode
                            ) ?? "—"
                            HStack(spacing: 5) {
                                Image(systemName: "line.3.horizontal")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                                VStack(spacing: 1) {
                                    Text(verbatim: metric == .network ? "↑↓" : sampleValue)
                                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(.primary)
                                    Text(verbatim: metric.compactLabel)
                                        .font(.system(size: 7.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        draggedMenuBarMetric == metric
                                            ? CNTheme.accent(for: settingsSkin)
                                            : CNTheme.hairline,
                                        lineWidth: draggedMenuBarMetric == metric ? 1.1 : 0.65
                                    )
                            )
                            .onDrag {
                                draggedMenuBarMetric = metric
                                return NSItemProvider(object: metric.rawValue as NSString)
                            }
                            .onDrop(
                                of: [UTType.plainText],
                                delegate: MenuBarMetricDropDelegate(
                                    targetMetric: metric,
                                    draggedMetric: $draggedMenuBarMetric,
                                    onReorder: { source, dest in
                                        staticUpdate {
                                            store.reorderMenuBarMetric(source, to: dest)
                                        }
                                    }
                                )
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(12)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .disabled(!store.menuBarConfiguration.isEnabled)
    }

    private func menuBarMetricTile(_ metric: MenuBarMetric) -> some View {
        let preference = store.menuBarConfiguration.preference(for: metric)
        let index = store.menuBarConfiguration.metrics.firstIndex(where: { $0.metric == metric }) ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                CNIconTile(symbol: metric.symbol, tint: metric.tint, size: 32)
                Text(metric.displayName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                VStack(spacing: 1) {
                    Button { store.moveMenuBarMetric(metric, by: -1) } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.plain)
                    .disabled(index == 0)
                    .accessibilityLabel(CNL10n.format("向前移动 %@", metric.displayName))
                    Button { store.moveMenuBarMetric(metric, by: 1) } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.plain)
                    .disabled(index >= store.menuBarConfiguration.metrics.count - 1)
                    .accessibilityLabel(CNL10n.format("向后移动 %@", metric.displayName))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                Toggle(CNL10n.format("在菜单栏显示 %@", metric.displayName), isOn: Binding(
                    get: { preference.isEnabled },
                    set: { store.setMenuBarMetricEnabled($0, metric: metric) }
                ))
                .labelsHidden()
                .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                .controlSize(.small)
                .accessibilityLabel(CNL10n.format("在菜单栏显示 %@", metric.displayName))
            }

            Text(menuBarMetricAvailability(metric))
                .font(.caption2)
                .foregroundStyle(menuBarMetricIsAvailable(metric) ? CNTheme.success(for: settingsSkin) : .secondary)
                .fixedSize(horizontal: false, vertical: true)

            CNAuroraSegmentedControl(
                items: [
                    CNAuroraSegmentItem(id: MenuBarMetricStyle.text, title: "数值"),
                    CNAuroraSegmentItem(id: MenuBarMetricStyle.graph, title: "曲线")
                ],
                selection: Binding(
                    get: { preference.style },
                    set: { store.setMenuBarMetricStyle($0, metric: metric) }
                ),
                compact: true,
                fillWidth: true
            )
            .disabled(!preference.isEnabled)
        }
        .cnOpticalInnerBlock(padding: 12)
    }

    private func menuBarMetricIsAvailable(_ metric: MenuBarMetric) -> Bool {
        nativeMonitorSample?.isAvailable(metric) == true
    }

    private func menuBarMetricAvailability(_ metric: MenuBarMetric) -> String {
        guard let sample = nativeMonitorSample else { return CNL10n.string("等待首个样本") }
        if metric == .fan, sample.fanCount == 0 { return CNL10n.string("本机为无风扇设计") }
        guard sample.isAvailable(metric) else { return CNL10n.string("当前硬件未返回有效值") }
        return sample.detailedValue(metric, temperatureUnit: store.menuBarConfiguration.temperatureUnit)
    }

    private var permissionCard: some View {
        SurfaceCard(title: "安全与权限", symbol: "lock.shield", tint: CNTheme.success(for: settingsSkin)) {
            VStack(spacing: 0) {
                settingsRow(
                    symbol: "externaldrive.badge.checkmark",
                    title: "完全磁盘访问",
                    detail: fullDiskAccessStatusDetail
                ) {
                    HStack(spacing: 8) {
                        if store.fullDiskAccessProbeIsRunning {
                            StaticBusyIndicator().controlSize(.small)
                        } else {
                            StatusPill(
                                text: fullDiskAccessStatusText,
                                symbol: fullDiskAccessStatusSymbol,
                                style: fullDiskAccessStatusStyle
                            )
                        }
                        Button("重新检测") {
                            Task { await store.refreshFullDiskAccessProbe() }
                        }
                        .disabled(store.fullDiskAccessProbeIsRunning)
                        Button(store.waitingForFullDiskAccessReturn ? "等待返回…" : "打开系统设置") {
                            store.openFullDiskAccessSettings()
                        }
                        .disabled(
                            store.waitingForFullDiskAccessReturn
                                || store.fullDiskAccessProbeIsRunning
                        )
                    }
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "trash",
                    title: "恢复策略",
                    detail: "当前所有原生清理与卸载操作只移到废纸篓。"
                ) {
                    StatusPill(text: "不可关闭", symbol: "lock.fill", style: .success)
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "link.badge.plus",
                    title: "符号链接保护",
                    detail: "为避免越过允许目录，符号链接目标一律跳过。"
                ) {
                    StatusPill(text: "已开启", symbol: "checkmark", style: .success)
                }
            }
        }
    }

    private var fullDiskAccessStatusDetail: String {
        if store.waitingForFullDiskAccessReturn {
            return "系统设置已由你手动打开；打开成功不等于已授权。确实离开并返回 CleanNest 后只会重新测试一次。"
        }
        if store.fullDiskAccessProbeIsRunning {
            return "CleanNest 正在由自身做一次轻量访问测试，不会启动递归扫描。"
        }
        switch store.fullDiskAccessProbeResult {
        case .accessible:
            return "CleanNest 自身的访问测试已通过。这是当前实际读取结果，不是“打开系统设置”的成功回执。"
        case .permissionDenied:
            return "CleanNest 自身的访问测试收到权限拒绝。受保护目录的扫描与 AI 采样会先被阻止。"
        case .indeterminate:
            return "本次访问测试无法得出结论。为避免连续授权弹窗，受保护目录仍默认不扫描。"
        }
    }

    private var fullDiskAccessStatusText: String {
        if store.waitingForFullDiskAccessReturn { return "等待返回" }
        switch store.fullDiskAccessProbeResult {
        case .accessible: return "访问测试通过"
        case .permissionDenied: return "访问测试未通过"
        case .indeterminate: return "状态待确认"
        }
    }

    private var fullDiskAccessStatusSymbol: String {
        if store.waitingForFullDiskAccessReturn { return "arrow.uturn.backward" }
        switch store.fullDiskAccessProbeResult {
        case .accessible: return "checkmark"
        case .permissionDenied: return "lock.fill"
        case .indeterminate: return "questionmark"
        }
    }

    private var fullDiskAccessStatusStyle: StatusPill.Style {
        if store.waitingForFullDiskAccessReturn { return .neutral }
        switch store.fullDiskAccessProbeResult {
        case .accessible: return .success
        case .permissionDenied: return .warning
        case .indeterminate: return .neutral
        }
    }

    private var localAICard: some View {
        SurfaceCard(
            title: "本机 AI 分析",
            symbol: "brain.head.profile",
            prominence: .prominent,
            tint: CNTheme.accentSecondary(for: settingsSkin)
        ) {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Circle()
                        .fill(localAIStatusColor)
                        .frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(CNL10n.string(localAIStatusTitle))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(CNL10n.string(localAIStatusDetail))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 12)
                    if localAIDraftIsDirty {
                        StatusPill(text: "待保存", symbol: "pencil", style: .warning)
                    } else if store.localAIServiceState.isBusy {
                        StaticBusyIndicator().controlSize(.small)
                    } else if store.localAIIsReady {
                        StatusPill(
                            text: store.localAIProcessOwned ? "App 管理" : "复用本机服务",
                            symbol: "checkmark",
                            style: .success
                        )
                    }
                    Toggle("启用本机 AI 分析", isOn: Binding(
                        get: { store.localAIEnabled },
                        set: { store.setLocalAIEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                    .accessibilityLabel(CNL10n.string("启用本机 AI 分析"))
                    .help(CNL10n.string("关闭后普通规则扫描仍可使用；只会停止由 CleanNest 自己启动的模型进程。"))
                }

                Divider()

                VStack(spacing: 10) {
                    HStack(spacing: 9) {
                        Text("当前模型")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 72, alignment: .leading)
                        Picker("选择本机模型", selection: $localAIModelPathDraft) {
                            if localAIModelPathDraft.isEmpty {
                                Text("请选择一个本机模型").tag("")
                            }
                            ForEach(store.localAIAvailableModels) { model in
                                Text(localAIModelPickerLabel(model)).tag(model.path)
                            }
                            if !localAIModelPathDraft.isEmpty,
                               !store.localAIAvailableModels.contains(where: { $0.path == localAIModelPathDraft }) {
                                Text(localAIUnmatchedModelLabel(for: localAIModelPathDraft))
                                    .tag(localAIModelPathDraft)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("localAI.modelPicker")
                        if store.localAIModelCatalogIsRefreshing {
                            StaticBusyIndicator()
                                .controlSize(.small)
                                .frame(width: 70)
                        } else {
                            Button("扫描模型") {
                                Task { await store.refreshLocalModelCatalog() }
                            }
                            .cnSecondaryGlassButton(size: .small)
                            .accessibilityIdentifier("localAI.scanModels")
                        }
                        Button("选择其他…") { chooseLocalAIModel() }
                            .cnSecondaryGlassButton(size: .small)
                    }

                    if let model = selectedLocalAIModel {
                        HStack(spacing: 11) {
                            CNIconTile(symbol: "cpu", tint: CNTheme.accentSecondary(for: settingsSkin), size: 34)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(model.displayName)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text(localAIModelFacts(model))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            StatusPill(text: "本机模型", symbol: "lock.shield", style: .success)
                        }
                        .cnOpticalInnerBlock(padding: 12)
                    } else {
                        Label(CNL10n.string(store.localAIModelCatalogDiagnostic), systemImage: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    DisclosureGroup(isExpanded: $localAIAdvancedExpanded) {
                        VStack(spacing: 10) {
                            HStack(spacing: 9) {
                                Text("服务地址")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 72, alignment: .leading)
                                TextField("http://127.0.0.1:8080/v1", text: $localAIEndpointDraft)
                                    .textFieldStyle(.roundedBorder)
                            }

                            HStack(spacing: 9) {
                                Text("API 模型")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 72, alignment: .leading)
                                Picker("选择服务公布的模型短名", selection: $localAIServiceModelIDDraft) {
                                    Text(serviceModelAutomaticLabel).tag("")
                                    ForEach(store.localAIAvailableServiceModelIDs, id: \.self) { modelID in
                                        Text(serviceModelPickerLabel(modelID)).tag(modelID)
                                    }
                                    if !localAIServiceModelIDDraft.isEmpty,
                                       !store.localAIAvailableServiceModelIDs.contains(where: {
                                           $0.caseInsensitiveCompare(localAIServiceModelIDDraft) == .orderedSame
                                       }) {
                                        Text(localAIServiceModelIDDraft).tag(localAIServiceModelIDDraft)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("localAI.serviceModelPicker")
                            }

                            Label(
                                "oMLX 调用必须使用 /v1/models 返回的短名；下方模型与程序只用于 CleanNest 自己启动 oMLX 或 MLX-LM。",
                                systemImage: "arrow.triangle.branch"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                            HStack(spacing: 9) {
                                Text("目录路径")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 72, alignment: .leading)
                                TextField("本机 MLX 模型目录", text: $localAIModelPathDraft)
                                    .textFieldStyle(.roundedBorder)
                                    .lineLimit(1)
                            }

                            HStack(spacing: 9) {
                                Text("运行程序")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 72, alignment: .leading)
                                TextField("omlx 或 mlx_lm.server 可执行文件", text: $localAIExecutablePathDraft)
                                    .textFieldStyle(.roundedBorder)
                                    .lineLimit(1)
                                Button("选择…") { chooseLocalAIExecutable() }
                                    .cnSecondaryGlassButton(size: .small)
                                if omlxAvailable {
                                    Button("使用 oMLX") {
                                        localAIExecutablePathDraft = "/opt/homebrew/bin/omlx"
                                    }
                                    .cnSecondaryGlassButton(size: .small)
                                }
                            }
                        }
                        .padding(.top, 11)
                    } label: {
                        HStack(spacing: 8) {
                            Label("连接与高级设置", systemImage: "slider.horizontal.3")
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text(localAIEndpointDraft)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .tint(CNTheme.accentSecondary(for: settingsSkin))
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(Color.white.opacity(0.07), lineWidth: 0.65)
                    )
                }
                .disabled(!store.localAIEnabled || store.localAIServiceState.isBusy)

                InlineBanner(
                    title: "启停与运行诊断已经归到本地模型页面",
                    detail: "设置页只保存 CleanNest 要连接的回环地址、API 短名和自启程序；启动、停止、守护、端口与客户端实连请在「运行 › 本地模型」处理。",
                    kind: .info
                )

                if let configurationError = store.localAIConfigurationError {
                    Label(configurationError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(CNTheme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(alignment: .center, spacing: 12) {
                    Label("只发送名称、脱敏路径、大小、类型、时间和扫描说明；不读取文件内容，AI 也不能勾选或删除。", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 10)
                    Button("打开本地模型") { store.selection = .models }
                        .cnPrimaryAuroraButton(size: .small)
                    Button("诊断详情") { store.showLocalAIDiagnostic() }
                        .cnSecondaryGlassButton(size: .small)
                    Button("仅保存并检测") {
                        Task {
                            _ = await applyLocalAIDrafts()
                        }
                    }
                    .cnSecondaryGlassButton(size: .small)
                    .accessibilityIdentifier("localAI.saveAndProbe")
                    .disabled(!store.localAIEnabled || store.localAIServiceState.isBusy)
                }
            }
        }
    }

    private var localAIStatusTitle: String {
        switch store.localAIServiceState {
        case .disabled: return "本机 AI 已关闭"
        case .unchecked: return "尚未检测本机模型"
        case .checking: return "正在检测本机模型…"
        case .starting: return "正在载入本机模型…"
        case .stopping: return "正在停止本机模型…"
        case .ready: return CNL10n.format("%@ 已连接", String(describing: store.localAIModelDisplayName))
        case .unavailable: return "本机模型尚未连接"
        }
    }

    private var localAIStatusDetail: String {
        switch store.localAIServiceState {
        case .disabled:
            return "普通扫描仍可继续使用。"
        case .unchecked:
            return "保存设置后即可检测，无需打开终端。"
        case .checking:
            return "正在检查回环服务与所选模型。"
        case .starting:
            return "大型模型首次载入可能需要几十秒，界面仍可继续使用。"
        case .stopping:
            return "正在安全结束由 CleanNest 启动的模型进程。"
        case .ready(let modelID):
            return modelID
        case .unavailable(let detail):
            return detail
        }
    }

    private var localAIStatusColor: Color {
        switch store.localAIServiceState {
        case .ready: return CNTheme.success(for: settingsSkin)
        case .checking, .starting, .stopping: return CNTheme.accent
        case .disabled, .unchecked: return Color.secondary
        case .unavailable: return CNTheme.warning
        }
    }

    private var localAIDraftIsDirty: Bool {
        localAIEndpointDraft != store.localAIEndpoint
            || localAIServiceModelIDDraft != store.localAIServiceModelID
            || localAIModelPathDraft != store.localAIModelPath
            || localAIExecutablePathDraft != store.localAIExecutablePath
    }

    private var serviceModelAutomaticLabel: String {
        if let defaultModelID = store.localAIDefaultServiceModelID, !defaultModelID.isEmpty {
            return CNL10n.format("自动（服务默认：%@）", defaultModelID)
        }
        return CNL10n.string("自动（读取服务默认模型）")
    }

    private func serviceModelPickerLabel(_ modelID: String) -> String {
        let lowered = modelID.lowercased()
        if lowered.contains("dflash") || lowered.contains("draftmodel") {
            return CNL10n.format("%@ · DFlash 加速草稿（不要直接选择）", modelID)
        }
        return modelID
    }

    private var selectedLocalAIModel: LocalModelDescriptor? {
        store.localAIAvailableModels.first { $0.path == localAIModelPathDraft }
            ?? (inspectedModelPath == localAIModelPathDraft ? inspectedDescriptor : nil)
    }

    private func localAIUnmatchedModelLabel(for path: String) -> String {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let components = url.pathComponents
        let last = url.lastPathComponent
        var baseName = last
        if let repoComponent = components.first(where: { $0.hasPrefix("models--") }) {
            let parts = repoComponent.dropFirst("models--".count).split(separator: "-").map(String.init)
            let repoName = repoComponent
                .replacingOccurrences(of: "models--", with: "")
                .components(separatedBy: "--")
                .last ?? repoComponent
            let genericSubfolders: Set<String> = ["4-bit", "8-bit", "4bit", "8bit", "fp16", "bf16", "main"]
            if genericSubfolders.contains(last.lowercased()) {
                baseName = "\(repoName) (\(last))"
            } else if !parts.isEmpty {
                baseName = repoName
            }
        } else {
            let parent = url.deletingLastPathComponent().lastPathComponent
            let genericSubfolders: Set<String> = ["4-bit", "8-bit", "4bit", "8bit", "fp16", "bf16", "main"]
            if genericSubfolders.contains(last.lowercased()), !parent.isEmpty, parent != "/" {
                baseName = "\(parent) (\(last))"
            }
        }
        if path == inspectedModelPath && !inspectedPathExists {
            return CNL10n.format("%@（目录未找到）", baseName)
        }
        return baseName
    }

    private func localAIModelPickerLabel(_ model: LocalModelDescriptor) -> String {
        var details: [String] = []
        if let quantization = model.quantization { details.append(quantization) }
        if model.weightBytes > 0 { details.append(CleanNestFormatting.bytes(model.weightBytes)) }
        guard !details.isEmpty else { return model.displayName }
        return "\(model.displayName) · \(details.joined(separator: " · "))"
    }

    private func localAIModelFacts(_ model: LocalModelDescriptor) -> String {
        var details: [String] = []
        if let architecture = model.architecture { details.append(architecture) }
        else if let modelType = model.modelType { details.append(modelType) }
        if let quantization = model.quantization { details.append(quantization) }
        if model.weightBytes > 0 { details.append(CleanNestFormatting.bytes(model.weightBytes)) }
        return details.isEmpty ? "MLX 模型" : details.joined(separator: " · ")
    }

    private var metricsCard: some View {
        SurfaceCard(title: "历史指标", symbol: "chart.xyaxis.line", tint: CNTheme.accent) {
            VStack(spacing: 0) {
                settingsRow(
                    symbol: "clock.arrow.circlepath",
                    title: "连续本机采样",
                    detail: "每 60 秒记录 CPU、内存、磁盘、电池与温度；使用 SQLite WAL，只保存在这台 Mac。"
                ) {
                    StatusPill(
                        text: store.metricsSamplingIsActive ? "正在采样" : "等待引擎",
                        symbol: store.metricsSamplingIsActive ? "checkmark" : "pause",
                        style: store.metricsSamplingIsActive ? .success : .neutral
                    )
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "calendar.badge.clock",
                    title: "保留期限",
                    detail: "到期样本自动清理，不影响当前系统状态。"
                ) {
                    Picker("保留期限", selection: Binding(
                        get: { store.metricsRetentionDays },
                        set: { days in Task { await store.setMetricsRetentionDays(days) } }
                    )) {
                        Text("7 天").tag(7)
                        Text("30 天").tag(30)
                        Text("90 天").tag(90)
                        Text("1 年").tag(365)
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "trash",
                    title: "删除历史指标",
                    detail: CNL10n.metricsDiagnostic(store.metricsDiagnostic)
                ) {
                    Button("清空…", role: .destructive) {
                        showsClearMetricsConfirmation = true
                    }
                    .cnDestructiveGlassButton(size: .small)
                }
            }
        }
    }

    private var incidentFlightRecorderCard: some View {
        SurfaceCard(title: "异常黑匣子快照", symbol: "waveform.badge.exclamationmark", tint: CNTheme.warning) {
            VStack(spacing: 0) {
                settingsRow(
                    symbol: "tray.full",
                    title: "已保存快照数量",
                    detail: store.incidentFlightRecorderDiagnostic
                        ?? CNL10n.format("当前保留 %d / 50 条脱敏异常抓拍，仅存本机。", store.incidentSnapshots.count)
                ) {
                    StatusPill(
                        text: CNL10n.format("%d / 50 条", store.incidentSnapshots.count),
                        symbol: "lock.shield",
                        style: store.incidentSnapshots.isEmpty ? .success : .warning
                    )
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "chart.xyaxis.line",
                    title: "时间线锚点回放",
                    detail: "在「系统 › 系统状态 › 趋势与告警」中点击任意锚点查看当时的五维内存与 Top 6 脱敏进程。"
                ) {
                    Button("查看黑匣子") {
                        store.openSystemStatusTrends()
                    }
                    .cnSecondaryGlassButton(size: .small)
                }
                CNOpticalDivider().padding(.leading, 43)
                settingsRow(
                    symbol: "trash",
                    title: "清空异常快照",
                    detail: "删除本机 incident-snapshots.json，不影响历史指标或活动记录。"
                ) {
                    Button("清空异常快照…", role: .destructive) {
                        showsClearIncidentsConfirmation = true
                    }
                    .cnDestructiveGlassButton(size: .small)
                    .disabled(store.incidentSnapshots.isEmpty)
                }
            }
        }
    }

    private var activityStorageCard: some View {
        SurfaceCard(title: "活动与累计成果", symbol: "clock.arrow.circlepath", tint: CNTheme.accentSecondary(for: settingsSkin)) {
            VStack(spacing: 0) {
                settingsRow(
                    symbol: "list.bullet.rectangle",
                    title: "记录与恢复",
                    detail: CNL10n.format("当前保留 %@ 条活动摘要；清理账本与助手恢复点独立保管，不会随摘要清空。", String(describing: store.activities.count))
                ) {
                    HStack(spacing: 8) {
                        Button("前往记录与恢复") { store.selection = .activity }
                            .cnSecondaryGlassButton(size: .small)
                        Button("前往清理偏好") { store.openCleanupSpace(mode: .preferences) }
                            .cnSecondaryGlassButton(size: .small)
                    }
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "chart.bar.xaxis",
                    title: "累计成果",
                    detail: CNL10n.format("已处理 %@；清空活动明细不会让这些计数归零。", String(describing: CleanNestFormatting.bytes(store.activityLifetimeTotals.processedBytes)))
                ) {
                    StatusPill(text: "独立保存", symbol: "checkmark", style: .success)
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "folder",
                    title: "本机存储边界",
                    detail: "活动明细、累计成果与历史指标分别保存；删除其中一种不会连带删除另外两种。"
                ) {
                    StatusPill(text: "只在本机", symbol: "lock.shield", style: .success)
                }
            }
        }
    }

    private var cliCard: some View {
        SurfaceCard(title: "只读命令行工具（cleannest CLI）", symbol: "apple.terminal", tint: CNTheme.accent(for: settingsSkin)) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("随 App 内置的只读终端诊断工具")
                            .font(.subheadline.weight(.semibold))
                        Text("支持 status、ports、orphans、doctor、containers、scan 与 --json 输出；100% 只读，不含任何删除文件或结束进程的子命令。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(text: "100% 只读", symbol: "lock.shield", style: .success)
                }

                cliSymlinkAssistantRow

                HStack(spacing: 8) {
                    Text(cliExecutablePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("复制路径") {
                        copyToPasteboard(cliExecutablePath)
                        cliCopyFeedback = CNL10n.string("已复制 cleannest 可执行文件路径")
                    }
                    .cnSecondaryGlassButton(size: .mini)
                    Button("刷新状态") {
                        store.refreshCLIMCPIntegrationStatus()
                    }
                    .cnSecondaryGlassButton(size: .mini)
                }
                .cnOpticalInnerBlock(padding: 10)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text("手动创建软链或通过 Homebrew 安装")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("复制 Homebrew 命令") {
                            copyToPasteboard("brew install --cask n9896027/tap/cleannest")
                            cliCopyFeedback = CNL10n.string("已复制 Homebrew 安装命令")
                        }
                        .cnSecondaryGlassButton(size: .mini)
                        Button("复制软链命令") {
                            copyToPasteboard(cliSymlinkCommand)
                            cliCopyFeedback = CNL10n.string("已复制 cleannest 软链命令")
                        }
                        .cnSecondaryGlassButton(size: .mini)
                    }

                    Text(cliSymlinkCommand)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cnOpticalInnerBlock(padding: 10)

                    if let feedback = cliCopyFeedback {
                        Label(feedback, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(CNTheme.success(for: settingsSkin))
                    }
                }

                Text("常用命令：cleannest status --json · cleannest ports --worktrees-only --json · cleannest containers --json · cleannest orphans --json · cleannest doctor --json")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var cliSymlinkAssistantRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("用户目录快捷软链（~/.local/bin/cleannest · 免 sudo）")
                        .font(.caption.weight(.semibold))
                    Text(cliSymlinkDetailText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                cliSymlinkStatusPill
                cliSymlinkActionButtons
            }
            if let pathHint = cliPathExportHint {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(CNTheme.warning)
                    Text(pathHint)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("复制 PATH 配置") {
                        copyToPasteboard("export PATH=\"$HOME/.local/bin:$PATH\"")
                        cliCopyFeedback = CNL10n.string("已复制 PATH 导出语句")
                    }
                    .cnSecondaryGlassButton(size: .mini)
                }
            }
        }
        .cnOpticalInnerBlock(padding: 11)
    }

    @ViewBuilder
    private var cliSymlinkStatusPill: some View {
        switch store.cliSymlinkState {
        case .linkedToCurrentApp:
            StatusPill(text: "已关联当前应用", symbol: "checkmark.circle", style: .success)
        case .linkedToOtherCleanNest:
            StatusPill(text: "指向旧副本", symbol: "exclamationmark.triangle", style: .warning)
        case .conflictNonCleanNest:
            StatusPill(text: "同名冲突保护", symbol: "hand.raised", style: .warning)
        case .notLinked(_, _, let hb):
            if hb != nil {
                StatusPill(text: "Homebrew 已就绪", symbol: "checkmark.circle", style: .success)
            } else {
                StatusPill(text: "尚未创建软链", symbol: "link", style: .neutral)
            }
        }
    }

    @ViewBuilder
    private var cliSymlinkActionButtons: some View {
        switch store.cliSymlinkState {
        case .linkedToCurrentApp:
            Button("移除软链") {
                store.removeCLISymlink()
            }
            .cnDestructiveGlassButton(size: .small)
        case .linkedToOtherCleanNest:
            HStack(spacing: 6) {
                Button("更新到当前版本") {
                    store.installCLISymlink()
                }
                .cnPrimaryAuroraButton(size: .small)
                Button("移除软链") {
                    store.removeCLISymlink()
                }
                .cnDestructiveGlassButton(size: .small)
            }
        case .conflictNonCleanNest:
            EmptyView()
        case .notLinked:
            Button("一键创建软链") {
                store.installCLISymlink()
            }
            .cnPrimaryAuroraButton(size: .small)
        }
    }

    private var cliSymlinkDetailText: String {
        switch store.cliSymlinkState {
        case .linkedToCurrentApp(_, let target, _):
            return CNL10n.format("当前已指向：%@", target)
        case .linkedToOtherCleanNest(_, let target, _):
            return CNL10n.format("当前指向另一份 CleanNest：%@", target)
        case .conflictNonCleanNest(_, let detail):
            return detail
        case .notLinked(_, _, let hb):
            if let hb {
                return CNL10n.format("已检测到系统路径 %@；也可额外绑定 ~/.local/bin/cleannest。", hb)
            }
            return CNL10n.string("在 ~/.local/bin 下创建指向当前 App 内置只读 CLI 的符号链接；若存在非 CleanNest 同名文件会自动中止。")
        }
    }

    private var cliPathExportHint: String? {
        switch store.cliSymlinkState {
        case .linkedToCurrentApp(_, _, let inPATH), .linkedToOtherCleanNest(_, _, let inPATH):
            return inPATH ? nil : CNL10n.string("当前环境变量 PATH 尚未包含 ~/.local/bin，可将导出语句加入 ~/.zshrc。")
        case .conflictNonCleanNest, .notLinked:
            return nil
        }
    }

    private var cliExecutablePath: String {
        store.bundledCLIExecutablePath
    }

    private var cliSymlinkCommand: String {
        "mkdir -p ~/.local/bin && ln -sf \"\(cliExecutablePath)\" ~/.local/bin/cleannest"
    }

    private var mcpCard: some View {
        let registeredCount = store.mcpClientStatuses.filter { $0.state.isRegisteredCurrent }.count
        let totalClients = store.mcpClientStatuses.count
        return SurfaceCard(title: "MCP 服务与 10 款 AI 客户端接入", symbol: "terminal", tint: CNTheme.accentSecondary(for: settingsSkin)) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("把 CleanNest 的本机证据与 Pro 令牌化协同能力接入你的 AI 客户端")
                            .font(.subheadline.weight(.semibold))
                        Text("通过本机 stdio 运行，无 HTTP 端口；17 项免费只读工具永久无锁，5 项 Pro 令牌化协同工具经 Developer ID 签名本地 UDS Broker 串行守护，零原始路径与 PID 参数。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 5) {
                        StatusPill(
                            text: CNL10n.format("%d 只读 + %d Pro 协同", ReadOnlyIntegrationCatalog.mcpToolCount, ProAutopilotMCPToolCatalog.toolDescriptors.count),
                            symbol: "lock.shield",
                            style: .success
                        )
                        if totalClients > 0 {
                            StatusPill(
                                text: CNL10n.format("已接入 %d / %d 款客户端", registeredCount, totalClients),
                                symbol: nil,
                                style: registeredCount > 0 ? .success : .neutral,
                                showDot: false
                            )
                        }
                    }
                }

                if let msg = store.cliMCPIntegrationMessage {
                    HStack(spacing: 8) {
                        Image(systemName: store.cliMCPIntegrationIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(store.cliMCPIntegrationIsWarning ? CNTheme.warning : CNTheme.success(for: settingsSkin))
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(store.cliMCPIntegrationIsWarning ? CNTheme.warning : .primary)
                        Spacer()
                    }
                    .padding(10)
                    .background(
                        (store.cliMCPIntegrationIsWarning ? CNTheme.warning : CNTheme.success(for: settingsSkin)).opacity(0.09),
                        in: RoundedRectangle(cornerRadius: 9)
                    )
                }

                if !store.mcpClientStatuses.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("本机 AI 客户端受控接入（先预览脱敏 Diff + 原文件备份，绝不静默改写）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        VStack(spacing: 6) {
                            ForEach(store.mcpClientStatuses) { summary in
                                mcpClientStatusRow(summary)
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text(mcpExecutablePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("复制路径") {
                        copyToPasteboard(mcpExecutablePath)
                        mcpCopyFeedback = CNL10n.string("已复制可执行文件路径")
                    }
                }
                .padding(10)
                .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text("手动复制接入片段")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("目标客户端", selection: $selectedMCPSnippetTarget) {
                            ForEach(MCPClientSnippetTarget.allCases) { target in
                                Text(target.displayName).tag(target)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 260)
                        Button("复制接入配置") {
                            copyToPasteboard(mcpConfiguration)
                            mcpCopyFeedback = CNL10n.format("已复制 %@ 配置", selectedMCPSnippetTarget.displayName)
                        }
                        .controlSize(.small)
                    }

                    Text(mcpConfiguration)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))

                    if let feedback = mcpCopyFeedback {
                        Label(feedback, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(CNTheme.success(for: settingsSkin))
                    }
                }

                Text("可读取：最新状态、历史趋势、统一内存五维沙盘、Agent/MCP 进程树、监听端口与 Worktree、新机与开发体检、容器虚拟盘与模拟器审计、内存进程、磁盘证据、系统数据摘要、本地模型磁盘账本、清理预览和活动记录。所有路径均在输出前脱敏为用户目录相对形式。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func mcpClientStatusRow(_ summary: MCPClientStatusSummary) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(summary.client.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(summary.configPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(mcpClientDetailText(summary.state))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            mcpClientBadge(summary.state)
            mcpClientButtons(summary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8.5)
        .background(CNTheme.surfaceSubtle.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder
    private func mcpClientBadge(_ state: MCPClientRegistrationState) -> some View {
        switch state {
        case .registeredCurrent:
            StatusPill(text: "已接入", symbol: "checkmark.circle", style: .success)
        case .registeredDifferentPath:
            StatusPill(text: "路径待同步", symbol: "arrow.triangle.2.circlepath", style: .warning)
        case .notRegistered(_, let detected, _):
            StatusPill(
                text: detected ? "未接入" : "未检测到目录",
                symbol: detected ? "plus.circle" : "circle.dashed",
                style: .neutral
            )
        case .malformedConfig:
            StatusPill(text: "只读保护", symbol: "exclamationmark.shield", style: .warning)
        }
    }

    @ViewBuilder
    private func mcpClientButtons(_ summary: MCPClientStatusSummary) -> some View {
        switch summary.state {
        case .registeredCurrent:
            Button("预览移除…") {
                store.requestMCPConfigPreview(client: summary.client, action: .remove)
            }
            .cnDestructiveGlassButton(size: .small)
        case .registeredDifferentPath:
            HStack(spacing: 6) {
                Button("预览更新…") {
                    store.requestMCPConfigPreview(client: summary.client, action: .installOrUpdate)
                }
                .cnPrimaryAuroraButton(size: .small)
                Button("预览移除…") {
                    store.requestMCPConfigPreview(client: summary.client, action: .remove)
                }
                .cnDestructiveGlassButton(size: .small)
            }
        case .notRegistered:
            Button("预览并接入…") {
                store.requestMCPConfigPreview(client: summary.client, action: .installOrUpdate)
            }
            .cnPrimaryAuroraButton(size: .small)
        case .malformedConfig:
            EmptyView()
        }
    }

    private func mcpClientDetailText(_ state: MCPClientRegistrationState) -> String {
        switch state {
        case .registeredCurrent(_, let siblings):
            return siblings > 0
                ? CNL10n.format("已指向当前 CleanNestMCP · 同文件其余 %lld 项服务保持原样", Int64(siblings))
                : CNL10n.string("已指向当前 CleanNestMCP")
        case .registeredDifferentPath(let cmd, _):
            return CNL10n.format("当前指向旧路径：%@", cmd)
        case .notRegistered(let exists, _, let siblings):
            if exists {
                return siblings > 0
                    ? CNL10n.format("配置文件存在（含 %lld 项既有 MCP 服务，写入时无损保留）", Int64(siblings))
                    : CNL10n.string("配置文件存在，尚未注册 cleannest")
            }
            return CNL10n.string("配置文件尚未创建；确认接入后将以 0600 权限新建")
        case .malformedConfig(let reason):
            return reason
        }
    }

    private var mcpExecutablePath: String {
        store.bundledMCPExecutablePath
    }

    private var mcpConfiguration: String {
        selectedMCPSnippetTarget.snippet(executablePath: mcpExecutablePath)
    }

    private func copyToPasteboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private var scanningCard: some View {
        SurfaceCard(title: "扫描范围", symbol: "scope", tint: CNTheme.warning) {
            VStack(spacing: 0) {
                settingsRow(
                    symbol: "hammer",
                    title: "开发者模式",
                    detail: "扫描 Xcode、Homebrew、npm、pip、Playwright、Cargo 与 CocoaPods 的可再生成缓存。"
                ) {
                    Toggle("开发者模式", isOn: Binding(
                        get: { store.developerMode },
                        set: { store.setDeveloperMode($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                    .accessibilityLabel(CNL10n.string("开发者模式"))
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "square.stack.3d.up",
                    title: "应用缓存",
                    detail: "默认关闭；开启后只展示，不会自动勾选。"
                ) {
                    Toggle("应用缓存", isOn: $store.includeApplicationCaches)
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                        .accessibilityLabel(CNL10n.string("应用缓存"))
                }
                Divider().padding(.leading, 43)
                settingsRow(
                    symbol: "externaldrive",
                    title: "外接磁盘",
                    detail: "磁盘浏览可以手动选择外接卷；后台自动扫描保持关闭。"
                ) {
                    StatusPill(text: "手动选择", symbol: "cursorarrow.click", style: .neutral)
                }
            }
        }
    }

    private var aboutCard: some View {
        SurfaceCard(title: "关于 CleanNest", brandMark: true, tint: CNTheme.accentSecondary(for: settingsSkin)) {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    CNNestMark(size: 58)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(AppMetadata.displayVersion)
                            .font(.headline)
                        Text("独立的原生 macOS 清理与系统维护客户端。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("内置原生引擎，无需安装 Homebrew 或任何外部清理引擎。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                Divider()
                    .padding(.vertical, 15)

                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CNTheme.accent)
                        .frame(width: 30, height: 30)
                        .background(CNTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("软件更新")
                            .font(.subheadline.weight(.medium))
                        Text(updateStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        store.presentUpdateChecker()
                    } label: {
                        Text(CNL10n.string(store.appUpdateState.isChecking ? "正在检查…" : "检查更新"))
                    }
                    .disabled(store.appUpdateState.isChecking)
                    .accessibilityLabel(CNL10n.string(store.appUpdateState.isChecking ? "正在检查…" : "检查更新"))
                }

                Divider()
                    .padding(.vertical, 15)

                HStack(spacing: 12) {
                    CNIconTile(symbol: "clock.arrow.2.circlepath", tint: CNTheme.accent, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("自动检查更新")
                            .font(.subheadline.weight(.medium))
                        Text("App 运行期间每 24 小时检查一次；发现新版本才提醒，不会自动下载或安装。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("自动检查更新", isOn: Binding(
                        get: { store.automaticallyChecksForUpdates },
                        set: { store.setAutomaticallyChecksForUpdates($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                    .accessibilityLabel(CNL10n.string("自动检查更新"))
                }

                Divider()
                    .padding(.vertical, 15)

                HStack(spacing: 12) {
                    CNIconTile(symbol: "doc.text.magnifyingglass", tint: CNTheme.accentSecondary(for: settingsSkin), size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("开源协议与贡献者约定")
                            .font(.subheadline.weight(.medium))
                        Text("采用 GNU GPL v3.0 开源发布；外部代码贡献适用贡献者许可协议（CLA）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Button("GPL-3.0") {
                            if let url = URL(string: "https://github.com/n9896027/CleanNest/blob/main/LICENSE") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                        Button("CLA 说明") {
                            if let url = URL(string: "https://github.com/n9896027/CleanNest/blob/main/CLA.md") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                }

                Divider()
                    .padding(.vertical, 15)

                HStack(spacing: 12) {
                    CNIconTile(symbol: "arrow.counterclockwise", tint: CNTheme.warning, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("恢复安全默认设置")
                            .font(.subheadline.weight(.medium))
                        Text("只重置偏好；活动、学习、扫描索引、历史指标和系统授权分别保留。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("恢复…", role: .destructive) {
                        showsResetPreferencesConfirmation = true
                    }
                }
            }
        }
    }

    private var updateStatusText: String {
        switch store.appUpdateState {
        case .idle:
            return CNL10n.string("从 GitHub 获取最新正式版本；不会自动安装。")
        case .checking:
            return CNL10n.string("正在读取 GitHub 最新正式 Release…")
        case .noPublishedRelease:
            return CNL10n.string("GitHub 目前尚未发布正式版本。")
        case .updateAvailable(_, let release):
            return CNL10n.format("可更新到 %@。", release.updateDisplayVersion)
        case .upToDate:
            return CNL10n.string("当前已是最新正式版本。")
        case .localVersionAhead:
            return CNL10n.string("当前构建比最新正式版本更新。")
        case .failed(_, let message):
            return message
        }
    }

    private func settingsRow<Accessory: View>(
        symbol: String,
        title: String,
        detail: String,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                settingsRowLabel(symbol: symbol, title: title, detail: detail)
                Spacer(minLength: 12)
                accessory()
            }
            VStack(alignment: .leading, spacing: 10) {
                settingsRowLabel(symbol: symbol, title: title, detail: detail)
                HStack {
                    Spacer()
                    accessory()
                }
            }
        }
        .padding(.vertical, 11)
    }

    private func settingsRowLabel(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            CNIconTile(symbol: symbol, tint: CNTheme.accent, size: 31)
            VStack(alignment: .leading, spacing: 3) {
                Text(CNL10n.string(title)).font(.subheadline.weight(.medium))
                Text(CNL10n.string(detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func chooseLocalAIModel() {
        let panel = NSOpenPanel()
        panel.title = CNL10n.string("选择 MLX 模型目录")
        panel.prompt = CNL10n.string("使用此模型")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        localAIModelPathDraft = url.path
    }

    private func chooseLocalAIExecutable() {
        let panel = NSOpenPanel()
        panel.title = CNL10n.string("选择 oMLX 或 mlx_lm.server")
        panel.prompt = CNL10n.string("使用此程序")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        localAIExecutablePathDraft = url.path
    }

    private func syncLocalAIDrafts(forceFromSaved: Bool = false) {
        if forceFromSaved {
            store.localAIDraftEndpoint = nil
            store.localAIDraftServiceModelID = nil
            store.localAIDraftModelPath = nil
            store.localAIDraftExecutablePath = nil
        }
        localAIEndpointDraft = store.localAIDraftEndpoint ?? store.localAIEndpoint
        localAIServiceModelIDDraft = store.localAIDraftServiceModelID ?? store.localAIServiceModelID
        localAIModelPathDraft = store.localAIDraftModelPath ?? store.localAIModelPath
        localAIExecutablePathDraft = store.localAIDraftExecutablePath ?? store.localAIExecutablePath
    }

    private func applyLocalAIDrafts() async -> Bool {
        let applied = await store.applyLocalAISettings(
            endpoint: localAIEndpointDraft,
            serviceModelID: localAIServiceModelIDDraft,
            modelPath: localAIModelPathDraft,
            executablePath: localAIExecutablePathDraft
        )
        if applied { syncLocalAIDrafts(forceFromSaved: true) }
        return applied
    }
}

private extension CleanNestSettingsSection {
    var title: String {
        switch self {
        case .general: return "常规"
        case .menuBar: return "菜单栏"
        case .scanAndPrivacy: return "扫描与隐私"
        case .localAI: return "本机 AI"
        case .historyAndStorage: return "历史与存储"
        case .advanced: return "高级"
        case .thermal: return "温控与许可"
        case .about: return "关于"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .menuBar: return "menubar.rectangle"
        case .scanAndPrivacy: return "lock.shield"
        case .localAI: return "brain.head.profile"
        case .historyAndStorage: return "clock.arrow.circlepath"
        case .advanced: return "slider.horizontal.3"
        case .thermal: return "fan"
        case .about: return "info.circle"
        }
    }
}

private struct MCPConfigPreviewSheet: View {
    let preview: MCPConfigChangePreview
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                CNIconTile(symbol: "terminal", tint: CNTheme.accent, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        preview.action == .installOrUpdate
                            ? CNL10n.format("预览接入只读 MCP · %@", preview.client.displayName)
                            : CNL10n.format("预览移除只读 MCP · %@", preview.client.displayName)
                    )
                    .font(.headline)
                    Text(preview.configDisplayPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text("安全承诺：写入前会在同一目录下自动生成 0600 权限的原文件时间戳备份；仅变更 cleannest 条目，绝不读取、展示或修改你其他 MCP 服务的环境变量与密钥。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                Text(preview.redactedPreviewText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(minHeight: 150, maxHeight: 240)
            .cnOpticalInnerBlock(cornerRadius: CNSurfaceTokens.innerBlockRadius)

            HStack {
                Button("取消", role: .cancel, action: onCancel)
                    .cnSecondaryGlassButton(size: .regular)
                Spacer()
                if preview.action == .installOrUpdate {
                    Button("备份原文件并写入", action: onConfirm)
                        .cnPrimaryAuroraButton(size: .regular)
                } else {
                    Button("备份原文件并移除", role: .destructive, action: onConfirm)
                        .cnDestructiveGlassButton(size: .regular)
                }
            }
        }
        .padding(22)
        .frame(width: 540)
        .monospacedDigit()
        .background(CNTheme.stage)
    }
}

private struct MenuBarMetricDropDelegate: DropDelegate {
    let targetMetric: MenuBarMetric
    @Binding var draggedMetric: MenuBarMetric?
    let onReorder: (MenuBarMetric, MenuBarMetric) -> Void

    func dropEntered(info: DropInfo) {
        guard let source = draggedMetric, source != targetMetric else { return }
        onReorder(source, targetMetric)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedMetric = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}

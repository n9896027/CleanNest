import SwiftUI
import CleanNestCore
import CleanNestMutation

/// Unified Primary Aurora CTA for Pro Cockpit sections, backed by `CNPrimaryAuroraButtonStyle`.
struct CNProPrimaryActionButton: View {
    let title: String
    var symbol: String? = nil
    var disabled: Bool = false
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6.5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(disabled ? .secondary : CNSurfaceTokens.accent(for: colorScheme))
                }
                Text(CNL10n.string(title))
                    .lineLimit(1)
            }
        }
        .cnPrimaryAuroraButton(size: .regular)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(disabled)
    }
}

/// High-contrast optical segmented switcher for Pro Cockpit controls, backed by `CNAuroraSegmentedControl`.
struct CNProSegmentedControl<Option: Hashable>: View {
    struct Item: Identifiable {
        let value: Option
        let titleKey: String
        var symbol: String? = nil
        var id: Option { value }
    }

    let items: [Item]
    @Binding var selection: Option
    var subdued: Bool = false

    var body: some View {
        CNAuroraSegmentedControl(
            items: items.map {
                CNAuroraSegmentItem(
                    id: $0.value,
                    title: $0.titleKey,
                    symbol: $0.symbol
                )
            },
            selection: $selection,
            compact: true,
            fillWidth: true
        )
    }
}

struct ProCockpitView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @State private var credentialDraft = ""
    @State private var showingLicenseDrawer = false
    @FocusState private var activationFieldFocused: Bool

    private var isUnlocked: Bool {
        store.proLicenseOverview.isProUnlocked
    }

    private var mutedCaptionColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.64) : Color(red: 0.36, green: 0.37, blue: 0.40)
    }

    private var liveOpportunitySubtitle: String {
        if store.demoMode {
            if let stage = store.spaceAdvisorReport?.storageSlimming?.stage,
               stage.reclaimableBytes > 0 {
                return CNL10n.format("空间计划约 %@", CleanNestFormatting.bytes(stage.reclaimableBytes))
            }
            return CNL10n.string("演示数据")
        }
        if store.proTurboJournal != nil {
            return CNL10n.string("当前有进行中的加速会话，可随时重新打开已退出应用或交还系统温控。")
        }
        if store.thermalEscortActive {
            return CNL10n.string("温控托管运行中；恢复系统默认温控无需依赖许可。")
        }
        if let plan = store.proTurboPlan, plan.estimatedTotalReclaimableBytes > 0 {
            return CNL10n.format(
                "本机实况：完整计划预计可腾退 %@（已选 %@）；先预演对比再确认执行。",
                CleanNestFormatting.memoryBytes(plan.estimatedTotalReclaimableBytes),
                CleanNestFormatting.memoryBytes(store.selectedProTurboEstimatedReclaimBytes)
            )
        }
        if let vault = store.proModelVaultReport, vault.totalEstimatedCoWReclaimableBytes > 0 {
            return CNL10n.format(
                "本机实况：检测到同卷重复权重预计可共享 %@。",
                CleanNestFormatting.bytes(vault.totalEstimatedCoWReclaimableBytes)
            )
        }
        if store.effectiveOrphanMCPCount > 0 {
            return CNL10n.format("本机实况：当前仅检测到 %d 个后台残留进程可复核。", store.effectiveOrphanMCPCount)
        }
        return CNL10n.string("查看可用功能：模型装载预算、性能与温控、模型空间、自动管理与团队策略。")
    }

    @ViewBuilder
    private var proHeaderStatusActions: some View {
        HStack(spacing: 8) {
            if store.proIsExecutingAction || store.proModelVaultIsScanning {
                StaticBusyIndicator().controlSize(.small)
            }
            if store.thermalEscortActive {
                Button {
                    _ = store.handBackThermalControl()
                } label: {
                    Label("交还系统温控", systemImage: "arrow.uturn.backward.circle")
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .cnSecondaryGlassButton(size: .small)
            }
        }
    }

    @ViewBuilder
    private var proHeaderManagementActions: some View {
        HStack(spacing: 8) {
            Button {
                staticUpdate {
                    showingLicenseDrawer.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isUnlocked ? "checkmark.seal" : "key.horizontal")
                        .font(.system(size: 11, weight: .semibold))
                    Text(CNL10n.string(isUnlocked ? "许可状态" : "管理许可"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .cnSecondaryGlassButton(size: .small)
            .fixedSize(horizontal: true, vertical: false)

            Button {
                Task { await store.refreshProCockpit() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                    Text(CNL10n.string("刷新遥测"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .cnSecondaryGlassButton(size: .small)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(store.proIsExecutingAction)
        }
    }

    private var proHeaderActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                proHeaderStatusActions
                proHeaderManagementActions
            }
            VStack(alignment: .leading, spacing: 8) {
                proHeaderStatusActions
                proHeaderManagementActions
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                sectionCapsuleBar
                Spacer(minLength: 0)
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: store.selectedProSection == .modelVaultLens ? 10 : 14) {
                        PageHeader(
                            title: "Pro 工作台",
                            subtitle: liveOpportunitySubtitle,
                            eyebrow: "CleanNest Pro · 100% 离线本地引擎"
                        ) {
                            proHeaderActions
                        }

                        if showingLicenseDrawer || (store.proActivationPromptHint?.isEmpty == false) {
                            licenseAndLedgerBanner
                                .id("pro-license-banner")
                        }

                        if store.selectedProSection != .modelVaultLens {
                            auroraSkinShowcaseStrip
                        }

                        if let message = store.proActionMessage, !message.isEmpty {
                            proFeedbackStrip(message: message, isWarning: store.proActionMessageIsWarning)
                        }

                        switch store.selectedProSection {
                        case .turboAndTelemetry:
                            ProTurboAndTelemetryView()
                        case .modelVaultLens:
                            ProModelVaultLensView()
                        case .autopilotGuard:
                            ProAutopilotGuardView()
                        case .rigCardAndPolicy:
                            ProRigCardAndPolicyView()
                        }
                    }
                    .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
                    .padding(.horizontal, CNTheme.pagePadding)
                    .padding(.top, 6)
                    .padding(.bottom, 136)
                }
                .cnFloatingNavScrollMask(
                    topFadeHeight: 14,
                    clearZoneHeight: store.selectedProSection == .modelVaultLens ? 74 : 76,
                    fadeHeight: store.selectedProSection == .modelVaultLens ? 34 : 46
                )
                .background {
                    MotionSurface(enabled: store.selection == .proCockpit && store.isMainWindowVisible
                                  && store.selectedProSection == .turboAndTelemetry) { state in
                        store.updateTelemetrySurfaceVisibility(state.visibility, for: .mainWindowProWorkbench,
                                                               sampling: state.allowsSampling)
                    }
                }
                .onAppear {
                    scrollToSnapshotTargetIfNeeded(proxy: proxy)
                }
                .onChange(of: store.requestedSnapshotScrollTarget) { _, _ in
                    scrollToSnapshotTargetIfNeeded(proxy: proxy)
                }
                .onChange(of: store.selectedProSection) { _, _ in
                    scrollToSnapshotTargetIfNeeded(proxy: proxy)
                }
                .onChange(of: store.proActivationFocusRequestID) { _, _ in
                    showingLicenseDrawer = true
                    staticUpdate {
                        proxy.scrollTo("pro-license-banner", anchor: .top)
                    }
                    activationFieldFocused = true
                }
            }
        }
    }

    private func scrollToSnapshotTargetIfNeeded(proxy: ScrollViewProxy) {
        guard let target = store.requestedSnapshotScrollTarget, !target.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            proxy.scrollTo(target, anchor: .top)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            proxy.scrollTo(target, anchor: .top)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.70) {
            proxy.scrollTo(target, anchor: .top)
        }
    }

    // MARK: - Top License & Value Ledger Banner

    @ViewBuilder
    private var licenseAndLedgerBanner: some View {
        if isUnlocked {
            unlockedStatusBanner
        } else {
            unlicensedLivePreviewBanner
        }
    }

    private var unlicensedLivePreviewBanner: some View {
        let isDark = colorScheme == .dark
        let canActivate = !credentialDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    livePreviewHeadline
                    Spacer(minLength: 10)
                    previewBenefitMetrics
                }
                VStack(alignment: .leading, spacing: 10) {
                    livePreviewHeadline
                    previewBenefitMetrics
                }
            }

            if let hint = store.proActivationPromptHint, !hint.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(CNTheme.accent)
                    Text(verbatim: hint)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        store.clearProActivationHint()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.string("关闭激活提示"))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(
                    CNTheme.accent.opacity(isDark ? 0.16 : 0.10),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(CNTheme.accent.opacity(0.32), lineWidth: 0.75)
                )
            }

            // Inline CN1. activation bar (zero navigation friction)
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "key.horizontal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isDark ? Color.white.opacity(0.68) : Color(red: 0.36, green: 0.38, blue: 0.42))
                    ZStack(alignment: .leading) {
                        if credentialDraft.isEmpty {
                            Text(CNL10n.string("粘贴 CN1. 离线凭证原地解锁整座驾驶舱（零联网、不上传）"))
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundStyle(isDark ? Color.white.opacity(0.64) : Color(red: 0.38, green: 0.40, blue: 0.44))
                                .lineLimit(1)
                                .allowsHitTesting(false)
                        }
                        SecureField(text: $credentialDraft) {
                            Text(CNL10n.string("粘贴 CN1. 离线凭证"))
                        }
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .focused($activationFieldFocused)
                        .onSubmit {
                            submitInlineLicense()
                        }
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(
                    isDark ? Color(red: 0.043, green: 0.051, blue: 0.075) : Color.white,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            activationFieldFocused
                                ? CNTheme.accent
                                : (isDark ? Color.white.opacity(0.16) : Color(red: 0.45, green: 0.42, blue: 0.38).opacity(0.32)),
                            lineWidth: activationFieldFocused ? 1.25 : 0.95
                        )
                )

                CNProPrimaryActionButton(
                    title: "离线激活",
                    symbol: "checkmark.seal",
                    disabled: !canActivate
                ) {
                    submitInlineLicense()
                }
            }

            if !store.thermalControlMessage.isEmpty && !isUnlocked {
                Text(CNL10n.string(store.thermalControlMessage))
                    .font(.system(size: 12))
                    .foregroundStyle(CNTheme.warning)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [CNTheme.ceramicHeroStart, CNTheme.ceramicHeroEnd],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .strokeBorder(
                    CNTheme.thinFilmRimGradient(isDark: isDark),
                    lineWidth: isDark ? 1.05 : 1.15
                )
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.34) : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.06),
            radius: 10,
            y: 3
        )
    }

    private var livePreviewHeadline: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                StatusPill(text: "实机真数据实时预览", symbol: nil, style: .neutral, showDot: false)
                Text(CNL10n.string("未激活亦可完整观测本机可腾退内存、重复模型与带宽指标"))
                    .font(.system(size: 13.5, weight: .semibold))
            }
            Text(CNL10n.string("一次性买断离线 CN1. 凭证，100% 本地验签、开源核心零遥测；确认本机真实收益后即可原地解锁自动化执行。"))
                .font(.system(size: 11.5))
                .foregroundStyle(mutedCaptionColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var previewBenefitMetrics: some View {
        let reclaimableMem = max(
            store.selectedProTurboEstimatedReclaimBytes,
            store.proTurboPlan?.estimatedTotalReclaimableBytes ?? 0
        )
        let dedupBytes = store.proModelVaultReport?.totalEstimatedCoWReclaimableBytes ?? 0
        let theoreticalPeak: Double? = SiliconBandwidthCalculator.currentChipBrand().flatMap {
            SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: $0)
        }
        let bwReading = HardwareMetricFallbackResolver.resolveBandwidthHeadline(
            liveBandwidthGBps: store.proBandwidthSnapshot?.totalGBps,
            theoreticalPeakBandwidthGBps: theoreticalPeak,
            sampledAt: store.proBandwidthSnapshot?.capturedAt
        )

        return HStack(spacing: 8) {
            ledgerStatChip(
                labelKey: "可腾退内存",
                value: reclaimableMem > 0 ? CleanNestFormatting.memoryBytes(reclaimableMem) : "0 GB",
                tint: CNTheme.accent
            )
            ledgerStatChip(
                labelKey: "可零损去重空间",
                value: dedupBytes > 0 ? CleanNestFormatting.bytes(dedupBytes) : CNL10n.string("待扫描"),
                tint: CNTheme.success(for: visualSkin)
            )
            ledgerStatChip(
                labelKey: bwReading.labelKey,
                value: bwReading.formattedValue,
                tint: CNTheme.accentSecondary(for: visualSkin)
            )
        }
    }

    private var unlockedStatusBanner: some View {
        let isDark = colorScheme == .dark
        let overview = store.proLicenseOverview
        let ledger = store.proValueLedger
        let tierTitle = overview.tier == .teamPack
            ? CNL10n.string("团队席位版 Team Pack")
            : CNL10n.string("创始专业版 Founding Pro")
        let steadyHours = Double(ledger.cumulativeThermalSteadySeconds) / 3_600.0
        let steadyText = steadyHours >= 1.0
            ? String(format: "%.1f h", steadyHours)
            : "\(max(0, ledger.cumulativeThermalSteadySeconds / 60)) min"

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                unlockedIdentityBlock(tierTitle: tierTitle, overview: overview)
                Spacer(minLength: 10)
                unlockedLedgerMetrics(ledger: ledger, steadyText: steadyText)
            }
            VStack(alignment: .leading, spacing: 12) {
                unlockedIdentityBlock(tierTitle: tierTitle, overview: overview)
                unlockedLedgerMetrics(ledger: ledger, steadyText: steadyText)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [CNTheme.ceramicHeroStart, CNTheme.ceramicHeroEnd],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .strokeBorder(
                    CNTheme.thinFilmRimGradient(isDark: isDark),
                    lineWidth: isDark ? 1.05 : 1.15
                )
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.34) : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.06),
            radius: 10,
            y: 3
        )
    }

    private func unlockedIdentityBlock(tierTitle: String, overview: ProLicenseOverview) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CNTheme.accent.opacity(colorScheme == .dark ? 0.18 : 0.11))
                    .frame(width: 40, height: 40)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(colorScheme == .dark ? CNTheme.haloCyan : CNTheme.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(verbatim: tierTitle)
                        .font(.system(size: 15.5, weight: .bold))
                    StatusPill(text: "离线验签生效", symbol: nil, style: .success, showDot: false)
                }
                HStack(spacing: 10) {
                    Text(CNL10n.format("席位 %d", overview.seats))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    if let formattedMask = Self.formattedCN1Mask(overview.maskedLicenseID) {
                        Text(verbatim: formattedMask)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text(CNL10n.string("100% 本地离线 · 零遥测"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(mutedCaptionColor)
                }
            }
        }
    }

    static func formattedCN1Mask(_ rawMask: String?) -> String? {
        guard let rawMask, !rawMask.isEmpty else { return nil }
        if rawMask.hasPrefix("CN1.") {
            return rawMask
        }
        let cleaned = rawMask
            .replacingOccurrences(of: "CN1-", with: "")
            .replacingOccurrences(of: "-", with: "")
        let suffix = String(cleaned.suffix(4))
        guard !suffix.isEmpty else { return "CN1.•••••" }
        return "CN1.•••••\(suffix)"
    }

    private func unlockedLedgerMetrics(ledger: ProValueLedgerSnapshot, steadyText: String) -> some View {
        HStack(spacing: 10) {
            ledgerStatChip(
                labelKey: "累计节省 / 去重空间",
                value: CleanNestFormatting.bytes(ledger.totalSavedAndReclaimedBytes),
                tint: CNTheme.accent
            )
            ledgerStatChip(
                labelKey: "累计收割孤儿进程",
                value: "\(ledger.cumulativeOrphansReapedCount)",
                tint: CNTheme.accent(for: visualSkin)
            )
            ledgerStatChip(
                labelKey: "热护航稳频时长",
                value: steadyText,
                tint: CNTheme.accentSecondary(for: visualSkin)
            )
        }
    }

    private func ledgerStatChip(labelKey: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(labelKey))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7.5)
        .background(CNTheme.surfaceSubtle.opacity(0.68), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(CNTheme.hairline, lineWidth: 0.7)
        )
    }

    private func submitInlineLicense() {
        let trimmed = credentialDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if store.activateOfflineLicense(trimmed) {
            credentialDraft = ""
            store.clearProActivationHint()
            store.proActionMessage = CNL10n.string("离线 CN1. 凭证验签通过，Pro 工作台全部执行能力已原地解锁。")
            store.proActionMessageIsWarning = false
            activationFieldFocused = false
        } else {
            store.proActionMessage = CNL10n.string(store.thermalControlMessage.isEmpty ? "离线凭证无效，未写入。" : store.thermalControlMessage)
            store.proActionMessageIsWarning = true
        }
    }

    // MARK: - Cosmic Sovereign Hybrid Film Plate Perk & Try-On Strip

    private var auroraSkinShowcaseStrip: some View {
        let isPreviewing = store.isShowingCosmicTryOnBanner
        let isCosmicActive = (store.effectiveVisualSkin == .cosmic)
        let stripAccent: Color = {
            switch visualSkin {
            case .classic: return CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
            case .aurora: return CNSurfaceTokens.auroraIce(for: colorScheme)
            case .cosmic: return CNSurfaceTokens.cosmicAmberGold
            }
        }()
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(stripAccent.opacity(colorScheme == .dark ? 0.18 : 0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(stripAccent)
            }
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Text(CNL10n.string("星海鲲鹏 Cosmic Sovereign 旗舰皮肤"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                    StatusPill(
                        text: isUnlocked ? "Pro 已解锁" : (isPreviewing ? "试穿中" : "Pro 专享"),
                        symbol: nil,
                        style: isUnlocked || isPreviewing ? .success : .neutral,
                        showDot: false
                    )
                }
                Text(
                    isUnlocked
                        ? CNL10n.string("已永久解锁星海鲲鹏电影级外观；经典与极光外观也可随时切换。")
                        : CNL10n.string("经典与极光外观永久免费；星海鲲鹏为 Pro 专属电影级外观，可先免费体验。")
                )
                .font(.system(size: 11.5))
                .foregroundStyle(mutedCaptionColor)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if isUnlocked {
                Button(CNL10n.string(isCosmicActive ? "切换 v20 极光" : "启用星海鲲鹏")) {
                    store.selectVisualSkin(isCosmicActive ? .aurora : .cosmic)
                }
                .cnSecondaryGlassButton(size: .small)
                .fixedSize(horizontal: true, vertical: false)
            } else if isPreviewing {
                Button(CNL10n.string("退出试穿")) {
                    store.exitCosmicPreview()
                }
                .cnSecondaryGlassButton(size: .small)
                .fixedSize(horizontal: true, vertical: false)
            } else {
                Button(CNL10n.string("免费试穿星海鲲鹏")) {
                    store.startCosmicPreview()
                }
                .cnPrimaryAuroraButton(size: .small)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
    }

    // MARK: - Section Capsule Switcher

    private var sectionCapsuleBar: some View {
        let isDark = (colorScheme == .dark)
        let isClassic = (visualSkin == .classic)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(ProCockpitSection.allCases) { section in
                    let isSelected = store.selectedProSection == section
                    Button {
                        staticUpdate {
                            store.selectedProSection = section
                        }
                        if section == .modelVaultLens && store.proModelVaultReport == nil && !store.proModelVaultIsScanning {
                            Task { await store.scanProModelVault() }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: section.symbol)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                            Text(CNL10n.string(section.titleKey))
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .frame(minHeight: 28)
                        .background {
                            if isSelected {
                                if isClassic {
                                    Capsule()
                                        .fill(isDark ? Color(red: 0.133, green: 0.153, blue: 0.212).cosmicWarm(Color(red: 0.212, green: 0.166, blue: 0.133)) : Color.white)
                                        .shadow(
                                            color: isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.06),
                                            radius: 3,
                                            y: 1
                                        )
                                } else if isDark {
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
                                if isClassic {
                                    Capsule()
                                        .strokeBorder(
                                            CNSurfaceTokens.classicBorder(level: .l2Floating, scheme: colorScheme),
                                            lineWidth: 1.0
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
                                            lineWidth: 1.0
                                        )
                                }
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3.5)
            .background {
                Capsule()
                    .fill(
                        isClassic
                            ? CNSurfaceTokens.classicInnerBlockFill(for: colorScheme)
                            : (isDark
                                ? Color(red: 0.045, green: 0.052, blue: 0.076).opacity(0.90)
                                : Color(red: 0.916, green: 0.906, blue: 0.886).opacity(0.86))
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            isClassic
                                ? CNSurfaceTokens.classicInnerBlockBorder(for: colorScheme)
                                : (isDark
                                    ? Color.white.opacity(0.09)
                                    : Color(red: 0.30, green: 0.27, blue: 0.22).opacity(0.11)),
                            lineWidth: 0.85
                        )
                    )
            }
        }
    }

    private func proFeedbackStrip(message: String, isWarning: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(isWarning ? CNTheme.warning : CNTheme.success(for: visualSkin))
            Text(verbatim: message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button {
                store.proActionMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CNL10n.string("关闭操作消息"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            (isWarning ? CNTheme.warning : CNTheme.success(for: visualSkin)).opacity(colorScheme == .dark ? 0.14 : 0.09),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke((isWarning ? CNTheme.warning : CNTheme.success(for: visualSkin)).opacity(0.32), lineWidth: 0.7)
        )
    }
}

// MARK: - Section 1: LLM Turbo & Silicon Telemetry

private struct ProTurboAndTelemetryView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @State private var showAllOrphanCandidates = false
    @State private var showAllBackgroundApps = false
    @State private var showingAdvancedThermalCurve = false

    private var plan: LLMTurboPlan? { store.proTurboPlan }

    private var mutedCaptionColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.62) : Color(red: 0.38, green: 0.39, blue: 0.42)
    }

    private func verdict(for tier: ModelFitTier, headroomBytes: Int64) -> ModelFitVerdict {
        if headroomBytes >= tier.comfortableThresholdBytes {
            return .comfortable
        }
        if headroomBytes >= tier.estimatedFootprintBytes {
            return .tight
        }
        return .insufficient
    }

    private func highestComfortableTier(for headroomBytes: Int64) -> ModelFitTier? {
        ModelFitTier.allCases.last { headroomBytes >= $0.comfortableThresholdBytes }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ProDiagnosticSpotlightStage()

            ProModelLoadBudgetCard()

            turboUpgradeCard

            integratedThermalControlCard
                .id("thermal-control")

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    bandwidthAndHUDCard
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    wiredVRAMGuardCard
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: 14) {
                    bandwidthAndHUDCard
                    wiredVRAMGuardCard
                }
            }

            ProMultiAssistantConcurrencyCard()
            ProSustainedLoadComparisonCard()
        }
        .onAppear {
            store.probeThermalHardwareIfNeeded()
        }
    }

    /// Unified Thermal & Power surface consolidated directly into Pro Workbench › Performance & Cooling.
    /// Fanless Macs display read-only power/temperature guidance without pushing fan speed controls.
    private var integratedThermalControlCard: some View {
        let sample = store.nativeMonitorSample
        let tempText = sample?.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "—"
        let wattsText = sample?.powerFlow.systemLoadWatts.map { String(format: "%.1f W", $0) } ?? "—"
        let isFanless = store.thermalFanless

        return SurfaceCard(
            title: "热功耗实时状态与温控",
            symbol: "fan",
            prominence: .standard,
            tint: store.thermalEscortActive ? CNTheme.warning : CNTheme.accent(for: visualSkin)
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("温度 / 整机功耗")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(tempText) · \(wattsText)")
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    }
                    Divider().frame(height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SMC 调速资格")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(CNL10n.string(isFanless ? "无风扇只读机型" : store.thermalHelperStatusKey))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isFanless ? .secondary : CNTheme.accent)
                    }
                    Spacer()
                    Button("一键交还系统控制") {
                        _ = store.handBackThermalControl()
                    }
                    .cnGlassButton()
                    .controlSize(.small)
                }

                if isFanless {
                    InlineBanner(
                        title: "当前为无风扇 Mac（仅只读功耗与降负载建议）",
                        detail: "无风扇设备不推送风扇调速；若持续推理温度偏高，建议通过上方「模型装载预算」降低并发或缩短上下文。",
                        kind: .info
                    )
                } else {
                    CNDetailSection(
                        title: "高级风扇曲线与温控 Helper 设置",
                        summary: store.thermalEscortActive ? "温控托管中 · 可编辑曲线或交还系统" : "按需展开自定义温控曲线、租期与 Helper 管理",
                        symbol: "slider.horizontal.3",
                        isExpanded: $showingAdvancedThermalCurve
                    ) {
                        ThermalSettingsSection(store: store)
                    }
                }
            }
        }
    }

    // MARK: 1.1 LLM Turbo Plan & Candidate Checklist

    private var turboUpgradeCard: some View {
        let selectedBytes = store.selectedProTurboEstimatedReclaimBytes
        let currentHeadroom = plan?.currentSafeHeadroomBytes ?? store.unifiedMemorySandbox?.safeModelHeadroomBytes ?? 0
        let projectedHeadroom = currentHeadroom + selectedBytes
        let currentTierName = highestComfortableTier(for: currentHeadroom)?.displayName
            ?? plan?.currentHighestComfortableTier?.displayName
            ?? CNL10n.string("基础档位")
        let projectedTierName = highestComfortableTier(for: projectedHeadroom)?.displayName ?? currentTierName

        return SurfaceCard(
            title: "LLM Turbo · 一键算力内存腾退",
            symbol: "bolt.fill",
            prominence: .standard,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 14) {
                // 3B–120B Tier Leap Bar
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(CNL10n.string("3B–120B 模型装载档位跃升预测"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            HStack(spacing: 8) {
                                Text(CNL10n.format(
                                    "当前 %@（%@）· 全部候选 %@ · 本次选择 +%@",
                                    CleanNestFormatting.memoryBytes(currentHeadroom),
                                    currentTierName,
                                    CleanNestFormatting.memoryBytes(plan?.estimatedTotalReclaimableBytes ?? 0),
                                    CleanNestFormatting.memoryBytes(selectedBytes)
                                ))
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                Text(CNL10n.format(
                                    "预计可用 %@（可装载 %@）",
                                    CleanNestFormatting.memoryBytes(projectedHeadroom),
                                    projectedTierName
                                ))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(CNTheme.accent)
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(CNL10n.string("3B–120B 模型装载档位跃升预测"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(CNL10n.format(
                                "预计可用 %@（可装载 %@）",
                                CleanNestFormatting.memoryBytes(projectedHeadroom),
                                projectedTierName
                            ))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(CNTheme.accent)
                        }
                    }

                    HStack(spacing: 8) {
                        ForEach(ModelFitTier.allCases) { tier in
                            let currentVerdict = verdict(for: tier, headroomBytes: currentHeadroom)
                            let projectedVerdict = verdict(for: tier, headroomBytes: projectedHeadroom)
                            let upgraded = currentVerdict != .comfortable && projectedVerdict == .comfortable
                            let comfortable = projectedVerdict == .comfortable
                            tierPill(
                                tier: tier,
                                comfortable: comfortable,
                                upgraded: upgraded,
                                tight: projectedVerdict == .tight
                            )
                        }
                    }
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Two-column selectable candidates (Orphan Agents & Idle GUI Apps)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        orphanCandidatesColumn
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        backgroundAppsColumn
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        orphanCandidatesColumn
                        backgroundAppsColumn
                    }
                }

                if let skipped = plan?.skippedProtectedAppNames, !skipped.isEmpty {
                    Text(CNL10n.format("已自动保护跳过（前景 / 系统 / 推理宿主）：%@", skipped.prefix(6).joined(separator: "、")))
                        .font(.system(size: 11.5))
                        .foregroundStyle(mutedCaptionColor)
                        .lineLimit(2)
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Action Bar: Single Primary Solid CTA + Secondary Restore + Thermal Escort Link
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) {
                        turboPrimaryButtons
                        Spacer(minLength: 10)
                        if store.proTurboThermalEscortEligible {
                            thermalEscortLinkToggle
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        turboPrimaryButtons
                        if store.proTurboThermalEscortEligible {
                            thermalEscortLinkToggle
                        }
                    }
                }
            }
        }
    }

    private var turboPrimaryButtons: some View {
        HStack(spacing: 10) {
            CNProPrimaryActionButton(
                title: store.proLicenseOverview.isProUnlocked ? "一键启动 LLM Turbo" : "解锁并启动 LLM Turbo",
                symbol: "bolt.fill",
                disabled: store.proIsExecutingAction
            ) {
                Task { await store.executeLLMTurbo() }
            }

            Button(CNL10n.string("选中建议项")) {
                store.selectSuggestedProTurboTargets()
            }
            .cnSecondaryGlassButton(size: .regular)
            .disabled(
                store.proIsExecutingAction
                    || (store.proSuggestedOrphanIDs.isEmpty && store.proSuggestedBackgroundAppIDs.isEmpty)
            )

            Button(CNL10n.string("清空选择")) {
                store.clearProTurboSelection()
            }
            .cnSecondaryGlassButton(size: .regular)
            .disabled(
                store.proIsExecutingAction
                    || (store.proSelectedOrphanIDs.isEmpty && store.proSelectedBackgroundAppIDs.isEmpty)
            )

            if let journal = store.proTurboJournal, !journal.terminatedApps.isEmpty {
                Button {
                    Task { await store.restoreLastTurboSession() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                        Text(CNL10n.format("恢复上次会话应用（%d）", journal.terminatedApps.count))
                    }
                }
                .cnSecondaryGlassButton(size: .regular)
                .disabled(store.proIsExecutingAction)
                .help(CNL10n.string("恢复上次 Turbo 会话无条件可用，不受离线许可状态限制。"))
            } else {
                Button {
                    Task { await store.restoreLastTurboSession() }
                } label: {
                    Text(CNL10n.string("恢复上次会话应用"))
                }
                .cnSecondaryGlassButton(size: .regular)
                .disabled(true)
            }
        }
    }

    private var thermalEscortLinkToggle: some View {
        HStack(spacing: 8) {
            Text(CNL10n.string("联动切入 AI 热护航强冷"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Toggle(
                CNL10n.string("联动切入 AI 热护航强冷"),
                isOn: Binding(
                    get: { store.proTurboLinkThermalEscort },
                    set: { store.setProTurboLinkThermalEscort($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
        }
    }

    private func tierPill(tier: ModelFitTier, comfortable: Bool, upgraded: Bool, tight: Bool) -> some View {
        let isDark = colorScheme == .dark
        let fillColor: Color
        let fgColor: Color
        if upgraded {
            fillColor = isDark ? CNTheme.haloCyan.opacity(0.24) : CNTheme.accent.opacity(0.18)
            fgColor = isDark ? CNTheme.haloCyan : CNTheme.accentStrong
        } else if comfortable {
            fillColor = CNTheme.success(for: visualSkin).opacity(isDark ? 0.16 : 0.11)
            fgColor = CNTheme.success(for: visualSkin)
        } else if tight {
            fillColor = CNTheme.warning.opacity(isDark ? 0.14 : 0.11)
            fgColor = CNTheme.warning
        } else {
            fillColor = CNTheme.surfaceSubtle.opacity(0.65)
            fgColor = mutedCaptionColor
        }

        return VStack(spacing: 2) {
            HStack(spacing: 3) {
                Text(verbatim: tier.displayName)
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                if upgraded {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5, weight: .bold))
                }
            }
            Text(CNL10n.string(upgraded ? "跃升流畅" : (comfortable ? "流畅" : (tight ? "紧凑" : "不足"))))
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(fgColor)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6.5)
        .background(fillColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(upgraded ? fgColor.opacity(0.68) : CNTheme.hairline, lineWidth: upgraded ? 1.15 : 0.7)
        )
    }

    private var orphanCandidatesColumn: some View {
        let orphans = plan?.eligibleOrphanProcesses ?? []
        let selectedOrphans = store.selectedProTurboOrphans
        let selectedBytes = selectedOrphans.reduce(Int64(0)) { $0 + max(0, $1.physicalFootprintBytes) }
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(CNL10n.format("孤儿无头 Agent / MCP · 已选 %d / 共 %d", selectedOrphans.count, orphans.count))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(verbatim: CleanNestFormatting.memoryBytes(selectedBytes))
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CNTheme.warning)
            }
            if orphans.isEmpty {
                Text(CNL10n.string("未检测到残留的孤儿无头 Agent 或浏览器进程。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                let visibleOrphans = showAllOrphanCandidates ? orphans : Array(orphans.prefix(6))
                VStack(spacing: 5) {
                    ForEach(visibleOrphans) { node in
                        let checked = store.proSelectedOrphanIDs.contains(node.id)
                        Button {
                            store.toggleProTurboOrphan(id: node.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 13))
                                    .foregroundStyle(checked ? CNSurfaceTokens.auroraEmerald(for: colorScheme) : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: node.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(verbatim: "PID \(node.pid) · \(node.role.displayName)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 6)
                                Text(verbatim: CleanNestFormatting.memoryBytes(node.physicalFootprintBytes))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(checked ? .primary : .secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6.5)
                            .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    if orphans.count > 6 {
                        Button(
                            showAllOrphanCandidates
                                ? CNL10n.string("收起部分候选")
                                : CNL10n.format("展开全部 %d 项", orphans.count)
                        ) {
                            showAllOrphanCandidates.toggle()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                    }
                }
            }
        }
    }

    private var backgroundAppsColumn: some View {
        let apps = plan?.eligibleBackgroundApps ?? []
        let selectedApps = store.selectedProTurboApps
        let selectedBytes = selectedApps.reduce(Int64(0)) { $0 + max(0, $1.physicalFootprintBytes) }
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(CNL10n.format("闲置高内存后台应用 · 已选 %d / 共 %d", selectedApps.count, apps.count))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(verbatim: CleanNestFormatting.memoryBytes(selectedBytes))
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CNTheme.accent)
            }
            if apps.isEmpty {
                Text(CNL10n.string("当前没有可优雅暂退的高内存后台 GUI 应用。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                let visibleApps = showAllBackgroundApps ? apps : Array(apps.prefix(6))
                VStack(spacing: 5) {
                    ForEach(visibleApps) { app in
                        let checked = store.proSelectedBackgroundAppIDs.contains(app.id)
                        Button {
                            store.toggleProTurboBackgroundApp(id: app.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 13))
                                    .foregroundStyle(checked ? CNSurfaceTokens.auroraEmerald(for: colorScheme) : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: app.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(checked ? .primary : .secondary)
                                        .lineLimit(1)
                                    Text(verbatim: app.bundleIdentifier)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Text(verbatim: CleanNestFormatting.memoryBytes(app.physicalFootprintBytes))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(checked ? .primary : .secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6.5)
                            .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    if apps.count > 6 {
                        Button(
                            showAllBackgroundApps
                                ? CNL10n.string("收起部分候选")
                                : CNL10n.format("展开全部 %d 项", apps.count)
                        ) {
                            showAllBackgroundApps.toggle()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                    }
                }
            }
        }
    }

    // MARK: 1.2 Silicon DRAM Bandwidth & Desktop Telemetry Capsule

    private var bandwidthAndHUDCard: some View {
        let bw = store.proBandwidthSnapshot
        let peakFallback = SiliconBandwidthCalculator.currentChipBrand().flatMap {
            SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: $0)
        }

        return SurfaceCard(
            title: "Apple Silicon DRAM 带宽与桌面遥测胶囊",
            symbol: "waveform.path.ecg.rectangle",
            tint: CNTheme.accent(for: visualSkin)
        ) {
            VStack(alignment: .leading, spacing: 11) {
                if let bw {
                    HStack(spacing: 10) {
                        bwStatBox(labelKey: "读取带宽", value: String(format: "%.1f GB/s", bw.readGBps), tint: CNTheme.accent(for: visualSkin))
                        bwStatBox(labelKey: "写入带宽", value: String(format: "%.1f GB/s", bw.writeGBps), tint: CNTheme.accentSecondary(for: visualSkin))
                        bwStatBox(labelKey: "实时总计", value: String(format: "%.1f GB/s", bw.totalGBps), tint: CNTheme.accent)
                    }

                    if let peak = bw.theoreticalPeakGBps, let util = bw.utilizationPercent {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(CNL10n.format("相对理论峰值（%.0f GB/s）", peak))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "%.1f%%", util))
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(CNTheme.accent)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(CNTheme.surfaceSubtle)
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [CNTheme.accent(for: visualSkin), CNTheme.accent, CNTheme.accentSecondary(for: visualSkin)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, util / 100.0)))))
                                }
                            }
                            .frame(height: 7)
                        }
                    }

                    if !bw.activeModelEstimates.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(CNL10n.string("活跃模型理论带宽天花板"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(bw.activeModelEstimates.prefix(3)) { est in
                                HStack {
                                    Text(verbatim: est.modelIdentifier)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    if let tok = est.theoreticalPeakTokensPerSecond {
                                        Text(String(format: "~%.1f tok/s", tok))
                                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CNTheme.accent)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CNL10n.string("本机未暴露零权限 DRAM 实时带宽硬件通道"))
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(
                            peakFallback.map {
                                CNL10n.format("已识别本机芯片理论统一内存峰值约 %.0f GB/s；当前系统未向用户态开放 AMC/DCS 带宽计数器，严守诚实只读不合成假数值。", $0)
                            } ?? CNL10n.string("当前芯片或虚拟化环境未开放用户态内存控制器通道，严守诚实只读不合成假数值。")
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.7)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string("桌面遥测胶囊"))
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(CNL10n.string("置顶轻量显示整机功耗、带宽/主频、活跃模型与热护航状态；关闭时自动销毁窗口（0 FPS）。"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Toggle(
                        CNL10n.string("桌面遥测胶囊"),
                        isOn: Binding(
                            get: { store.proFloatingHUDEnabled },
                            set: { store.setProFloatingHUDEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle(width: 42, height: 23))
                }
            }
        }
    }

    private func bwStatBox(labelKey: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(labelKey))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(CNTheme.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: 1.3 Kernel iogpu.wired_limit_mb Read-Only Brick Guardrail

    private var wiredVRAMGuardCard: some View {
        let rec = store.proWiredVRAMGuard ?? WiredVRAMGuardProbe.captureLive()
        let riskStyle: StatusPill.Style
        let riskTitleKey: String
        switch rec.riskLevel {
        case .systemDefault:
            riskStyle = .neutral
            riskTitleKey = "系统默认动态池"
        case .safe:
            riskStyle = .success
            riskTitleKey = "处于安全护栏内"
        case .elevated:
            riskStyle = .warning
            riskTitleKey = "高于保守推荐"
        case .criticalBrickRisk:
            riskStyle = .danger
            riskTitleKey = "高风险 · 建议下调"
        }

        return SurfaceCard(
            title: "内核 Wired VRAM 防砖护栏（只读）",
            symbol: "memorychip",
            tint: CNTheme.accentSecondary(for: visualSkin)
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    CNTelemetryTag(text: "iogpu.wired_limit_mb")
                    Spacer()
                    StatusPill(text: riskTitleKey, symbol: "shield.lefthalf.filled", style: riskStyle, showDot: false)
                }

                HStack(spacing: 10) {
                    bwStatBox(
                        labelKey: "当前内核上限",
                        value: rec.currentLimitMB.map { "\($0) MB" } ?? CNL10n.string("动态默认"),
                        tint: .primary
                    )
                    bwStatBox(
                        labelKey: "推荐安全上限",
                        value: "\(rec.recommendedWiredLimitMB) MB",
                        tint: CNTheme.success(for: visualSkin)
                    )
                    bwStatBox(
                        labelKey: "内核防砖保留底线",
                        value: CleanNestFormatting.memoryBytes(rec.minimumKernelReserveBytes),
                        tint: CNTheme.warning
                    )
                }

                Text(verbatim: rec.riskSummary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(verbatim: rec.applyRecommendedCommand)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        Button(CNL10n.string("复制调优命令")) {
                            store.copyTextToPasteboard(
                                rec.applyRecommendedCommand,
                                feedback: CNL10n.string("已复制推荐 iogpu.wired_limit_mb 终端调优命令（只读护栏，需用户自行在终端确认执行）。")
                            )
                        }
                        .cnSecondaryGlassButton(size: .small)
                    }
                    HStack(spacing: 8) {
                        Text(verbatim: rec.resetToDefaultCommand)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Button(CNL10n.string("复制还原命令")) {
                            store.copyTextToPasteboard(
                                rec.resetToDefaultCommand,
                                feedback: CNL10n.string("已复制还原 macOS 默认 Wired VRAM 池的终端命令。")
                            )
                        }
                        .cnSecondaryGlassButton(size: .small)
                    }
                }
                .cnOpticalInnerBlock(padding: 10)
            }
        }
    }
}

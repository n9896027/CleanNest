import SwiftUI
import CleanNestCore
import CleanNestMutation

struct ProCockpitView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var credentialDraft = ""
    @FocusState private var activationFieldFocused: Bool

    private var isUnlocked: Bool {
        store.proLicenseOverview.isProUnlocked
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeader(
                        title: "Pro 驾驶舱",
                        subtitle: "面向本地 AI 与高负载 Mac 工作站的算力腾退、无损去重、无人巡航与脱敏战绩中枢。",
                        eyebrow: "CleanNest Pro · 100% 离线本地引擎"
                    ) {
                        HStack(spacing: 8) {
                            if store.proIsExecutingAction || store.proModelVaultIsScanning {
                                ProgressView().controlSize(.small)
                            }
                            Button {
                                store.openSettings(.thermal)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(CNL10n.string("温控与许可"))
                                        .font(.system(size: 12, weight: .medium))
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            CNCeramicActionButton(
                                title: "刷新遥测",
                                symbol: "arrow.clockwise",
                                disabled: store.proIsExecutingAction
                            ) {
                                Task { await store.refreshProCockpit() }
                            }
                        }
                    }

                    licenseAndLedgerBanner
                        .id("pro-license-banner")

                    if let message = store.proActionMessage, !message.isEmpty {
                        proFeedbackStrip(message: message, isWarning: store.proActionMessageIsWarning)
                    }

                    sectionCapsuleBar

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
                .padding(CNTheme.pagePadding)
            }
            .onChange(of: store.proActivationFocusRequestID) { _, _ in
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo("pro-license-banner", anchor: .top)
                }
                activationFieldFocused = true
            }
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

        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    livePreviewHeadline
                    Spacer(minLength: 10)
                    trustPillsRow
                }
                VStack(alignment: .leading, spacing: 10) {
                    livePreviewHeadline
                    trustPillsRow
                }
            }

            if let hint = store.proActivationPromptHint, !hint.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.shield.fill")
                        .font(.system(size: 12.5))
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

            // Inline CN1 activation bar (zero navigation friction)
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "key.horizontal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    SecureField(
                        text: $credentialDraft,
                        prompt: Text(CNL10n.string("粘贴 CN1. 离线凭证原地解锁整座驾驶舱（零联网、不上传）"))
                            .foregroundStyle(isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.38))
                    ) {
                        Text(CNL10n.string("粘贴 CN1 凭证"))
                    }
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .monospaced))
                    .focused($activationFieldFocused)
                    .onSubmit {
                        submitInlineLicense()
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
                            activationFieldFocused ? CNTheme.accent : CNTheme.hairline,
                            lineWidth: activationFieldFocused ? 1.25 : 0.85
                        )
                )

                CNCeramicActionButton(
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
        .padding(18)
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
                    lineWidth: isDark ? 1.1 : 1.25
                )
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.38) : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.07),
            radius: 12,
            y: 4
        )
    }

    private var livePreviewHeadline: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                StatusPill(text: "实机真数据实时预览", symbol: "eye", style: .neutral)
                Text(CNL10n.string("未激活亦可完整观测本机可腾退内存、重复模型与带宽指标"))
                    .font(.system(size: 13.5, weight: .semibold))
            }
            Text(CNL10n.string("不打马赛克、不锁观测交互；验证真实收益后粘贴离线 CN1 凭证即可原地解锁所有自动化执行能力。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var trustPillsRow: some View {
        HStack(spacing: 6) {
            trustBadge("$19 Founding Pro / $79 Team")
            trustBadge(CNL10n.string("一次性买断"))
            trustBadge(CNL10n.string("100% 离线 CN1 验签"))
            trustBadge(CNL10n.string("开源核心零遥测"))
        }
    }

    private func trustBadge(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(CNTheme.surfaceSubtle.opacity(0.8), in: Capsule())
            .overlay(Capsule().stroke(CNTheme.hairline, lineWidth: 0.65))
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
        .padding(18)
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
                    lineWidth: isDark ? 1.1 : 1.25
                )
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.38) : Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.07),
            radius: 12,
            y: 4
        )
    }

    private func unlockedIdentityBlock(tierTitle: String, overview: ProLicenseOverview) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CNTheme.accent.opacity(colorScheme == .dark ? 0.18 : 0.11))
                    .frame(width: 42, height: 42)
                Image(systemName: "bolt.shield.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(colorScheme == .dark ? CNTheme.haloCyan : CNTheme.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(verbatim: tierTitle)
                        .font(.system(size: 15.5, weight: .bold))
                    StatusPill(text: "离线验签生效", symbol: "checkmark.seal.fill", style: .success)
                }
                HStack(spacing: 10) {
                    Text(CNL10n.format("席位 %d", overview.seats))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    if let masked = overview.maskedLicenseID, !masked.isEmpty {
                        Text(verbatim: masked)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text(CNL10n.string("100% 本地离线 · 零遥测"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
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
                tint: CNTheme.cyan
            )
            ledgerStatChip(
                labelKey: "热护航稳频时长",
                value: steadyText,
                tint: CNTheme.violet
            )
        }
    }

    private func ledgerStatChip(labelKey: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(labelKey))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(CNTheme.surfaceSubtle.opacity(0.68), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(CNTheme.hairline, lineWidth: 0.65)
        )
    }

    private func submitInlineLicense() {
        let trimmed = credentialDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if store.activateOfflineLicense(trimmed) {
            credentialDraft = ""
            store.clearProActivationHint()
            store.proActionMessage = CNL10n.string("离线 CN1 凭证验签通过，Pro 驾驶舱全部执行能力已原地解锁。")
            store.proActionMessageIsWarning = false
            activationFieldFocused = false
        } else {
            store.proActionMessage = CNL10n.string(store.thermalControlMessage.isEmpty ? "离线凭证无效，未写入。" : store.thermalControlMessage)
            store.proActionMessageIsWarning = true
        }
    }

    // MARK: - Section Capsule Switcher

    private var sectionCapsuleBar: some View {
        HStack(spacing: 4) {
            ForEach(ProCockpitSection.allCases) { section in
                let isSelected = store.selectedProSection == section
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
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
                    .padding(.vertical, 6.5)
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
                                            colors: [Color.white, Color(red: 0.980, green: 0.973, blue: 0.957)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .shadow(color: Color(red: 0.30, green: 0.27, blue: 0.23).opacity(0.10), radius: 5, y: 2)
                            }
                        }
                    }
                    .overlay {
                        if isSelected {
                            Capsule()
                                .strokeBorder(colorScheme == .dark ? CNTheme.glassRimTop : Color.white, lineWidth: 0.75)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background {
            if colorScheme == .dark {
                Capsule()
                    .fill(Color(red: 0.043, green: 0.051, blue: 0.075))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
            } else {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.890, green: 0.875, blue: 0.843), Color(red: 0.933, green: 0.922, blue: 0.898)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.80), lineWidth: 0.65))
            }
        }
    }

    private func proFeedbackStrip(message: String, isWarning: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(isWarning ? CNTheme.warning : CNTheme.success)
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
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            (isWarning ? CNTheme.warning : CNTheme.success).opacity(colorScheme == .dark ? 0.14 : 0.09),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke((isWarning ? CNTheme.warning : CNTheme.success).opacity(0.32), lineWidth: 0.7)
        )
    }
}

// MARK: - Section 1: LLM Turbo & Silicon Telemetry

private struct ProTurboAndTelemetryView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    private var plan: LLMTurboPlan? { store.proTurboPlan }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            turboUpgradeCard
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 18) {
                    bandwidthAndHUDCard
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    wiredVRAMGuardCard
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: 18) {
                    bandwidthAndHUDCard
                    wiredVRAMGuardCard
                }
            }
        }
    }

    // MARK: 1.1 LLM Turbo Plan & Candidate Checklist

    private var turboUpgradeCard: some View {
        let selectedBytes = store.selectedProTurboEstimatedReclaimBytes
        let currentHeadroom = plan?.currentSafeHeadroomBytes ?? store.unifiedMemorySandbox?.safeModelHeadroomBytes ?? 0
        let projectedHeadroom = currentHeadroom + selectedBytes
        let currentTierName = plan?.currentHighestComfortableTier?.displayName ?? CNL10n.string("基础档位")
        let projectedTierName = plan?.projectedHighestComfortableTier?.displayName ?? currentTierName

        return SurfaceCard(
            title: "LLM Turbo · 一键算力内存腾退",
            symbol: "bolt.fill",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 16) {
                // 3B–120B Tier Leap Bar
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(CNL10n.string("3B–120B 模型装载档位跃升预测"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            Text(CNL10n.format(
                                "当前 %@（%@）→ 腾退 +%@ 后预计 %@（%@）",
                                currentTierName,
                                CleanNestFormatting.memoryBytes(currentHeadroom),
                                CleanNestFormatting.memoryBytes(selectedBytes),
                                projectedTierName,
                                CleanNestFormatting.memoryBytes(projectedHeadroom)
                            ))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(CNTheme.accent)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(CNL10n.string("3B–120B 模型装载档位跃升预测"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(CNL10n.format(
                                "当前 %@ → 预计腾退 +%@ 跃升至 %@",
                                currentTierName,
                                CleanNestFormatting.memoryBytes(selectedBytes),
                                projectedTierName
                            ))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(CNTheme.accent)
                        }
                    }

                    HStack(spacing: 8) {
                        ForEach(ModelFitTier.allCases) { tier in
                            let currentVerdict = plan?.currentAssessments.first(where: { $0.tier == tier })?.currentVerdict
                            let projectedVerdict = plan?.projectedAssessments.first(where: { $0.tier == tier })?.currentVerdict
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
                    HStack(alignment: .top, spacing: 18) {
                        orphanCandidatesColumn
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        backgroundAppsColumn
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        orphanCandidatesColumn
                        backgroundAppsColumn
                    }
                }

                if let skipped = plan?.skippedProtectedAppNames, !skipped.isEmpty {
                    Text(CNL10n.format("已自动保护跳过（前景 / 系统 / 推理宿主）：%@", skipped.prefix(6).joined(separator: "、")))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }

                Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                // Action Bar: Execute Turbo + Thermal Escort Link + Unconditional Restore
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
            CNCeramicActionButton(
                title: store.proLicenseOverview.isProUnlocked ? "一键启动 LLM Turbo" : "解锁并启动 LLM Turbo",
                symbol: "bolt.fill",
                disabled: store.proIsExecutingAction
            ) {
                Task { await store.executeLLMTurbo() }
            }

            if let journal = store.proTurboJournal, !journal.terminatedApps.isEmpty {
                Button {
                    Task { await store.restoreLastTurboSession() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                        Text(CNL10n.format("恢复上次会话应用（%d）", journal.terminatedApps.count))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CNTheme.cyan)
                .controlSize(.regular)
                .disabled(store.proIsExecutingAction)
                .help(CNL10n.string("恢复上次 Turbo 会话无条件可用，不受离线许可状态限制。"))
            } else {
                Button(CNL10n.string("恢复上次会话应用")) {
                    Task { await store.restoreLastTurboSession() }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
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
            .toggleStyle(CNHaloToggleStyle(width: 38, height: 21))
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
            fillColor = CNTheme.success.opacity(isDark ? 0.16 : 0.11)
            fgColor = CNTheme.success
        } else if tight {
            fillColor = CNTheme.warning.opacity(isDark ? 0.14 : 0.10)
            fgColor = CNTheme.warning
        } else {
            fillColor = CNTheme.surfaceSubtle.opacity(0.65)
            fgColor = .secondary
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
        .padding(.vertical, 7)
        .background(fillColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(upgraded ? fgColor.opacity(0.65) : CNTheme.hairline, lineWidth: upgraded ? 1.1 : 0.65)
        )
    }

    private var orphanCandidatesColumn: some View {
        let orphans = plan?.eligibleOrphanProcesses ?? []
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(CNL10n.format("孤儿无头 Agent / MCP（%d）", orphans.count))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(verbatim: CleanNestFormatting.memoryBytes(plan?.estimatedReclaimableOrphanBytes ?? 0))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CNTheme.warning)
            }
            if orphans.isEmpty {
                Text(CNL10n.string("未检测到残留的孤儿无头 Agent 或浏览器进程。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 6) {
                    ForEach(orphans.prefix(6)) { node in
                        let checked = store.proSelectedOrphanIDs.contains(node.id)
                        Button {
                            if checked {
                                store.proSelectedOrphanIDs.remove(node.id)
                            } else {
                                store.proSelectedOrphanIDs.insert(node.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 13))
                                    .foregroundStyle(checked ? CNTheme.accent : .secondary)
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
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var backgroundAppsColumn: some View {
        let apps = plan?.eligibleBackgroundApps ?? []
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(CNL10n.format("闲置高内存后台应用（%d）", apps.count))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(verbatim: CleanNestFormatting.memoryBytes(plan?.estimatedReclaimableAppBytes ?? 0))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CNTheme.accent)
            }
            if apps.isEmpty {
                Text(CNL10n.string("当前没有可优雅暂退的高内存后台 GUI 应用。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 6) {
                    ForEach(apps.prefix(6)) { app in
                        let checked = store.proSelectedBackgroundAppIDs.contains(app.id)
                        Button {
                            if checked {
                                store.proSelectedBackgroundAppIDs.remove(app.id)
                            } else {
                                store.proSelectedBackgroundAppIDs.insert(app.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: checked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 13))
                                    .foregroundStyle(checked ? CNTheme.accent : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: app.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.primary)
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
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(CNTheme.surfaceSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: 1.2 Silicon DRAM Bandwidth & Floating Holographic Capsule HUD

    private var bandwidthAndHUDCard: some View {
        let bw = store.proBandwidthSnapshot
        let peakFallback = SiliconBandwidthCalculator.currentChipBrand().flatMap {
            SiliconBandwidthCalculator.theoreticalPeakBandwidthGBps(forChipBrand: $0)
        }

        return SurfaceCard(
            title: "Apple Silicon DRAM 带宽与全息胶囊 HUD",
            symbol: "waveform.path.ecg.rectangle",
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let bw {
                    HStack(spacing: 10) {
                        bwStatBox(labelKey: "读取带宽", value: String(format: "%.1f GB/s", bw.readGBps), tint: CNTheme.cyan)
                        bwStatBox(labelKey: "写入带宽", value: String(format: "%.1f GB/s", bw.writeGBps), tint: CNTheme.violet)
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
                                                colors: [CNTheme.cyan, CNTheme.accent, CNTheme.violet],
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
                        Text(CNL10n.string("桌面悬浮全息胶囊 HUD"))
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(CNL10n.string("置顶轻量显示整机功耗、带宽/主频、活跃模型与热护航状态；关闭时自动销毁窗口（0 FPS）。"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Toggle(
                        CNL10n.string("桌面悬浮全息胶囊 HUD"),
                        isOn: Binding(
                            get: { store.proFloatingHUDEnabled },
                            set: { store.setProFloatingHUDEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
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
            tint: CNTheme.violet
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    CNTelemetryTag(text: "iogpu.wired_limit_mb")
                    Spacer()
                    StatusPill(text: riskTitleKey, symbol: "shield.lefthalf.filled", style: riskStyle)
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
                        tint: CNTheme.success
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
                        .buttonStyle(.bordered)
                        .controlSize(.small)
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
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(CNTheme.surfaceSubtle.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

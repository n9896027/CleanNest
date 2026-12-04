import SwiftUI
import CleanNestCore

struct SpaceSavingAdvisorCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var showPerAgentFootprint = false

    private var report: SpaceSavingAdvisorReport? {
        store.spaceAdvisorReport
    }

    var body: some View {
        SurfaceCard(
            title: "省空间一键诊断与清理",
            symbol: "sparkles.rectangle.stack",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 16) {
                headerBar

                if store.spaceAdvisorIsRunning {
                    scanningProgressStrip
                }

                if store.spaceAdvisorIsExecutingAction {
                    executingProgressStrip
                }

                if let feedback = store.spaceAdvisorFeedbackMessage {
                    InlineBanner(
                        title: store.spaceAdvisorFeedbackIsWarning ? "部分项目需留意" : "清理已完成",
                        detail: feedback,
                        kind: store.spaceAdvisorFeedbackIsWarning ? .warning : .info
                    )
                }

                if let report {
                    safeOneClickHero(report)

                    if let agentSlimming = report.agentSlimming {
                        agentSlimmingSection(agentSlimming)
                    }

                    if !report.heavyDecisions.isEmpty {
                        heavyDecisionsSection(report.heavyDecisions)
                    }

                    bottomFootnoteBar(report)
                } else if !store.spaceAdvisorIsRunning {
                    initialEmptyGuide
                }
            }
        }
        .onAppear {
            if store.demoMode, store.spaceAdvisorReport == nil {
                store.recomputeSpaceSavingAdvisorReport()
            } else if !store.demoMode,
                      store.spaceAdvisorReport == nil,
                      (store.cleanupHasScanned
                        || store.containerSimulatorSnapshot != nil
                        || !store.localModelStorageLedger.entries.isEmpty
                        || store.agentWorkspaceSnapshot != nil
                        || store.applicationsHaveScanned
                        || store.diskHasScanned) {
                store.recomputeSpaceSavingAdvisorReport()
            }
        }
        .sheet(item: $store.spaceAdvisorPendingConfirmation) { confirmation in
            SpaceAdvisorConfirmationSheet(
                confirmation: confirmation,
                onCancel: { store.dismissSpaceAdvisorConfirmation() },
                onConfirm: {
                    Task { await store.confirmSpaceAdvisorAction(confirmation) }
                }
            )
        }
    }

    // MARK: - Header & Progress

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("用大白话讲清以前 AI 或工具留下的大文件是干啥的；安全项一键清，不确定的点一下就能移入废纸篓（清空前随时能放回）。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if store.spaceAdvisorIsRunning {
                Button("取消扫描", role: .cancel) {
                    store.cancelSpaceSavingAdvisorScan()
                }
                .cnGlassButton()
            } else {
                Button {
                    store.navigateToSpaceSavingDestination(.diskAnalyzerHome)
                } label: {
                    Label("浏览主目录大文件", systemImage: "folder")
                }
                .cnGlassButton()
                .disabled(store.spaceAdvisorIsExecutingAction)

                CNCeramicActionButton(
                    title: report == nil ? "开始全盘省空间诊断" : "重新扫描",
                    symbol: "arrow.clockwise",
                    disabled: store.isWorking || store.spaceAdvisorIsExecutingAction
                ) {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
            }
        }
    }

    private var scanningProgressStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(store.spaceAdvisorStageText.isEmpty
                     ? CNL10n.string("正在盘点本机空间占用…")
                     : store.spaceAdvisorStageText)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(store.spaceAdvisorCompletedSteps) / \(store.spaceAdvisorTotalSteps)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(
                value: Double(store.spaceAdvisorCompletedSteps),
                total: Double(max(1, store.spaceAdvisorTotalSteps))
            )
            .tint(CNTheme.accent)
        }
        .padding(12)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
        )
    }

    private var executingProgressStrip: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(store.spaceAdvisorExecutionStageText.isEmpty
                 ? CNL10n.string("正在安全执行清理…")
                 : store.spaceAdvisorExecutionStageText)
                .font(.subheadline.weight(.medium))
            Spacer()
        }
        .padding(12)
        .background(CNTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(CNTheme.accent.opacity(0.25), lineWidth: 0.7)
        )
    }

    private var initialEmptyGuide: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "internaldrive.trianglebadge.exclamationmark")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(CNTheme.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("以前装过不少 AI 助手、跑过开发任务，现在不知道哪些大文件能删？")
                    .font(.subheadline.weight(.semibold))
                Text("点右上角「开始全盘省空间诊断」，自动识别 AI 助手膨胀缓存、容器虚拟硬盘、Xcode 虚拟手机系统与闲置大模型，并用大白话告诉你每个文件当时的用途与能否一键清理。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
        )
    }

    // MARK: - Section 1: One-Click Safe Cleanup Hero

    private func safeOneClickHero(_ report: SpaceSavingAdvisorReport) -> some View {
        let plan = report.safeCleanupPlan
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("无损安全清理")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CNTheme.accent)
                        if report.volumeAvailableBytes > 0 {
                            Text(CNL10n.format(
                                "当前可用 %@ → 清理后预计可用 %@",
                                CleanNestFormatting.bytes(report.volumeAvailableBytes),
                                CleanNestFormatting.bytes(report.projectedAvailableBytesAfterSafeCleanup)
                            ))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }

                    Text(plan.totalSafeBytes > 0
                         ? CleanNestFormatting.bytes(plan.totalSafeBytes)
                         : (plan.hasExecutableWork ? CNL10n.string("可清理旧安装包缓存") : CNL10n.string("当前已很干净")))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    Text("100% 保留全部账号登录态、聊天记录、记忆配置、数据库与项目代码；仅清理可自动重建的缓存、旧日志与过期包。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                if plan.hasExecutableWork {
                    CNCeramicActionButton(
                        title: plan.totalSafeBytes > 0
                            ? CNL10n.format("一键安全释放 %@", CleanNestFormatting.bytes(plan.totalSafeBytes))
                            : CNL10n.string("一键清理旧包缓存"),
                        symbol: "sparkles",
                        disabled: store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning
                    ) {
                        store.requestSafeAllInOneCleanup()
                    }
                } else {
                    StatusPill(
                        text: "无需清理",
                        symbol: "checkmark.circle.fill",
                        style: .success
                    )
                }
            }

            if plan.hasExecutableWork {
                safePlanChipsRow(plan)
            }
        }
        .padding(14)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(CNTheme.accent.opacity(0.28), lineWidth: 0.85)
        )
    }

    private func safePlanChipsRow(_ plan: SpaceSavingSafeCleanupPlan) -> some View {
        var chips: [String] = []
        if plan.recommendedCleanupBytes > 0 {
            chips.append(CNL10n.format("系统与开发缓存 %@", CleanNestFormatting.bytes(plan.recommendedCleanupBytes)))
        }
        if plan.agentSafeCacheBytes > 0 {
            chips.append(CNL10n.format("AI 助手无损缓存 %@", CleanNestFormatting.bytes(plan.agentSafeCacheBytes)))
        }
        if plan.dockerSafeBytes + plan.simulatorSafeBytes > 0 {
            chips.append(CNL10n.format("容器与模拟器缓存 %@", CleanNestFormatting.bytes(plan.dockerSafeBytes + plan.simulatorSafeBytes)))
        }
        if plan.orphanModelBlobBytes > 0 {
            chips.append(CNL10n.format("残缺模型分片 %@", CleanNestFormatting.bytes(plan.orphanModelBlobBytes)))
        }
        if !plan.readyNativeTools.isEmpty {
            let names = plan.readyNativeTools.map(\.displayName).joined(separator: "/")
            chips.append(CNL10n.format("%@ 旧包清理", names))
        }

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(chips, id: \.self) { chip in
                    Text(verbatim: chip)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(CNTheme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(CNTheme.hairline, lineWidth: 0.6))
                }
            }
        }
    }

    // MARK: - Section 2: Occasional Multi-Agent User Lossless Slimming

    private func agentSlimmingSection(_ slimming: SpaceSavingAgentSlimmingOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "cpu")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CNTheme.cyan)
                Text(CNL10n.format(
                    "用过很多 AI 助手 · 偶尔还会用（检出 %d 款，共占 %@）",
                    slimming.detectedAgentCount,
                    CleanNestFormatting.bytes(slimming.totalAllocatedBytes)
                ))
                .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Button("打开 AI 工作区") {
                    store.navigateToSpaceSavingDestination(.agentWorkspace)
                }
                .font(.caption)
                .buttonStyle(.plain)
                .foregroundStyle(CNTheme.accent)
            }

            VStack(alignment: .leading, spacing: 10) {
                // Keep vs Safe Clean clear split
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            StatusPill(text: "只清缓存 · 账号与对话保留", symbol: "lock.shield", style: .success)
                            Text(CNL10n.format(
                                "已为你保护约 %@ 的登录态、历史对话、记忆与运行插件",
                                CleanNestFormatting.bytes(slimming.preservedCoreBytes)
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        if slimming.safeCacheBytes > 0 {
                            let topCleanable = slimming.providers
                                .filter { $0.safeCacheBytes > 0 }
                                .prefix(4)
                                .map { "\($0.displayName) \(CleanNestFormatting.bytes($0.safeCacheBytes))" }
                                .joined(separator: " · ")
                            Text(CNL10n.format("可无损清理的运行缓存与旧日志：%@", topCleanable))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.top, 2)
                        } else {
                            Text("各款 AI 助手的静置缓存与旧日志当前已很干净；下次打开任意 AI 都能直接接着用。")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                        }
                    }

                    Spacer(minLength: 8)

                    if slimming.safeCacheBytes > 0 {
                        Button {
                            store.requestAgentSafeCacheCleanup()
                        } label: {
                            Text(CNL10n.format("一键清 AI 缓存（省 %@）", CleanNestFormatting.bytes(slimming.safeCacheBytes)))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .controlSize(.small)
                        .cnGlassButton()
                        .disabled(store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning)
                    }
                }

                // Optional AI sandbox VMs / old archives with 1-click Trash
                if !slimming.optionalItems.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("可选深度瘦身：AI 留下的独立沙盒虚拟机与早期备份（移入废纸篓不影响登录与日常对话）")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        ForEach(slimming.optionalItems) { opt in
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(verbatim: opt.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        if let days = opt.idleDays, days > 0 {
                                            Text(CNL10n.format("已静置 %d 天", days))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 5.5)
                                                .padding(.vertical, 1.5)
                                                .background(CNTheme.surface, in: Capsule())
                                        }
                                    }
                                    Text(verbatim: opt.whatIsIt)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(verbatim: opt.deletionImpact)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                VStack(alignment: .trailing, spacing: 5) {
                                    Text(CleanNestFormatting.bytes(opt.allocatedBytes))
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    if opt.isLockedByActivity {
                                        StatusPill(text: "正在使用中", symbol: "lock.fill", style: .warning)
                                    } else {
                                        Button("移入废纸篓") {
                                            store.requestAgentOptionalItemTrash(opt)
                                        }
                                        .controlSize(.small)
                                        .cnGlassButton()
                                        .disabled(store.spaceAdvisorIsExecutingAction)
                                    }
                                }
                            }
                            .padding(9)
                            .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                // Collapsible per-agent breakdown so occasional users see who takes how much space
                DisclosureGroup(isExpanded: $showPerAgentFootprint) {
                    VStack(spacing: 5) {
                        ForEach(slimming.providers.sorted(by: { $0.totalAllocatedBytes > $1.totalAllocatedBytes }).prefix(8)) { p in
                            HStack(spacing: 8) {
                                Text(verbatim: p.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                if p.hasActiveFiles {
                                    Text("运行中")
                                        .font(.caption2)
                                        .foregroundStyle(CNTheme.accent)
                                }
                                Spacer()
                                if p.safeCacheBytes > 0 {
                                    Text(CNL10n.format("可清缓存 %@", CleanNestFormatting.bytes(p.safeCacheBytes)))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(CNTheme.accent)
                                }
                                Text(CNL10n.format("总占 %@", CleanNestFormatting.bytes(p.totalAllocatedBytes)))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 88, alignment: .trailing)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text("查看各款 AI 助手占用明细")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )
        }
    }

    // MARK: - Section 3: Heavy AI / Dev Mystery Artifacts with Memory-Joggers & Direct Actions

    private func heavyDecisionsSection(_ items: [SpaceSavingHeavyDecisionItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "questionmark.folder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                Text("大体积历史残留 · 帮你回忆以前是干啥的，按需一键清理")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
            }

            VStack(spacing: 10) {
                ForEach(items) { item in
                    heavyDecisionCard(item)
                }
            }
        }
    }

    private func heavyDecisionCard(_ item: SpaceSavingHeavyDecisionItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: item.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)

                StatusPill(
                    text: item.statusTag,
                    symbol: item.isActiveOrLocked ? "bolt.horizontal.circle" : "clock",
                    style: item.isActiveOrLocked ? .warning : .neutral
                )

                Spacer(minLength: 8)

                Text(CleanNestFormatting.bytes(item.allocatedBytes))
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(.primary)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    Text("回忆线索：")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(verbatim: item.memoryClue)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: 4) {
                    Text("这是干啥的：")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: item.whatIsIt)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .top, spacing: 4) {
                    Text("删了会怎样：")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: item.deletionImpact)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                if case let .containerVirtualDisk(_, path, _) = item.kind, !store.demoMode {
                    Button {
                        store.revealContainerOrSimulatorPath(path)
                    } label: {
                        Label("在访达查看位置", systemImage: "folder")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if let secondaryTitle = item.secondaryActionTitle {
                    Button {
                        store.triggerHeavyDecisionSecondaryAction(item)
                    } label: {
                        Text(verbatim: secondaryTitle)
                    }
                    .controlSize(.small)
                    .cnGlassButton()
                    .disabled(store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning)
                }

                Button {
                    store.triggerHeavyDecisionPrimaryAction(item)
                } label: {
                    Text(verbatim: item.primaryActionTitle)
                        .font(.system(size: 12, weight: .semibold))
                }
                .controlSize(.small)
                .cnGlassButton()
                .disabled(store.spaceAdvisorIsExecutingAction || store.spaceAdvisorIsRunning)
            }
            .padding(.top, 2)
        }
        .padding(12)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
        )
    }

    // MARK: - Bottom Subtle Footnote

    private func bottomFootnoteBar(_ report: SpaceSavingAdvisorReport) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            if report.apfsPurgeableBytes >= 1_000_000_000 {
                Text(CNL10n.format(
                    "说明：macOS 另预留约 %@ 本地快照与系统临时空间，当写入大文件空间不足时系统会自动腾出，无需手动清理。",
                    CleanNestFormatting.bytes(report.apfsPurgeableBytes)
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("所有移入废纸篓的项目在清空废纸篓前均可随时放回原处。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Confirmation Sheet

struct SpaceAdvisorConfirmationSheet: View {
    let confirmation: SpaceAdvisorPendingConfirmation
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: headerSymbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.string(headerTitle))
                        .font(.system(size: 15, weight: .semibold))
                    Text(verbatim: headerSubtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(bulletLines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(CNTheme.accent)
                            .padding(.top, 2)
                        Text(verbatim: line)
                            .font(.system(size: 12.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text(verbatim: safetyPromise)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(CNL10n.string("取消"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                CNCeramicActionButton(
                    title: confirmButtonTitle,
                    symbol: "play.fill",
                    action: onConfirm
                )
            }
        }
        .padding(22)
        .frame(width: 470)
        .background(CNTheme.stage)
    }

    private var headerSymbol: String {
        switch confirmation {
        case .safeAllInOne: return "sparkles"
        case .agentSafeCaches, .agentOptionalItem: return "cpu"
        case .trashVirtualDisk: return "shippingbox"
        case .removeSimulatorRuntime, .shutdownBootedSimulators: return "iphone"
        }
    }

    private var headerTitle: String {
        switch confirmation {
        case .safeAllInOne:
            return "确认一键安全释放空间"
        case .agentSafeCaches:
            return "确认清理 AI 助手无损缓存"
        case .agentOptionalItem:
            return "确认移入 macOS 废纸篓"
        case .trashVirtualDisk:
            return "确认将容器虚拟硬盘移入废纸篓"
        case .removeSimulatorRuntime:
            return "确认移除 Xcode 虚拟手机系统镜像"
        case .shutdownBootedSimulators:
            return "确认关闭后台运行的虚拟手机"
        }
    }

    private var headerSubtitle: String {
        switch confirmation {
        case .safeAllInOne(let plan):
            return plan.totalSafeBytes > 0
                ? CNL10n.format("预计处理约 %@", CleanNestFormatting.bytes(plan.totalSafeBytes))
                : CNL10n.string("执行开发包管理器官方瘦身命令")
        case let .agentSafeCaches(bytes, _):
            return CNL10n.format("预计将约 %@ 缓存与旧日志移入废纸篓", CleanNestFormatting.bytes(bytes))
        case .agentOptionalItem(let item):
            return "\(item.title) · \(CleanNestFormatting.bytes(item.allocatedBytes))"
        case let .trashVirtualDisk(engine, bytes, _):
            return "\(engine.displayName) · \(CleanNestFormatting.bytes(bytes))"
        case let .removeSimulatorRuntime(_, displayName, bytes, _):
            return "\(displayName) · \(CleanNestFormatting.bytes(bytes))"
        case .shutdownBootedSimulators(let names):
            return names.joined(separator: "、")
        }
    }

    private var bulletLines: [String] {
        switch confirmation {
        case .safeAllInOne(let plan):
            var lines: [String] = []
            if plan.recommendedCleanupBytes > 0 {
                lines.append(CNL10n.format(
                    "系统与开发推荐缓存（%d 项，约 %@）→ 移入废纸篓",
                    plan.recommendedCleanupCount,
                    CleanNestFormatting.bytes(plan.recommendedCleanupBytes)
                ))
            }
            if plan.agentSafeCacheBytes > 0 {
                let names = plan.agentSafeCacheProviderNames.prefix(4).joined(separator: "、")
                lines.append(CNL10n.format(
                    "AI 助手静置缓存与旧日志（%@，约 %@）→ 移入废纸篓",
                    names,
                    CleanNestFormatting.bytes(plan.agentSafeCacheBytes)
                ))
            }
            if plan.dockerSafeBytes + plan.simulatorSafeBytes > 0 {
                lines.append(CNL10n.format(
                    "容器无用构建层与失效模拟器缓存（约 %@）→ 官方受控回收",
                    CleanNestFormatting.bytes(plan.dockerSafeBytes + plan.simulatorSafeBytes)
                ))
            }
            if plan.orphanModelBlobBytes > 0 {
                lines.append(CNL10n.format(
                    "无引用的残缺大模型分片（%d 项，%@）→ 移入废纸篓",
                    plan.orphanModelBlobCount,
                    CleanNestFormatting.bytes(plan.orphanModelBlobBytes)
                ))
            }
            if !plan.readyNativeTools.isEmpty {
                lines.append(CNL10n.format(
                    "包管理器旧安装包副本（%@）→ 官方命令清理",
                    plan.readyNativeTools.map(\.displayName).joined(separator: " / ")
                ))
            }
            return lines

        case let .agentSafeCaches(_, names):
            return [
                CNL10n.format("清理范围：%@ 中已静置超过 15 分钟的缓存、临时文件与旧日志。", names.joined(separator: "、")),
                CNL10n.string("保留不动：所有账号登录态、API Key、聊天历史、记忆库、Skills 与运行插件 100% 不动。"),
                CNL10n.string("执行前将实时复核打开文件列表，正在运行的 AI 会话会自动跳过。")
            ]

        case .agentOptionalItem(let item):
            return [
                CNL10n.format("这是干啥的：%@", item.whatIsIt),
                CNL10n.string("清理方式：整组移入 macOS 废纸篓，绝不直接永久删除。"),
                item.deletionImpact
            ]

        case let .trashVirtualDisk(engine, _, clue):
            return [
                CNL10n.format("回忆线索：%@", clue),
                CNL10n.format("执行前将再次确认 %@ 未在运行且无进程打开该虚拟磁盘。", engine.displayName),
                CNL10n.string("移入 macOS 废纸篓后，在清空废纸篓前随时可一键放回原处；彻底确认没用后再清空废纸篓即可腾出空间。")
            ]

        case let .removeSimulatorRuntime(_, displayName, bytes, bootedNames):
            var lines: [String] = []
            if !bootedNames.isEmpty {
                lines.append(CNL10n.format(
                    "检测到后台虚拟手机「%@」正在运行，将先正常关机（simctl shutdown），再移除镜像。",
                    bootedNames.joined(separator: "、")
                ))
            }
            lines.append(CNL10n.format(
                "调用 Xcode 官方命令（simctl runtime delete）卸载 %@ 手机系统镜像（约 %@）。",
                displayName,
                CleanNestFormatting.bytes(bytes)
            ))
            lines.append(CNL10n.string("绝不会删除任何你的项目源码文件；以后若需在电脑上模拟运行 iOS App，打开 Xcode 可重新下载。"))
            return lines

        case .shutdownBootedSimulators(let names):
            let joined = names.joined(separator: "、")
            return [
                CNL10n.format("将正常关停后台运行的虚拟手机「%@」，释放后台进程与内存。", joined),
                CNL10n.format("不会删除 %@ 的沙盒数据，也不会删除 8 GB 系统镜像。", joined)
            ]
        }
    }

    private var safetyPromise: String {
        switch confirmation {
        case .removeSimulatorRuntime:
            return "提示：模拟器系统镜像由 Xcode 官方服务直接释放磁盘块（不经过废纸篓），项目代码与 Xcode 本体完全保留。"
        case .shutdownBootedSimulators:
            return "随时可在 Xcode 或模拟器应用中重新启动该虚拟手机。"
        default:
            return "安全兜底：文件类清理全部进入 macOS 废纸篓，不执行不可逆的 rm -rf；清空废纸篓前均可恢复。"
        }
    }

    private var confirmButtonTitle: String {
        switch confirmation {
        case .safeAllInOne: return "立即一键清理"
        case .agentSafeCaches: return "移入废纸篓"
        case .agentOptionalItem: return "移入废纸篓"
        case .trashVirtualDisk: return "移入废纸篓"
        case .removeSimulatorRuntime: return "确认移除系统镜像"
        case .shutdownBootedSimulators: return "确认关闭虚拟手机"
        }
    }
}

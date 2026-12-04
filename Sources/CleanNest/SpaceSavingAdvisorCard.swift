import SwiftUI
import CleanNestCore

struct SpaceSavingAdvisorCard: View {
    @EnvironmentObject private var store: AppStore

    private var report: SpaceSavingAdvisorReport? {
        store.spaceAdvisorReport
    }

    var body: some View {
        SurfaceCard(
            title: "本机省空间一键诊断与推荐",
            symbol: "sparkles.rectangle.stack",
            prominence: .prominent,
            tint: CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text("串联缓存、开发工具链、容器与模拟器、本地大模型、Agent 工作区与大型应用 6 大维度。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                headerActionRow

                if store.spaceAdvisorIsRunning {
                    runningProgressStrip
                }

                if let report {
                    summaryMetricsGrid(report)

                    ForEach(SpaceSavingTier.allCases) { tier in
                        let items = report.recommendations(for: tier)
                        if !items.isEmpty {
                            tierSection(tier: tier, items: items)
                        }
                    }
                } else if !store.spaceAdvisorIsRunning {
                    initialPromptStrip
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
    }

    private var headerActionRow: some View {
        HStack(alignment: .center, spacing: 10) {
            if let report {
                Text(CNL10n.format(
                    "最近诊断 %@ · 所有处置均需由你确认，默认走废纸篓或官方受控命令",
                    report.generatedAt.formatted(date: .omitted, time: .shortened)
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            } else {
                Text("只读扫描本机 6 大空间来源，不自动删除任何文件或数据卷。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if store.spaceAdvisorIsRunning {
                Button("取消诊断", role: .cancel) {
                    store.cancelSpaceSavingAdvisorScan()
                }
                .cnGlassButton()
            } else {
                Button {
                    store.navigateToSpaceSavingDestination(.diskAnalyzerHome)
                } label: {
                    Label("浏览主目录大项", systemImage: "folder.badge.gearshape")
                }
                .cnGlassButton()

                CNCeramicActionButton(
                    title: report == nil ? "一键扫描省空间方案" : "重新全盘诊断",
                    symbol: "arrow.clockwise",
                    disabled: store.isWorking
                ) {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
            }
        }
    }

    private var runningProgressStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(store.spaceAdvisorStageText.isEmpty
                     ? CNL10n.string("正在汇总本机空间证据…")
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
        .padding(11)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
        )
    }

    private var initialPromptStrip: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "internaldrive.trianglebadge.exclamationmark")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(CNTheme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("传统缓存清完后硬盘依然很满？")
                    .font(.subheadline.weight(.semibold))
                Text("点击右上角“一键扫描省空间方案”，一次查清容器悬空层、旧模拟器、Homebrew 旧包、闲置本地大模型、Agent 历史备份与 1 GB 以上大型应用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
        )
    }

    private func summaryMetricsGrid(_ report: SpaceSavingAdvisorReport) -> some View {
        let safeDetail: String = report.readyNativeToolCount > 0
            ? CNL10n.format("另含 %d 项原生 CLI 工具可瘦身", report.readyNativeToolCount)
            : CNL10n.string("可自动重建缓存与悬空层")
        let safeCard = MetricCard(
            label: "低风险可即刻释放",
            value: CleanNestFormatting.bytes(report.safeImmediateBytes),
            detail: safeDetail,
            symbol: "sparkles",
            tint: CNTheme.accent
        )
        let reviewCard = MetricCard(
            label: "按需精简大资产",
            value: CleanNestFormatting.bytes(report.reviewableAssetBytes),
            detail: "闲置模型、大型应用与归档备份",
            symbol: "square.stack.3d.up",
            tint: CNTheme.cyan
        )
        let projectedDetail: String = report.apfsPurgeableBytes >= 1_000_000_000
            ? CNL10n.format("系统另估可回收 +%@", CleanNestFormatting.bytes(report.apfsPurgeableBytes))
            : CNL10n.format("当前可用 %@", CleanNestFormatting.bytes(report.volumeAvailableBytes))
        let projectedCard = MetricCard(
            label: "即刻释放后预计可用",
            value: CleanNestFormatting.bytes(report.projectedAvailableBytesAfterSafeCleanup),
            detail: projectedDetail,
            symbol: "internaldrive",
            tint: CNTheme.success
        )

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                safeCard
                reviewCard
                projectedCard
            }
            VStack(spacing: 10) {
                safeCard
                reviewCard
                projectedCard
            }
        }
    }

    private func tierSection(tier: SpaceSavingTier, items: [SpaceSavingRecommendation]) -> some View {
        let tierTint: Color = {
            switch tier {
            case .safeRebuildable: return CNTheme.accent
            case .reviewableAssets: return CNTheme.cyan
            case .accountingDisclosure: return CNTheme.violet
            }
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(tierTint)
                    .frame(width: 6.5, height: 6.5)
                Text(CNL10n.string(tier.title))
                    .font(.system(size: 13, weight: .semibold))
                Text(CNL10n.string(tier.subtitle))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.top, 2)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    recommendationRow(item: item, tint: tierTint)
                    if index < items.count - 1 {
                        Divider()
                            .padding(.leading, 12)
                    }
                }
            }
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )
        }
    }

    private func recommendationRow(item: SpaceSavingRecommendation, tint: Color) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(verbatim: item.badge)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .frame(minWidth: 74, alignment: .center)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(CNL10n.string(item.title))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    if let contextLabel = item.contextLabel, !contextLabel.isEmpty {
                        Text(verbatim: contextLabel)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if item.itemCount > 0 {
                        Text(CNL10n.format("%d 项", item.itemCount))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(CNTheme.surface, in: Capsule())
                    }
                }
                Text(CNL10n.string(item.summary))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 5) {
                if item.estimatedBytes > 0 {
                    Text(CleanNestFormatting.bytes(item.estimatedBytes))
                        .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.tier == .safeRebuildable ? CNTheme.accent : .primary)
                } else if item.destination == .developerNativeTools {
                    Text("官方预演就绪")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(CNTheme.accent)
                }

                Button(CNL10n.string(item.actionTitle)) {
                    store.navigateToSpaceSavingDestination(item.destination)
                }
                .controlSize(.small)
                .cnGlassButton()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

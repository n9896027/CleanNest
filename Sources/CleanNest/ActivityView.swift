import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CleanNestCore

struct ActivityView: View {
    @EnvironmentObject private var store: AppStore
    @State private var focusedReceipt: String?
    @State private var confirmingClear = false
    @State private var confirmingTotalsReset = false
    @State private var exportMessage: String?
    @State private var exportFailed = false
    @State private var searchText = ""
    @State private var categoryScope = ActivityCategoryScope.all
    @State private var outcomeScope = ActivityOutcomeScope.all
    @State private var timeWindow = ActivityTimeWindow.all
    @State private var selectedEntry: ActivityEntry?
    @State private var ledgerScope: HistoryLedgerScope = .unified

    private enum HistoryLedgerScope: String, CaseIterable, Identifiable {
        case unified = "统一账本"
        case restorableOnly = "可恢复项"
        case activities = "活动摘要"

        var id: String { rawValue }
    }

    private enum ActivityCategoryScope: String, CaseIterable, Identifiable {
        case all
        case cleanup
        case applicationUninstall
        case other

        var id: String { rawValue }
        var category: ActivityEntry.Category? {
            switch self {
            case .all: return nil
            case .cleanup: return .cleanup
            case .applicationUninstall: return .applicationUninstall
            case .other: return .other
            }
        }
        var label: String {
            switch self {
            case .all: return "全部类型"
            case .cleanup: return "清理"
            case .applicationUninstall: return "App 卸载"
            case .other: return "维护与其他"
            }
        }
    }

    private enum ActivityOutcomeScope: String, CaseIterable, Identifiable {
        case all
        case success
        case partial
        case failed

        var id: String { rawValue }
        var outcome: ActivityEntry.Outcome? {
            switch self {
            case .all: return nil
            case .success: return .success
            case .partial: return .partial
            case .failed: return .failed
            }
        }
        var label: String {
            switch self {
            case .all: return "全部结果"
            case .success: return "完成"
            case .partial: return "部分完成"
            case .failed: return "未完成"
            }
        }
    }

    private var filteredActivities: [ActivityEntry] {
        ActivityFilter(
            query: searchText,
            category: categoryScope.category,
            outcome: outcomeScope.outcome,
            timeWindow: timeWindow
        ).apply(to: store.activities)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "记录与恢复",
                    subtitle: "串联清理账本、助手恢复点、维护凭据与自动管理回执；仅对仍有可恢复对象的记录显示放回操作。"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            exportActivities()
                        } label: {
                            Label("导出", systemImage: "square.and.arrow.up")
                        }
                        .cnSecondaryGlassButton(size: .small)
                        .disabled(store.activities.isEmpty)
                        Button("清空活动摘要…", role: .destructive) {
                            confirmingClear = true
                        }
                        .cnDestructiveGlassButton(size: .small)
                        .disabled(store.activities.isEmpty)
                        Button {
                            store.openTrash()
                        } label: {
                            Label("打开废纸篓", systemImage: "trash")
                        }
                        .cnSecondaryGlassButton(size: .small)
                    }
                }

                CNSegmentedFilterBar(
                    items: [
                        CNSegmentedFilterItem(
                            id: HistoryLedgerScope.unified,
                            title: CNL10n.string("统一记录"),
                            badgeCount: store.unifiedHistoryRecords.isEmpty ? nil : store.unifiedHistoryRecords.count
                        ),
                        CNSegmentedFilterItem(
                            id: HistoryLedgerScope.restorableOnly,
                            title: CNL10n.string("可恢复项"),
                            badgeCount: restorableUnifiedRecords.isEmpty ? nil : restorableUnifiedRecords.count
                        ),
                        CNSegmentedFilterItem(
                            id: HistoryLedgerScope.activities,
                            title: CNL10n.string("活动摘要"),
                            badgeCount: store.activities.isEmpty ? nil : store.activities.count
                        )
                    ],
                    selection: $ledgerScope
                )

                if let exportMessage {
                    InlineBanner(
                        title: exportFailed ? "活动记录未能导出" : "活动记录已导出",
                        detail: exportMessage,
                        kind: exportFailed ? .warning : .success
                    )
                }

                if ledgerScope != .activities {
                    unifiedHistorySection
                } else if store.activities.isEmpty {
                    EmptyPanel(
                        symbol: "clock.arrow.circlepath",
                        title: store.activityLifetimeTotals.productiveOperations > 0
                            ? "活动明细已清空"
                            : "还没有操作记录",
                        detail: store.activityLifetimeTotals.productiveOperations > 0
                            ? "累计成果仍保留；新的清理、卸载或维护结果会继续出现在这里。"
                            : "完成一次清理、卸载或维护后，这里会显示结果。"
                    )
                } else {
                    let filtered = filteredActivities
                    filterBar(filteredCount: filtered.count)

                    SurfaceCard {
                        if filtered.isEmpty {
                            EmptyPanel(
                                symbol: "line.3.horizontal.decrease.circle",
                                title: "没有符合条件的记录",
                                detail: "调整搜索、类型、结果或时间范围；不会修改原始记录。"
                            )
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(filtered.enumerated()), id: \.element.id) { index, entry in
                                    Button { selectedEntry = entry } label: {
                                        ActivityRow(entry: entry)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(
                                        CNL10n.format(
                                            "%@。%@。%@。%@",
                                            CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(entry.title)),
                                            CleanNestFormatting.strippingTrailingSentencePunctuation(CNL10n.string(entry.displayDetail)),
                                            CNL10n.string(entry.outcome.rawValue),
                                            CleanNestFormatting.relativePastTime(from: entry.date)
                                        )
                                    )
                                    .accessibilityHint("打开这条记录的完整详情")
                                    if index < filtered.count - 1 { Divider().padding(.leading, 45) }
                                }
                            }
                        }
                    }
                }

                if store.activityLifetimeTotals.productiveOperations > 0 || !store.activities.isEmpty {
                    CNDetailSection(
                        title: "累计成果",
                        summary: CNL10n.format("已处理 %@ · %@ 次有成果操作", String(describing: CleanNestFormatting.bytes(store.activityLifetimeTotals.processedBytes)), String(describing: store.activityLifetimeTotals.productiveOperations)),
                        symbol: "chart.bar.xaxis"
                    ) {
                        ActivitySummaryPanel(
                            totals: store.activityLifetimeTotals,
                            detailCount: store.activities.count,
                            onReset: { confirmingTotalsReset = true }
                        )
                    }
                }

                InlineBanner(
                    title: "操作记录保存在本机",
                    detail: "CleanNest 的活动记录位于 Application Support；清空明细不会删除文件或清空废纸篓。",
                    kind: .info,
                    actionTitle: store.lastTechnicalDetail.isEmpty ? nil : "诊断详情"
                ) {
                    store.showTechnicalDetail()
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 14)
            .padding(.bottom, 136)
        }
        .cnFloatingNavScrollMask()
        .onChange(of: store.lastExecutionBatchReceipt?.operationID) { _, id in
            focusedReceipt = id
        }
        .onChange(of: store.restoreReceipt?.id) { _, _ in
            focusedReceipt = store.restoreReceipt?.record
        }
        .confirmationDialog(
            "清空所有 CleanNest 活动明细？",
            isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("清空记录", role: .destructive) {
                store.clearActivities()
                exportMessage = "活动明细已清空；累计成果仍保留，文件、扫描结果与废纸篓未改变。"
                exportFailed = false
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("这项操作不能从 CleanNest 内撤销，但累计成果不会归零；也不会删除文件或清空废纸篓。")
        }
        .confirmationDialog(
            "把累计成果归零？",
            isPresented: $confirmingTotalsReset,
            titleVisibility: .visible
        ) {
            Button("累计成果归零", role: .destructive) {
                store.resetActivityLifetimeTotals()
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("只会重置累计空间、清理项目、卸载 App 和有成果操作计数；活动明细、文件与废纸篓保持不变。")
        }
        .sheet(item: $selectedEntry) { entry in
            ActivityDetailView(entry: entry)
        }
        .onAppear { presentRequestedDetailIfNeeded() }
        .onChange(of: store.requestedActivityDetailID) {
            presentRequestedDetailIfNeeded()
        }
    }

    private var restorableUnifiedRecords: [UnifiedHistoryRecord] {
        store.unifiedHistoryRecords.filter { $0.recoveryCapability.supportsDirectRestoreAction }
    }

    private var displayedUnifiedRecords: [UnifiedHistoryRecord] {
        let base = (ledgerScope == .restorableOnly)
            ? restorableUnifiedRecords
            : store.unifiedHistoryRecords
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter { record in
            record.title.localizedCaseInsensitiveContains(trimmed)
                || record.summary.localizedCaseInsensitiveContains(trimmed)
                || record.operationID.localizedCaseInsensitiveContains(trimmed)
        }
    }

    @ViewBuilder
    private var unifiedHistorySection: some View {
        let records = displayedUnifiedRecords
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("搜索操作编号、记录标题或说明…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .cnLiquidGlassCapsule()

            if records.isEmpty {
                EmptyPanel(
                    symbol: ledgerScope == .restorableOnly ? "arrow.uturn.backward.circle" : "clock.arrow.circlepath",
                    title: ledgerScope == .restorableOnly ? "当前没有可放回原位的项目" : "还没有统一操作记录",
                    detail: ledgerScope == .restorableOnly
                        ? "只有仍在废纸篓或拥有有效恢复点的记录才会提供放回入口。"
                        : "完成一次清理、卸载、维护或自动管理后，操作编号与恢复凭据会统一汇总在这里。"
                )
            } else {
                SurfaceCard {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                            unifiedHistoryRow(record)
                            if index < records.count - 1 {
                                Divider().padding(.leading, 44)
                            }
                        }
                    }
                }
            }
        }
    }

    private func unifiedHistoryRow(_ record: UnifiedHistoryRecord) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: unifiedSourceSymbol(record.source))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(unifiedStatusColor(record.batchStatus))
                .frame(width: 28, height: 28)
                .background(unifiedStatusColor(record.batchStatus).opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(CNL10n.string(record.title))
                        .font(.system(size: 13, weight: .semibold))
                    StatusPill(
                        text: unifiedStatusLabel(record.batchStatus),
                        symbol: unifiedStatusSymbol(record.batchStatus),
                        style: unifiedStatusPillStyle(record.batchStatus)
                    )
                    Text(CleanNestFormatting.relativePastTime(from: record.timestamp))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                Text(record.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    if record.movedOrEstimatedBytes > 0 {
                        Text(CNL10n.format("处理量 %@", CleanNestFormatting.bytes(record.movedOrEstimatedBytes)))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let delta = record.measuredFreeDeltaBytes {
                        Text(CNL10n.format("可用空间变化 %@%@", delta >= 0 ? "+" : "", CleanNestFormatting.bytes(delta)))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(delta >= 0 ? CNTheme.success : .secondary)
                    }
                    Text(verbatim: "#\(formattedOperationID(record.operationID))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                switch record.recoveryCapability {
                case .inspectionEvidenceOnly(let reason), .notRecordedInLedger(let reason):
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                default:
                    EmptyView()
                }
            }

            Spacer(minLength: 8)

            unifiedRecoveryActionButton(record)
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func unifiedRecoveryActionButton(_ record: UnifiedHistoryRecord) -> some View {
        switch record.recoveryCapability {
        case .restoreFromTrash(let executionRecordID, let count) where count > 0:
            Button(CNL10n.format("查看放回（%d）", count)) {
                store.openCleanupExecutionLedger(recordID: executionRecordID)
            }
            .cnGlassButton()
            .controlSize(.small)
        case .restoreAssistantRecoveryPoint:
            Button("查看恢复点") {
                store.selection = .agentWorkspace
            }
            .cnGlassButton()
            .controlSize(.small)
        case .reopenSessionApplications:
            Button("重开会话应用") {
                store.openProCockpit(section: .turboAndTelemetry)
            }
            .cnGlassButton()
            .controlSize(.small)
        case .inspectionEvidenceOnly, .notRecordedInLedger, .restoreFromTrash:
            if record.source == .systemMaintenance {
                Button("查看凭据") {
                    store.openHealthAndRepair(mode: .repair)
                }
                .cnGlassButton()
                .controlSize(.small)
            }
        }
    }

    private func formattedOperationID(_ rawID: String) -> String {
        if UUID(uuidString: rawID) != nil {
            return String(rawID.prefix(8))
        }
        return rawID
    }

    private func unifiedSourceSymbol(_ source: UnifiedHistorySource) -> String {
        switch source {
        case .cleanupLedger: return "trash.circle"
        case .systemMaintenance: return "wrench.and.screwdriver"
        case .activitySummary: return "clock.arrow.circlepath"
        case .proAutopilot: return "shield.checkered"
        case .assistantRecoveryPoint: return "arrow.uturn.backward.circle"
        }
    }

    private func unifiedStatusColor(_ status: ExecutionBatchStatus) -> Color {
        switch status {
        case .completed: return CNTheme.success
        case .partial, .needsVerification: return CNTheme.warning
        case .failed: return CNTheme.danger
        case .notExecuted: return .secondary
        }
    }

    private func unifiedStatusLabel(_ status: ExecutionBatchStatus) -> String {
        switch status {
        case .completed: return "完成"
        case .partial: return "部分完成"
        case .notExecuted: return "未执行"
        case .failed: return "失败"
        case .needsVerification: return "待核对"
        }
    }

    private func unifiedStatusSymbol(_ status: ExecutionBatchStatus) -> String {
        switch status {
        case .completed: return "checkmark.circle"
        case .partial: return "exclamationmark.circle"
        case .notExecuted: return "minus.circle"
        case .failed: return "xmark.circle"
        case .needsVerification: return "questionmark.circle"
        }
    }

    private func unifiedStatusPillStyle(_ status: ExecutionBatchStatus) -> StatusPill.Style {
        switch status {
        case .completed: return .success
        case .partial, .needsVerification: return .warning
        case .failed: return .danger
        case .notExecuted: return .neutral
        }
    }

    private func filterBar(filteredCount: Int) -> some View {
        SurfaceCard(prominence: .quiet, tint: CNTheme.cyan) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("搜索标题或说明", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .accessibilityHint("搜索只改变当前显示，不会删除或修改记录")
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .cnLiquidGlassCapsule()

                CNDetailSection(
                    title: "筛选记录",
                    summary: activeFilterDescription,
                    symbol: "line.3.horizontal.decrease.circle"
                ) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { filterControls }
                        VStack(alignment: .leading, spacing: 10) { filterControls }
                    }
                }

                HStack {
                    Text(CNL10n.format("显示 %d / %d 条 · 条件：%@", filteredCount, store.activities.count, CNL10n.string(activeFilterDescription)))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    if !searchText.isEmpty || categoryScope != .all || outcomeScope != .all || timeWindow != .all {
                        Button("重置筛选") {
                            searchText = ""
                            categoryScope = .all
                            outcomeScope = .all
                            timeWindow = .all
                        }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(CNTheme.accent)
                    }
                }
            }
        }
    }

    private var activeFilterDescription: String {
        let defaults: Set<String> = ["全部类型", "全部结果", "全部时间"]
        let labels: [String] = [categoryScope.label, outcomeScope.label, timeWindowLabel]
        let values: [String] = labels.filter { !defaults.contains($0) }
        return values.isEmpty ? "全部记录" : values.joined(separator: " · ")
    }

    private var timeWindowLabel: String {
        switch timeWindow {
        case .all: return "全部时间"
        case .day: return "最近 24 小时"
        case .week: return "最近 7 天"
        case .month: return "最近 30 天"
        }
    }

    @ViewBuilder
    private var filterControls: some View {
        Picker("类型", selection: $categoryScope) {
            ForEach(ActivityCategoryScope.allCases) { scope in
                Text(CNL10n.string(scope.label)).tag(scope)
            }
        }
        .frame(width: 150)
        Picker("结果", selection: $outcomeScope) {
            ForEach(ActivityOutcomeScope.allCases) { scope in
                Text(CNL10n.string(scope.label)).tag(scope)
            }
        }
        .frame(width: 140)
        Picker("时间", selection: $timeWindow) {
            Text("全部时间").tag(ActivityTimeWindow.all)
            Text("最近 24 小时").tag(ActivityTimeWindow.day)
            Text("最近 7 天").tag(ActivityTimeWindow.week)
            Text("最近 30 天").tag(ActivityTimeWindow.month)
        }
        .frame(width: 150)
    }

    private func presentRequestedDetailIfNeeded() {
        guard let id = store.requestedActivityDetailID,
              let entry = store.activities.first(where: { $0.id == id }) else { return }
        selectedEntry = entry
        DispatchQueue.main.async {
            if store.requestedActivityDetailID == id {
                store.requestedActivityDetailID = nil
            }
        }
    }

    private func exportActivities() {
        let panel = NSSavePanel()
        panel.title = CNL10n.string("导出活动记录")
        panel.prompt = CNL10n.string("导出")
        panel.nameFieldStringValue = "CleanNest-Activity-\(Date.now.formatted(.iso8601.year().month().day()))"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                try await store.exportActivities(to: url)
                exportMessage = "已写入你选择的位置；JSON 可能包含操作项目名称，请在公开分享前检查。"
                exportFailed = false
            } catch {
                exportMessage = error.localizedDescription
                exportFailed = true
            }
        }
    }
}

private struct ActivitySummaryPanel: View {
    let totals: ActivityLifetimeTotals
    let detailCount: Int
    let onReset: () -> Void

    private struct Definition: Identifiable {
        let label: String
        let value: String
        let detail: String
        let symbol: String
        let tint: Color

        var id: String { label }
    }

    private var definitions: [Definition] {
        [
            Definition(
                label: "累计处理空间",
                value: CleanNestFormatting.bytes(totals.processedBytes),
                detail: "独立累计，不随明细清空",
                symbol: "internaldrive",
                tint: CNTheme.cyan
            ),
            Definition(
                label: "清理项目",
                value: totals.cleanedItems.formatted(),
                detail: "已成功移入废纸篓",
                symbol: "sparkles",
                tint: CNTheme.mint
            ),
            Definition(
                label: "卸载 App",
                value: totals.uninstalledApplications.formatted(),
                detail: "App 本体已移入废纸篓",
                symbol: "app.badge.checkmark",
                tint: CNTheme.mint
            ),
            Definition(
                label: "有成果操作",
                value: totals.productiveOperations.formatted(),
                detail: "完成或部分完成",
                symbol: "checkmark.seal",
                tint: CNTheme.success
            )
        ]
    }

    var body: some View {
        SurfaceCard(
            title: "累计成果",
            symbol: "chart.bar.xaxis",
            prominence: .prominent,
            tint: CNTheme.mint
        ) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    statisticTiles
                }
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    alignment: .leading,
                    spacing: 10
                ) {
                    statisticTiles
                }
            }

            HStack(alignment: .top, spacing: 10) {
                Label(
                    CNL10n.format("累计成果与 %@ 条活动明细分开保存；移入废纸篓不等于已释放 APFS 空间。", String(describing: detailCount)),
                    systemImage: "info.circle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("累计归零…", role: .destructive, action: onReset)
                    .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private var statisticTiles: some View {
        ForEach(definitions) { definition in
            ActivityStatisticTile(
                label: definition.label,
                value: definition.value,
                detail: definition.detail,
                symbol: definition.symbol,
                tint: definition.tint
            )
        }
    }
}

private struct ActivityStatisticTile: View {
    let label: String
    let value: String
    let detail: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                Text(CNL10n.string(label))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .tracking(-0.35)
                .monospacedMetric()
            Text(CNL10n.string(detail))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 170, maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
        .padding(12)
        .background(tint.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(tint.opacity(0.14), lineWidth: 0.7)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CNL10n.format("只读统计，%@：%@。%@", label, value, detail))
    }
}

private struct ActivityDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let entry: ActivityEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 13) {
                CNIconTile(symbol: entry.outcome.symbol, tint: Color.outcome(entry.outcome), size: 42)
                VStack(alignment: .leading, spacing: 5) {
                    Text(CNL10n.string(entry.title))
                        .font(.title2.weight(.semibold))
                    Text(entry.date.formatted(date: .long, time: .standard))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusPill(
                    text: entry.outcome.rawValue,
                    symbol: nil,
                    style: entry.outcome == .success ? .success : (entry.outcome == .partial ? .warning : .danger)
                )
            }

            Text(CNL10n.string(entry.displayDetail))
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { detailFacts }
                VStack(spacing: 10) { detailFacts }
            }

            InlineBanner(
                title: entry.cleanupResult == nil ? "这是一条本机结果记录" : "三个数字代表不同事情",
                detail: entry.cleanupResult == nil
                    ? "它能说明当时发生了什么，但不会重新执行操作。需要恢复文件时，请先在废纸篓或对应功能页核对当前状态。"
                    : "候选体积是你当时勾选的量；移入废纸篓体积是成功处理的量；APFS 变化是操作前后立即实测，可受其他系统活动影响。只移入废纸篓通常不会立即释放空间。",
                kind: .info
            )

            HStack {
                if let executionID = entry.executionID,
                   store.cleanupExecutionLedger.records.contains(where: { $0.id == executionID }) {
                    Button {
                        store.openCleanupExecutionLedger(recordID: executionID)
                        dismiss()
                    } label: {
                        Label("在清理账本中查看", systemImage: "list.bullet.clipboard")
                    }
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(minWidth: 560, idealWidth: 640, maxWidth: 720)
    }

    @ViewBuilder
    private var detailFacts: some View {
        detailFact("类型", categoryLabel, symbol: "tray.full")
        detailFact("项目", entry.affectedItems.formatted(), symbol: "number")
        if let result = entry.cleanupResult {
            detailFact("候选体积", CleanNestFormatting.bytes(result.candidateBytes), symbol: "shippingbox")
            detailFact("移入废纸篓", CleanNestFormatting.bytes(result.trashedBytes), symbol: "trash")
            detailFact("APFS 实测变化", result.apfsFreeBytesDelta.map { CleanNestDisplayPath.signedByteDelta($0) } ?? "—", symbol: "internaldrive")
        } else {
            detailFact("记录体积", CleanNestFormatting.bytes(entry.bytes), symbol: "internaldrive")
        }
        detailFact("记录 ID", String(entry.id.uuidString.prefix(8)), symbol: "number.square")
    }

    private func detailFact(_ label: String, _ value: String, symbol: String) -> some View {
        HStack(spacing: 9) {
            CNIconTile(symbol: symbol, tint: CNTheme.cyan, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption2).foregroundStyle(.tertiary)
                Text(value).font(.caption.weight(.semibold)).textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var categoryLabel: String {
        switch entry.effectiveCategory {
        case .cleanup: return "清理"
        case .applicationUninstall: return "App 卸载"
        case .other: return "维护与其他"
        }
    }
}

private struct ActivityRow: View {
    let entry: ActivityEntry

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: entry.outcome.symbol)
                .font(.system(size: 18))
                .foregroundStyle(Color.outcome(entry.outcome))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(CNL10n.string(entry.title))
                        .font(.subheadline.weight(.semibold))
                    StatusPill(
                        text: entry.outcome.rawValue,
                        symbol: nil,
                        style: entry.outcome == .success ? .success : (entry.outcome == .partial ? .warning : .danger)
                    )
                    if entry.isLegacyExternalEngineRecord {
                        StatusPill(text: "旧版引擎记录", symbol: "clock", style: .neutral)
                    }
                }
                Text(CNL10n.string(entry.displayDetail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                    if entry.affectedItems > 0 { Text(CNL10n.format("%d 项", entry.affectedItems)) }
                    if entry.bytes > 0 { Text(CleanNestFormatting.bytes(entry.bytes)) }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                if let result = entry.cleanupResult {
                    Text(CNL10n.format("候选 %@ · 移入废纸篓 %@ · APFS %@", CleanNestFormatting.bytes(result.candidateBytes), CleanNestFormatting.bytes(result.trashedBytes), result.apfsFreeBytesDelta.map { CleanNestDisplayPath.signedByteDelta($0) } ?? "—"))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 12)
    }
}

import SwiftUI
import CleanNestCore

/// Compact, live-trash-aware recovery and execution ledger.
/// Keeps the main cleanup workspace clear while preserving full recovery & audit controls.
struct CleanupExecutionLedgerCard: View {
    @EnvironmentObject private var store: AppStore
    let snapshot: CleanupExecutionLedgerSnapshot
    let diagnostic: String?
    var initiallyExpandedRecordID: String? = nil

    @State private var expandedRecordIDs = Set<String>()
    @State private var showsAllRecords = false
    @State private var confirmingPrune = false

    private var visibleRecords: [CleanupExecutionRecord] {
        showsAllRecords ? snapshot.records : Array(snapshot.records.prefix(5))
    }

    private var prunableRecordCount: Int {
        snapshot.records.reduce(0) { partial, record in
            partial + (record.isComplete && (store.ledgerPresence[record.id]?.restorable ?? []).isEmpty ? 1 : 0)
        }
    }

    private var totalRestorableCount: Int {
        snapshot.records.reduce(0) { $0 + (store.ledgerPresence[$1.id]?.restorable.count ?? 0) }
    }

    var body: some View {
        let _ = store.cleanupLedgerRefreshToken
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ledgerSummaryLine)
                        .font(.subheadline.weight(.medium))
                    Text("实时核对废纸篓现状；仍在废纸篓中的文件可一键放回原位置。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.refreshCleanupExecutionLedgerPresence()
                } label: {
                    Label("刷新废纸篓状态", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                if prunableRecordCount > 0 {
                    Button {
                        confirmingPrune = true
                    } label: {
                        Label(CNL10n.format("清理已清空记录（%d）", prunableRecordCount), systemImage: "trash.slash")
                    }
                    .controlSize(.small)
                }
            }

            if let diagnostic {
                InlineBanner(title: "账本需要复核", detail: diagnostic, kind: .warning)
            }

            if snapshot.records.isEmpty {
                Text("暂无清理执行记录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 10) {
                    ForEach(visibleRecords) { record in
                        CleanupExecutionRecordView(
                            record: record,
                            isExpanded: expandedRecordIDs.contains(record.id),
                            onToggleExpanded: {
                                staticUpdate {
                                    if expandedRecordIDs.contains(record.id) {
                                        expandedRecordIDs.remove(record.id)
                                    } else {
                                        expandedRecordIDs.insert(record.id)
                                    }
                                }
                            }
                        )
                    }
                }

                if snapshot.records.count > 5 {
                    Button(showsAllRecords
                        ? "只显示最近 5 次"
                        : CNL10n.format("查看全部 %d 次执行记录", snapshot.records.count)) {
                        staticUpdate {
                            showsAllRecords.toggle()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CNTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
                }
            }
        }
        .onAppear {
            seedInitialExpansion()
        }
        .onChange(of: initiallyExpandedRecordID) { _, newValue in
            guard let newValue else { return }
            expandedRecordIDs.insert(newValue)
            if !snapshot.records.prefix(5).contains(where: { $0.id == newValue }) {
                showsAllRecords = true
            }
        }
        .confirmationDialog(
            "清理已从废纸篓清空的历史账本记录？",
            isPresented: $confirmingPrune,
            titleVisibility: .visible
        ) {
            Button("移除已完成记录", role: .destructive) {
                store.pruneEmptiedCleanupExecutionRecords()
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("仅移除废纸篓中已无对应文件的历史记录；仍在废纸篓里可恢复的记录会被完整保留。")
        }
    }

    private var ledgerSummaryLine: String {
        if totalRestorableCount > 0 {
            return CNL10n.format(
                "共 %d 次清理记录 · 当前 %d 项仍在废纸篓可恢复",
                snapshot.records.count,
                totalRestorableCount
            )
        }
        return CNL10n.format(
            "共 %d 次历史记录 · 所涉废纸篓项目均已清空或已恢复",
            snapshot.records.count
        )
    }

    private func seedInitialExpansion() {
        if let requested = initiallyExpandedRecordID {
            expandedRecordIDs.insert(requested)
            return
        }
        if expandedRecordIDs.isEmpty,
           let firstActive = snapshot.records.first(where: { !$0.isComplete || !(store.ledgerPresence[$0.id]?.restorable ?? []).isEmpty }) {
            expandedRecordIDs.insert(firstActive.id)
        }
    }
}

private struct CleanupExecutionRecordView: View {
    @EnvironmentObject private var store: AppStore
    let record: CleanupExecutionRecord
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    @State private var showingReconciliationDetails = false
    @State private var showsAllItems = false

    private var restorableItems: [CleanupExecutionItem] {
        (store.ledgerPresence[record.id]?.restorable ?? [])
    }

    private var emptiedCount: Int {
        store.ledgerPresence[record.id]?.emptied ?? 0
    }

    private var restoredCount: Int {
        record.liveRestoredItemCount()
    }

    private var attentionCount: Int {
        store.ledgerPresence[record.id]?.attention ?? 0
    }

    private var isRestoringBatch: Bool {
        store.cleanupRestoringRecordID == record.id
    }

    private var visibleItems: [CleanupExecutionItem] {
        showsAllItems ? record.items : Array(record.items.prefix(12))
    }

    private var recordStatusPill: (text: String, symbol: String, style: StatusPill.Style, isMutedHistory: Bool) {
        if !record.isComplete {
            return ("中断未完成", "exclamationmark.triangle", .warning, false)
        }
        if !restorableItems.isEmpty {
            return (CNL10n.format("可恢复 %d 项", restorableItems.count), "arrow.uturn.backward.circle", .success, false)
        }
        if restoredCount > 0, restoredCount == record.items.count {
            return ("已全部恢复", "checkmark.circle", .success, false)
        }
        if attentionCount > 0, emptiedCount == 0 {
            return (CNL10n.format("%d 项未移动", attentionCount), "exclamationmark.shield", .warning, false)
        }
        return ("废纸篓已清空", "trash.slash", .neutral, true)
    }

    private var formattedTimestamp: String {
        let reference = record.completedAt ?? record.startedAt
        if Calendar.current.isDateInToday(reference) {
            return CNL10n.format("今天 %@", reference.formatted(date: .omitted, time: .shortened))
        }
        if Calendar.current.isDateInYesterday(reference) {
            return CNL10n.format("昨天 %@", reference.formatted(date: .omitted, time: .shortened))
        }
        return reference.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        let status = recordStatusPill
        let receipt = store.restoreReceipt.flatMap { $0.record == record.id ? $0 : nil }
        return VStack(alignment: .leading, spacing: 0) {
            if let receipt {
                Text(CNL10n.format("放回 %d 项 · 未放回 %d 项", receipt.restored, receipt.itemIDs.count - receipt.restored))
                    .font(.caption.monospacedDigit())
                if !receipt.saved {
                    Text(CNL10n.string("放回结果未保存，请核对原位置和废纸篓。")).foregroundStyle(CNTheme.warning)
                }
            }
            Button(action: onToggleExpanded) {
                HStack(spacing: 10) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(formattedTimestamp)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(CNL10n.format("%d 项 · %@", record.items.count, CleanNestFormatting.bytes(record.movedBytes > 0 ? record.movedBytes : record.candidateBytes)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(recordBreakdownLine)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if status.isMutedHistory {
                        HStack(spacing: 4) {
                            Image(systemName: status.symbol)
                                .font(.caption2)
                            Text(CNL10n.string(status.text))
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(CNTheme.surfaceSubtle, in: Capsule())
                        .overlay(Capsule().stroke(CNTheme.divider, lineWidth: 0.7))
                    } else {
                        StatusPill(text: status.text, symbol: status.symbol, style: status.style)
                    }
                }
                .padding(11)
                .contentShape(Rectangle())
            }
            .motionMark(.restore, value: receipt?.id) { _, id in id != nil }
            .buttonStyle(.plain)

            if isExpanded {
                Divider().padding(.horizontal, 11)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if !restorableItems.isEmpty {
                            Button {
                                Task { await store.restoreAllCleanupExecutionItems(recordID: record.id) }
                            } label: {
                                if isRestoringBatch {
                                    StaticBusyIndicator().controlSize(.small)
                                } else {
                                    Label(CNL10n.format("全部恢复（%d 项）", restorableItems.count), systemImage: "arrow.uturn.backward")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(store.isWorking || store.cleanupRestoringItemID != nil || store.cleanupRestoringRecordID != nil)

                            Button {
                                store.openTrash()
                            } label: {
                                Label("打开废纸篓", systemImage: "trash")
                            }
                            .controlSize(.small)
                        } else if record.isComplete {
                            Button("移除此记录") {
                                store.dismissCleanupExecutionRecord(recordID: record.id)
                            }
                            .controlSize(.small)
                        }
                        Spacer()
                        Button(showingReconciliationDetails ? "收起空间对账" : "空间对账详情") {
                            staticUpdate {
                                showingReconciliationDetails.toggle()
                            }
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    if showingReconciliationDetails {
                        VStack(alignment: .leading, spacing: 8) {
                            CleanupReconciliationFacts(record: record)
                            HStack(spacing: 10) {
                                Text(CNL10n.format("编号 #%@ · 最终观测在废纸篓清空后生成，包含同期系统变化。", record.shortID))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Button("复核最终空间") {
                                    store.reconcileCleanupExecution(recordID: record.id)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(!record.isComplete)
                            }
                        }
                        .padding(10)
                        .background(CNTheme.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                    }

                    VStack(spacing: 6) {
                        ForEach(visibleItems) { item in
                            CleanupExecutionItemRow(recordID: record.id, item: item)
                        }
                    }

                    if record.items.count > 12 {
                        Button(showsAllItems
                            ? "收起项目列表"
                            : CNL10n.format("展开其余 %d 项", record.items.count - 12)) {
                            staticUpdate {
                                showsAllItems.toggle()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CNTheme.accent)
                    }
                }
                .padding(11)
            }
        }
        .background(CNTheme.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(
                    !restorableItems.isEmpty ? CNTheme.success.opacity(0.24) : CNTheme.divider.opacity(0.5),
                    lineWidth: 0.7
                )
        )
    }

    private var recordBreakdownLine: String {
        var parts: [String] = []
        if !restorableItems.isEmpty {
            parts.append(CNL10n.format("废纸篓可恢复 %d", restorableItems.count))
        }
        if emptiedCount > 0 {
            parts.append(CNL10n.format("已清空 %d", emptiedCount))
        }
        if restoredCount > 0 {
            parts.append(CNL10n.format("已恢复 %d", restoredCount))
        }
        if attentionCount > 0 {
            parts.append(CNL10n.format("未移动 %d", attentionCount))
        }
        if let finalDelta = record.finalAPFSFreeBytesDelta {
            let prefix = finalDelta > 0 ? "+" : ""
            parts.append(CNL10n.format("清空后观测 %@%@", prefix, CleanNestFormatting.bytes(finalDelta)))
        }
        return parts.isEmpty ? CNL10n.format("编号 #%@", record.shortID) : parts.joined(separator: " · ")
    }
}

private struct CleanupReconciliationFacts: View {
    let record: CleanupExecutionRecord

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { facts }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                facts
            }
        }
    }

    @ViewBuilder
    private var facts: some View {
        fact("候选体积", CleanNestFormatting.bytes(record.candidateBytes))
        fact("已移入废纸篓", CleanNestFormatting.bytes(record.movedBytes))
        fact("操作时 APFS 变化", byteDelta(record.immediateAPFSFreeBytesDelta))
        fact("清空后 APFS 观测", byteDelta(record.finalAPFSFreeBytesDelta))
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(title)).font(.caption2).foregroundStyle(.tertiary)
            Text(value).font(.caption.weight(.semibold)).monospacedMetric()
        }
    }

    private func byteDelta(_ value: Int64?) -> String {
        guard let value else { return CNL10n.string("待清空复核") }
        if value == 0 { return "0 KB" }
        return (value > 0 ? "+" : "−") + CleanNestFormatting.bytes(abs(value))
    }
}

private struct CleanupExecutionItemRow: View {
    @EnvironmentObject private var store: AppStore
    let recordID: String
    let item: CleanupExecutionItem

    private var presence: CleanupExecutionTrashPresence {
        store.ledgerPresence[recordID]?.items[item.id] ?? .notMoved
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: statusSymbol)
                    .font(.caption)
                    .foregroundStyle(statusColor)
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(CleanNestFormatting.bytes(item.candidateAllocatedBytes))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                Text(statusTitle)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(statusColor)
                if presence == .inTrash {
                    if let trashURL = item.trashURL {
                        Button {
                            store.revealInFinder(trashURL)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .help("在废纸篓中显示")
                        .accessibilityLabel(CNL10n.format("在废纸篓中显示 %@", item.name))
                    }
                    restoreButton
                }
            }
            Text(displayPath(item.sourceURL))
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if let error = item.errorDescription, presence != .emptiedFromTrash {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(CNTheme.surface.opacity(0.68), in: RoundedRectangle(cornerRadius: 8))
    }

    private var restoreButton: some View {
        Button {
            Task { await store.restoreCleanupExecutionItem(recordID: recordID, itemID: item.id) }
        } label: {
            if store.cleanupRestoringItemID == item.id {
                StaticBusyIndicator().controlSize(.small)
            } else {
                Label("恢复原位置", systemImage: "arrow.uturn.backward")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(store.isWorking || store.cleanupRestoringItemID != nil || store.cleanupRestoringRecordID != nil)
    }

    private var statusTitle: String {
        switch presence {
        case .inTrash:
            return item.status == .restoreFailed ? CNL10n.string("上次恢复未成功 · 仍在废纸篓") : CNL10n.string("可恢复")
        case .emptiedFromTrash:
            return CNL10n.string("已从废纸篓清空")
        case .restored:
            return CNL10n.string("已恢复原位置")
        case .notMoved:
            switch item.status {
            case .pending: return CNL10n.string("中断待核对")
            case .failed: return CNL10n.string("未移动")
            case .indeterminate: return CNL10n.string("结果不确定")
            default: return CNL10n.string("未移动")
            }
        }
    }

    private var statusSymbol: String {
        switch presence {
        case .inTrash: return "arrow.uturn.backward.circle.fill"
        case .emptiedFromTrash: return "checkmark.circle"
        case .restored: return "checkmark.seal.fill"
        case .notMoved: return "exclamationmark.triangle.fill"
        }
    }

    private var statusColor: Color {
        switch presence {
        case .inTrash: return item.status == .restoreFailed ? .orange : CNTheme.success
        case .emptiedFromTrash: return .secondary
        case .restored: return CNTheme.mint
        case .notMoved: return .orange
        }
    }

    private func displayPath(_ url: URL) -> String {
        CleanNestDisplayPath.abbreviatingCurrentHome(url.path)
    }
}

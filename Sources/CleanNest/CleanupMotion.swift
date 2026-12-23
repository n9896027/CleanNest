import SwiftUI
import CleanNestCore

struct CleanupStage: Equatable {
    let request: String
    let finished, total, examined: Int
    var fraction: Double? { total > 0 ? min(1, max(0, Double(finished) / Double(total))) : nil }
}

struct RestoreReceipt: Equatable {
    let id = UUID()
    let record: String
    let itemIDs: [String]
    let restored: Int
    let saved: Bool
}

struct CleanupProgressStrip: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        if let stage = store.cleanupStage {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    if let message = store.phase.message, store.cleanupScanIsActive {
                        Text(CNL10n.string(message))
                    }
                    Spacer()
                    if stage.total > 0 {
                        Text(CNL10n.format("已完成 %d / %d 阶段", stage.finished, stage.total))
                    }
                    Text(CNL10n.format("已检查 %d 个文件", stage.examined))
                }
                .font(.caption.monospacedDigit())

                if let fraction = stage.fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .tint(CNTheme.accent)
                }
            }
        }
    }
}

struct CleanupResultLine: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let receipt = store.lastExecutionBatchReceipt
        if let receipt, let record = store.cleanupExecutionLedger.records.first(where: { $0.id == receipt.operationID }) {
            VStack(alignment: .leading, spacing: 4) {
                Text(CNL10n.format("已移动 %d · 跳过 %d · 失败 %d · 待核实 %d · APFS %@",
                    receipt.succeededCount, receipt.skippedCount + store.cleanupSkippedCount,
                    receipt.failedCount, receipt.indeterminateCount,
                    record.immediateAPFSFreeBytesDelta.map { CleanNestDisplayPath.signedByteDelta($0) } ?? "—"))
                    .font(.caption.monospacedDigit())
                if !receipt.ledgerPersisted {
                    Text(CNL10n.string("账本未保存，请直接核对废纸篓。")).foregroundStyle(CNTheme.warning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

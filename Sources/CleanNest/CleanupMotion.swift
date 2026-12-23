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
        let stage = store.cleanupStage
        VStack(alignment: .leading, spacing: 5) {
            if let stage {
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
            }
            MotionCanvas(unit: .scan, value: stage, animate: { a, b, _, _ in
                guard let b, b.fraction != nil else { return false }
                return a?.request == b.request && (a?.finished ?? 0) < b.finished
            }) { ctx, size, old, new, p in
                guard let new, new.fraction != nil else { return }
                let count = new.total
                let w = max(0, (size.width - 4*Double(count-1)) / Double(count))
                let previous = Double(old?.finished ?? 0)
                let amount = previous + (Double(new.finished) - previous) * MotionCircuitBreaker.damped(p)
                for i in 0..<count {
                    var rect = CGRect(x: CGFloat(i)*(w+4), y: 0, width: w, height: 4)
                    ctx.setFillColor(NSColor.secondaryLabelColor.withAlphaComponent(0.15).cgColor)
                    ctx.fill(rect)
                    rect.size.width *= min(1, max(0, amount - Double(i)))
                    ctx.setFillColor(NSColor.systemTeal.cgColor)
                    ctx.fill(rect)
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
        }
    }
}

struct CleanupResultLine: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        let receipt = store.lastExecutionBatchReceipt
        VStack(alignment: .leading, spacing: 4) {
            if let receipt, let record = store.cleanupExecutionLedger.records.first(where: { $0.id == receipt.operationID }) {
                Text(CNL10n.format("已移动 %d · 跳过 %d · 失败 %d · 待核实 %d · APFS %@",
                    receipt.succeededCount, receipt.skippedCount + store.cleanupSkippedCount,
                    receipt.failedCount, receipt.indeterminateCount,
                    record.immediateAPFSFreeBytesDelta.map { CleanNestDisplayPath.signedByteDelta($0) } ?? "—"))
                    .font(.caption.monospacedDigit())
                if !receipt.ledgerPersisted {
                    Text(CNL10n.string("账本未保存，请直接核对废纸篓。")).foregroundStyle(CNTheme.warning)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 2, alignment: .trailing)
        .motionMark(.execute, value: receipt?.operationID) { _, new in new != nil }
    }
}

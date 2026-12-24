import SwiftUI
import CleanNestCore

struct StorageReviewCards: View {
    let report: StorageSlimmingReport?
    let includeAdvice: Bool
    var includeInventory = true
    @EnvironmentObject private var store: AppStore
    @State private var expanded = false
    @State private var copied: SpaceSavingPrescription.Tool?
    @State private var copyFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let report {
                if includeInventory {
                    SurfaceCard(title: CNL10n.string("工作树构建缓存"), symbol: "square.stack.3d.up", tint: CNTheme.mint) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(CNL10n.string("跳过有锁、文件打开或六小时内写入的工作树。无法确认空闲时也会跳过。"))
                                .font(.callout).fixedSize(horizontal: false, vertical: true)
                            if report.artifacts.isEmpty {
                                Text(CNL10n.string("未发现可复核的空闲构建目录")).font(.callout)
                            }
                            ForEach(report.artifacts.prefix(expanded ? report.artifacts.count : 5), id: \.directory) { item in
                                let path = item.directory.path
                                let name = item.worktree.lastPathComponent + "/" + path.dropFirst(item.worktree.path.count + 1)
                                row(name, item.allocatedBytes, badge: tier(item.tier), safe: item.tier == .safeRebuildable)
                            }
                            if report.artifacts.count > 5 || report.revisions.count > 3 {
                                Button {
                                    expanded.toggle()
                                } label: {
                                    Label(
                                        expanded ? CNL10n.string("收起") : CNL10n.string("显示全部目录"),
                                        systemImage: expanded ? "chevron.up" : "chevron.down"
                                    )
                                }
                                .cnSecondaryGlassButton(size: .mini)
                            }
                            Divider()
                            Text(CNL10n.string("工具链版本 · 每类保留最新版")).font(.headline)
                            if report.revisions.isEmpty { Text(CNL10n.string("未发现版本缓存")).font(.callout) }
                            ForEach(report.revisions.prefix(expanded ? report.revisions.count : 3), id: \.directory) { revision in
                                row(revision.directory.lastPathComponent, revision.allocatedBytes,
                                    badge: disposition(revision.disposition), safe: revision.disposition == .recommended)
                            }
                        }
                    }
                }
                if includeAdvice && !report.prescriptions.isEmpty {
                    SurfaceCard(title: CNL10n.string("减少重复写入"), symbol: "doc.on.doc", tint: CNTheme.mint) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(report.prescriptions, id: \.tool) { card in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Text(card.tool == .cargo ? "Cargo" : card.tool.rawValue)
                                            .font(.headline)
                                        Spacer(minLength: 4)
                                        Button {
                                            let board = NSPasteboard.general
                                            board.clearContents()
                                            let success = board.setString(card.snippet, forType: .string)
                                            copied = success ? card.tool : nil
                                            copyFailed = !success
                                        } label: {
                                            Label(copied == card.tool ? CNL10n.string("已复制") : CNL10n.string("复制配置"),
                                                  systemImage: copied == card.tool ? "checkmark" : "doc.on.doc")
                                        }
                                        .cnGhostPillButton(size: .mini)
                                        .fixedSize()
                                        .accessibilityLabel(CNL10n.format("复制 %@ 配置", card.tool.rawValue))
                                    }
                                    Text(card.configuration)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .fixedSize(horizontal: false, vertical: true)
                                    HStack(spacing: 8) {
                                        Spacer(minLength: 0)
                                        Text(CNL10n.format("预计最多减少 %@", CleanNestFormatting.bytes(card.potentialAvoidedBytes)))
                                            .monospacedDigit().font(.callout).fixedSize()
                                    }
                                    Text(card.guidance).font(.callout).fixedSize(horizontal: false, vertical: true)
                                    Text(card.snippet)
                                        .font(.system(size: 12, design: .monospaced))
                                        .textSelection(.enabled)
                                        .lineLimit(card.snippet.contains("\n") ? 3 : 1)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .minimumScaleFactor(0.72)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .cnOpticalInnerBlock(padding: 10)
                                }
                            }
                            if copyFailed { Text(CNL10n.string("复制失败，请手动选择配置片段。")) }
                        }
                    }
                }
            } else {
                Button(CNL10n.string("扫描存储分层")) {
                    Task { await store.runSpaceSavingAdvisorScan() }
                }
                .cnSecondaryGlassButton(size: .regular)
                .disabled(store.spaceAdvisorIsRunning || store.isWorking)
            }
        }
    }

    private func row(_ name: String, _ bytes: Int64, badge: String, safe: Bool) -> some View {
        let tint = safe ? CNTheme.success : CNTheme.warning
        return HStack(spacing: 10) {
            Text(name).lineLimit(1).truncationMode(.middle).help(name)
            Spacer(minLength: 4)
            Text(CleanNestFormatting.bytes(bytes)).monospacedDigit().fixedSize()
            HStack(spacing: 5) {
                Circle()
                    .fill(tint)
                    .frame(width: 5.5, height: 5.5)
                Text(badge)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(tint.opacity(0.11), in: Capsule())
            .fixedSize()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private func tier(_ value: SpaceSavingTier) -> String {
        switch value {
        case .safeRebuildable: return CNL10n.string("安全可回收")
        case .reviewableAssets: return CNL10n.string("手动复核")
        case .accountingDisclosure: return CNL10n.string("仅统计")
        }
    }

    private func disposition(_ value: ToolchainRevision.Disposition) -> String {
        switch value {
        case .keepLatest: return CNL10n.string("保留最新版")
        case .recommended: return tier(.safeRebuildable)
        case .active: return CNL10n.string("使用中保护")
        case .recent: return CNL10n.string("近期写入")
        case .unknown: return CNL10n.string("活动状态未知")
        }
    }
}

struct ModelReliefView: View {
    let ledger: LocalModelStorageLedgerSnapshot
    @State private var showEvidence = false

    private struct StorageRow: Identifiable {
        let id: String
        let title: String
        let bytes: Int64
        let detail: String
        let shield: Bool
    }

    private func rows() -> [StorageRow] {
        var result: [StorageRow] = ledger.entries.prefix(4).map { entry in
            StorageRow(
                id: "entry:\(entry.id)",
                title: entry.displayName,
                bytes: entry.exclusiveBytes + entry.sharedBytes,
                detail: entry.shield == .inUse ? CNL10n.string("使用中保护") : CNL10n.string("独占空间"),
                shield: entry.shield == .inUse
            )
        }
        if let review = ledger.cacheReview {
            for (index, item) in review.orphanedHubBlobs.enumerated() where result.count < 4 {
                result.append(StorageRow(
                    id: "blob:\(index)",
                    title: CNL10n.string("孤立模型分片"),
                    bytes: item.allocatedBytes,
                    detail: CNL10n.string("待复核 · 已纳入去重账本"),
                    shield: false
                ))
            }
            for (index, item) in review.retiredKVDirectories.enumerated() where result.count < 4 {
                result.append(StorageRow(
                    id: "kv:\(index)",
                    title: CNL10n.string("旧版 KV 缓存"),
                    bytes: item.allocatedBytes,
                    detail: CNL10n.string("待复核 · 已纳入去重账本"),
                    shield: false
                ))
            }
        }
        return Array(result.prefix(4))
    }

    var body: some View {
        if ledger.totalPhysicalBytes > 0 {
            let review = ledger.cacheReview
            let occupied = CleanNestFormatting.bytes(ledger.totalPhysicalBytes)
            let items = rows()
            let maxBytes = max(items.map(\.bytes).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: 12) {
                if !items.isEmpty {
                    SurfaceCard(
                        title: CNL10n.format("模型去重占用 %@", occupied),
                        symbol: "cube.transparent",
                        tint: CNTheme.cyan
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(items) { item in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        if item.shield {
                                            Image(systemName: "shield.fill")
                                                .font(.system(size: 11))
                                                .foregroundStyle(CNTheme.warning)
                                                .accessibilityHidden(true)
                                        }
                                        Text(item.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer(minLength: 8)
                                        Text(item.detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Text(CleanNestFormatting.bytes(item.bytes))
                                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                            .monospacedDigit()
                                            .fixedSize()
                                    }
                                    GeometryReader { proxy in
                                        let ratio = max(0.02, min(1, Double(item.bytes) / Double(maxBytes)))
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(CNTheme.surfaceSubtle)
                                            Capsule()
                                                .fill(item.shield ? CNTheme.warning.opacity(0.72) : CNTheme.cyan.opacity(0.75))
                                                .frame(width: proxy.size.width * ratio)
                                        }
                                    }
                                    .frame(height: 5)
                                    .accessibilityHidden(true)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
                if let review {
                    let blobs = review.orphanedHubBlobs
                    let retired = review.retiredKVDirectories
                    let families = review.duplicateFamilies
                    DisclosureGroup(isExpanded: $showEvidence) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(CNL10n.string("仅供复核。同族名称不代表文件内容相同。"))
                                .font(.callout)
                            ForEach(families, id: \.key) { family in
                                Text(family.key).font(.headline)
                                ForEach(family.locations, id: \.self) { Text($0).textSelection(.enabled) }
                            }
                            ForEach(blobs + retired, id: \.displayLocation) { item in
                                HStack {
                                    Text(item.displayLocation).textSelection(.enabled)
                                    Spacer()
                                    Text(CleanNestFormatting.bytes(item.allocatedBytes)).monospacedDigit().fixedSize()
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                    } label: {
                        Text(CNL10n.format("待复核 · 孤立分片 %d · 旧 KV 缓存 %d · 重复模型族 %d",
                                           blobs.count, retired.count, families.count))
                            .font(.headline).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

struct DiskReliefView: View {
    let entries: [DiskEntry]

    var body: some View {
        let top = Array(entries.prefix(4))
        let maxBytes = max(top.map(\.bytes).max() ?? 1, 1)
        SurfaceCard(title: CNL10n.string("目录占用分布"), symbol: "internaldrive", tint: CNTheme.mint) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(top) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(entry.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(CleanNestFormatting.bytes(entry.bytes))
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .fixedSize()
                        }
                        GeometryReader { proxy in
                            let ratio = max(0.02, min(1, Double(entry.bytes) / Double(maxBytes)))
                            ZStack(alignment: .leading) {
                                Capsule().fill(CNTheme.surfaceSubtle)
                                Capsule()
                                    .fill(CNTheme.mint.opacity(0.75))
                                    .frame(width: proxy.size.width * ratio)
                            }
                        }
                        .frame(height: 5)
                        .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

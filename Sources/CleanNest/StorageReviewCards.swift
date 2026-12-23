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
                                Button(expanded ? CNL10n.string("收起") : CNL10n.string("显示全部目录")) { expanded.toggle() }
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
                                        .buttonStyle(.borderless)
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
                                        .padding(10).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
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
                .disabled(store.spaceAdvisorIsRunning || store.isWorking)
            }
        }
    }

    private func row(_ name: String, _ bytes: Int64, badge: String, safe: Bool) -> some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle).help(name)
            Spacer(minLength: 4)
            Text(CleanNestFormatting.bytes(bytes)).monospacedDigit().fixedSize()
            Label(badge, systemImage: safe ? "arrow.triangle.2.circlepath" : "shield")
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color(cgColor: InstrumentOptics.color(safe ? 0x358C72 : 0xC68A3F, 0.18)), in: Capsule())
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

    private func labels() -> [InstrumentLabel] {
        var strata: [(title: String, bytes: Int64, detail: String, shield: Bool, finish: InstrumentScene.Finish)] = ledger.entries.prefix(4).map { entry in
            (entry.displayName, entry.exclusiveBytes + entry.sharedBytes,
             entry.shield == .inUse ? CNL10n.string("使用中保护") : CNL10n.string("独占空间"),
             entry.shield == .inUse, entry.shield == .inUse ? .bronze : .titanium)
        }
        if let review = ledger.cacheReview {
            for item in review.orphanedHubBlobs where strata.count < 4 {
                strata.append((CNL10n.string("孤立模型分片"), item.allocatedBytes,
                               CNL10n.string("待复核 · 已纳入去重账本"), false, .bronze))
            }
            for item in review.retiredKVDirectories where strata.count < 4 {
                strata.append((CNL10n.string("旧版 KV 缓存"), item.allocatedBytes,
                               CNL10n.string("待复核 · 已纳入去重账本"), false, .bronze))
            }
        }
        return strata.prefix(4).map { item in
            InstrumentLabel(title: item.title, value: CleanNestFormatting.bytes(item.bytes),
                            detail: item.detail,
                            reading: .init(amount: Double(item.bytes), finish: item.finish,
                                           protectedFraction: item.shield ? 1 : 0),
                            shield: item.shield)
        }
    }

    var body: some View {
        if ledger.totalPhysicalBytes > 0 {
            let review = ledger.cacheReview
            let occupied = CleanNestFormatting.bytes(ledger.totalPhysicalBytes)
            let modelLabels = labels()
            VStack(alignment: .leading, spacing: 12) {
                if !modelLabels.isEmpty {
                    InstrumentPanel(title: CNL10n.format("模型去重占用 %@", occupied), style: .relief, rows: modelLabels)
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
        InstrumentPanel(title: CNL10n.string("目录占用分布"), style: .relief, rows: entries.map { entry in
            .init(title: entry.name, value: CleanNestFormatting.bytes(entry.bytes), detail: "",
                  reading: .init(amount: Double(entry.bytes), finish: .titanium))
        })
    }
}

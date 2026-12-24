import AppKit
import SwiftUI
import CleanNestCore

/// Keep progress out of the large AppStore publisher. Only this sheet observes
/// it, and only compact aggregate results survive closing the sheet.
@MainActor final class SystemDataPresentationState: ObservableObject {
    @Published private(set) var report: SystemDataReport?
    @Published private(set) var previousReport: SystemDataReport?
    @Published private(set) var progress: ScannerServiceProgress?
    @Published private(set) var isScanning = false
    @Published private(set) var message: String?
    private let client = ScannerServiceClient()
    private var task: Task<Void, Never>?
    private static let storage = DispatchQueue(label: "CleanNest.systemData", qos: .utility)
    private var generation: UInt64 = 0

    func scan(protectedAccess: Bool, demoMode: Bool) {
        guard task == nil else { return }
        generation &+= 1
        let scanGeneration = generation
        if demoMode {
            previousReport = report
            report = Self.demoReport()
            message = "演示数据，不读取本机目录。"
            return
        }
        isScanning = true
        message = nil
        progress = nil
        let request = SystemDataScannerRequest(
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser,
            protectedAccessConfirmed: protectedAccess
        )
        task = Task { [weak self] in
            guard let self else { return }
            defer { self.isScanning = false; self.progress = nil; self.task = nil }
            do {
                let response = try await self.client.scanSystemData(request) { [weak self] value in
                    await self?.receive(value, requestID: request.requestID)
                }
                try Task.checkCancellation()
                guard scanGeneration == self.generation, response.requestID == request.requestID else { throw ScannerServiceClientError.invalidResponse }
                self.previousReport = self.report
                self.report = response.report
                Self.storage.async { [report = response.report] in
                    try? SystemDataReportPersistence.save(report, to: CleanNestDataPaths.systemDataSnapshot())
                }
            } catch is CancellationError {
                self.message = "已取消；上一次完成的清单仍保留，没有处理任何文件。"
            } catch {
                self.message = CNL10n.format("本次扫描未完成；旧结果已保留。%@", String(describing: error.localizedDescription))
            }
        }
    }

    private func receive(_ value: ScannerServiceProgress, requestID: String) {
        guard value.requestID == requestID, value.operation == .systemData else { return }
        progress = value
    }

    func loadPersistedIfNeeded(demoMode: Bool) async {
        guard !demoMode, report == nil, task == nil else { return }
        generation &+= 1
        let loadGeneration = generation
        let saved = await Self.storage.readOrdered {
            try? SystemDataReportPersistence.load(from: CleanNestDataPaths.systemDataSnapshot(),
                homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
        }
        guard !Task.isCancelled, loadGeneration == generation, report == nil else { return }
        report = saved
    }

    func cancel() { generation &+= 1; task?.cancel() }

    private static func demoReport() -> SystemDataReport {
        let examples: [(String, Int64)] = [("docker", 31_600_000_000), ("huggingface", 28_000_000_000),
            ("simulators", 16_200_000_000), ("xcode-build", 8_100_000_000), ("npm", 5_330_000_000),
            ("ios-backups", 4_200_000_000)]
        let home = AppStore.demoHome
        let items = examples.compactMap { id, bytes -> SystemDataItem? in
            guard let location = SystemDataCatalog.locations.first(where: { $0.id == id }) else { return nil }
            return SystemDataItem(location: location, url: location.url(in: home), status: .measured,
                                  allocatedBytes: bytes, latestModificationDate: Date().addingTimeInterval(-86_400 * 20))
        } + SystemDataCatalog.locations.filter { $0.id == "app-caches" }.map {
            SystemDataItem(location: $0, url: $0.url(in: home), status: .protectedLocation)
        }
        return SystemDataReport(items: items, volume: DiskVolumeSnapshot(
            selectedRoot: home, volumeRoot: URL(fileURLWithPath: "/"), volumeName: "Macintosh HD",
            totalBytes: 1_000_000_000_000, availableBytes: 126_000_000_000,
            availableForImportantUsageBytes: 138_000_000_000, selectedRootIsVolumeRoot: false))
    }
}

struct SystemDataView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var state: SystemDataPresentationState
    var embeddedInDiskBrowser: Bool = false
    var onAnalyzeDirectory: ((URL) -> Void)? = nil
    @State private var query = ""
    @State private var filter = SystemDataFilter.all
    @State private var selectedID: String?

    private var items: [SystemDataItem] {
        state.report?.visibleItems(query: query, filter: filter, previous: state.previousReport) ?? []
    }

    private var selectedItem: SystemDataItem? {
        if let selectedID, let matched = items.first(where: { $0.id == selectedID }) {
            return matched
        }
        return items.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !embeddedInDiskBrowser {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("系统数据").font(.title2.bold())
                        Text("找到大项，看懂用途，再决定怎么处理。").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("关闭") { state.cancel(); dismiss() }
                        .cnGlassButton()
                        .keyboardShortcut(.cancelAction)
                }
            }

            if let report = state.report {
                summary(report)
            } else {
                Text(CNL10n.format("检查本机 %d 个常见位置：开发缓存、模拟器、设备备份、模型和虚拟机。只读元数据，不扫描你的整块硬盘。", SystemDataCatalog.locations.count))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("搜索软件、用途或路径", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .accessibilityLabel("搜索系统数据")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .cnLiquidGlassCapsule()

                Picker("筛选", selection: $filter) {
                    Text("全部").tag(SystemDataFilter.all)
                    Text("可重建").tag(SystemDataFilter.rebuildable)
                    Text("需保留 / 工具管理").tag(SystemDataFilter.managed)
                    Text("扫描缺口").tag(SystemDataFilter.gaps)
                }
                .frame(width: 185)
                CNCeramicActionButton(
                    title: state.report == nil ? "开始扫描" : "重新扫描",
                    symbol: "arrow.clockwise",
                    disabled: state.isScanning || store.isWorking
                ) {
                    selectedID = nil
                    state.scan(protectedAccess: store.fullDiskAccessProbePassed, demoMode: store.demoMode)
                }
                .keyboardShortcut("r", modifiers: .command)
            }

            if state.isScanning {
                HStack {
                    StaticBusyIndicator().controlSize(.small)
                    Text(CNL10n.format("%d / %d · %@", state.progress?.completed ?? 0, state.progress?.total ?? SystemDataCatalog.locations.count, CNL10n.string(state.progress?.currentName ?? "正在连接扫描服务")))
                        .font(.callout).lineLimit(2)
                    Spacer()
                    Button("取消扫描") { state.cancel() }
                    .cnDestructiveGlassButton(size: .small)
                }
                if state.report != nil { Text("下方仍是上次完成的结果，本次扫描尚未替换它。").font(.caption).foregroundStyle(.secondary) }
            }
            if let message = state.message {
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    systemDataItemsList
                        .frame(minWidth: 380, maxWidth: .infinity)
                    if let inspected = selectedItem {
                        systemDataInspector(inspected)
                            .frame(width: 310)
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    systemDataItemsList
                    if let inspected = selectedItem {
                        systemDataInspector(inspected)
                    }
                }
            }

            CNDetailSection(title: "统计范围与口径", summary: "占用不是可释放空间；模型与备份不能直接删。") {
                Text("只统计清单内已读到的文件分配块；硬链接 / APFS 克隆可能共享空间，合计不等于可释放空间或 macOS“系统数据”。不含系统快照、系统级运行时、交换文件和自定义目录。每处最多遍历 10 万项；不跨卷、不跟随符号链接。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(embeddedInDiskBrowser ? 0 : 24)
        .background(embeddedInDiskBrowser ? Color.clear : CNTheme.stage)
        .frame(
            minWidth: embeddedInDiskBrowser ? nil : 700,
            idealWidth: embeddedInDiskBrowser ? nil : 880,
            maxWidth: embeddedInDiskBrowser ? .infinity : 1100,
            minHeight: embeddedInDiskBrowser ? nil : 560,
            idealHeight: embeddedInDiskBrowser ? nil : 740
        )
        .onDisappear { state.cancel() }
        .onAppear {
            consumeRequestedSystemDataQueryIfNeeded()
        }
        .onChange(of: store.requestedSystemDataQuery) { _, requested in
            if requested != nil {
                consumeRequestedSystemDataQueryIfNeeded()
            }
        }
        .task {
            if store.demoMode && state.report == nil {
                state.scan(protectedAccess: false, demoMode: true)
            } else {
                await state.loadPersistedIfNeeded(demoMode: store.demoMode)
            }
            consumeRequestedSystemDataQueryIfNeeded()
        }
    }

    private func consumeRequestedSystemDataQueryIfNeeded() {
        guard let requested = store.requestedSystemDataQuery, !requested.isEmpty else { return }
        query = requested
        filter = .all
        if let matched = state.report?.visibleItems(query: requested, filter: .all, previous: state.previousReport).first {
            selectedID = matched.id
        }
        DispatchQueue.main.async {
            if store.requestedSystemDataQuery == requested {
                store.requestedSystemDataQuery = nil
            }
        }
    }

    private func previous(_ item: SystemDataItem) -> SystemDataItem? {
        state.previousReport?.items.first { $0.id == item.id }
    }

    @ViewBuilder private func summary(_ report: SystemDataReport) -> some View {
        let recon = report.reconciliationSummary()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("已解释的占用").font(.caption).foregroundStyle(.secondary)
                    Text(CleanNestFormatting.bytes(report.measuredBytes)).font(.title.bold()).monospacedDigit()
                    Text(CNL10n.format("%d 个位置 · %d 处未完整扫描", recon.measuredLocationCount, recon.incompleteLocationCount))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let share = recon.explainedShareOfVolumeUsed {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("已对账占整盘已用比例").font(.caption).foregroundStyle(.secondary)
                        Text(CNL10n.format("%.1f%%", share * 100.0)).font(.title2.bold()).monospacedDigit()
                        Text(CNL10n.format("合计解释 %@（含系统可回收估算）", CleanNestFormatting.bytes(recon.totalExplainedHiddenBytes)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let volume = report.volume {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("磁盘实际可用").font(.caption).foregroundStyle(.secondary)
                        Text(CleanNestFormatting.bytes(volume.availableBytes)).font(.title2.bold()).monospacedDigit()
                        if let estimate = volume.reclaimableCapacityBytes {
                            Text(CNL10n.format("系统另估可回收 %@，不保证立即释放", CleanNestFormatting.bytes(estimate)))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if recon.protectedGapCount > 0 {
                Text(CNL10n.format("当前尚有 %d 处隐私受保护位置（如应用缓存、邮件下载、信息附件、iCloud 云盘或手机备份）未纳入统计；开启完全磁盘访问权限后可补齐对账。", recon.protectedGapCount))
                    .font(.caption)
                    .foregroundStyle(CNTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .cnOpticalInnerBlock(cornerRadius: CNSurfaceTokens.innerBlockRadius, tint: CNTheme.accent)
        .monospacedDigit()
        Text(CNL10n.format("采样 %@ · 变化只比较本次打开 App 后的两次完整测量", report.capturedAt.formatted(date: .abbreviated, time: .shortened)))
            .font(.caption).foregroundStyle(.secondary)
    }

    private var systemDataItemsList: some View {
        SurfaceCard(prominence: .quiet) {
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    inventoryRow(item)
                    if idx < items.count - 1 {
                        Divider()
                    }
                }
                if items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "internaldrive").font(.largeTitle).foregroundStyle(.secondary)
                        Text(state.report == nil ? "点“开始扫描”生成占用清单" : "没有符合条件的项目")
                        if state.report != nil { Text("可以清空搜索或切回“全部”；默认路径未找到不代表该软件没有安装。").font(.caption).foregroundStyle(.secondary) }
                    }.frame(maxWidth: .infinity).padding(40)
                }
            }
        }
    }

    private func systemDataInspector(_ item: SystemDataItem) -> some View {
        SurfaceCard(
            title: item.location.name,
            symbol: "sidebar.right",
            prominence: .prominent,
            tint: item.status == .protectedLocation ? CNTheme.warning : CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(item.allocatedBytes.map(CleanNestFormatting.bytes) ?? CNL10n.string("未测量"))
                        .font(.system(size: 20, weight: .semibold, design: .monospaced))
                    Spacer()
                    StatusPill(
                        text: item.status.label,
                        symbol: item.status == .protectedLocation ? "lock.shield" : "checkmark.circle",
                        style: item.status == .protectedLocation ? .warning : .neutral
                    )
                }
                if item.status == .protectedLocation {
                    Text("此位置受隐私权限保护，尚未确认是否存在；开启完全磁盘访问后可补齐对账。")
                        .font(.caption)
                        .foregroundStyle(CNTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(item.location.purpose)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Label(item.location.impact, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(CleanNestDisplayPath.abbreviatingCurrentHome(item.url.path))
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if let evidence = item.traversal {
                    Text(CNL10n.format("已读 %d 个文件 · 不可读 %d · 链接跳过 %d%@", evidence.regularFileCount, evidence.unreadableEntryCount, evidence.symbolicLinkCount, evidence.reachedEntryLimit ? CNL10n.string(" · 已达条目上限，大小仅为下限") : ""))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let date = item.latestModificationDate {
                    Text(CNL10n.format("最近文件写入：%@（不是最后使用时间）", date.formatted(date: .abbreviated, time: .shortened)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Divider()
                rowActions(item)
            }
        }
    }

    private func inventoryRow(_ item: SystemDataItem) -> some View {
        let isSelected = selectedItem?.id == item.id
        return Button {
            selectedID = item.id
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.location.name)
                        .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                    Text(item.location.owner + " · " + item.location.disposition.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(item.allocatedBytes.map(CleanNestFormatting.bytes) ?? "未测量")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .fixedSize()
                    if let delta = item.change(from: previous(item)), delta != 0 {
                        Text(CNL10n.format("较上次 %@%@", delta > 0 ? "+" : "−", CleanNestFormatting.bytes(abs(delta))))
                            .font(.caption2).foregroundStyle(delta > 0 ? CNTheme.warning : CNTheme.success)
                    } else {
                        Text(item.status.label).font(.caption2)
                            .foregroundStyle(item.status == .measured ? .secondary : CNTheme.warning)
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
            .background(
                isSelected ? CNTheme.accent.opacity(0.09) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CNL10n.format("%@，%@，查看用途和处理影响", CNL10n.string(item.location.name), CNL10n.string(item.status.label)))
        .accessibilityValue(item.allocatedBytes.map(CleanNestFormatting.bytes) ?? "未测量")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private func rowActions(_ item: SystemDataItem) -> some View {
        HStack(spacing: 8) {
            if item.status == .protectedLocation {
                Button("查看访问权限") {
                    state.cancel()
                    if !embeddedInDiskBrowser { dismiss() }
                    store.openSettings(.scanAndPrivacy)
                }
                .cnSecondaryGlassButton(size: .small)
            } else if item.status == .measured || item.status == .partial {
                Button("在 Finder 查看") {
                    if !store.demoMode { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(store.demoMode)
                Button("查看里面的大项") {
                    state.cancel()
                    if let onAnalyzeDirectory {
                        onAnalyzeDirectory(item.url)
                    } else {
                        if !embeddedInDiskBrowser { dismiss() }
                        Task { await store.analyze(item.url) }
                    }
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(state.isScanning || store.demoMode)
            }
            if item.location.disposition == .rebuildable {
                Button("去清理空间复核") {
                    state.cancel()
                    if !embeddedInDiskBrowser { dismiss() }
                    store.selection = .cleanup
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(state.isScanning)
            } else if item.id == "aerial-wallpapers" {
                Button("打开系统壁纸设置") {
                    if !store.demoMode, let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(store.demoMode)
            } else if item.id == "icloud-clouddocs" || ["ios-backups", "messages-attachments"].contains(item.id) {
                Button("打开系统储存空间管理") {
                    if !store.demoMode, let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(store.demoMode)
            } else if ["ollama", "huggingface", "lmstudio", "claude-vm"].contains(item.id) {
                Button(item.id == "claude-vm" ? "去 AI 助手" : "去本地模型") {
                    state.cancel()
                    if !embeddedInDiskBrowser { dismiss() }
                    store.selection = item.id == "claude-vm" ? .agentWorkspace : .models
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(state.isScanning)
            } else if ["uv", "pnpm-mac", "pnpm-local", "simulators", "docker"].contains(item.id) {
                Button("去开发工具预演") {
                    state.cancel()
                    if !embeddedInDiskBrowser { dismiss() }
                    store.openDeveloperTools(mode: item.id == "docker" || item.id == "simulators" ? .containers : .toolCaches)
                }
                .cnSecondaryGlassButton(size: .small)
                .disabled(state.isScanning)
            }
        }
    }
}
